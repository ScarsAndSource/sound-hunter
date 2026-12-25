--!nonstrict
-- Buffers ghost snapshots and plays them back slightly in the past, so movement stays smooth over a lossy remote.
local Motion = require(script.Parent.Motion)

local Interp = {}
Interp.__index = Interp

local KEEP = 1.5 -- seconds of history

function Interp.new(delay: number)
	return setmetatable({ Delay = delay, _frames = {} }, Interp)
end

function Interp:Push(time: number, entries)
	local byId = {}
	for _, entry in entries do
		byId[entry.id] = entry
	end
	local frames = self._frames
	local at = #frames
	while at > 0 and frames[at].t > time do -- unreliable packets can arrive out of order
		at -= 1
	end
	if at > 0 and frames[at].t == time then
		return
	end
	table.insert(frames, at + 1, { t = time, e = byId })
	while #frames > 2 and frames[2].t < time - KEEP do
		table.remove(frames, 1)
	end
end

function Interp:Clear()
	table.clear(self._frames)
end

-- Returns { [id] = { pos, yaw, stance, speed } } for the given server time.
function Interp:Sample(now: number)
	local frames = self._frames
	local time = now - self.Delay
	local result = {}
	if #frames == 0 then
		return result
	end
	local after = #frames + 1
	for index, frame in frames do
		if frame.t > time then
			after = index
			break
		end
	end
	local a = frames[math.max(after - 1, 1)]
	local b = frames[math.min(after, #frames)]
	local span = b.t - a.t
	local alpha = if span > 1e-4 then math.clamp((time - a.t) / span, 0, 1) else 1
	for id, last in b.e do
		local first = a.e[id] or last
		local move = last.pos - first.pos
		-- A long jump is a teleport, and sliding through walls would look like a glitch.
		if move.Magnitude > 14 then
			first, move = last, Vector3.zero
		end
		result[id] = {
			pos = first.pos + move * alpha,
			yaw = Motion.Wrap(first.yaw + Motion.Wrap(last.yaw - first.yaw) * alpha),
			stance = last.stance,
			speed = if span > 1e-4 then Vector3.new(move.X, 0, move.Z).Magnitude / span else 0,
		}
	end
	return result
end

return Interp
