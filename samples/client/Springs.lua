--!strict
-- Small damped springs for the feedback layer (FOV punch, flinch roll, HUD pops). A spring rests at 0; kick() throws it
-- and step() lets it ring back. Each step is the exact solution of the damped spring over dt (no integrator error:
-- a 240 Hz Euler substep lost ~20% of a stiff spring's peak), capped at 0.1 s so a hitch never jumps it far.
-- Pure: no instances, no connections.
local Springs = {}

export type Spring = { x: number, v: number, w: number, z: number, k: number, c: number, g: number }

-- The first peak of a spring at rest given a unit velocity (so kick() can aim its peak exactly, at any damping).
local function unitPeak(w: number, z: number): number
	if math.abs(z - 1) < 1e-4 then
		return 1 / (w * math.exp(1)) -- x = t e^-wt, peaks at t = 1/w
	elseif z < 1 then
		local a = z * w
		local wd = w * math.sqrt(1 - z * z)
		local t = math.atan2(wd, a) / wd -- x = e^-at sin(wd t) / wd, peaks where tan(wd t) = wd / a
		return math.exp(-a * t) * math.sin(wd * t) / wd
	else
		local root = w * math.sqrt(z * z - 1)
		local r1, r2 = -z * w + root, -z * w - root
		local t = math.log(r2 / r1) / (r1 - r2) -- x = (e^r1t - e^r2t) / (r1 - r2)
		return (math.exp(r1 * t) - math.exp(r2 * t)) / (r1 - r2)
	end
end

-- frequency: natural angular frequency (rad/s; ~1/frequency is how long it takes to peak); damping: ratio, 1 = critical
-- (no overshoot), below 1 rings once or twice.
function Springs.new(frequency: number, damping: number): Spring
	return {
		x = 0,
		v = 0,
		w = frequency,
		z = damping,
		k = frequency * frequency,
		c = 2 * damping * frequency,
		g = unitPeak(frequency, damping),
	}
end

-- Advance the spring by dt; returns its displacement.
function Springs.step(s: Spring, dt: number): number
	local t = math.min(math.max(dt, 0), 0.1)
	if t <= 0 or (s.x == 0 and s.v == 0) then
		return s.x
	end
	local w, z, x0, v0 = s.w, s.z, s.x, s.v
	if math.abs(z - 1) < 1e-4 then
		-- critical: x = e^-wt (x0 + (v0 + w x0) t)
		local b = v0 + w * x0
		local e = math.exp(-w * t)
		s.x = e * (x0 + b * t)
		s.v = e * (v0 - w * b * t)
	elseif z < 1 then
		-- underdamped: x = e^-at (x0 cos wd t + (v0 + a x0) / wd sin wd t), a = z w
		local a = z * w
		local wd = w * math.sqrt(1 - z * z)
		local b = (v0 + a * x0) / wd
		local e = math.exp(-a * t)
		local cos, sin = math.cos(wd * t), math.sin(wd * t)
		s.x = e * (x0 * cos + b * sin)
		s.v = e * ((b * wd - a * x0) * cos - (a * b + x0 * wd) * sin)
	else
		-- overdamped: two decaying exponentials
		local root = w * math.sqrt(z * z - 1)
		local r1, r2 = -z * w + root, -z * w - root
		local c2 = (v0 - r1 * x0) / (r2 - r1)
		local c1 = x0 - c2
		local e1, e2 = math.exp(r1 * t), math.exp(r2 * t)
		s.x = c1 * e1 + c2 * e2
		s.v = r1 * c1 * e1 + r2 * c2 * e2
	end
	if math.abs(s.x) < 1e-5 and math.abs(s.v) < 1e-4 then
		s.x, s.v = 0, 0
	end
	return s.x
end

-- An impulse sized so that, from rest, the spring's first peak lands exactly at `peak` (any damping). Kicks on a
-- moving spring add up.
function Springs.kick(s: Spring, peak: number)
	s.v += peak / s.g
end

function Springs.reset(s: Spring)
	s.x, s.v = 0, 0
end

return table.freeze(Springs)
