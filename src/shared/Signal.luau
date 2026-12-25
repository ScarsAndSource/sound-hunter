--!nonstrict
-- Minimal signal. Handlers run in their own thread, so one failing listener cannot stop the rest.
local Signal = {}
Signal.__index = Signal

export type Connection = { Disconnect: (Connection) -> (), Connected: boolean }

function Signal.new()
	return setmetatable({ _handlers = {} }, Signal)
end

function Signal:Connect(fn)
	local connection = { Connected = true }
	local handlers = self._handlers
	handlers[connection] = fn
	function connection:Disconnect()
		self.Connected = false
		handlers[self] = nil
	end
	return connection
end

function Signal:Once(fn)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal:Fire(...)
	-- Copied first: handlers may connect or disconnect while the signal is firing.
	local list = {}
	for connection, fn in self._handlers do
		table.insert(list, { connection, fn })
	end
	for _, entry in list do
		if entry[1].Connected then
			task.spawn(entry[2], ...)
		end
	end
end

function Signal:Destroy()
	table.clear(self._handlers)
end

return Signal
