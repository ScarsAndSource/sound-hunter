--!nonstrict
-- Loads every controller and screen, wires them together, then tells the server this client is ready.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local root = script.Parent

-- Order matters: later entries may use earlier ones in Start, and Step runs in this order.
local ORDER = {
	{ "State", root },
	{ "Audio", root.Controllers },
	{ "World", root.Controllers },
	{ "Echo", root.Controllers },
	{ "Phantoms", root.Controllers },
	{ "Input", root.Controllers },
	{ "Character", root.Controllers },
	{ "Camera", root.Controllers },
	{ "Listener", root.Controllers },
	{ "House", root.Controllers },
	{ "Zone", root.Controllers },
	{ "Lobby", root.Controllers },
	{ "Ghost", root.Controllers },
	{ "Replay", root.Controllers },
	{ "Tutorial", root.Controllers },
	{ "Dread", root.UI },
	{ "Hud", root.UI },
	{ "Captions", root.UI },
	{ "Touch", root.UI },
	{ "Banner", root.UI },
	{ "GhostHud", root.UI },
	{ "TutorialHud", root.UI },
	{ "Menu", root.UI },
	{ "Results", root.UI },
}

local Services = {}
for _, entry in ORDER do
	Services[entry[1]] = require(entry[2]:WaitForChild(entry[1]))
end
for _, entry in ORDER do
	local service = Services[entry[1]]
	if service.Init then
		service:Init(Services)
	end
end
for _, entry in ORDER do
	local service = Services[entry[1]]
	if service.Start then
		service:Start()
	end
end

local Kit = require(root.UI.Kit)
RunService:BindToRenderStep("SoundHunter", Enum.RenderPriority.Camera.Value + 1, function(dt)
	dt = math.min(dt, 0.1)
	for _, entry in ORDER do
		local service = Services[entry[1]]
		if service.Step then
			service:Step(dt)
		end
	end
	Kit.Step(dt)
end)

task.spawn(function()
	-- CoreGui may not be ready on the first frames.
	for _ = 1, 20 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
			StarterGui:SetCore("ResetButtonCallback", false)
		end)
		if ok then
			break
		end
		task.wait(0.5)
	end
end)

Net.Fire("Act", "Ready")
