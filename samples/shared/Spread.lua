--!strict
-- Seeded shot spread, shared by client prediction and server validation (CombatConfig.ServerSpreadValidation).
-- The server hands each equip a random seed; shot n's offset inside the spread cone is a pure function of
-- (seed, n), so both sides compute the same direction without trusting the client's. The client sends its aim
-- (pre-spread) and its cone; the server rebuilds the direction and refuses cones below its own floor.
local Spread = {}

local TWO32 = 4294967296

-- 32-bit multiply without losing precision in doubles (split into 16-bit halves).
local function mul32(a: number, b: number): number
	local aLo, aHi = bit32.band(a, 0xFFFF), bit32.rshift(a, 16)
	local bLo, bHi = bit32.band(b, 0xFFFF), bit32.rshift(b, 16)
	local mid = (aHi * bLo + aLo * bHi) % 65536
	return (aLo * bLo + mid * 65536) % TWO32
end

-- Integer avalanche hash (lowbias32).
local function hash(x: number): number
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7feb352d)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846ca68b)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x
end

-- Uniform point in the unit disc for shot `serial` under `seed` (both integers).
function Spread.offset(seed: number, serial: number): (number, number)
	local s = bit32.band(math.floor(seed), 0xFFFFFFFF)
	local n = bit32.band(math.floor(serial), 0xFFFFFFFF)
	local h1 = hash(bit32.bxor(s, mul32(n, 0x9E3779B1)))
	local h2 = hash(bit32.bxor(h1, 0x85EBCA6B))
	local radius = math.sqrt(h1 / TWO32)
	local angle = h2 / TWO32 * math.pi * 2
	return radius * math.cos(angle), radius * math.sin(angle)
end

