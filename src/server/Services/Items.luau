--!nonstrict
-- Things worth making a noise for. Pickups are never announced to anybody: they hum, and you have to be close enough.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Catalogue = require(Shared.Items)
local Palette = require(Shared.Palette)

local Items = {
	Pickups = {}, -- { kind = "Item" | "Bottle", item, pos, humAt }
}

local ROOT = Vector3.new(0, Config.Body.RootHeight, 0)
local CLEARANCE = 24 -- new pickups keep this far from the living, or appearing would tell on them
local PICKUP_HEIGHT = 4
local TAKE_RADIUS = 6
local UNEVEN = Config.Move.Speed[2] / Config.Move.SendRate -- a real footfall lands on the next packet, so up to this late

local S
local rng = Random.new()
local active = false
local respawns = {} -- { kind, at }
local radios = {} -- decoys that are still walking

local function now(): number
	return workspace:GetServerTimeNow()
end

function Items:Init(services)
	S = services
end

local function rollItem(): string
	local total = 0
	for _, id in Catalogue.Order do
		total += Catalogue[id].weight
	end
	local roll = rng:NextNumber(0, total)
	for _, id in Catalogue.Order do
		roll -= Catalogue[id].weight
		if roll <= 0 then
			return id
		end
	end
	return Catalogue.Order[1]
end

local function pickSpot(kind: string): Vector3?
	local taken = {}
	for _, pickup in Items.Pickups do
		taken[pickup.pos] = true
	end
	local alive = S.Actors:Alive()
	local clear = {}
	local farthest, farthestDistance
	for _, point in if kind == "Bottle" then S.Map.Data.bottles else S.Map.Data.pickups do
		if not taken[point] then
			local nearest = math.huge
			for _, actor in alive do
				nearest = math.min(nearest, (actor.pos - ROOT - point).Magnitude)
			end
			if nearest >= CLEARANCE then
				table.insert(clear, point)
			end
			if not farthestDistance or nearest > farthestDistance then
				farthest, farthestDistance = point, nearest
			end
		end
	end
	return if #clear > 0 then clear[rng:NextInteger(1, #clear)] else farthest
end

local function spawnPickup(kind: string)
	local pos = pickSpot(kind)
	if pos then
		table.insert(Items.Pickups, {
			kind = kind,
			item = if kind == "Item" then rollItem() else nil,
			pos = pos,
			humAt = now() + rng:NextNumber(0.5, Config.Item.HumEvery[2]),
		})
	end
end

function Items:Begin()
	Items:End()
	active = true
	for _ = 1, Config.Item.ActivePickups do
		spawnPickup("Item")
	end
	for _ = 1, Config.Item.ActiveBottles do
		spawnPickup("Bottle")
	end
end

function Items:End()
	active = false
	Items.Pickups = {}
	respawns = {}
	radios = {}
end

local function hum(pickup)
	S.Noise:Emit({
		kind = Config.Noise.Hum,
		pos = pickup.pos,
		radius = Config.Item.HumRadius,
		colour = if pickup.kind == "Item" then Palette.HazardIndex else 0,
		surface = pickup.item or "Bottle",
	})
end

local function wants(actor, pickup): boolean
	if pickup.kind == "Bottle" then
		return actor.bottles < Config.Bottle.Max
	end
	return actor.item == nil
end

local function take(actor, pickup)
	if pickup.kind == "Bottle" then
		actor.bottles += 1
		S.Actors:SendSelf(actor, { bottles = actor.bottles })
	else
		actor.item = pickup.item
		S.Actors:SendSelf(actor, { item = actor.item })
	end
	S.Noise:Emit({
		kind = Config.Noise.Hum,
		pos = pickup.pos,
		radius = TAKE_RADIUS,
		colour = if pickup.kind == "Item" then Palette.HazardIndex else 0,
		actor = actor,
		only = actor,
		surface = pickup.item or "Bottle",
	})
end

local function collect()
	local alive = S.Actors:Alive()
	for index = #Items.Pickups, 1, -1 do
		local pickup = Items.Pickups[index]
		for _, actor in alive do
			local offset = actor.pos - ROOT - pickup.pos
			if
				math.abs(offset.Y) <= PICKUP_HEIGHT
				and Vector3.new(offset.X, 0, offset.Z).Magnitude <= Config.Item.PickupRange
				and wants(actor, pickup)
				and S.Map:SeesBody(actor.pos, pickup.pos + ROOT)
			then
				table.remove(Items.Pickups, index)
				table.insert(respawns, { kind = pickup.kind, at = now() + Config.Item.RespawnTime })
				take(actor, pickup)
				break
			end
		end
	end
