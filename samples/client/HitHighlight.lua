--!strict
-- Who you're hitting: every body you hit glows through a Highlight whose strength is the damage you've been putting
-- into it lately, not an on/off switch.
--   heat      each confirmed hit adds damage / HeatPerDamage (a headshot a little more); heat decays smoothly
--             (Tau), so one pistol hit is a quick red blink, sustained machine-gun fire keeps the body lit and
--             white-rimmed, and letting off fades it out
--   look      the fill is red, its strength rising with heat; the outline is white, reaching full sooner; each hit
--             also flashes the fill toward white for a few frames (Flash), so single hits still read as hits
--   depth     Occluded: it never shows a body through a wall
--   budget    Roblox draws at most 31 Highlights at once, so this uses at most MaxActive; past that, the faintest one
--             is handed to the new target
--   off       setEnabled(false) (the player's Hit highlight setting, or CombatConfig.HitFeedback.Highlight) clears
--             every highlight; while a game hides the combat HUD (Combat.API setHudHidden) they're disabled too
-- Built by Hud.new, fed by Hud:hitFeedback from the server's Hit confirms (yours only), stepped by Hud.step. Inert at
-- require. Local to this client: nobody else sees your highlights.
local Workspace = game:GetService("Workspace")

local HitHighlight = {}
HitHighlight.__index = HitHighlight

HitHighlight.STYLE = table.freeze({
	FillColor = Color3.fromRGB(255, 52, 40), -- a hot red
	OutlineColor = Color3.fromRGB(255, 255, 255),
	FlashColor = Color3.fromRGB(255, 236, 228), -- the fill's colour on the hit frames
	HeatPerDamage = 34, -- this much damage is one heat (full strength)
	HeadshotBonus = 0.35, -- extra heat on a headshot
	KillBonus = 0.6, -- extra heat on the hit that kills or downs
	MaxHeat = 1.8, -- heat stops building here (so a long burst fades in a sensible time)
	Tau = 0.17, -- s: heat decays as exp(-dt / Tau)
	Flash = 0.07, -- s the white flash on each hit takes to fade
	FillMin = 0.92, -- the fill's transparency at the faintest...
	FillMax = 0.38, -- ...and at full heat (never solid: you still see the body)
	OutlineMin = 0.85, -- the outline's transparency at the faintest...
	OutlineMax = 0, -- ...and at full heat
	OutlineCurve = 0.55, -- the outline reaches full sooner than the fill (heat ^ this)
	Cutoff = 0.02, -- heat under this: the highlight goes back to the pool
	MaxActive = 12, -- highlights in use at once (Roblox renders 31 in all)
})

-- The look for a heat and a flash (pure): (fill transparency, outline transparency, fill colour).
function HitHighlight.look(heat: number, flash: number): (number, number, Color3)
	local s = HitHighlight.STYLE
	local h = math.clamp(heat, 0, 1)
	local fill = s.FillMin + (s.FillMax - s.FillMin) * h
	local outline = s.OutlineMin + (s.OutlineMax - s.OutlineMin) * (h ^ s.OutlineCurve)
	local f = math.clamp(flash, 0, 1)
	-- the flash brightens the fill a little too, so even a faint target blinks
	fill = math.max(s.FillMax * 0.8, fill - 0.25 * f)
	return fill, outline, s.FillColor:Lerp(s.FlashColor, 0.55 * f)
end

-- The heat a hit adds (pure).
function HitHighlight.heatFor(damage: number, headshot: boolean?, final: boolean?): number
	local s = HitHighlight.STYLE
	local heat = math.max(damage, 0) / s.HeatPerDamage
	if headshot then
		heat += s.HeadshotBonus
	end
	if final then
		heat += s.KillBonus
	end
	return heat
end

-- (Combat.API setHudHidden) whether a game has the combat HUD hidden, read lazily from ClientHub
local hubModule: any = nil
local function hudHidden(): boolean
	if hubModule == nil then
		local ok, m = pcall(function()
			local h = script.Parent.Parent and (script.Parent.Parent :: Instance):FindFirstChild("ClientHub")
			return if h and h:IsA("ModuleScript") then require(h) :: any else nil
		end)
		hubModule = if ok and m then m else false
	end
	return hubModule ~= false and hubModule.isHudHidden ~= nil and hubModule.isHudHidden() == true
end

-- parent: where the Highlights live (default: a local folder in Workspace, made on first use).
function HitHighlight.new(parent: Instance?)
	local self = setmetatable({
		parent = parent,
		folder = nil :: Folder?,
		enabled = true,
		targets = {} :: { [Model]: any }, -- model -> { heat, flash, highlight }
		pool = {} :: { Highlight },
		count = 0, -- highlights in use
	}, HitHighlight)
	return self
end

function HitHighlight._folder(self: any): Instance
	if self.parent then
		return self.parent
	end
	local f = self.folder
	if f == nil or f.Parent == nil then
		f = Instance.new("Folder")
		f.Name = "CombatHitHighlights"
		f.Parent = Workspace
		self.folder = f
	end
	return f :: Folder
end

function HitHighlight._take(self: any, model: Model): Highlight?
	local s = HitHighlight.STYLE
	local h: Highlight? = table.remove(self.pool)
	if h == nil or h.Parent == nil then
		if self.count >= s.MaxActive then
			-- out of budget: hand over the faintest one
			local faintest, low = nil, math.huge
			for m, t in self.targets do
				if t.highlight and t.heat < low then
					faintest, low = m, t.heat
				end
			end
			if faintest == nil then
				return nil
			end
			local t = self.targets[faintest]
			h = t.highlight
			t.highlight = nil
			self.targets[faintest] = nil
			self.count -= 1
		else
			local new = Instance.new("Highlight")
			new.Name = "HitHighlight"
			new.DepthMode = Enum.HighlightDepthMode.Occluded
			new.OutlineColor = s.OutlineColor
			h = new
		end
	end
	local hl = h :: Highlight
	hl.Adornee = model
	hl.FillTransparency = 1
	hl.OutlineTransparency = 1
	hl.Enabled = false
	hl.Parent = self:_folder()
	self.count += 1
	return hl
end

function HitHighlight._release(self: any, model: Model)
	local t = self.targets[model]
	if not t then
		return
	end
	self.targets[model] = nil
	local h = t.highlight
	if h then
		self.count -= 1
		h.Enabled = false
		h.Adornee = nil
		if h.Parent ~= nil then
			table.insert(self.pool, h)
		end
	end
end

-- A hit of yours, confirmed by the server: model (the body or vehicle hit), damage dealt, and whether it was a
-- headshot or the hit that killed or downed it.
function HitHighlight.hit(self: any, model: Instance?, damage: number, headshot: boolean?, final: boolean?)
	if not self.enabled or typeof(model) ~= "Instance" or not (model :: Instance):IsA("Model") or (model :: Instance).Parent == nil then
		return
	end
	local m = model :: Model
	local t = self.targets[m]
	if not t then
		t = { heat = 0, flash = 0, highlight = nil }
		self.targets[m] = t
	end
	if t.highlight == nil then
		t.highlight = self:_take(m)
	end
	t.heat = math.min(t.heat + HitHighlight.heatFor(damage, headshot, final), HitHighlight.STYLE.MaxHeat)
	t.flash = 1
	self:_apply(t)
end

function HitHighlight._apply(self: any, t: any)
	local h = t.highlight
	if not h then
		return
	end
	local fill, outline, color = HitHighlight.look(t.heat, t.flash)
	h.FillTransparency = fill
	h.OutlineTransparency = outline
	h.FillColor = color
	h.Enabled = not hudHidden()
end

function HitHighlight.step(self: any, dt: number)
	local s = HitHighlight.STYLE
	local decay = math.exp(-dt / s.Tau)
	local flashDecay = math.exp(-dt / s.Flash)
	for m, t in self.targets do
		t.heat *= decay
		t.flash *= flashDecay
		if t.heat < s.Cutoff or m.Parent == nil then
			self:_release(m)
		else
			if t.highlight == nil then
				t.highlight = self:_take(m)
			end
			self:_apply(t)
		end
	end
end

-- The player's setting (or the game's): off clears every highlight at once.
function HitHighlight.setEnabled(self: any, on: boolean)
	self.enabled = on
	if not on then
		for m in self.targets do
			self:_release(m)
		end
	end
end

-- (tests) the heat on a model, and how many highlights are in use
function HitHighlight.heatOf(self: any, model: Model): number
	local t = self.targets[model]
	return if t then t.heat else 0
end

function HitHighlight.highlightOf(self: any, model: Model): Highlight?
	local t = self.targets[model]
	return if t then t.highlight else nil
end

function HitHighlight.destroy(self: any)
	for m in self.targets do
		self:_release(m)
	end
	for _, h in self.pool do
		h:Destroy()
	end
	table.clear(self.pool)
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
end

return HitHighlight
