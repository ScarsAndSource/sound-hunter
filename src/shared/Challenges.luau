--!nonstrict
-- Daily detentions. Everyone in the world gets the same three on the same UTC day: one easy, one fair, one annoying.
-- `stat` names a number the server works out for each finished round (Rewards.Metrics) and adds to the progress.
local Challenges = {}

Challenges.List = {
	{ id = "Attend", text = "Finish 3 rounds.", goal = 3, coins = 30, stat = "rounds", tier = 1 },
	{ id = "Litter", text = "Land 3 thrown bottles.", goal = 3, coins = 30, stat = "bottles", tier = 1 },
	{ id = "Applaud", text = "Clap 5 times. Nobody asked you to.", goal = 5, coins = 30, stat = "claps", tier = 1 },
	{ id = "Borrow", text = "Use 3 items you found on the floor.", goal = 3, coins = 35, stat = "items", tier = 1 },
	{ id = "Haunt", text = "Play 2 false noises as a ghost.", goal = 2, coins = 30, stat = "fakes", tier = 1 },

	{ id = "Bell", text = "Still be in the building when the final silence starts, twice.", goal = 2, coins = 50, stat = "silence", tier = 2 },
	{ id = "Podium", text = "Finish in the top three twice.", goal = 2, coins = 50, stat = "podium", tier = 2 },
	{ id = "RollCall", text = "Eliminate 3 people.", goal = 3, coins = 55, stat = "elims", tier = 2 },
	{ id = "Personal", text = "Pass within 6 studs of somebody and both walk away.", goal = 1, coins = 50, stat = "nearMiss", tier = 2 },
	{ id = "Foresight", text = "Die, then correctly predict who wins.", goal = 1, coins = 45, stat = "predicted", tier = 2 },
	{ id = "Endure", text = "Stay alive for 6 minutes in total.", goal = 360, coins = 50, stat = "seconds", tier = 2 },

	{ id = "NoRunning", text = "Win a round without sprinting.", goal = 1, coins = 100, stat = "winNoSprint", tier = 3 },
	{ id = "Blame", text = "Get the Listener to take somebody else.", goal = 1, coins = 90, stat = "lured", tier = 3 },
	{ id = "Pacifist", text = "Win a round without eliminating anyone.", goal = 1, coins = 100, stat = "winNoElim", tier = 3 },
	{ id = "HandsStill", text = "Finish in the top three without clapping.", goal = 1, coins = 80, stat = "podiumNoClap", tier = 3 },
	{ id = "Double", text = "Eliminate 2 people in one round.", goal = 1, coins = 90, stat = "doubleElim", tier = 3 },
	{ id = "Winner", text = "Win a round. Any way you like.", goal = 1, coins = 80, stat = "wins", tier = 3 },
	{ id = "Hoarder", text = "Win a round without using an item.", goal = 1, coins = 100, stat = "winNoItem", tier = 3 },
}

local byId = {}
local tiers = { {}, {}, {} }
for _, entry in Challenges.List do
	byId[entry.id] = entry
	table.insert(tiers[entry.tier], entry)
end

function Challenges.Get(id: string)
	return byId[id]
end

function Challenges.DayIndex(unixTime: number): number
	return math.floor(unixTime / 86400)
end

-- Tier lengths are 5, 6 and 7, so the same trio only comes back after 210 days.
function Challenges.ForDay(dayIndex: number)
	local day = {}
	for tier, list in tiers do
		day[tier] = list[dayIndex % #list + 1]
	end
	return day
end

return Challenges
