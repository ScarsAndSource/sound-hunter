--!nonstrict
-- Decides how much light this machine can afford. Starts from the device and only ever steps down by itself.
local UserInputService = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)

local function between(low, high)
	return math.floor((low + high) / 2)
end

local E = Config.Echo
local TIERS = {
	{ name = "Low", edges = E.PoolLow, rings = E.RingsLow, lights = 2, shadows = 0, prints = 8, shards = 12, phantoms = 4, strings = 20, flecks = 12, twins = 0, dashes = 150, runners = 3 },
	{ name = "Medium", edges = between(E.PoolLow, E.PoolHigh), rings = between(E.RingsLow, E.RingsHigh), lights = 4, shadows = 1, prints = 14, shards = 20, phantoms = 6, strings = 30, flecks = 22, twins = 0, dashes = 360, runners = 6 },
	{ name = "High", edges = E.PoolHigh, rings = E.RingsHigh, lights = 6, shadows = 2, prints = 22, shards = 30, phantoms = 8, strings = 40, flecks = 34, twins = 80, dashes = 720, runners = 12 },
}

local SLOW = 1 / 40 -- a frame longer than this is a struggle
local PATIENCE = 3 -- seconds of struggling before giving something up

local Quality = {
	Level = 3,
	Changed = Signal.new(), -- (tier)
}
Quality.Tier = TIERS[3]

local automatic = true
local average = 1 / 60
local slowFor = 0

local function set(level)
	if level ~= Quality.Level then
		Quality.Level = level
		Quality.Tier = TIERS[level]
		Quality.Changed:Fire(Quality.Tier)
	end
end

function Quality.Apply(setting: string)
	automatic = setting ~= "High" and setting ~= "Low"
	slowFor = 0
	average = 1 / 60
	if setting == "High" then
		set(3)
	elseif setting == "Low" then
		set(1)
	else
		set(if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then 1 else 3)
	end
end

function Quality.Step(dt: number)
	if not automatic or Quality.Level == 1 then
		return
	end
	average += (dt - average) * 0.05
	slowFor = if average > SLOW then slowFor + dt else math.max(0, slowFor - dt)
	if slowFor > PATIENCE then
		slowFor = 0
		average = 1 / 60
		set(Quality.Level - 1)
	end
end

return Quality
