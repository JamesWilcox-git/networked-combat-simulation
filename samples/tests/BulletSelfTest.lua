--!strict
-- Self-test for ballistic rounds (no Play): the arc, client stepping against the server's closed form, the hit-claim
-- rules (Bullet.checkClaim) and the wall check (Bullet.clear, with a temporary wall part that is removed again).
--   print(require(game.ReplicatedStorage.Combat.Tests.BulletSelfTest)())
local Combat = script.Parent.Parent
local Bullet = require(Combat:WaitForChild("Bullet")) :: any
local Config = require(Combat:WaitForChild("CombatConfig")) :: any
local Weapons = require(Combat:WaitForChild("Weapons")) :: any

return function(): string
	local report = {}
	local function check(ok: boolean, label: string)
		assert(ok, "FAILED: " .. label)
		table.insert(report, "ok  " .. label)
	end
	local kestrel = Weapons.Kestrel
	local speed, g = Bullet.speed(kestrel), Bullet.gravity(kestrel, Config)
	check(speed == 650 and g == 18, "KESTREL: 650 studs/s, gravity 18")

	-- drop at 300 studs: 0.5 x 18 x (300/650)^2 = 1.92
	local drop = Bullet.drop(300, speed, g)
	check(math.abs(drop - 1.917) < 0.01, string.format("KESTREL drops %.2f studs over 300 (about 1.9)", drop))
	local origin = Vector3.new(0, 10, 0)
	local dir = Vector3.new(0, 0, -1)
	local t300 = 300 / speed
	local p300 = Bullet.at(origin, dir, speed, g, t300)
	check(math.abs((origin.Y - p300.Y) - drop) < 1e-6 and math.abs(p300.Z + 300) < 1e-6, "the closed-form arc agrees with the drop formula")

	-- the client steps the arc frame by frame (uneven frames) and finds a wall at 300 studs by its segment
	-- raycast; the time it claims must put the server's closed-form point on that same spot
	local aim = Vector3.new(0.1, 0.02, -1).Unit
	local wallZ = -300
	local rng = Random.new(7)
	local t, last = 0, origin
	local hitAt: Vector3? = nil
	local tHit = 0
	local worst = 0
	while t < 2 and not hitAt do
		local dt = rng:NextNumber(1 / 240, 1 / 30)
		local t1 = t + dt
		local p1 = Bullet.at(origin, aim, speed, g, t1)
		-- chord vs curve: the midpoint of the frame's segment against the true mid-time point
		local mid = Bullet.at(origin, aim, speed, g, t + dt / 2)
		worst = math.max(worst, ((last + p1) / 2 - mid).Magnitude)
		if p1.Z <= wallZ then
			local fraction = (wallZ - last.Z) / (p1.Z - last.Z)
			hitAt = last + (p1 - last) * fraction
			tHit = t + dt * fraction
		end
		t, last = t1, p1
	end
	check(hitAt ~= nil, "a stepped round reaches the wall")
	local server = Bullet.at(origin, aim, speed, g, tHit)
	check((server - (hitAt :: Vector3)).Magnitude < 0.02, string.format("client hit point and server arc point agree within %.4f studs", (server - (hitAt :: Vector3)).Magnitude))
	check(worst < 0.01, string.format("frame chords stay within %.4f studs of the curve", worst))

	-- hit claims (the server's rule): a target standing on the arc at t = 0.4 s
	local shot = {
		origin = origin,
		direction = aim,
		speed = speed,
		gravity = g,
		maxAge = Bullet.maxAge(kestrel, Config),
		at = 100,
	}
	local truth = Bullet.at(origin, aim, speed, g, 0.4)
	local function standingAt(spot: Vector3)
		return function(point: Vector3): number
			return math.max(0, (point - spot).Magnitude - 1)
		end
	end
	local ok, why = Bullet.checkClaim(shot, 0.4, 100.45, standingAt(truth))
	check(ok, "a claim at the true arc point passes (" .. why .. ")")
	ok, why = Bullet.checkClaim(shot, 0.4, 100.45, standingAt(truth + Vector3.new(0, 6, 0)))
	check(not ok and why == "off-arc", "a target 6 studs off the arc is refused (" .. why .. ")")
	ok, why = Bullet.checkClaim(shot, 0.4, 100.1, standingAt(truth))
	check(not ok and why == "early", "a claim arriving before the round could have got there is refused (" .. why .. ")")
	ok, why = Bullet.checkClaim(shot, 3, 103, standingAt(Bullet.at(origin, aim, speed, g, 3)))
	check(not ok and why == "travel", "a travel time past the round's life is refused (" .. why .. ")")
	ok, why = Bullet.checkClaim(shot, 0.4, 102, standingAt(truth))
	check(not ok and why == "late", "a claim held back long after the hit is refused (" .. why .. ")")
	ok, why = Bullet.checkClaim(shot, -0.1, 100.2, standingAt(truth))
	check(not ok and why == "travel", "a negative travel time is refused")
	ok = Bullet.checkClaim(shot, 0 / 0, 100.2, standingAt(truth))
	check(not ok, "a NaN travel time is refused")

	-- every gun's rounds: speeds as specified, life capped by Range
	local speeds = { Kestrel = 650, Merlin = 480, Wren = 420, Harrier = 380, Osprey = 950 }
	for id, v in speeds do
		check(Weapons[id].MuzzleVelocity == v, string.format("%s: %d studs/s", id, v))
	end
	local harrier = Weapons.Harrier
	check(math.abs(Bullet.maxAge(harrier, Config) - harrier.Range / harrier.MuzzleVelocity) < 1e-6, string.format("HARRIER pellets fly %.2f s (out to its %d-stud range)", Bullet.maxAge(harrier, Config), harrier.Range))
	check(Bullet.maxAge(Weapons.Osprey, Config) <= Config.BulletMaxAge, "OSPREY rounds live at most BulletMaxAge")

	-- tracers: streak length scales with speed, clamped
	local style = Config.Tracer
	check(math.abs(Bullet.tracerLength(style, 650, false) - 19.5) < 1e-6, "KESTREL streak 19.5 studs (650 x 0.03)")
	check(Bullet.tracerLength(style, 380, false) == style.MinLength, "HARRIER pellet streaks clamp to the 12-stud minimum")
	check(math.abs(Bullet.tracerLength(style, 650, true) - 19.5 * 1.35) < 1e-6, "your own rounds are drawn 1.35x longer")
	check(Weapons.Osprey.TracerColor ~= nil and Weapons.Osprey.TracerColor ~= style.Color, "OSPREY has its own cooler tracer colour")

	-- walls: a temporary wall across the arc at 150 studs blocks the claim; without it the arc is clear
	-- (temporary objects live under one Workspace folder, removed in a pcall'd cleanup)
	local temp = Instance.new("Folder")
	temp.Name = "_TEMP_Scripter"
	temp.Parent = workspace
	local blocked, before = false, false
	local fixtureOk, fixtureErr = pcall(function()
		local wall = Instance.new("Part")
		wall.Name = "BulletSelfTestWall"
		wall.Anchored = true
		wall.Size = Vector3.new(60, 60, 2)
		wall.Position = Vector3.new(0, 5000, -150)
		wall.Parent = temp
		local high = { origin = Vector3.new(0, 5000, 0), direction = Vector3.new(0, 0, -1), speed = speed, gravity = g, maxAge = 2, at = 0 }
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { wall }
		blocked = not Bullet.clear(high, 0.4, params, 1)
		before = Bullet.clear(high, 0.2, params, 1)
	end)
	pcall(function()
		temp:Destroy()
	end)
	assert(fixtureOk, fixtureErr)
	check(blocked, "a wall between the muzzle and the claimed point blocks the hit")
	check(before, "a target in front of that wall is still reachable")
	return table.concat(report, "\n")
end
