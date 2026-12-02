--!strict
-- The thrown grenade's flight. No engine physics (it bounced unpredictably and some throws slid twice as far): a fixed-
-- step sim, sphere-cast against the world, so the same throw always lands, hops and settles the same way, and the
-- server's grenade and every client's drawing of it follow one path.
--   flight   gravity x def.Body.GravityScale, the ball sphere-cast along each step
--   a hop    the speed into the surface comes back x Restitution (lower with every hop: RestitutionDecay), the speed
--            along it loses Friction; no spin, no randomness
--   rolling  a hop softer than SettleSpeed off a floor ends the hopping: it rolls along the floor, slowing at Roll
--            studs/s^2 (and pulled down a slope), so it stops a few studs after its last hop on flat ground
-- Step it with GrenadeSim.advance(state, def, toTime, params): whole fixed steps of DT, whatever the frame rate, so the
-- server (Heartbeat) and a client (RenderStepped) reach the same state at the same flight time.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local GrenadeSim = {}

GrenadeSim.DT = 1 / 120 -- the fixed step (seconds)
local SKIN = 0.01 -- studs kept between the ball and a surface it rests on
local BACK = 0.05 -- each cast starts this far behind the ball: a cast ignores what it starts touching, so a step
-- that ends with the ball exactly against a wall would otherwise let the next step slip through it

-- Sphere-cast `move` from `from`, starting a little behind (BACK): the hit's distance along move (0 when the ball is
-- already against it), or nil.
local function cast(from: Vector3, radius: number, move: Vector3, params: RaycastParams): (RaycastResult?, number)
	local length = move.Magnitude
	if length < 1e-9 then
		return nil, 0
	end
	local dir = move / length
	local hit = Workspace:Spherecast(from - dir * BACK, radius, dir * (length + BACK), params)
	if not hit then
		return nil, 0
	end
	return hit, math.max(hit.Distance - BACK, 0)
end

-- Defaults when a def's Body doesn't say (the frag and smoke grenades set their own).
GrenadeSim.DEFAULTS = table.freeze({
	Size = 0.55,
	GravityScale = 1,
	Restitution = 0.3, -- the first hop: 30% of the speed into the ground comes back
	RestitutionDecay = 0.6, -- each later hop keeps 60% of the last one's restitution
	Friction = 0.45, -- each hop takes this share of the speed along the surface
	LandFriction = 0.7, -- the contact that ends the hopping (it lands) takes this share: it digs in, it doesn't skate
	Roll = 25, -- studs/s^2 of rolling resistance once it's down: a hard throw stops 3-5 studs after landing
	SettleSpeed = 3, -- studs/s: a hop softer than this off a floor ends the hopping; it rolls
	FloorY = 0.55, -- a surface whose normal points up at least this much is a floor (it can roll and rest on it)
})

export type State = {
	position: Vector3,
	velocity: Vector3,
	t: number, -- flight time reached (seconds, whole steps)
	hops: number,
	rolling: boolean, -- down on a floor, rolling
	stopped: boolean, -- at rest
	floor: Vector3?, -- the floor's normal while rolling
	contact: { position: Vector3, normal: Vector3, instance: Instance? }?, -- a Sticky or Shatter body's first contact (it ends the flight; instance: what it struck)
}

export type Bounce = { position: Vector3, normal: Vector3, speed: number }

local function body(def: any, key: string): number
	local b = def and def.Body
	local v = b and b[key]
	return if typeof(v) == "number" then v else GrenadeSim.DEFAULTS[key]
end

-- A grenade leaving the hand at origin with velocity.
function GrenadeSim.new(origin: Vector3, velocity: Vector3): State
	return { position = origin, velocity = velocity, t = 0, hops = 0, rolling = false, stopped = false, floor = nil, contact = nil }
end

