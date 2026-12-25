--!nonstrict
-- The rotating weekly rule. Each entry only overrides the keys it needs.
local Modifiers = {}

Modifiers.Default = {
	id = "None",
	name = "Term Time",
	blurb = "House rules. Nothing extra is trying to kill you.",
	listenerSpeed = 1, -- multiplies every Listener speed
	listenerSleep = 1, -- multiplies its sleep time
	floor = nil, -- surface name that replaces every floor
	bottles = nil, -- starting bottles
	clapCooldown = 1, -- multiplier
	stepRadius = 1, -- multiplier
	crouchOnly = false,
}

Modifiers.List = {
	{ id = "GlassHouse", name = "Glass House", blurb = "Every floor is broken glass.", floor = "Glass" },
	{ id = "Insomnia", name = "Insomnia", blurb = "The Listener barely sleeps, and it is quicker.", listenerSpeed = 1.2, listenerSleep = 0.35 },
	{ id = "BottleBank", name = "Bottle Bank", blurb = "You start with your arms full.", bottles = 3 },
	{ id = "Applause", name = "Applause", blurb = "Claps recharge twice as fast.", clapCooldown = 0.5 },
	{ id = "SoftSoles", name = "Soft Soles", blurb = "Footsteps carry half as far. So trust nothing.", stepRadius = 0.55 },
	{ id = "HardOfHearing", name = "Hobnails", blurb = "Footsteps carry much further.", stepRadius = 1.5 },
}

local WEEK = 7 * 24 * 3600

function Modifiers.WeekIndex(unixTime: number): number
	return math.floor((unixTime - 4 * 24 * 3600) / WEEK) -- weeks turn over on Monday, UTC
end

function Modifiers.Resolve(id: string?)
	local result = table.clone(Modifiers.Default)
	for _, entry in Modifiers.List do
		if entry.id == id then
			for key, value in entry do
				result[key] = value
			end
		end
	end
	return result
end

function Modifiers.ForTime(unixTime: number)
	local index = Modifiers.WeekIndex(unixTime) % #Modifiers.List + 1
	return Modifiers.Resolve(Modifiers.List[index].id)
end

return Modifiers
