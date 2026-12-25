--!nonstrict
-- The chalk alphabet and the words written with it.
local player = game:GetService("Players").LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local UI = ((scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client).UI
local Alphabet = require(UI.Alphabet)
local Kit = require(UI.Kit)

local ALL = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,'!?:-_+/%"

local function visible(word)
	local count = 0
	for _, path in word.Instance:GetChildren() do
		if path:IsA("Path2D") and path.Visible then
			count += 1
		end
	end
	return count
end

local function run(seconds)
	for _ = 1, math.ceil(seconds * 60) do
		Kit.Step(1 / 60)
	end
end

return {
	["every character has strokes that stay inside its box"] = function()
		for index = 1, #ALL do
			local char = ALL:sub(index, index)
			expect(Alphabet.Knows(char), char)
			local width = Alphabet.Measure(char)
			local strokes = Alphabet.Strokes(char)
			expect(#strokes >= 1, char)
			for _, stroke in strokes do
				expect(#stroke.points >= 4 and #stroke.points % 2 == 0, char)
				expect(#stroke.points / 2 <= 50, char .. " has too many points for one Path2D")
				for at = 1, #stroke.points, 2 do
					local x, y = stroke.points[at], stroke.points[at + 1]
					expect(x > -0.06 and x < width + 0.06, ("%s x %.2f of %.2f"):format(char, x, width))
					expect(y > -0.06 and y < 1.18, ("%s y %.2f"):format(char, y))
				end
			end
		end
	end,
	["widths add up and are never zero"] = function()
		expect(Alphabet.Measure("") > 0)
		expect(Alphabet.Measure("HUNTER") > Alphabet.Measure("HUNT"))
		expect(Alphabet.Measure("A B") > Alphabet.Measure("AB"))
	end,
	["names in any script are still shown"] = function()
		local holder = Instance.new("Frame")
		local word = Kit.Lettering(holder, { Text = "Zoë", Cap = 40 })
		expect(not Alphabet.Knows(word.Text))
		local label = word.Instance:FindFirstChildOfClass("TextLabel")
		expect(label and label.Visible and #label.Text > 0)
		word:SetText("KIT")
		expect(not label.Visible, "the label steps aside")
		expect(visible(word) > 0)
		holder:Destroy()
	end,
	["a word is written, shaken still again, and wiped"] = function()
		local holder = Instance.new("Frame")
		local word = Kit.Lettering(holder, { Text = "HUNTER", Cap = 60 })
		local whole = visible(word)
		Kit.ReducedFlash = false
		word:Write(0.5)
		expectEq(visible(word), 0)
		run(0.25)
		local half = visible(word)
		expect(half > 0 and half < whole, "half way: " .. half)
		run(0.5)
		expectEq(visible(word), whole)
		word:Kick(200)
		run(0.1)
		expect(word._shaken, "it shakes")
		run(3)
		expect(not word._shaken, "it comes to rest")
		word:Wipe(0.5)
		expect(visible(word) > 0 and visible(word) < whole)
		word:Wipe(1)
		expectEq(visible(word), 0)
		holder:Destroy()
	end,
	["less movement means no writing in"] = function()
		local holder = Instance.new("Frame")
		local word = Kit.Lettering(holder, { Text = "HUNTER", Cap = 60 })
		local whole = visible(word)
		Kit.Reduce({ reducedFlash = true })
		word:Write(0.5)
		expectEq(visible(word), whole)
		Kit.Reduce({ reducedFlash = false })
		holder:Destroy()
	end,
	["changing a word reuses its strokes"] = function()
		local holder = Instance.new("Frame")
		local word = Kit.Lettering(holder, { Text = "0.0", Cap = 60 })
		local function count()
			for value = 1, 60 do
				word:SetText(("%.1f"):format(value / 2))
			end
		end
		count()
		local before = #word.Instance:GetChildren()
		count()
		expectEq(#word.Instance:GetChildren(), before)
		holder:Destroy()
	end,
}
