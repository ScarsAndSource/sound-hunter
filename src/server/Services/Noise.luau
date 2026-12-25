--!nonstrict
-- The only door through which a living player can learn where somebody else is.
-- If you are adding a way to find people, it goes through Emit or it does not go in.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Signal = require(Shared.Signal)

local Noise = {
	Made = Signal.new(), -- (spec, time). spec.colour is the colour that was heard, after any Mimic
}

local TICK = 20 -- event times are rounded down, or the exact millisecond would separate real steps from scripted ones
local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)

local S
local rng = Random.new()
local queues = {} -- [player] = { NoiseEvent }

function Noise:Init(services)
	S = services
end

function Noise:Start()
	S.Actors.Removed:Connect(function(actor)
		if actor.player then
			queues[actor.player] = nil
		end
	end)
end

-- Somebody else to be blamed: a random other living actor, or nil when there is nobody left to frame.
function Noise:Scapegoat(actor)
	local others = {}
	for _, other in S.Actors:Alive() do
		if other ~= actor and other.colour ~= actor.colour then
			table.insert(others, other)
		end
	end
	return if #others > 0 then others[rng:NextInteger(1, #others)] else nil
end

local function queue(player: Player, event)
	local events = queues[player]
	if not events then
		events = {}
		queues[player] = events
	end
	table.insert(events, event)
end

--[[
	spec = {
		kind, pos (floor level), radius, colour,
		actor?      the body that made it. Its client gets w = true, and a waiting Mimic is spent
		owner?      who is responsible without being the source (decoys, tripped hazards). Server only
		yaw?, stance?
		surface?    sent as `f`: floor surface, hazard kind, item name or what the Listener is doing
		from?       server only: where a bottle was thrown from. The Listener learns to care
		tell?       server only: a sound the Listener made that is not a step
		echoes?     sent to spec.actor and nobody else
		silentTo?   an actor who should not get this event
		only?       private: one actor hears it, and neither the Listener nor bots notice
		fake?       server only. Must never influence what is sent
	}
]]
function Noise:Emit(spec)
	local time = workspace:GetServerTimeNow()
	local actor = spec.actor
	local colour = spec.colour or 0
	if actor and actor.mimic and not spec.fake and not spec.only and colour ~= 0 and colour == actor.colour then
		actor.mimic = false
		local other = Noise:Scapegoat(actor)
		colour = if other then other.colour else colour
	end

	-- The Steps cosmetic follows the colour, not the actor, or a disguise would be given away by its shoes.
	local wearer = if Palette.Players[colour] then S.Actors:FromColour(colour) else nil
	local event = {
		k = spec.kind,
		p = spec.pos,
		r = spec.radius,
		c = colour,
		y = spec.yaw,
		s = spec.stance,
		f = spec.surface,
		st = wearer and wearer.style,
		t = math.floor(time * TICK) / TICK,
	}

	local own
	if actor and actor.player then
		own = table.clone(event)
		own.w = true
		own.e = spec.echoes
	end

	if spec.only then
		if spec.only.player then
			queue(spec.only.player, if spec.only == actor then own else event)
		end
		return event
	end

	for _, listener in S.Actors:All() do
		local player = listener.player
		if player and listener ~= spec.silentTo then
			if listener == actor then
				queue(player, own)
			elseif listener.state == "Ghost" then
				queue(player, event)
			elseif listener.state == "Alive" and (listener.pos - ROOT - spec.pos).Magnitude <= spec.radius then
				queue(player, event)
			end
		end
	end

	local made = table.clone(spec)
	made.colour = colour
	Noise.Made:Fire(made, time)
	return event
end

function Noise:Step()
	local ready = queues
	queues = {}
	for player, events in ready do
		Net.Send(player, "Noise", events)
	end
end

return Noise