-- The raycast filter a grenade flies through: the world only (pass the characters, the grenades folder, effects and
-- the camera to exclude), the same set on the server and on every client.
function GrenadeSim.params(exclude: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	return params
end

-- The world a grenade flies in, the same on the server and every client: characters, other grenades, smoke, effects,
-- moving patrol dummies and the camera (the viewmodel) excluded, so nothing that moves or exists on one side only
-- can turn one side's bounce from another's. Rebuilt per throw (cheap: a handful of folders and characters).
GrenadeSim.EXCLUDED_FOLDERS = table.freeze({ "CombatGrenades", "CombatSmoke", "CombatLocalFx", "CombatPatrol" })
function GrenadeSim.worldParams(): RaycastParams
	local list: { Instance } = {}
	for _, name in GrenadeSim.EXCLUDED_FOLDERS do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(list, f)
		end
	end
	if Workspace.CurrentCamera then
		table.insert(list, Workspace.CurrentCamera)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	return GrenadeSim.params(list)
end

local function gravity(def: any): Vector3
	return Vector3.new(0, -Workspace.Gravity * body(def, "GravityScale"), 0)
end

-- A contact: the speed into the surface comes back (or it settles on a floor), the speed along it loses Friction.
-- A Sticky body (the C4 charge) stops dead on its first contact, stuck to that surface; a Shatter body (the
-- molotov) breaks there. Either way the flight ends and s.contact says where and on what.
local function contact(s: State, def: any, v: Vector3, n: Vector3, at: Vector3, what: Instance?): (Vector3, Bounce?)
	local b = def and def.Body
	if b and (b.Sticky == true or b.Shatter == true) then
		s.stopped = true
		s.rolling, s.floor = false, nil
		s.contact = { position = at, normal = n, instance = what }
		return Vector3.zero, { position = at, normal = n, speed = math.max(-v:Dot(n), 0) }
	end
	local into = v:Dot(n)
	if into >= 0 then
		return v, nil -- grazing away from it
	end
	local along = v - n * into
	local tangent = along * (1 - body(def, "Friction"))
	local back = -into * body(def, "Restitution") * body(def, "RestitutionDecay") ^ s.hops
	local b: Bounce = { position = at, normal = n, speed = -into }
	if n.Y >= body(def, "FloorY") and back < body(def, "SettleSpeed") then
		s.rolling = true -- too soft to hop again: it lands, digs in, and rolls
		s.floor = n
		return along * (1 - body(def, "LandFriction")), b
	end
	s.hops += 1
	s.rolling = false
	s.floor = nil
	return tangent + n * back, b
end

-- One fixed step. Returns the contact it made, if any.
local function step(s: State, def: any, params: RaycastParams): Bounce?
	local h = GrenadeSim.DT
	s.t += h
	if s.stopped then
		return nil
	end
	local radius = math.max(body(def, "Size") * 0.5, 0.05)
	local g = gravity(def)
	local n = s.floor
	if s.rolling and n then
		-- along the floor: the slope's pull, rolling resistance against the motion
		local pull = g - n * g:Dot(n)
		local v = s.velocity - n * s.velocity:Dot(n) + pull * h
		local speed = v.Magnitude
		local slow = body(def, "Roll") * h
		if speed <= slow and pull.Magnitude <= body(def, "Roll") then
			s.velocity = Vector3.zero
			s.stopped = true -- at rest
			return nil
		end
		v = v * (math.max(speed - slow, 0) / math.max(speed, 1e-6))
		local start = s.position + n * SKIN
		local move = v * h
		local hit, along = cast(start, radius, move, params)
		local bounce: Bounce? = nil
		if hit then
			s.position = start + move.Unit * math.max(along - SKIN, 0)
			if hit.Normal.Y >= body(def, "FloorY") then
				s.floor = hit.Normal -- onto a new floor (a ramp): keep rolling along it
				v = v - hit.Normal * math.min(v:Dot(hit.Normal), 0)
			else
				s.rolling, s.floor = false, nil -- into a wall: it knocks off it
				v, bounce = contact(s, def, v, hit.Normal, hit.Position, hit.Instance)
			end
		else
			s.position = start + move
			-- back down onto the floor, or off an edge into the air
			local down, drop = cast(s.position, radius, -n * (SKIN * 2 + 0.25), params)
			if down and down.Normal.Y >= body(def, "FloorY") then
				s.position += -n * math.max(drop - SKIN, 0)
				s.floor = down.Normal
			else
				s.rolling, s.floor = false, nil
			end
		end
		s.velocity = v
		return bounce
	end
	-- in the air
	local v = s.velocity + g * h
	local move = v * h
	local hit, along = cast(s.position, radius, move, params)
	local bounce: Bounce? = nil
	if hit then
		s.position += move.Unit * math.max(along - SKIN, 0)
		v, bounce = contact(s, def, v, hit.Normal, hit.Position, hit.Instance)
	else
		s.position += move
	end
	s.velocity = v
	return bounce
end

-- Advance to flight time `toTime` (seconds since the throw) in whole fixed steps. Returns the contacts on the way.
function GrenadeSim.advance(s: State, def: any, toTime: number, params: RaycastParams): { Bounce }
	local bounces = {}
	local guard = 0
	while s.t + GrenadeSim.DT <= toTime + 1e-9 and guard < 2400 do
		guard += 1
		local b = step(s, def, params)
		if b then
			table.insert(bounces, b)
		end
	end
	return bounces
end

-- The whole flight from a throw for `duration` seconds (self-tests, aim previews): the final state and its contacts.
function GrenadeSim.run(def: any, origin: Vector3, velocity: Vector3, duration: number, params: RaycastParams): (State, { Bounce })
	local s = GrenadeSim.new(origin, velocity)
	local bounces = GrenadeSim.advance(s, def, duration, params)
	return s, bounces
end

return table.freeze(GrenadeSim)
