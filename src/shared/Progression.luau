--!nonstrict
-- Levels, the season track and badges. Pure data and arithmetic, safe to use on both sides.
local Progression = {}

local FIRST_LEVEL = 100
local LEVEL_GROWTH = 45

-- Returns level (from 1), xp earned inside that level, and the xp the level needs in total.
function Progression.Level(xp: number): (number, number, number)
	local level, need = 1, FIRST_LEVEL
	local left = math.max(0, math.floor(xp or 0))
	while left >= need do
		left -= need
		level += 1
		need += LEVEL_GROWTH
	end
	return level, left, need
end

-- A number is that many coins. A string is a Cosmetics id. Every id listed here has a matching `season` tier there.
Progression.Season = {
	id = "S1",
	name = "Detention",
	xpPerTier = 350,
	tiers = {
		{ free = "Detainee", premium = "Benefactor" },
		{ free = 40, premium = 100 },
		{ free = "Fern" },
		{ premium = 150 },
		{ free = 60 },
		{ free = "Drips", premium = 100 },
		{ premium = 150 },
		{ free = 80 },
		{ free = "Feedback", premium = 150 },
		{ free = 100, premium = 200 },
		{ premium = 100 },
		{ free = 80, premium = "Glacier" },
		{ premium = 150 },
		{ free = "Monitor", premium = 100 },
		{ free = 100 },
		{ premium = "Resonance" },
		{ free = 120, premium = 200 },
		{ premium = 200 },
		{ free = 150, premium = 250 },
		{ free = "Alumnus", premium = "DeadChannel" },
	},
}

-- How many tiers a season xp total has completed.
function Progression.Tier(seasonXp: number): number
	return math.clamp(math.floor((seasonXp or 0) / Progression.Season.xpPerTier), 0, #Progression.Season.tiers)
end

-- `map` marks badges that can only be earned on that map.
Progression.Badges = {
	{ id = "Induction", name = "Induction", text = "Walked, stopped and threw something, as instructed." },
	{ id = "Present", name = "Present", text = "Finished a round." },
	{ id = "LastBell", name = "Last One Out", text = "Won a round." },
	{ id = "NoRunning", name = "No Running in the Corridors", text = "Won without sprinting once." },
	{ id = "Blameless", name = "It Was Like That When I Got Here", text = "The Listener took somebody because of a noise you made." },
	{ id = "RollCall", name = "Roll Call", text = "Eliminated three people in one round." },
	{ id = "BreathHeld", name = "Breath Held", text = "Passed within one stud of somebody. Both of you walked away." },
	{ id = "Attendance", name = "Perfect Attendance", text = "Won three rounds in a row." },
	{ id = "KeptBehind", name = "Kept Behind", text = "Won in overtime." },
	{ id = "SchoolKeys", name = "Keys to the Building", text = "Won ten rounds in the Abandoned School.", map = "School" },
	{ id = "SchoolYear", name = "Repeated the Year", text = "Finished fifty rounds in the Abandoned School.", map = "School" },
}

-- Roblox badge ids from the Creator Dashboard. 0 keeps the badge inside the game only.
Progression.BadgeIds = {
	Induction = 0,
	Present = 0,
	LastBell = 0,
	NoRunning = 0,
	Blameless = 0,
	RollCall = 0,
	BreathHeld = 0,
	Attendance = 0,
	KeptBehind = 0,
	SchoolKeys = 0,
	SchoolYear = 0,
}

return Progression
