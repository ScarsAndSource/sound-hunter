--!nonstrict
-- Every remote in the game, in one list. The server creates them, the client waits for them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

local RELIABLE = "RemoteEvent"
local UNRELIABLE = "UnreliableRemoteEvent"
local FUNCTION = "RemoteFunction"

Net.Definitions = {
	-- server to client
	Round = RELIABLE, -- RoundState
	Place = RELIABLE, -- PlaceMessage: you are now in this state, at this position
	Noise = RELIABLE, -- { NoiseEvent }
	Elim = RELIABLE, -- { id, by, cause, alive }, never a position
	Self = RELIABLE, -- partial SelfState, merged by the client
	Correct = RELIABLE, -- Vector3: the server rejected your movement
	Zone = RELIABLE, -- ZoneState or nil
	Replay = RELIABLE, -- { finalKill: Clip?, nearMiss: Clip? }
	Results = RELIABLE, -- ResultsMessage
	Profile = RELIABLE, -- PublicProfile
	Toast = RELIABLE, -- { kind, title, body }
	LobbyPing = RELIABLE, -- actor id that clapped in the lobby
	Snapshot = UNRELIABLE, -- buffer, see Codec. Only ever sent to ghosts.
	-- client to server
	Move = UNRELIABLE, -- position: Vector3, yaw: number, stance: number
	Act = RELIABLE, -- name: string, argument: any
	Query = FUNCTION, -- name: string, argument: any
}

local folder

function Net.Setup()
	assert(RunService:IsServer(), "Net.Setup runs on the server")
	folder = Instance.new("Folder")
	folder.Name = "Remotes"
	for name, class in Net.Definitions do
		local remote = Instance.new(class)
		remote.Name = name
		remote.Parent = folder
	end
	folder.Parent = ReplicatedStorage
end

function Net.Get(name: string)
	assert(Net.Definitions[name], "unknown remote " .. name)
	if not folder then
		folder = ReplicatedStorage:WaitForChild("Remotes")
	end
	return folder:WaitForChild(name)
end

-- server
function Net.Send(player: Player, name: string, ...)
	Net.Get(name):FireClient(player, ...)
end

function Net.Broadcast(name: string, ...)
	Net.Get(name):FireAllClients(...)
end

-- client
function Net.Fire(name: string, ...)
	Net.Get(name):FireServer(...)
end

function Net.On(name: string, handler)
	local remote = Net.Get(name)
	if RunService:IsServer() then
		return remote.OnServerEvent:Connect(handler)
	end
	return remote.OnClientEvent:Connect(handler)
end

return Net
