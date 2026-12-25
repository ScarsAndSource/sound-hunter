--!nonstrict
-- What there is to hear, in words, for anybody who cannot or would rather not. Only sounds the player really gets, and
-- where they came from: the same knowledge as the ears have, no more.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)
local Hud = require(script.Parent.Hud)

local Captions = {}

local S
local N = Config.Noise
local LINES = 3
local STAY = 2.6
local RED = { [N.ListenerStep] = true, [N.Scream] = true, [N.Snore] = true }
local WORDS = {
	[N.Step] = "Footsteps", [N.Clap] = "A clap", [N.Bottle] = "Glass breaks", [N.Strike] = "Somebody swings", [N.Elim] = "Somebody falls",
	[N.Flare] = "An air horn", [N.ListenerStep] = "Heavy steps", [N.Scream] = "It screams", [N.Hum] = "Something hums",
	[N.Heartbeat] = "A heartbeat", [N.Snore] = "It is snoring",
}
local TELLS = { Click = "It clicks, searching", Turn = "Its head turns", Drag = "Nails along metal", Breath = "It breathes", Loom = "It bends over you",
	Tune = "It hums a tune", Answer = "It claps back", Stand = "It is standing there", Above = "Breathing, from the ceiling" }
Captions.Tells = TELLS
local HAZARDS = { Piano = "A piano", Cymbal = "A cymbal", Drum = "A drum", Bell = "The school bell", Locker = "A locker slams", Door = "A door creaks", Drip = "Dripping" }
local HOUSE = {
	pipe = "Pipes knock", settle = "The building settles", far_door = "A door closes", rain = "Rain on the roof", thunder = "Thunder",
	hinge = "A door creaks", chain = "A lamp swings", pant = "You are out of breath",
}

function Captions:Init(services)
	S = services
	self._lines = {}
end

-- "ahead", "behind", "left", "right", and how far.
function Captions.Where(from: Vector3, yaw: number, point: Vector3): string
	local away = (point - from).Magnitude
	if away < 5 then
		return "right here"
	end
	local turn = Hud.Bearing(from, yaw, point) % 1
	local side = if turn < 0.125 or turn > 0.875 then "ahead" elseif turn < 0.375 then "right" elseif turn < 0.625 then "behind" else "left"
	return if away > 45 then side .. ", far" elseif away < 16 then side .. ", close" else side
end

function Captions:Say(text: string, point: Vector3?, color: Color3?)
	if not self.Gui or S.State.Settings.captions ~= true then
		return
	end
	local here = S.Character and S.Character.Active and S.Character.Position
	local where = if point and here then Captions.Where(here, S.Camera and S.Camera.Yaw or 0, point) else nil
	-- The same thing again only keeps its line alive.
	for _, line in self._lines do
		if line.text == text and line.life > 0 then
			line.life = STAY
			line.where = where
			self:_write(line)
			return
		end
	end
	local oldest = self._lines[1]
	for _, line in self._lines do
		if line.life < oldest.life then
			oldest = line
		end
	end
	self._order += 1
	oldest.text, oldest.where, oldest.life, oldest.born = text, where, STAY, self._order
	oldest.color = color or Palette.Bone
	self:_write(oldest)
end

function Captions:_write(line)
	line.label.Text = if line.where then `{line.text}  ({line.where})` else line.text
	line.label.TextColor3 = line.color
end

function Captions:Start()
	local gui, root = Kit.Screen("Captions", 12)
	self.Gui = gui
	self._order = 0
	for index = 1, LINES do
		self._lines[index] = {
			label = Kit.Text({ Name = "Line", TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 1), BackgroundColor3 = Palette.Void, Parent = root }),
			life = 0, born = 0, color = Palette.Bone,
		}
	end
	gui.Enabled = false
	S.State.NoiseHeard:Connect(function(event)
		if event.w or not event.p or S.State.Me.state == "Ghost" then
			return
		end
		local text = if event.k == N.ListenerStep then TELLS[event.f or ""] or WORDS[event.k]
			elseif event.k == N.Hazard then HAZARDS[event.f or ""] or "Something falls"
			else WORDS[event.k]
		if text then
			self:Say(text, event.p, if RED[event.k] then Palette.Listener:Lerp(Palette.Bone, 0.35) else nil)
		end
	end)
	if S.Audio and S.Audio.Murmured then
		S.Audio.Murmured:Connect(function(name, point)
			if HOUSE[name] then
				self:Say(HOUSE[name], point, Palette.Ash)
			end
		end)
	end
end

function Captions:Step(dt)
	local me = S.State.Me.state
	local on = S.State.Settings.captions == true and (me == "Alive" or me == "Tutorial")
	self.Gui.Enabled = on
	if not on then
		return
	end
	local size, k = Hud.Canvas(), Hud.TypeScale()
	-- On a phone the lower half is thumbs and the middle is where it stands. That leaves the top left.
	local corner = Kit.Compact or (S.Input ~= nil and S.Input.Device == "Touch")
	local left = Hud.Insets()
	local shown = {}
	for _, line in self._lines do
		line.life = math.max(0, line.life - dt)
		line.label.Visible = line.life > 0
		if line.life > 0 then
			table.insert(shown, line)
		end
	end
	table.sort(shown, function(a, b)
		return a.born > b.born
	end)
	for index, line in shown do
		local label = line.label
		label.TextSize = Theme.Type.Body[1] * k
		label.AnchorPoint = if corner then Vector2.zero else Vector2.new(0.5, 1)
		label.TextXAlignment = if corner then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		label.Size = UDim2.fromOffset(if corner then size.X * 0.36 else math.min(620 * k, size.X * 0.6), 30 * k)
		label.Position = if corner
			then UDim2.fromOffset(left + 24 * k, size.Y * 0.2 + (index - 1) * 32 * k)
			else UDim2.fromOffset(size.X / 2, size.Y - 150 * k - (index - 1) * 32 * k)
		label.BackgroundTransparency = if corner then 1 else 0.35
		label.TextTransparency = 1 - math.min(1, line.life * 2)
	end
end

return Captions
