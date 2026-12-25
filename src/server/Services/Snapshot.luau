--!nonstrict
-- The ghosts' view of everybody. The recipient check in here is what keeps the living in the dark.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codec = require(Shared.Codec)
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Snapshot = {}

local MAX_ENTRIES = 60 -- 9 + 60 * 15 bytes stays under the unreliable limit

local S
local waited = 0

function Snapshot:Init(services)
	S = services
end

function Snapshot:Step(dt: number)
	waited += dt
	if waited < 1 / Config.Ghost.SnapshotRate then
		return
	end
	waited %= 1 / Config.Ghost.SnapshotRate
	if not S.Round.Live then
		return
	end

	local ghosts, entries = {}, {}
	for _, actor in S.Actors:All() do
		if actor.state == "Alive" then
			if #entries < MAX_ENTRIES - 1 then
				table.insert(entries, { id = actor.id, pos = actor.pos, yaw = actor.yaw, stance = actor.stance })
			end
		elseif actor.state == "Ghost" and actor.player then
			table.insert(ghosts, actor.player)
		end
	end
	if #ghosts == 0 then
		return
	end
	local monster = S.Listener
	if monster.State ~= "Gone" then
		table.insert(entries, { id = Codec.ListenerId, pos = monster.Pos, yaw = monster.Yaw, stance = monster.Stance })
	end
	local packed = Codec.Encode(workspace:GetServerTimeNow(), entries)
	for _, player in ghosts do
		Net.Send(player, "Snapshot", packed)
	end
end

return Snapshot
