--!nonstrict
--[[
	The left half of the lobby: a wordmark nailed to the bottom corner, a tuning scale of words above it, and one line
	about when the dark comes. Screens replace all of it and are built on opening, destroyed on closing.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Maid = require(Shared.Maid)
local Modifiers = require(Shared.Modifiers)
local Net = require(Shared.Net)
local Palette = require(Shared.Palette)
local Progression = require(Shared.Progression)
local Kit = require(script.Parent.Kit)

local Folder = script.Parent.Screens
local Fx = require(Folder.Fx)

local Menu = {
	Shown = false,
	Current = nil, -- the open screen's id
}

local ORDER = { "Locker", "Contracts", "Season", "Boards", "Settings" }
local WORDS = {
	{ id = "Locker", text = "LOCKER" },
	{ id = "Contracts", text = "CONTRACTS" },
	{ id = "Season", text = "SEASON" },
	{ id = "Boards", text = "BOARDS" },
	{ id = "Settings", text = "SETTINGS" },
	{ id = "Tutorial", text = "TUTORIAL" },
	{ id = "Invite", text = "INVITE" },
}
local DIGITS = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
}

local S
local gui, root
local home, homeMaid -- everything on the front page
local aside -- coins and level, shared by the front page and the screens
local page, pageMaid, handle -- the open screen
local invitable = nil -- nil while asking
local lastTick = 0

function Menu:Init(services)
	S = services
	Fx.Audio = services.Audio
end

-- ---------------------------------------------------------------- words

-- The headline and the dry line under it, for whatever the server is doing while you stand in the lobby.
function Menu.PhaseLines(round, now: number): (string, string)
	local left = math.max(0, (round.endsAt or 0) - now)
	local phase = round.phase
	if phase == "Loading" then
		return "TUNING IN", "Give it a second. The building is old."
	elseif phase == "Waiting" then
		local missing = math.max(1, Config.Players.MinActors - (round.total or 0))
		return "WAITING", ("%d more and it starts by itself."):format(missing)
	elseif phase == "Lobby" then
		return "NEXT ROUND " .. Kit.Clock(left), if left <= 5 then "Stop talking." else "It starts by itself. You do not get a vote."
	elseif phase == "Replay" or phase == "Results" then
		return "ROUND OVER", "The next one is close."
	elseif phase == "Drop" then
		return "LIGHTS OUT", "You are too late for this one."
	end
	return "ROUND RUNNING " .. Kit.Clock(left), ("%d of %d still breathing. You are in the next one."):format(round.alive or 0, round.total or 0)
end

-- A few characters beside each word, so the list already answers the obvious question.
local function noteFor(id: string): string
	local profile = S.State.Profile
	if id == "Invite" then
		return if invitable == false then "NOT HERE" else ""
	elseif not profile then
		return ""
	elseif id == "Contracts" then
		local done = 0
		for _, entry in profile.daily or {} do
			if entry.done then
				done += 1
			end
		end
		return ("%d/%d"):format(done, #(profile.daily or {}))
	elseif id == "Season" then
		return "TIER " .. (profile.season and profile.season.tier or 0)
	elseif id == "Boards" then
		local wins = profile.stats and profile.stats.wins or 0
		return if wins == 1 then "1 WIN" else Fx.Commas(wins) .. " WINS"
	elseif id == "Tutorial" then
		return if profile.tutorialDone then "" else "START HERE"
	end
	return ""
end

-- ---------------------------------------------------------------- front page

local function dismissHome(animate: boolean)
	if not home then
		return
	end
	local old = home
	homeMaid:Clean()
	home, homeMaid = nil, nil
	if animate then
		old.mark1:Kick(70)
		old.mark2:Kick(90)
		Fx.Scatter(old.frame)
	else
		old.frame:Destroy()
	end
end

local function placeWordmark(parts, L)
	-- The two words share one width, and the lower one is cut off by the bottom of the screen.
	local crop = parts.mark2.Cap * 0.1
	local lower = L.H + crop - parts.mark2.Cap * 0.5
	local gap = L.Pick(9, 9)
	parts.mark2:Place(UDim2.fromOffset(parts.markX, lower))
	parts.mark1:Place(UDim2.fromOffset(parts.markX, lower - parts.mark2.Cap * 0.5 - gap - parts.mark1.Cap * 0.5))
end

local function buildRoster(parts, L)
	-- Hangs from the coins. The corner below belongs to your own figure, which stands there in the dark.
	local pitch = L.Pick(37, 38)
	local nameSize = L.Pick(22, 32)
	local sigilSize = L.Pick(31, 36)
	local holder = Kit.New("Frame", {
		Name = "Roster",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(L.Right, L.Pick(100, 108)),
		Size = UDim2.fromOffset(L.Pick(330, 380), pitch * Config.Players.MaxActors),
		Parent = parts.frame,
	})
	local rows = {}
	for index = 1, Config.Players.MaxActors do
		local row = Kit.New("Frame", {
			Size = UDim2.new(1, 0, 0, pitch),
			Position = UDim2.fromOffset(0, (index - 1) * pitch),
			Visible = false,
			Parent = holder,
		})
		rows[index] = {
			frame = row,
			spring = Kit.Spring(0, 5, 0.25),
			name = Kit.Text({
				FontFace = Kit.Display,
				TextSize = nameSize,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, -sigilSize - 12, 0, L.Pick(22, 38)),
				Parent = row,
			}),
			-- Phones only get names: a title at that size would be a grey smear.
			title = if L.Compact
				then nil
				else Kit.Text({
					TextSize = 14,
					TextColor3 = Palette.Ash,
					TextXAlignment = Enum.TextXAlignment.Right,
					TextTruncate = Enum.TextTruncate.AtEnd,
					Position = UDim2.fromOffset(0, 20),
					Size = UDim2.new(1, -sigilSize - 12, 0, 15),
					Parent = row,
				}),
			sigil = Kit.Sigil(row, {
				Size = sigilSize,
				Count = 42,
				Grain = L.Pick(2, 3),
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
			}),
		}
	end

	local stop
	local function shake()
		if stop then
			return
		end
		stop = Kit.OnStep(holder, function(dt)
			local moving = false
			for _, row in rows do
				local spring = row.spring
				if spring.Value ~= 0 or spring.Velocity ~= 0 then
					spring:Step(dt)
					if math.abs(spring.Value) < 0.1 and math.abs(spring.Velocity) < 2 then
						spring.Value, spring.Velocity = 0, 0
					end
					row.name.Position = UDim2.fromOffset(spring.Value, 0)
					row.sigil.Instance.Position = UDim2.new(1, -spring.Value * 0.4, 0.5, 0)
					moving = true
				end
			end
			if not moving then
				stop()
				stop = nil
			end
		end)
	end

	function parts:Roster()
		local roster = S.State.Round.roster
		for index, row in rows do
			local entry = roster[index]
			row.frame.Visible = entry ~= nil
			row.id = entry and entry.id
			if entry then
				local mine = entry.id == S.State.Me.id
				local colour = Palette.Get(entry.colour)
				row.name.Text = entry.name
				row.name.TextColor3 = if mine then colour else Palette.Bone
				if row.title then
					local title = if entry.title and entry.title ~= "" then entry.title .. ", " else ""
					row.title.Text = title .. "level " .. (entry.level or 1)
				end
				if row.shade ~= colour or row.colour ~= entry.colour then
					row.shade, row.colour = colour, entry.colour
					row.sigil:SetColour(entry.colour)
				end
			end
		end
	end
	function parts:Pinged(id)
		for _, row in rows do
			if row.id == id then
				row.spring:Kick(-420)
				shake()
			end
		end
	end
	return rows
end

local function clapHint(): string
	local device = S.Input and S.Input.Device or "Keyboard"
	if device == "Touch" then
		return "Tap the plate to clap. It helps nobody."
	elseif device == "Gamepad" then
		return "Y to clap. It helps nobody."
	end
	return "Space to clap. It helps nobody."
end

local function buildHome()
	local L = Fx.Layout()
	local loading = S.State.Round.phase == "Loading"
	homeMaid = Maid.new()
	local frame = Kit.New("Frame", { Name = "Home", Size = UDim2.fromScale(1, 1), Parent = root })
	local parts = { frame = frame, L = L, loading = loading, buttons = {}, notes = {} }

	if not loading then
		-- The plate itself is the clap button. It lies under everything else on the page.
		local plate = Kit.New("TextButton", {
			Name = "Plate",
			Text = "",
			Selectable = false,
			ZIndex = 0,
			Position = UDim2.fromOffset(L.W * 0.46, 0),
			Size = UDim2.fromOffset(L.W * 0.54, L.H),
			Parent = frame,
		})
		plate.Activated:Connect(function()
			if S.Input then
				S.Input:Press("Clap")
			end
		end)
	end

	local phaseTop = L.Pick(60, 10)
	parts.phase = Kit.Text({
		Name = "Phase",
		FontFace = Kit.Display,
		TextSize = L.Pick(50, 66),
		Position = UDim2.fromOffset(L.HeadX, phaseTop),
		Size = UDim2.fromOffset(L.Pick(540, 760), L.Pick(48, 62)),
		Parent = frame,
	})
	parts.status = Kit.Text({
		Name = "Status",
		TextSize = L.Mono,
		TextColor3 = Palette.Ash,
		Position = UDim2.fromOffset(L.HeadX, phaseTop + L.Pick(48, 60)),
		Size = UDim2.fromOffset(L.Pick(560, 900), L.Pick(22, 32)),
		Parent = frame,
	})
	parts.rule = Kit.Text({
		Name = "Rule",
		TextSize = L.Mono,
		Position = UDim2.fromOffset(L.HeadX, phaseTop + L.Pick(70, 92)),
		Size = UDim2.fromOffset(L.Pick(620, 1100), L.Pick(22, 32)),
		Visible = not loading,
		Parent = frame,
	})

	local listTop = L.Pick(166, 142)
	local listBottom = listTop
	if not loading then
		local pitch = L.Touch
		local columns = L.Pick(1, 2)
		local perColumn = math.ceil(#WORDS / columns)
		listBottom = listTop + perColumn * pitch
		local wordX = L.X + L.Pick(34, 0)

		-- The tuning scale: a needle slides to whichever word is live.
		if not L.Compact then
			for index = 0, #WORDS * 5 do
				local major = index % 5 == 2
				Kit.Line({
					Name = "Mark",
					Position = UDim2.fromOffset(L.X, math.floor(listTop + (index + 0.5) * pitch / 5)),
					Size = UDim2.fromOffset(if major then 14 else 6, 1),
					BackgroundColor3 = if major then Palette.Ash else Palette.Soot,
					Parent = frame,
				})
			end
			parts.needle = Kit.Line({
				Name = "Needle",
				Position = UDim2.fromOffset(L.X - 14, listTop + pitch * 0.5),
				Size = UDim2.fromOffset(38, 2),
				BackgroundColor3 = Palette.Get(S.State.Me.colour),
				Parent = frame,
			})
			parts.needleSpring = Kit.Spring(0.5, 4, 0.55)
		end

		for index, word in WORDS do
			local column = (index - 1) // perColumn
			local x = wordX + column * 350
			local y = listTop + (index - 1) % perColumn * pitch
			local button = Kit.WordButton(frame, {
				Name = word.id,
				Text = word.text,
				TextSize = L.Pick(38, 60),
				Width = L.Pick(178, 236),
				Height = pitch,
				Position = UDim2.fromOffset(x, y),
				Accent = Palette.Get(S.State.Me.colour),
			})
			parts.buttons[index] = button
			parts.notes[index] = Kit.Text({
				Name = "Note",
				TextSize = L.Small,
				TextColor3 = Palette.Ash,
				Position = UDim2.fromOffset(x + L.Pick(190, 244), y),
				Size = UDim2.fromOffset(L.Pick(150, 104), pitch - 4),
				Parent = frame,
			})
			button.Hovered:Connect(function()
				if parts.needleSpring then
					parts.needleSpring.Target = index - 0.5
					parts:Swing()
				end
				Fx.Sound("Hover")
			end)
			button.Pressed:Connect(function()
				Menu:Choose(word.id)
			end)
		end
		for index, button in parts.buttons do
			local up, down = parts.buttons[index - 1], parts.buttons[index + 1]
			button.Instance.NextSelectionUp = up and up.Instance or button.Instance
			button.Instance.NextSelectionDown = down and down.Instance or button.Instance
		end

		local stop
		function parts:Swing()
			if stop then
				return
			end
			stop = Kit.OnStep(self.needle, function(dt)
				local spring = self.needleSpring
				spring:Step(dt)
				self.needle.Position = UDim2.fromOffset(L.X - 14, math.floor(listTop + spring.Value * pitch))
				if math.abs(spring.Target - spring.Value) < 0.003 and math.abs(spring.Velocity) < 0.01 then
					stop()
					stop = nil
				end
			end)
		end

		buildRoster(parts, L)
		parts.hint = Kit.Text({
			Name = "Hint",
			TextSize = L.Small,
			TextColor3 = Palette.Ash,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromOffset(0, L.H - L.Pick(22, 16)),
			Size = UDim2.fromOffset(L.Pick(330, 520), L.Pick(20, 30)),
			Text = clapHint(),
			Parent = frame,
		})
	end

	-- Whatever height is left belongs to the wordmark. Together the two words are about 0.56 of their width tall.
	local room = L.H - listBottom - L.Pick(14, 10)
	local markWidth = math.min(if loading then L.W * 0.62 else L.W * 0.43, room / 0.515)
	parts.markX = L.Pick(-7, 84)
	if parts.hint then
		parts.hint.Position = UDim2.fromOffset(parts.markX + markWidth + 36, L.H - L.Pick(22, 16))
	end
	-- In a frame of its own: the arrival moves that frame, while a late font may still move the words inside it.
	local corner = Kit.New("Frame", { Name = "Wordmark", Size = UDim2.fromScale(1, 1), Parent = frame })
	local function fitted()
		if parts.mark1 and parts.mark2 then
			placeWordmark(parts, L)
		end
	end
	for index, text in { "SOUND", "HUNTER" } do
		parts["mark" .. index] = Fx.Headline(corner, {
			Text = text,
			Width = markWidth,
			Position = UDim2.new(),
			Slices = 30,
			Amp = 2.2,
			Speed = 1.3 + index * 0.35,
			Fitted = fitted,
		})
	end
	fitted()

	if loading then
		local trace = Kit.Trace(frame, {
			Position = UDim2.fromOffset(L.X, phaseTop + L.Pick(84, 100)),
			Size = UDim2.fromOffset(L.Pick(420, 700), 60),
			Points = 50,
			Color = Palette.Ash,
		})
		Kit.OnStep(trace.Instance, function(_, clock)
			local tuned = 0.5 + 0.5 * math.sin(clock * 1.3)
			trace:Draw(function(x)
				local noise = math.sin(x * 91 + clock * 31) * math.sin(x * 47 - clock * 17)
				return (noise * (1 - tuned) * 0.5 + math.sin(x * 26 + clock * 8) * tuned * 0.7) * math.sin(x * math.pi)
			end)
		end)
	end

	homeMaid:Give(S.State.LobbyPing:Connect(function(id)
		parts.mark1:Kick(20)
		parts.mark2:Kick(34)
		if parts.Pinged then
			parts:Pinged(id)
		end
	end))
	if S.Input and S.Input.DeviceChanged then
		homeMaid:Give(S.Input.DeviceChanged:Connect(function()
			if parts.hint then
				parts.hint.Text = clapHint()
			end
		end))
	end
	home = parts
	Menu:Refresh()
	return parts
end

-- ---------------------------------------------------------------- coins and level

local function buildAside()
	if aside then
		aside.frame:Destroy()
	end
	local L = Fx.Layout()
	local width = L.Pick(260, 360)
	local line = L.Pick(24, 34)
	local frame = Kit.New("Frame", {
		Name = "Purse",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(L.Right, L.Pick(26, 12)),
		Size = UDim2.fromOffset(width, line * 2 + 16),
		ZIndex = 6,
		Parent = root,
	})
	aside = { frame = frame }
	for index, key in { "coins", "level" } do
		aside[key] = Kit.Text({
			FontFace = Kit.MonoBold,
			TextSize = L.Pick(20, 30),
			TextXAlignment = Enum.TextXAlignment.Right,
			Position = UDim2.fromOffset(0, (index - 1) * line),
			Size = UDim2.new(1, 0, 0, line),
			Parent = frame,
		})
	end
	Kit.Line({ Position = UDim2.fromOffset(0, line * 2 + 8), BackgroundColor3 = Palette.Soot, Parent = frame })
	aside.bar = Kit.Line({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, line * 2 + 7), Size = UDim2.fromOffset(0, 3), Parent = frame })
end

local function refreshAside()
	if not aside then
		return
	end
	local profile = S.State.Profile
	aside.frame.Visible = profile ~= nil
	if profile then
		local level, into, need = Progression.Level(profile.xp or 0)
		aside.coins.Text = Fx.Commas(profile.coins or 0) .. (if profile.coins == 1 then " coin" else " coins")
		aside.level.Text = ("level %d"):format(level)
		aside.bar.Size = UDim2.new(math.clamp(into / math.max(1, need), 0, 1), 0, 0, 3)
		aside.bar.BackgroundColor3 = Palette.Get(S.State.Me.colour)
	end
end

function Menu:Refresh()
	refreshAside()
	if not home then
		return
	end
	local round = S.State.Round
	if not home.loading then
		for index, word in WORDS do
			home.notes[index].Text = noteFor(word.id)
			home.notes[index].TextColor3 = if word.id == "Tutorial" then Palette.Bone else Palette.Ash
			if word.id == "Invite" then
				home.buttons[index]:SetEnabled(invitable == true)
			end
		end
		home:Roster()
		local rule = Modifiers.Resolve(round.modifier)
		home.rule.Text = ("This week: %s. %s"):format(rule.name, rule.blurb)
		if home.needle then
			home.needle.BackgroundColor3 = Palette.Get(S.State.Me.colour)
		end
	end
end

-- ---------------------------------------------------------------- screens

local function focusOn(object)
	if object and S.Input and S.Input.Device == "Gamepad" then
		GuiService.SelectedObject = object
	end
end

local function dismissPage(animate: boolean)
	if not page then
		return
	end
	local old = page
	pageMaid:Clean()
	page, pageMaid, handle = nil, nil, nil
	Fx.Focused = nil
	if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(old) then
		GuiService.SelectedObject = nil
	end
	if animate then
		old.Scrim:Destroy() -- the dark lifts at once, only the writing is swept away
		Fx.Scatter(old.Content, function()
			old:Destroy()
		end)
	else
		old:Destroy()
	end
end

local function buildScrim(parent, L)
	local scrim = Kit.New("Frame", { Name = "Scrim", Size = UDim2.fromScale(1, 1), ZIndex = 0, Parent = parent })
	if L.Compact then
		scrim.BackgroundTransparency = 0.12
		scrim.BackgroundColor3 = Palette.Void
		return
	end
	local function shade(position, size, rotation, keys)
		local frame = Kit.New("Frame", {
			Position = position,
			Size = size,
			BackgroundTransparency = 0,
			BackgroundColor3 = Palette.Void,
			ZIndex = 0,
			Parent = scrim,
		})
		local points = {}
		for _, key in keys do
			table.insert(points, NumberSequenceKeypoint.new(key[1], key[2]))
		end
		Kit.New("UIGradient", { Rotation = rotation, Transparency = NumberSequence.new(points), Parent = frame })
	end
	shade(UDim2.new(), UDim2.new(0.68, 0, 1, 0), 0, { { 0, 0.08 }, { 0.72, 0.2 }, { 1, 1 } })
	shade(UDim2.new(0, 0, 1, -330), UDim2.new(1, 0, 0, 330), 90, { { 0, 1 }, { 0.35, 0.25 }, { 1, 0.08 } })
end

function Menu:Open(id: string)
	if not self.Shown or self.Current == id or not table.find(ORDER, id) then
		return
	end
	dismissHome(true)
	dismissPage(true)
	self.Current = id
	local Screen = require(Folder[id])
	local L = Fx.Layout()
	L.Bottom = L.H - L.Pick(72, L.Touch + 8)
	pageMaid = Maid.new()
	page = Kit.New("Frame", { Name = id, Size = UDim2.fromScale(1, 1), Parent = root })
	buildScrim(page, L)
	local content = Kit.New("Frame", { Name = "Content", Size = UDim2.fromScale(1, 1), Parent = page })
	local title = Fx.Headline(content, {
		Text = Screen.Title,
		Cap = L.Pick(56, 56),
		Position = UDim2.fromOffset(L.HeadX, L.Pick(98, 48)),
		Slices = 18,
		Amp = 1.8,
	})
	title:Kick(46)
	Fx.SandLine(content, {
		Position = UDim2.fromOffset(L.HeadX, L.Pick(130, 84)),
		Width = L.Pick(L.W * 0.5 - L.HeadX, L.W * 0.62 - L.HeadX),
		Seed = #id,
	})
	local back = Kit.WordButton(content, {
		Name = "Back",
		Text = "BACK",
		TextSize = L.Pick(32, 52),
		Width = L.Pick(66, 120),
		Height = L.Touch,
		Position = UDim2.fromOffset(L.X, L.H - L.Pick(L.Touch + 14, L.Touch + 2)),
		Accent = Palette.Get(S.State.Me.colour),
	})
	back.Pressed:Connect(function()
		self:Back()
	end)
	local device = S.Input and S.Input.Device
	Kit.Text({
		Name = "Keys",
		Text = if device == "Gamepad" then "B goes back. L1 and R1 change page." elseif device == "Touch" then "" else "Backspace goes back. 1 to 5 change page.",
		TextSize = L.Small,
		TextColor3 = Palette.Ash,
		Position = UDim2.fromOffset(L.X + L.Pick(92, 160), L.H - L.Pick(L.Touch + 14, L.Touch + 2)),
		Size = UDim2.fromOffset(L.Pick(420, 700), L.Touch - 4),
		Parent = content,
	})
	local ok, result = pcall(Screen.Open, {
		Layout = L,
		State = S.State,
		Services = S,
		Content = content,
		Maid = pageMaid,
	})
	if not ok then
		warn("[Menu] " .. id .. ": " .. tostring(result))
		self:Back()
		return
	end
	handle = result
	Fx.Sound("Open")
	Fx.Settle(content)
	focusOn(handle.Focus or back.Instance)
end

function Menu:Back()
	if not self.Current then
		return
	end
	dismissPage(true)
	self.Current = nil
	Fx.Sound("Close")
	buildHome()
	Fx.Settle(home.frame)
	if home.buttons[1] then
		focusOn(home.buttons[1].Instance)
	end
end

function Menu:Choose(id: string)
	if id == "Tutorial" then
		Fx.Sound("Press")
		Net.Fire("Act", "EnterTutorial")
	elseif id == "Invite" then
		Fx.Sound("Press")
		pcall(function()
			SocialService:PromptGameInvite(Players.LocalPlayer)
		end)
	else
		self:Open(id)
	end
end

function Menu:Cycle(direction: number)
	local at = table.find(ORDER, self.Current) or (if direction > 0 then 0 else 1)
	self:Open(ORDER[(at - 1 + direction) % #ORDER + 1])
end

-- ---------------------------------------------------------------- showing and hiding

function Menu:_wanted(): boolean
	local state = S.State.Me.state
	if S.Results and S.Results.Shown then
		return false
	end
	return state == "Lobby" or state == "Loading"
end

function Menu:Update()
	local wanted = self:_wanted()
	if wanted ~= self.Shown then
		self.Shown = wanted
		if wanted then
			gui.Enabled = true
			buildAside()
			buildHome()
			Fx.Settle(home.frame)
			if home.buttons[1] then
				focusOn(home.buttons[1].Instance)
			end
			self:_askInvite()
		else
			dismissHome(true)
			dismissPage(true)
			self.Current = nil
			aside.frame.Visible = false
			if S.Input and S.Input.Device == "Gamepad" then
				GuiService.SelectedObject = nil -- the game needs the buttons back
			end
			task.delay(0.5, function()
				if not self.Shown then
					gui.Enabled = false
				end
			end)
		end
	elseif wanted then
		if home and home.loading ~= (S.State.Round.phase == "Loading") then
			dismissHome(true)
			buildHome()
			Fx.Settle(home.frame)
		end
		self:Refresh()
	end
end

-- Built for one window size, so a new size means building again.
function Menu:_rebuild()
	if not self.Shown then
		return
	end
	local open = self.Current
	dismissHome(false)
	dismissPage(false)
	self.Current = nil
	buildAside()
	if open then
		self:Open(open)
		refreshAside()
	else
		buildHome()
	end
end

function Menu:_askInvite()
	if invitable ~= nil then
		return
	end
	task.spawn(function()
		local ok, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(Players.LocalPlayer)
		end)
		invitable = ok and can == true
		self:Refresh()
	end)
end

function Menu:_key(input: InputObject)
	if not self.Shown or UserInputService:GetFocusedTextBox() then
		return
	end
	local code = input.KeyCode
	local digit = table.find(DIGITS, code)
	if digit then
		if not home or not home.loading then
			local word = WORDS[digit]
			-- From inside a screen the numbers only turn pages, so a stray 6 does not start the tutorial.
			if home or digit <= #ORDER then
				if word.id ~= "Invite" or invitable then
					self:Choose(word.id)
				end
			end
		end
	elseif code == Enum.KeyCode.Backspace or code == Enum.KeyCode.ButtonB then
		self:Back()
	elseif code == Enum.KeyCode.ButtonL1 or code == Enum.KeyCode.ButtonR1 then
		if S.State.Round.phase ~= "Loading" then
			self:Cycle(if code == Enum.KeyCode.ButtonR1 then 1 else -1)
		end
	elseif code == Enum.KeyCode.ButtonY then
		if home and S.Input then
			S.Input:Press("Clap")
		end
	elseif code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.DPadRight then
		if Fx.Focused then
			Fx.Focused(if code == Enum.KeyCode.DPadRight then 1 else -1)
		end
	elseif code == Enum.KeyCode.Left or code == Enum.KeyCode.Right then
		local nudge = Fx.Focused or (handle and handle.Nudge)
		if nudge then
			nudge(if code == Enum.KeyCode.Right then 1 else -1)
		end
	end
end

function Menu:Start()
	gui, root = Kit.Screen("Menu", 20)
	gui.Enabled = false
	Kit.ReducedFlash = S.State.Settings.reducedFlash

	S.State.MeChanged:Connect(function()
		self:Update()
	end)
	S.State.RoundChanged:Connect(function()
		self:Update()
	end)
	S.State.ProfileChanged:Connect(function()
		self:Refresh()
	end)
	local mode = S.State.Settings.palette
	S.State.SettingsChanged:Connect(function(settings)
		Kit.ReducedFlash = settings.reducedFlash
		if settings.palette ~= mode then
			mode = settings.palette
			self:Refresh()
		end
	end)
	if S.Results and S.Results.ShownChanged then
		S.Results.ShownChanged:Connect(function()
			self:Update()
		end)
	end
	local size = Kit.Viewport
	Kit.Resized:Connect(function(viewport)
		if viewport ~= size then
			size = viewport
			self:_rebuild()
		end
	end)
	if S.Input and S.Input.DeviceChanged then
		S.Input.DeviceChanged:Connect(function(device)
			if device == "Gamepad" and self.Shown then
				focusOn(if handle then handle.Focus elseif home and home.buttons[1] then home.buttons[1].Instance else nil)
			elseif device ~= "Gamepad" then
				GuiService.SelectedObject = nil
			end
		end)
	end
	UserInputService.InputBegan:Connect(function(input)
		self:_key(input)
	end)
	-- A held thumbstick steps slowly, like a stiff dial.
	local nextStep = 0
	UserInputService.InputChanged:Connect(function(input)
		if input.KeyCode ~= Enum.KeyCode.Thumbstick1 or not Fx.Focused then
			return
		end
		local x = input.Position.X
		if math.abs(x) < 0.5 then
			nextStep = 0
		elseif os.clock() >= nextStep then
			nextStep = os.clock() + 0.22
			Fx.Focused(if x > 0 then 1 else -1)
		end
	end)
	self:Update()
end

function Menu:Step()
	if not self.Shown or not home then
		return
	end
	local round = S.State.Round
	local now = S.State.Now()
	local headline, status = Menu.PhaseLines(round, now)
	if home.phase.Text ~= headline then
		home.phase.Text = headline
	end
	if home.status.Text ~= status then
		home.status.Text = status
	end
	-- The last five seconds hit the wordmark harder each time, in step with the plate.
	if round.phase == "Lobby" then
		local second = math.ceil((round.endsAt or 0) - now)
		if second ~= lastTick then
			lastTick = second
			if second >= 1 and second <= 5 then
				local force = 14 + (5 - second) * 14
				home.mark1:Kick(force)
				home.mark2:Kick(force * 1.3)
				Fx.Sound("Tick")
			end
		end
	end
end

return Menu
