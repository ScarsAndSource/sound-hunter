--!nonstrict
--[[
	Fear, as a layer over the picture and under the interface. The edges of your sight close in as the Listener comes nearer
	and give a little on every beat of your heart; a scream leaves an after-image; and when it takes you, it takes the screen.
	It only repeats what you can already hear, so it gives nothing away.
]]
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Palette = require(Shared.Palette)
local Kit = require(script.Parent.Kit)

local S
local Dread = { Biting = false }

local LIVE = { Drop = true, Hunt = true, Silence = true, Overtime = true }
local TEETH = 22
local CLOSE, HELD, GONE = 0.2, 0.42, 0.35 -- seconds the mouth takes to shut, stays shut, and lets go

function Dread:Init(services)
	S = services
	self._shown = Kit.Spring(0, 2, 1)
	self._beat, self._pulse, self._flare = 0, 0, 0
end

local function edge(parent, name, anchor, size, rotation)
	local frame = Kit.New("Frame", {
		Name = name,
		AnchorPoint = anchor,
		Position = UDim2.fromScale(anchor.X, anchor.Y),
		Size = size,
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Parent = parent,
	})
	local gradient = Kit.New("UIGradient", {
		Rotation = rotation,
		Color = ColorSequence.new(Color3.new()),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.45, 0.55), NumberSequenceKeypoint.new(1, 1) }),
		Parent = frame,
	})
	return { frame = frame, gradient = gradient, size = size }
end

function Dread:Start()
	local gui, root = Kit.Screen("Dread", 5)
	self.Gui = gui
	self.Edges = {
		edge(root, "Left", Vector2.new(0, 0), UDim2.fromScale(0.34, 1), 0),
		edge(root, "Right", Vector2.new(1, 0), UDim2.fromScale(0.34, 1), 180),
		edge(root, "Top", Vector2.new(0, 0), UDim2.fromScale(1, 0.3), 90),
		edge(root, "Bottom", Vector2.new(0, 1), UDim2.fromScale(1, 0.3), 270),
	}
	self.Flare = Kit.New("Frame", { Name = "Flare", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Palette.Listener, Parent = root })

	-- The horn from the inside: a black iris whose rim is the last thing you see.
	local biteGui, bite = Kit.Screen("Bite", 40) -- over everything, the announcement of it included
	self.BiteGui = biteGui
	self.Black = Kit.New("Frame", { Name = "Black", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), Parent = bite })
	self.Mouth = Kit.New("Frame", { Name = "Mouth", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = bite })
	self.Rim = Kit.Arc(self.Mouth, { Thickness = 5, Color = Palette.Listener, Radius = 0.5 })
	self.Teeth = {}
	for index = 1, TEETH do
		local path = Instance.new("Path2D")
		path.Thickness = 3
		path.Color3 = Palette.Listener
		path.Parent = self.Mouth
		self.Teeth[index] = path
	end
	gui.Enabled, biteGui.Enabled = false, false

	S.State.NoiseHeard:Connect(function(event)
		if event.k == Config.Noise.Scream then
			self._flare = 1
		elseif event.k == Config.Noise.Elim then
			self._pulse = 1
		end
	end)
	S.State.Eliminated:Connect(function(elim)
		if elim.id == S.State.Me.id and elim.cause == "Listener" then
			self:Bite()
		end
	end)
	S.State.RoundChanged:Connect(function(round, previous)
		if round.phase ~= previous and not LIVE[round.phase] then
			self:_release()
		end
	end)
end

function Dread:Bite()
	self.Biting = true
	self._bite = 0
	self.BiteGui.Enabled = true
	if S.Audio and S.Audio.Play then
		S.Audio:Play("scream", { volume = 0.9, pitch = 1.25 })
	end
	self:_mouth(0)
end

function Dread:_release()
	self.Biting = false
	self._bite = nil
	self.BiteGui.Enabled = false
end

-- `shut`: 0 wide open, 1 closed on you.
function Dread:_mouth(shut: number)
	local size = Kit.Viewport / Kit.Scale
	local across = math.max(size.X, size.Y) * (1.5 - 1.42 * shut)
	self.Mouth.Size = UDim2.fromOffset(across, across)
	for index, path in self.Teeth do
		local angle = (index + Kit.Hash(index) * 0.5) / TEETH * 2 * math.pi
		local length = 0.09 + 0.2 * Kit.Hash(index * 3.3) + 0.12 * shut
		local out, along = Vector2.new(math.cos(angle), math.sin(angle)), Vector2.new(-math.sin(angle), math.cos(angle))
		local base, tip = out * 0.5, out * (0.5 - length) + along * (Kit.Hash(index * 7.1) - 0.5) * 0.05
		local points = {}
		for n, point in { base - along * 0.03, tip, base + along * 0.03 } do
			points[n] = Path2DControlPoint.new(UDim2.fromScale(0.5 + point.X, 0.5 + point.Y))
		end
		path:SetControlPoints(points)
	end
end

function Dread:_stepBite(dt)
	if not self._bite then
		return
	end
	self._bite += dt
	local t = self._bite
	if t >= CLOSE + HELD + GONE then
		self:_release()
		return
	end
	local calm = Kit.ReducedFlash
	self.Mouth.Visible = not calm and t < CLOSE + 0.05
	if self.Mouth.Visible then
		self:_mouth(math.min(1, t / CLOSE) ^ 2)
	end
	self.Black.BackgroundTransparency = if t < CLOSE
		then 1 - 0.9 * (t / CLOSE) ^ (if calm then 1 else 3)
		else math.clamp((t - CLOSE - HELD) / GONE, 0, 1)
end

function Dread:Step(dt)
	self:_stepBite(dt)
	local me = S.State.Me.state
	local wanted = me == "Tutorial" or (me == "Alive" and LIVE[S.State.Round.phase] == true)
	self._shown.Target = if wanted then 1 else 0
	local shown = math.clamp(self._shown:Step(dt), 0, 1)
	self.Gui.Enabled = shown > 0.01
	if not self.Gui.Enabled then
		return
	end
	local near = S.Listener and S.Listener.Proximity
	near = if type(near) == "number" then math.clamp(near, 0, 1) else 0
	self._beat += dt * (0.9 + near * 1.7)
	if self._beat >= 1 then
		self._beat %= 1
		self._pulse = math.max(self._pulse, near)
	end
	self._pulse *= math.exp(-dt * 5)
	self._flare *= math.exp(-dt * 6)
	-- The dark comes in to about half way. Further, and it would be hiding things you have a right to see.
	local reach = 0.72 + 0.62 * near + 0.16 * self._pulse
	for index, entry in self.Edges do
		local size = entry.size
		entry.frame.Size = if index <= 2 then UDim2.fromScale(size.X.Scale * reach, 1) else UDim2.fromScale(1, size.Y.Scale * reach)
		entry.frame.BackgroundTransparency = 1 - shown * (0.62 + 0.36 * near)
	end
	self.Flare.BackgroundTransparency = 1 - self._flare * (if Kit.ReducedFlash then 0.05 else 0.24)
end

return Dread
