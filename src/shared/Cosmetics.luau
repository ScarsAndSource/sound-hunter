--!nonstrict
-- Everything a player can wear. None of it changes how loud, fast or visible anybody is.
-- An entry is unlocked in exactly one way: free, price (coins), level, or season tier (premium means the pass track).
local Cosmetics = {}

Cosmetics.Slots = { "Colour", "Steps", "Effect", "Title" }

Cosmetics.List = {
	-- Colour: value is a palette index
	{ id = "Cyan", slot = "Colour", name = "Cyan", blurb = "Standard issue. Somebody has to be.", free = true, value = 1 },
	{ id = "Mint", slot = "Colour", name = "Mint", blurb = "Cool, fresh, easily located.", free = true, value = 2 },
	{ id = "Violet", slot = "Colour", name = "Violet", blurb = "The colour of a bruise on day two.", free = true, value = 3 },
	{ id = "Azure", slot = "Colour", name = "Azure", blurb = "Like the sky you will not be seeing.", free = true, value = 4 },
	{ id = "Orchid", slot = "Colour", name = "Orchid", blurb = "Needs little light. Lucky.", price = 300, value = 5 },
	{ id = "Frost", slot = "Colour", name = "Frost", blurb = "Nearly white. Hides nothing.", price = 500, value = 6 },
	{ id = "Lime", slot = "Colour", name = "Lime", blurb = "Sour, and seen from the car park.", price = 300, value = 7 },
	{ id = "Indigo", slot = "Colour", name = "Indigo", blurb = "Dark enough to feel clever.", level = 4, value = 8 },
	{ id = "Lagoon", slot = "Colour", name = "Lagoon", blurb = "Still water. Something in it.", price = 400, value = 9 },
	{ id = "Iris", slot = "Colour", name = "Iris", blurb = "The part of the eye with nothing to do here.", level = 9, value = 10 },
	{ id = "Fern", slot = "Colour", name = "Fern", blurb = "Grows well in neglected buildings.", season = 3, value = 11 },
	{ id = "Glacier", slot = "Colour", name = "Glacier", blurb = "Slow. Quiet. Wins eventually.", season = 12, premium = true, value = 12 },

	-- Steps: how your footfalls sound and what they leave on the floor. The radius is always the same.
	{ id = "PlainShoes", slot = "Steps", name = "Plain Shoes", blurb = "Black, polished, regulation.", free = true, value = { sound = "Shoe", pitch = 1, print = "Shoe" } },
	{ id = "IndoorShoes", slot = "Steps", name = "Indoor Shoes", blurb = "They squeak. You were warned in September.", free = true, value = { sound = "Squeak", pitch = 1.1, print = "Shoe" } },
	{ id = "WorkBoots", slot = "Steps", name = "Caretaker's Boots", blurb = "He will want them back.", price = 250, value = { sound = "Boot", pitch = 0.8, print = "Shoe" } },
	{ id = "Claws", slot = "Steps", name = "Class Pet", blurb = "Nobody remembers feeding it.", price = 450, value = { sound = "Claw", pitch = 1.25, print = "Paw" } },
	{ id = "Crutch", slot = "Steps", name = "Off Games", blurb = "Excused from sport, not from this.", price = 400, value = { sound = "Wood", pitch = 1.05, print = "Dot" } },
	{ id = "Ruler", slot = "Steps", name = "Thirty Centimetres", blurb = "Every step is a rule being applied.", level = 3, value = { sound = "Wood", pitch = 1.4, print = "Bar" } },
	{ id = "Coins", slot = "Steps", name = "Dinner Money", blurb = "Jingles. Mostly other people's.", level = 7, value = { sound = "Coin", pitch = 1.15, print = "Dot" } },
	{ id = "Drips", slot = "Steps", name = "Burst Pipe", blurb = "Please do not follow the wet patches.", season = 6, value = { sound = "Drip", pitch = 1, print = "Ring" } },
	{ id = "Metronome", slot = "Steps", name = "Metronome", blurb = "Ninety beats a minute, then none.", price = 700, value = { sound = "Tick", pitch = 1, print = "Bar" } },
	{ id = "Resonance", slot = "Steps", name = "Standing Wave", blurb = "The floor hums where you were.", season = 16, premium = true, value = { sound = "Hum", pitch = 0.9, print = "Ring" } },

	-- Effect: what the person you eliminate turns into
	{ id = "Shatter", slot = "Effect", name = "Shatter", blurb = "They come apart. It is quite tidy.", free = true, value = "Shatter" },
	{ id = "ChalkDust", slot = "Effect", name = "Chalk Dust", blurb = "Bang two erasers together. That.", price = 350, value = "Chalk Dust" },
	{ id = "Sand", slot = "Effect", name = "Sand", blurb = "Settles into a pattern. You may keep it.", price = 600, value = "Sand" },
	{ id = "TuningFork", slot = "Effect", name = "Tuning Fork", blurb = "A clean A, held for one person.", level = 5, value = "Tuning Fork" },
	{ id = "LightsOut", slot = "Effect", name = "Lights Out", blurb = "One click, and the desk is empty.", price = 900, value = "Lights Out" },
	{ id = "Feedback", slot = "Effect", name = "Feedback", blurb = "The assembly microphone gets its revenge.", season = 9, value = "Feedback" },
	{ id = "Undertow", slot = "Effect", name = "Undertow", blurb = "The floor takes them in.", level = 14, value = "Undertow" },
	{ id = "DeadChannel", slot = "Effect", name = "Dead Channel", blurb = "Their signal, minus them.", season = 20, premium = true, value = "Dead Channel" },

	-- Title: value is the text under your name
	{ id = "NewStarter", slot = "Title", name = "New Starter", blurb = "Everyone was, once.", free = true, value = "New Starter" },
	{ id = "Absent", slot = "Title", name = "Marked Absent", blurb = "The register does not know you are here.", price = 150, value = "Marked Absent" },
	{ id = "NotListening", slot = "Title", name = "Not Listening", blurb = "Quoted from every report you ever had.", price = 200, value = "Not Listening" },
	{ id = "Whisperer", slot = "Title", name = "Talks in Libraries", blurb = "The rarest kind of criminal.", price = 350, value = "Talks in Libraries" },
	{ id = "Loudest", slot = "Title", name = "Known to Shout", blurb = "A confession, worn proudly.", price = 500, value = "Known to Shout" },
	{ id = "Prefect", slot = "Title", name = "Prefect", blurb = "A badge, and nobody's respect.", level = 2, value = "Prefect" },
	{ id = "HeldBack", slot = "Title", name = "Held Back", blurb = "You could have left by now.", level = 6, value = "Held Back" },
	{ id = "Bursar", slot = "Title", name = "The Bursar", blurb = "Knows where the money went. Is where it went.", price = 2500, value = "The Bursar" },
	{ id = "Headteacher", slot = "Title", name = "Acting Head", blurb = "The last three are also in the building.", level = 20, value = "Acting Head" },
	{ id = "Detainee", slot = "Title", name = "Kept Behind", blurb = "Season one. You served it.", season = 1, value = "Kept Behind" },
	{ id = "Monitor", slot = "Title", name = "Corridor Monitor", blurb = "Watching. Well, listening.", season = 14, value = "Corridor Monitor" },
	{ id = "Alumnus", slot = "Title", name = "Never Left", blurb = "The yearbook has no photo of you.", season = 20, value = "Never Left" },
	{ id = "Benefactor", slot = "Title", name = "Has a Wing Named After Them", blurb = "It is the wing that flooded.", season = 1, premium = true, value = "Has a Wing Named After Them" },
}

-- What a new profile wears.
Cosmetics.Default = { Colour = "Cyan", Steps = "PlainShoes", Effect = "Shatter", Title = "NewStarter" }

local byId = {}
local bySlot = {}
for _, slot in Cosmetics.Slots do
	bySlot[slot] = {}
end
for _, entry in Cosmetics.List do
	byId[entry.id] = entry
	table.insert(bySlot[entry.slot], entry)
end

function Cosmetics.Get(id: string?)
	return if id == nil then nil else byId[id]
end

function Cosmetics.InSlot(slot: string)
	return bySlot[slot] or {}
end

return Cosmetics
