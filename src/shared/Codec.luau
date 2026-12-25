--!nonstrict
-- Packs ghost snapshots into a buffer so they stay far below the 1000 byte unreliable limit.
local Codec = {}

local STRIDE = 15
Codec.ListenerId = 255

export type Entry = { id: number, pos: Vector3, yaw: number, stance: number }

function Codec.Encode(serverTime: number, entries: { Entry }): buffer
	local packed = buffer.create(9 + #entries * STRIDE)
	buffer.writef64(packed, 0, serverTime)
	buffer.writeu8(packed, 8, #entries)
	for index, entry in entries do
		local at = 9 + (index - 1) * STRIDE
		buffer.writeu8(packed, at, entry.id)
		buffer.writef32(packed, at + 1, entry.pos.X)
		buffer.writef32(packed, at + 5, entry.pos.Y)
		buffer.writef32(packed, at + 9, entry.pos.Z)
		local turn = (entry.yaw / (2 * math.pi)) % 1
		buffer.writeu8(packed, at + 13, math.floor(turn * 256) % 256)
		buffer.writeu8(packed, at + 14, entry.stance)
	end
	return packed
end

function Codec.Decode(packed: buffer): (number, { Entry })
	local serverTime = buffer.readf64(packed, 0)
	local count = buffer.readu8(packed, 8)
	local entries = table.create(count)
	for index = 1, count do
		local at = 9 + (index - 1) * STRIDE
		entries[index] = {
			id = buffer.readu8(packed, at),
			pos = Vector3.new(buffer.readf32(packed, at + 1), buffer.readf32(packed, at + 5), buffer.readf32(packed, at + 9)),
			yaw = buffer.readu8(packed, at + 13) / 256 * 2 * math.pi,
			stance = buffer.readu8(packed, at + 14),
		}
	end
	return serverTime, entries
end

return Codec
