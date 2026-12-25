--!nonstrict
-- The bodies you see for a second when somebody makes a noise. They mark where a person was, never where they are.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = script.Parent.Parent.World
local Quality = require(Kit.Quality)
local Rig = require(Kit.Rig)

local Phantoms = {}

local S
local KIND = Config.Noise
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local SOLID = 0.24 -- share of its life a silhouette stays bright
local SPEEDS = Config.Move.Speed
-- Seconds a silhouette lasts. Noises that are not here either draw no body or have their own controller.
local LIFE = {
	[KIND.Step] = 0.95,
	[KIND.Strike] = 1.15,
	[KIND.Clap] = 1.35,
	[KIND.Flare] = 1.6,
	[KIND.Heartbeat] = 0.8,
}
local ACTS = { [KIND.Strike] = "Strike", [KIND.Clap] = "Clap" }

local folder
local pool = {}
local queue = {}
local strides = {} -- [colour] = which foot comes next
local clock = 0
local reducedFlash = false

function Phantoms:Init(services)
	S = services
end

--[[
	The shared body. Rig:Pose(frame, stance, speed, dt) draws it anywhere (anchored); Rig:Animate(speed, stance, dt) only
	moves the limbs of a body that physics carries. HipHeight for a Humanoid is Config.Body.RootHeight - 1.
	options: simple (fewer parts), parent
]]
function Phantoms.NewRig(colour: number?, options)
	return Rig.new("Body", colour or 0, options)
end

function Phantoms.NewListenerRig(options)
	return Rig.new("Listener", Palette.ListenerIndex, options)
end

-- An outline that walls still hide. Used sparingly: the engine and the eye both tire of them.
function Phantoms.Outline(rig, color: Color3?): Highlight
	local highlight = Instance.new("Highlight")
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = Color3.new()
	highlight.FillTransparency = 0.5
	highlight.OutlineColor = color or Palette.Echo(rig.Colour, 0.3)
	highlight.Adornee = rig.Model
	highlight.Parent = rig.Model
	return highlight
end

local function build(tier)
	while #pool > tier.phantoms do
		table.remove(pool).rig:Destroy()
	end
	while #pool < tier.phantoms do
		local rig = Rig.new("Body", 0, { simple = true, motors = false, parent = folder })
		local highlight = Phantoms.Outline(rig)
		highlight.Enabled = false
		rig:Park()
		table.insert(pool, { rig = rig, highlight = highlight, live = false, born = 0, life = 1 })
	end
end

function Phantoms:Flash(position: Vector3, yaw: number, stance: number?, colour: number?, seconds: number?, act: string?)
	local slot
	for _, candidate in pool do
		if not candidate.live then
			slot = candidate
			break
		elseif not slot or candidate.born < slot.born then
			slot = candidate
		end
	end
	if not slot then
		return
	end
	colour = colour or 0
	stance = stance or Config.Stance.Still
	local rig = slot.rig
	slot.live = true
	slot.born = clock
	slot.life = seconds or 1
	-- Caught at the moment the foot lands, left and right in turn.
	local stride = (strides[colour] or 0) + 0.5
	strides[colour] = stride % 1
	rig:SetPhase(stride + 0.06)
	rig:SetColour(colour)
	rig._act = nil
	if act then
		rig:Act(act)
		rig._actTime = 0.17
	end
	rig:Pose(CFrame.new(position) * CFrame.Angles(0, yaw or 0, 0), stance, SPEEDS[stance] or 0, 0)
	slot.highlight.OutlineColor = Palette.Echo(colour, 0.3)
	slot.highlight.OutlineTransparency = 0
	slot.highlight.FillTransparency = 0.5
	slot.highlight.Enabled = true
end

function Phantoms:Start()
	folder = Instance.new("Folder")
	folder.Name = "Phantoms"
	folder.Parent = workspace
	self.Folder = folder
	reducedFlash = S.State.Settings.reducedFlash == true
	build(Quality.Tier)
	Quality.Changed:Connect(build)
	S.State.SettingsChanged:Connect(function(settings)
		reducedFlash = settings.reducedFlash == true
	end)
	S.State.NoiseHeard:Connect(function(event)
		-- Ghosts already see every body, and your own is drawn by Character.
		if S.State.Me.state == "Ghost" then
			return
		end
		local life = LIFE[event.k]
		if life and event.s and not event.w then
			self:Flash(event.p + ROOT, event.y, event.s, event.c, life, ACTS[event.k])
		end
		for _, echo in event.e or {} do
			-- The clap has to reach them before they show.
			table.insert(queue, { at = clock + (echo.p - event.p).Magnitude / Config.Echo.WaveSpeed, echo = echo })
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and round.phase ~= "Silence" and round.phase ~= "Overtime" then
			self:Clear()
		end
	end)
end

local function retire(slot)
	slot.live = false
	slot.highlight.Enabled = false
	slot.rig:Park()
end

function Phantoms:Clear()
	table.clear(queue)
	for _, slot in pool do
		if slot.live then
			retire(slot)
		end
	end
end

function Phantoms:Count(): (number, number)
	local live = 0
	for _, slot in pool do
		if slot.live then
			live += 1
		end
	end
	return live, #pool
end

function Phantoms:Step(dt)
	clock += dt
	for index = #queue, 1, -1 do
		local entry = queue[index]
		if clock >= entry.at then
			table.remove(queue, index)
			local echo = entry.echo
			if echo.c == Palette.ListenerIndex then
				S.Listener:Caught(echo) -- it has a body of its own, and it is not one of these
			else
				self:Flash(echo.p, echo.y, echo.s, echo.c, 1.5)
			end
		end
	end
	for _, slot in pool do
		if slot.live then
			local x = (clock - slot.born) / slot.life
			if x >= 1 then
				retire(slot)
			else
				local fall = math.clamp((x - SOLID) / (1 - SOLID), 0, 1)
				-- White-hot as the wave crosses it, settled a blink later, then it goes out where it stands.
				local flash = if reducedFlash then 0 else math.max(0, 1 - x / 0.1) * 0.17
				slot.rig:SetGlow((1 + flash) * (1 - fall) ^ 1.8)
				slot.highlight.OutlineTransparency = fall ^ 0.45
				slot.highlight.FillTransparency = 0.5 + 0.5 * fall
			end
		end
	end
end

return Phantoms
