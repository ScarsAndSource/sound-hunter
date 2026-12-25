--!nonstrict
-- Which rule change the building is under this week.
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Modifiers = require(Shared.Modifiers)

local Rules = {
	Current = Modifiers.Resolve(nil),
	Override = nil, -- a modifier id, for tests. The "Modifier" attribute on ServerScriptService does the same from Studio.
}

function Rules:Choose()
	local forced = Rules.Override or ServerScriptService:GetAttribute("Modifier")
	if type(forced) == "string" and forced ~= "" then
		Rules.Current = Modifiers.Resolve(forced)
	else
		Rules.Current = Modifiers.ForTime(workspace:GetServerTimeNow())
	end
	return Rules.Current
end

function Rules:Start()
	Rules:Choose()
end

return Rules
