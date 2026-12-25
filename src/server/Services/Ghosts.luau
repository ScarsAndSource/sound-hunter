--!nonstrict
-- What the dead may still do: two false noises each, and one bet on the winner.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapKit = require(Shared.MapKit)
local Signal = require(Shared.Signal)

local Ghosts = {
	Results = {}, -- [actor] = whether the prediction was right, filled by Settle
	Faked = Signal.new(), -- (actor)
}

local S
local rng = Random.new()
local hands = {} -- [actor] = { fakes, readyAt, predicted }

local function handOf(actor)
	local hand = hands[actor]
	if not hand then
		hand = { fakes = Config.Ghost.Fakes, readyAt = 0, predicted = nil, used = 0 }
		hands[actor] = hand
	end
	return hand
end

function Ghosts:Init(services)
	S = services
end

function Ghosts:Start()
	S.Actors.StateChanged:Connect(function(actor)
		if actor.state == "Ghost" then
			local hand = handOf(actor)
			actor.fakes = hand.fakes
			S.Actors:SendSelf(actor, { fakes = hand.fakes, predicted = hand.predicted or false })
		end
	end)
	S.Actors.Removed:Connect(function(actor)
		hands[actor] = nil
		Ghosts.Results[actor] = nil
	end)
end

-- Called by Round before anybody is placed, so last round's ghosts start with full hands.
function Ghosts:Begin()
	table.clear(hands)
	table.clear(Ghosts.Results)
end

function Ghosts:FakesUsed(actor): number
	return if hands[actor] then hands[actor].used else 0
end

-- Puts a clicked point on a real floor inside the building, or returns nil.
local function land(pos: Vector3): Vector3?
	local bounds = S.Map.Data.bounds
	local inside = Vector3.new(
		math.clamp(pos.X, bounds.min.X + 1, bounds.max.X - 1),
		math.clamp(pos.Y, bounds.min.Y, bounds.max.Y),
		math.clamp(pos.Z, bounds.min.Z + 1, bounds.max.Z - 1)
	)
	local floor = MapKit.FloorAt(S.Map.Data, inside + Vector3.new(0, 0.5, 0))
	if floor then
		return Vector3.new(inside.X, floor, inside.Z)
	end
	local node = S.Map.Data.nodes[S.Map.Nav:Nearest(inside)]
	return node
end

function Ghosts:Fake(actor, pos: Vector3): boolean
	if not S.Round.Live or actor.state ~= "Ghost" then
		return false
	end
	local hand = handOf(actor)
	local now = workspace:GetServerTimeNow()
	if hand.fakes <= 0 or now < hand.readyAt then
		return false
	end
	local alive = S.Actors:Alive()
	if #alive == 0 then
		return false
	end
	local at = land(pos)
	if not at then
		return false
	end

	hand.fakes -= 1
	hand.used += 1
	hand.readyAt = now + Config.Ghost.FakeCooldown
	actor.fakes = hand.fakes

	-- A real walker faces along a route, so the fake one does too.
	local yaw = rng:NextNumber(-math.pi, math.pi)
	local ahead = S.Map.Data.nodes[S.Map.Nav:Nearest(at)]
	if ahead then
		local away = Vector3.new(ahead.X - at.X, 0, ahead.Z - at.Z)
		if away.Magnitude > 0.5 then
			yaw = math.atan2(-away.X, -away.Z)
		end
	end

	-- Same radius a real walker would have on this floor: a round number would give the trick away.
	local surface = S.Map:SurfaceAt(at)
	local radius = Config.Ghost.FakeRadius * (Config.Surface[surface] or 1) * S.Rules.Current.stepRadius
	S.Noise:Emit({
		kind = Config.Noise.Step,
		pos = at,
		radius = radius,
		colour = alive[rng:NextInteger(1, #alive)].colour,
		yaw = yaw % (2 * math.pi),
		stance = Config.Stance.Walk,
		surface = surface,
		fake = true,
	})
	S.Actors:SendSelf(actor, { fakes = hand.fakes })
	Ghosts.Faked:Fire(actor)
	return true
end

-- Bets close when the final silence starts: by then the survivors are easy to read from above.
function Ghosts:Predict(actor, targetId: number): boolean
	if actor.state ~= "Ghost" or S.Round.Phase ~= "Hunt" then
		return false
	end
	local hand = handOf(actor)
	local target = S.Actors:Get(targetId)
	if hand.predicted or not target or target.state ~= "Alive" or #S.Actors:Alive() < 2 then
		return false
	end
	hand.predicted = target.id
	S.Actors:SendSelf(actor, { predicted = target.id })
	return true
end

function Ghosts:Settle(winner)
	table.clear(Ghosts.Results)
	for actor, hand in hands do
		if hand.predicted then
			Ghosts.Results[actor] = winner ~= nil and hand.predicted == winner.id
		end
	end
	return Ghosts.Results
end

return Ghosts
