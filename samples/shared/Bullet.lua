--!strict
-- Ballistic rounds (CombatConfig.BulletMode = "Ballistic"). A round leaves `origin` along `direction` at the weapon's
-- MuzzleVelocity and drops under BulletGravity. Its path is a closed form of (origin, direction, speed, gravity, t),
-- so the shooter, every observer and the server trace exactly the same curve however their frames fall.
--
-- Hit claims: the shooter's client steps its rounds (segment raycasts) and claims a body hit with the shot serial,
-- the pellet index, the part and the round's travel time t. The server already holds that shot's origin and seeded
-- direction, so it rebuilds the arc point at t and accepts the claim only if
--   * t is a legal flight time (0 < t <= the round's max age),
--   * the claim didn't arrive before the round could have got there (or long after),
--   * the claimed part's recorded pose (HitHistory) around fire time + t lies on the arc (TOLERANCE), and
--   * no world geometry stands between the muzzle and that point along the arc (Bullet.clear).
local Bullet = {}

Bullet.TOLERANCE = 2.5 -- studs between the arc point and the claimed part's recorded surface
Bullet.REWIND = 0.5 -- seconds of the victim's history before fire time + t that may hold the pose the shooter saw
Bullet.EARLY = 0.2 -- a claim may arrive this much sooner than the round's flight time (network jitter)
Bullet.LATE = 1.0 -- ...and at most this much later
Bullet.STEP = 0.25 -- seconds per server wall-check segment (the chord stays within ~0.15 stud of the curve)

export type Shot = {
	origin: Vector3,
	direction: Vector3,
	speed: number,
	gravity: number,
	maxAge: number,
	at: number, -- server clock when the shot was accepted
}

function Bullet.speed(def: any): number
	return def.MuzzleVelocity or 600
end

function Bullet.gravity(def: any, config: any): number
	return def.BulletGravity or config.BulletGravity or 18
end

-- Longest flight: the config's cap, and never past the weapon's Range.
function Bullet.maxAge(def: any, config: any): number
	local cap = config.BulletMaxAge or 2.2
	if def.Range then
		cap = math.min(cap, def.Range / Bullet.speed(def))
	end
	return cap
end

-- Where the round is t seconds after leaving origin.
function Bullet.at(origin: Vector3, direction: Vector3, speed: number, gravity: number, t: number): Vector3
	return origin + direction * (speed * t) - Vector3.new(0, 0.5 * gravity * t * t, 0)
end

function Bullet.velocity(direction: Vector3, speed: number, gravity: number, t: number): Vector3
	return direction * speed - Vector3.new(0, gravity * t, 0)
end

-- How far below the line of fire a round has fallen after covering `distance` studs.
function Bullet.drop(distance: number, speed: number, gravity: number): number
	local t = distance / speed
	return 0.5 * gravity * t * t
end

-- Distance flown in t seconds (damage falloff is by this).
function Bullet.distance(speed: number, t: number): number
	return speed * t
end

-- The tracer streak's length for a round at `speed` (CombatConfig.Tracer; longer for your own rounds).
function Bullet.tracerLength(tracer: any, speed: number, mine: boolean): number
	local length = math.clamp(speed * tracer.LengthPerSpeed, tracer.MinLength, tracer.MaxLength)
	return if mine then length * tracer.MineScale else length
end

-- Claim timing: a legal flight time, not claimed sooner than the round could fly it nor long after.
function Bullet.timingOk(travel: any, sinceFire: number, maxAge: number): (boolean, string)
	if typeof(travel) ~= "number" or travel ~= travel or travel <= 0 or travel > maxAge + 1e-3 then
		return false, "travel"
	end
	if sinceFire < travel - Bullet.EARLY then
		return false, "early"
	end
	if sinceFire > travel + Bullet.LATE then
		return false, "late"
	end
	return true, "ok"
end

-- The whole claim check apart from walls. nearest(point, from, to) -> studs from point to the claimed part's
-- recorded surface over [from, to] (the server passes HitHistory.nearest for the claimed victim and part).
function Bullet.checkClaim(shot: Shot, travel: any, now: number, nearest: (Vector3, number, number) -> number): (boolean, string, Vector3?)
	local ok, why = Bullet.timingOk(travel, now - shot.at, shot.maxAge)
	if not ok then
		return false, why, nil
	end
	local point = Bullet.at(shot.origin, shot.direction, shot.speed, shot.gravity, travel)
	if nearest(point, shot.at + travel - Bullet.REWIND, now) > Bullet.TOLERANCE then
		return false, "off-arc", point
	end
	return true, "ok", point
end

-- A short straight ray through the arc point at t, along the round's flight there (`back` studs either side): the
-- server traces it against the victim's recorded poses (HitHistory.resolve) to find which body part the round
-- actually entered, so a claim can't turn a chest hit into a headshot by naming the head.
function Bullet.finalRay(shot: Shot, t: number, back: number): (Vector3, Vector3, number)
	local point = Bullet.at(shot.origin, shot.direction, shot.speed, shot.gravity, t)
	local dir = Bullet.velocity(shot.direction, shot.speed, shot.gravity, t).Unit
	return point - dir * back, dir, back * 2
end

-- No world geometry along the arc from the muzzle to t (stopping `short` studs before the end, the target's own
-- surface). params should exclude every character, and the victim's own model. Blocked, it also returns what blocked.
function Bullet.clear(shot: Shot, t: number, params: RaycastParams, short: number?): (boolean, Instance?)
	local steps = math.max(1, math.ceil(t / Bullet.STEP))
	local last = shot.origin
	for k = 1, steps do
		local tk = t * k / steps
		local point = Bullet.at(shot.origin, shot.direction, shot.speed, shot.gravity, tk)
		local delta = point - last
		if k == steps and short then
			local length = delta.Magnitude
			if length <= short then
				break
			end
			delta = delta.Unit * (length - short)
		end
		local hit = workspace:Raycast(last, delta, params)
		if hit then
			return false, hit.Instance
		end
		last = point
	end
	return true
end

return table.freeze(Bullet)
