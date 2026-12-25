--!nonstrict
-- Colour ramps: the lifetime of a chalk edge, from freshly drawn to wiped off, baked into 22 steps.
-- Edges fade by darkening instead of by transparency. On black it looks the same, stays opaque, and allocates nothing.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Palette = require(Shared.Palette)

local Ramp = {}
Ramp.Steps = 22
Ramp.Bands = 4 -- how far the noise colour has cooled towards bone by the time the wave gets there

local WHITE = Color3.new(1, 1, 1)
local cache = {}
local sequences = {}
local soft = false

function Ramp.Build(base: Color3, heat: number?): { Color3 }
	local ramp = table.create(Ramp.Steps)
	for step = 1, Ramp.Steps do
		local x = (step - 1) / (Ramp.Steps - 1)
		local fresh = math.max(0, 1 - x / 0.18) * (heat or 1)
		local color = base:Lerp(WHITE, fresh * (if soft then 0.1 else 0.34))
		local value = (1 - x) ^ 1.7 * (if soft then 0.66 else 0.86)
		ramp[step] = Color3.new(color.R * value, color.G * value, color.B * value)
	end
	return ramp
end

function Ramp.Get(colour: number, band: number?): { Color3 }
	band = band or 1
	local key = colour * 8 + band
	local ramp = cache[key]
	if not ramp then
		-- The Listener is pen, not chalk: it neither pales when fresh nor mixes with anything on the way.
		local pen = colour == Palette.ListenerIndex
		local cooled = Palette.Get(colour):Lerp(Palette.Bone, if pen then 0 else (band - 1) / (Ramp.Bands - 1) * 0.62)
		ramp = Ramp.Build(cooled, if pen then 0 else 1)
		cache[key] = ramp
	end
	return ramp
end

function Ramp.Sequence(colour: number): ColorSequence
	local sequence = sequences[colour]
	if not sequence then
		sequence = ColorSequence.new(Palette.Get(colour))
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
