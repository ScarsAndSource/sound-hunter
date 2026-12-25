--!nonstrict
-- Boots every service and drives them from one fixed-rate loop, so a round always runs in the same order.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
Net.Setup()

local ORDER = {
	"Rules",
	"Map",
	"Actors",
	"Noise",
	"Movement",
	"Combat",
	"Items",
	"Hazards",
	"Listener",
	"Director",
	"Zone",
	"Ghosts",
	"Bots",
	"Replay",
	"Data",
	"Rewards",
	"Shop",
	"Boards",
	"Round",
	"Snapshot",
	"Gateway",
}

local Services = {}
for _, name in ORDER do
	Services[name] = require(script.Parent.Services[name])
end
for _, name in ORDER do
	if Services[name].Init then
		Services[name]:Init(Services)
	end
end
for _, name in ORDER do
	if Services[name].Start then
		Services[name]:Start()
	end
end

local STEP = 1 / 20
local accumulated = 0
RunService.Heartbeat:Connect(function(dt)
	accumulated = math.min(accumulated + dt, STEP * 4)
	while accumulated >= STEP do
		accumulated -= STEP
		for _, name in ORDER do
			local service = Services[name]
			if service.Step then
				-- One broken service must not freeze the round for everybody.
				local ok, message = xpcall(service.Step, debug.traceback, service, STEP)
				if not ok then
					warn(("[%s] %s"):format(name, message))
				end
			end
		end
	end
end)
