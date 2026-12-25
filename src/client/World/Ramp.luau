--!nonstrict
-- Colour ramps: the lifetime of anything a wave touches, baked into 22 steps. A hard flash as the front goes over it,
-- a drop to almost nothing, then a long time going out.
-- Edges fade by darkening instead of by transparency. On black it looks the same, stays opaque, and allocates nothing.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)

local Ramp = {}
Ramp.Steps = 22
Ramp.Bands = 4 -- how far the noise colour has cooled towards bone by the time the wave gets there

local WHITE = Color3.new(1, 1, 1)
local FLASH, EMBER = 0.2, 0.34 -- the share of its life that is flash, and how bright it is once that is over
local cache = {}
local sequences = {}
local soft = false

function Ramp.Build(base: Color3, heat: number?): { Color3 }
	local ramp = table.create(Ramp.Steps)
	for step = 1, Ramp.Steps do
		local x = (step - 1) / (Ramp.Steps - 1)
		local fresh = math.max(0, 1 - x / 0.18) * (heat or 1)
		local color = base:Lerp(WHITE, fresh * (if soft then 0.1 else 0.34))
		local value = if x < FLASH then 1 - x / FLASH * (1 - EMBER) else EMBER * (1 - (x - FLASH) / (1 - FLASH)) ^ 1.7
		value *= if soft then 0.5 else 1
		ramp[step] = Color3.new(color.R * value, color.G * value, color.B * value)
	end
	return ramp
end

function Ramp.Get(colour: number, band: number?): { Color3 }
	band = band or 1
	local key = colour * 8 + band
	local ramp = cache[key]
	if not ramp then
		-- The Listener neither pales when fresh nor cools on the way.
		local pen = colour == Palette.ListenerIndex
		local cooled = Palette.Echo(colour):Lerp(Palette.Ash, if pen then 0 else (band - 1) / (Ramp.Bands - 1) * 0.4)
		ramp = Ramp.Build(cooled, if pen then 0 else 1)
		cache[key] = ramp
	end
	return ramp
end

-- For the marks that say who it was: footprints and sigils.
function Ramp.Mark(colour: number): { Color3 }
	local key = 1000 + colour
	local ramp = cache[key]
	if not ramp then
		ramp = Ramp.Build(Palette.Echo(colour, 0.75), 0)
		cache[key] = ramp
	end
	return ramp
end

function Ramp.Sequence(colour: number): ColorSequence
	local sequence = sequences[colour]
	if not sequence then
		sequence = ColorSequence.new(Palette.Echo(colour))
		sequences[colour] = sequence
	end
	return sequence
end

-- Called when the palette or the reduced flash setting changes.
function Ramp.Reset(reducedFlash: boolean)
	soft = reducedFlash
	table.clear(cache)
	table.clear(sequences)
end

return Ramp
