--!nonstrict
--[[
	A band you turn past a fixed needle, like a radio dial. Drag it, tap a mark, use the wheel, or nudge it.
	Cells are pooled: Make builds one, Bind gives it an index, Paint(cell, distance from the needle in cells) styles it.
]]
local UserInputService = game:GetService("UserInputService")

local Kit = require(script.Parent.Parent.Kit)
local Fx = require(script.Parent.Fx)

local Strip = {}
Strip.__index = Strip

function Strip.new(parent: Instance, options)
	local width, height = options.Width, options.Height
	local frame = Kit.New("TextButton", {
		Name = options.Name or "Strip",
		Text = "",
		ClipsDescendants = true,
		Position = options.Position,
		Size = UDim2.fromOffset(width, height),
	})
	local self = setmetatable({
		Instance = frame,
		Index = 1,
		Count = 0,
		_options = options,
		_spring = Kit.Spring(1, 3.4, 0.82),
		_cells = {},
		_connections = {},
	}, Strip)
	local pool = math.ceil(width / options.Spacing) + 2
	for index = 1, pool do
		local holder = Kit.New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Size = UDim2.fromOffset(options.Spacing, height),
			Visible = false,
			Parent = frame,
		})
		self._cells[index] = { frame = holder, cell = options.Make(holder), index = 0 }
	end
	frame.Parent = parent
	Fx.Focus(frame, function(direction)
		self:Nudge(direction)
	end)
	self:_listen()
	return self
end

function Strip:_listen()
	local frame = self.Instance
	local drag
	local function connect(signal, fn)
		table.insert(self._connections, signal:Connect(fn))
	end
	connect(frame.InputBegan, function(input)
		if Fx.IsPress(input) then
			drag = { input = input, x = input.Position.X, from = self._spring.Value, moved = 0, last = input.Position.X, speed = 0 }
			self._held = true
		end
	end)
	connect(frame.InputChanged, function(input)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			self:Nudge(if input.Position.Z > 0 then -1 else 1)
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if drag and Fx.SamePress(drag.input, input) then
			local x = input.Position.X
			local delta = (x - drag.x) / Kit.Scale
			drag.moved = math.max(drag.moved, math.abs(delta))
			drag.speed = (x - drag.last) / Kit.Scale
			drag.last = x
			local spring = self._spring
			-- Half a cell of give at either end.
			spring.Value = math.clamp(drag.from - delta / self._options.Spacing, 0.5, self.Count + 0.5)
			spring.Target = spring.Value
			spring.Velocity = 0
			self:_wake()
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if not drag or not Fx.SamePress(drag.input, input) then
			return
		end
		local spacing = self._options.Spacing
		local target
		if drag.moved < 8 then
			local x = (input.Position.X - frame.AbsolutePosition.X) / Kit.Scale
			target = self._spring.Value + (x - self._options.Needle) / spacing
		else
			target = self._spring.Value - math.clamp(drag.speed * 6 / spacing, -4, 4)
		end
		drag = nil
		self._held = false
		self:Select(math.floor(target + 0.5))
	end)
end

function Strip:SetCount(count: number, index: number)
	self.Count = count
	self.Index = math.clamp(index, 1, math.max(1, count))
	self._spring.Value, self._spring.Target, self._spring.Velocity = self.Index, self.Index, 0
	self:Rebind()
end

function Strip:Rebind()
	for _, slot in self._cells do
		slot.index = 0
	end
	self:_draw()
end

function Strip:Select(index: number)
	self._spring.Target = math.clamp(index, 1, math.max(1, self.Count))
	self:_wake()
end

function Strip:Nudge(direction: number)
	self:Select(math.floor(self._spring.Target + 0.5) + direction)
end

function Strip:_wake()
	if self._stop then
		return
	end
	self._stop = Kit.OnStep(self.Instance, function(dt)
		local spring = self._spring
		if not self._held then
			spring:Step(dt)
		end
		if not self._held and math.abs(spring.Target - spring.Value) < 0.002 and math.abs(spring.Velocity) < 0.02 then
			spring.Value, spring.Velocity = spring.Target, 0
			self._stop()
			self._stop = nil
		end
		self:_draw()
		local index = math.clamp(math.floor(spring.Value + 0.5), 1, math.max(1, self.Count))
		if index ~= self.Index then
			self.Index = index
			self._options.Changed(index)
		end
	end)
end

function Strip:_draw()
	local options = self._options
	local position = self._spring.Value
	local pool = #self._cells
	local first = math.floor(position - options.Needle / options.Spacing)
	for index = first, first + pool - 1 do
		local slot = self._cells[index % pool + 1]
		local real = index >= 1 and index <= self.Count
		slot.frame.Visible = real
		if real then
			if slot.index ~= index then
				slot.index = index
				options.Bind(slot.cell, index)
			end
			slot.frame.Position = UDim2.fromOffset(options.Needle + (index - position) * options.Spacing, 0)
			if options.Paint then
				options.Paint(slot.cell, index - position)
			end
		end
	end
	if options.Moved then
		options.Moved(position)
	end
end

function Strip:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return Strip