end

-- Cuts a route into footfalls.
function Items:Tread(points: { Vector3 }, count: number, stride: number)
	local treads = {}
	local base = stride * rng:NextNumber(0.6, 1)
	local function footfallAt(n: number): number
		return base + n * stride + rng:NextNumber(0, UNEVEN) -- never accumulates, or the walk would be too fast
	end
	local wanted = footfallAt(0)
	local walked = 0
	for index = 2, #points do
		local a, b = points[index - 1], points[index]
		local offset = b - a
		local length = offset.Magnitude
		if length > 1e-3 then
			local yaw = math.atan2(-offset.X, -offset.Z)
			while walked + length >= wanted do
				local pos = a + offset * ((wanted - walked) / length)
				table.insert(treads, { pos = pos, yaw = yaw })
				if #treads >= count then
					return treads
				end
				wanted = footfallAt(#treads)
			end
			walked += length
		end
	end
	return treads
end

local function dropRadio(actor)
	local start = actor.pos - ROOT
	local stride = Config.Move.Stride[Config.Stance.Walk]
	local needed = Config.Item.DecoySteps * stride * 1.12
	local points = { start }
	local length = 0
	for _ = 1, 8 do
		local from = points[#points]
		for _, point in S.Map.Nav:Path(from, S.Map.Nav:RandomPoint(rng)) do
			local gap = (point - points[#points]).Magnitude
			if gap > 0.1 then
				length += gap
				table.insert(points, point)
			end
		end
		if length >= needed then
			break
		end
	end
	table.insert(radios, {
		treads = Items:Tread(points, Config.Item.DecoySteps, stride),
		index = 1,
		stepAt = now() + Config.Item.DecoyInterval,
		disguise = S.Noise:Scapegoat(actor) or actor,
		owner = actor,
	})
end

-- Emits exactly what Movement emits for a real walker.
local function playRadios(time: number)
	for slot = #radios, 1, -1 do
		local radio = radios[slot]
		if radio.disguise.state ~= "Alive" then
			table.remove(radios, slot) -- a dead man's footsteps would give the trick away
		elseif time >= radio.stepAt then
			local tread = radio.treads[radio.index]
			if tread then
				local surface = S.Map:SurfaceAt(tread.pos)
				S.Noise:Emit({
					kind = Config.Noise.Step,
					pos = Vector3.new(tread.pos.X, S.Map:FloorAt(tread.pos) or tread.pos.Y, tread.pos.Z),
					radius = S.Movement:StepRadius(Config.Stance.Walk, surface),
					colour = radio.disguise.colour,
					owner = radio.owner,
					yaw = tread.yaw % (2 * math.pi),
					stance = Config.Stance.Walk,
					surface = surface,
					fake = true,
				})
			end
			radio.index += 1
			radio.stepAt += Config.Item.DecoyInterval
			if radio.index > #radio.treads then
				table.remove(radios, slot)
			end
		end
	end
end

local uses = {
	Decoy = function(actor)
		dropRadio(actor)
	end,
	Boots = function(actor)
		actor.bootsUntil = now() + Config.Item.SoftBootsTime
		S.Actors:SendSelf(actor, { itemUntil = actor.bootsUntil })
	end,
	Flare = function(actor)
		S.Noise:Emit({
			kind = Config.Noise.Flare,
			pos = actor.pos - ROOT,
			radius = 1000,
			colour = actor.colour,
			actor = actor,
			yaw = actor.yaw,
			stance = actor.stance,
		})
	end,
	Mimic = function(actor)
		actor.mimic = true
	end,
}

function Items:Use(actor): boolean
	local use = actor.item and uses[actor.item]
	if not use or not S.Round.Live or actor.state ~= "Alive" then
		return false
	end
	actor.item = nil
	actor.stats.itemsUsed += 1
	S.Actors:SendSelf(actor, { item = false })
	use(actor)
	return true
end

function Items:Step()
	if not active then
		return
	end
	local time = now()
	for index = #respawns, 1, -1 do
		if time >= respawns[index].at then
			spawnPickup(respawns[index].kind)
			table.remove(respawns, index)
		end
	end
	for _, pickup in Items.Pickups do
		if time >= pickup.humAt then
			pickup.humAt = time + rng:NextNumber(Config.Item.HumEvery[1], Config.Item.HumEvery[2])
			hum(pickup)
		end
	end
	collect()
	playRadios(time)
end

return Items