-- A uniform point for pellet `index` of shot `serial`: an independent stream per pellet (the pattern's jitter).
local function pelletUniform(seed: number, serial: number, index: number): (number, number)
	local s = bit32.band(math.floor(seed), 0xFFFFFFFF)
	local mixed = bit32.bxor(s, mul32(bit32.band(math.floor(index), 0xFFFF) + 1, 0x27D4EB2D))
	return Spread.offset(mixed, serial)
end

-- PELLET PATTERN. N independent points in a uniform disc put half of them in its outer third, so anywhere from 1 to 8
-- of 8 pellets landed at the same range, and some shots clumped off one side. A shotgun throws a fixed pattern: one pellet at the centre, an inner ring and an outer ring evenly spaced, the
-- whole pattern turned by a seeded angle each shot, every pellet nudged by a small seeded jitter. Radii are shares of
-- the cone. A pure function of (seed, serial, index, count), so client and server build the same fan.
Spread.PATTERN = table.freeze({
	Inner = 0.35, -- the inner ring's radius
	Outer = 0.7, -- the outer ring's radius
	InnerShare = 0.4, -- of the pellets past the centre one, the share in the inner ring (8 pellets: 1 + 3 + 4)
	Jitter = 0.08, -- each pellet's random nudge, as a share of the cone
})

-- Where pellet `index` (1..count) sits in the pattern before the turn and the jitter: (radius, angle).
function Spread.patternPoint(index: number, count: number): (number, number)
	if index <= 1 or count <= 1 then
		return 0, 0
	end
	local rest = count - 1
	local inner = math.max(1, math.ceil(rest * Spread.PATTERN.InnerShare - 1e-9))
	local outer = rest - inner
	local k = index - 1
	if k <= inner then
		return Spread.PATTERN.Inner, (k - 1) / inner * math.pi * 2
	end
	return Spread.PATTERN.Outer, (k - inner - 0.5) / math.max(outer, 1) * math.pi * 2 -- between the inner ring's spokes
end

-- Offset of pellet `index` (1..count) of shot `serial` in the unit disc, the same on client and server: the pattern
-- point, turned by the shot's angle, plus jitter. Without a count (an old caller), an independent uniform point.
function Spread.pelletOffset(seed: number, serial: number, index: number, count: number?): (number, number)
	local jx, jy = pelletUniform(seed, serial, index)
	if not count then
		return jx, jy
	end
	local tx, ty = Spread.offset(bit32.bxor(bit32.band(math.floor(seed), 0xFFFFFFFF), 0x5BD1E995), serial)
	local turn = math.atan2(ty, tx)
	local r, a = Spread.patternPoint(index, count)
	local x = r * math.cos(a + turn) + jx * Spread.PATTERN.Jitter
	local y = r * math.sin(a + turn) + jy * Spread.PATTERN.Jitter
	local m = math.sqrt(x * x + y * y)
	if m > 1 then
		x, y = x / m, y / m
	end
	return x, y
end

-- How much bloom, movement and air widen a gun's cone. A pellet gun's pattern barely blooms and moves half as much
-- (its spread is the pattern, not recoil); every other gun takes them in full. GunWeapon and Spread.floor both use it.
-- MOVE_SCALE tunes every gun's moving term; the client's cone and the server's floor below both take it, so an honest
-- moving shot still passes
Spread.MOVE_SCALE = 0.5

function Spread.weights(def: any): (number, number, number)
	if def and def.Pellets then
		return 0.25, 0.5, 0.5
	end
	return 1, 1, 1
end

-- The shot direction: aim tilted inside a cone of half-angle coneDegrees by the disc offset (ox, oy).
function Spread.apply(aim: Vector3, coneDegrees: number, ox: number, oy: number): Vector3
	local frame = CFrame.lookAt(Vector3.zero, aim.Unit)
	local t = math.tan(math.rad(math.max(coneDegrees, 0)))
	return frame:VectorToWorldSpace(Vector3.new(ox * t, oy * t, -1)).Unit
end

-- BLOOM MODEL (recoil = inaccuracy, never aim movement). Each shot adds BloomPerShot degrees to the cone, capped at
-- BloomMax; both scale down toward AdsBloomScale while aimed (ease 0 = hip, 1 = aimed). Once the trigger has rested
-- for BloomDelay seconds, bloom falls at BloomRecovery degrees per second. The client applies it per frame; the
-- server simulates the same thing from accepted shot times with the aimed (smallest) numbers, a low estimate.
function Spread.bloomScale(def: any, ease: number): number
	return 1 + (def.Spread.AdsBloomScale - 1) * math.clamp(ease, 0, 1)
end

function Spread.bloomAfterShot(def: any, bloom: number, ease: number): number
	local k = Spread.bloomScale(def, ease)
	return math.min(bloom + def.Spread.BloomPerShot * k, def.Spread.BloomMax * k)
end

-- server: state = {bloom, at = last accepted shot}; decay to `now` before judging a shot, add after accepting it
function Spread.decay(def: any, state: { bloom: number, at: number }, now: number): number
	local resting = math.max(0, now - state.at - def.Spread.BloomDelay)
	state.bloom = math.max(0, state.bloom - def.Spread.BloomRecovery * resting)
	state.at = now
	return state.bloom
end

function Spread.add(def: any, state: { bloom: number, at: number })
	state.bloom = Spread.bloomAfterShot(def, state.bloom, 1)
end

-- The smallest cone an honest client could be using: ADS base, plus part of the simulated bloom, plus the low end
-- of the movement/air terms from the server's view of the shooter (which lags the client), with slack.
function Spread.floor(def: any, bloom: number, flatSpeed: number, walkSpeed: number, airborne: boolean): number
	local s = def.Spread
	local wBloom, wMove, wAir = Spread.weights(def)
	local moving = math.clamp(flatSpeed / math.max(walkSpeed, 1), 0, 1)
	-- the tightest aimed cone it has: a shouldered aim's own (Spread.Shoulder: x0.6 of the hip) when that's
	-- under the sights' (the client aims with it, never with Ads)
	local aimed = if typeof(def.Ads) == "table" and def.Ads.Mode == "Shoulder" and typeof(s.Shoulder) == "number" then math.min(s.Shoulder, s.Ads) else s.Ads
	local cone = aimed + bloom * 0.6 * wBloom + s.Move * wMove * moving * 0.25 * 0.5 * Spread.MOVE_SCALE + (if airborne then s.Air * wAir * 0.5 * 0.5 else 0)
	return cone * 0.85
end

-- A claimed cone is acceptable if it is a real number at or above the floor (and not absurdly wide).
function Spread.accepts(cone: number, floor: number): boolean
	return cone == cone and cone >= floor - 1e-4 and cone <= 45
end

return table.freeze(Spread)
