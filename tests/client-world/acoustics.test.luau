--!nonstrict
-- The real school, listened to with your eyes shut.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MapKit = require(Shared.MapKit)
local player = game:GetService("Players").LocalPlayer
local scripts = player and player:FindFirstChild("PlayerScripts")
local Client = (scripts and scripts:FindFirstChild("Client")) or game:GetService("StarterPlayer").StarterPlayerScripts.Client
local Acoustics = require(Client.World.Acoustics)

local data = MapKit.Get("School")
local folder
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include

local function blocked(a, b)
	if not folder then
		folder = MapKit.Build(data, workspace)
		folder.Name = "Acoustics"
		params.FilterDescendantsInstances = { folder }
	end
	return workspace:Raycast(a, b - a, params) ~= nil
end

local EAR = Vector3.new(0, 3, 0)

return {
	["every room has a voice, and you can tell them apart"] = function()
		local rooms = Acoustics.Rooms(data)
		for _, room in data.rooms do
			local made = rooms[room.name]
			expect(made, room.name)
			expect(made.decay >= 0.25 and made.decay <= 6 and made.wet >= -22 and made.wet <= -5, room.name)
		end
		expect(rooms.Gymnasium.decay > rooms["South Corridor"].decay * 1.4, "the gym against a corridor")
		expect(rooms["South Corridor"].decay > rooms.Library.decay * 1.8, "a corridor against the library")
		expect(rooms.Showers.decay > rooms["Sick Bay"].decay * 1.2, "tiles against beds")
		expect(rooms["South Corridor"].diffusion < 0.5 and rooms.Gymnasium.diffusion >= 0.55, "corridors flutter, halls do not")
	end,

	["in plain sight a sound comes from where it is"] = function()
		local paths = Acoustics.Paths(data, blocked)
		local way = paths:Hear(Vector3.new(-30, 3, 50), Vector3.new(0, 1.2, 50), 0)
		expect(way.open)
		expectEq(way.pos, Vector3.new(0, 1.2, 50))
		expectEq(way.gain, 1)
	end,

	["round a corner it comes through the door, duller and from further away"] = function()
		local paths = Acoustics.Paths(data, blocked)
		-- You are in the South Corridor. It is in the gym, off to one side of the door at x = -36.
		local ear, source = Vector3.new(-36, 3, 19), Vector3.new(-8, 1.2, 44)
		expect(blocked(ear, source))
		local way = paths:Hear(ear, source, 0)
		expect(not way.open)
		expect(way.high < -5 and way.mid < 0 and way.gain < 1)
		expect((way.pos - ear).Magnitude >= (source - ear).Magnitude - 1, "it had further to come")
		local seems, is = (way.pos - ear).Unit, (source - ear).Unit
		local door = (Vector3.new(-36, 3, 26) - ear).Unit
		expect(seems:Dot(door) > is:Dot(door), "it should seem to come from the doorway")
	end,

	["with no way round there is only the wall"] = function()
		local paths = Acoustics.Paths(data, blocked)
		-- Straight up through the floor of the staff room.
		local source = Vector3.new(-40, 17.2, -3)
		local way = paths:Hear(Vector3.new(-40, 3, -3), source, 0)
		expectEq(way.pos, source)
		expect(way.high <= -30)
	end,

	["a map without a floor plan still sounds"] = function()
		local paths = Acoustics.Paths({ boxes = {}, rooms = {} }, function()
			return true
		end)
		expect(paths:Hear(EAR, Vector3.new(20, 0, 0), 0).high <= -30)
	end,
}
