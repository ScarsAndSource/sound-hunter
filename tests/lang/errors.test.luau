-- Error messages, metatables and coroutines.
local tests = {}

local function message(fn, ...)
	local ok, text = pcall(fn, ...)
	expect(not ok, "the call should have failed")
	return text
end
-- Drops "file:line: " so tests do not depend on where they sit.
local function reason(fn, ...)
	return (string.gsub(message(fn, ...), "^[^:]+:%d+: ", ""))
end

tests["messages for wrong operations"] = function()
	local none: any = nil
	local t: any = {}
	for _, case in
		{
			{
				function()
					return none.x
				end,
				"attempt to index nil with 'x'",
			},
			{
				function()
					t.a.b = 1
				end,
				"attempt to index nil with 'b'",
			},
			{
				function()
					none()
				end,
				"attempt to call a nil value",
			},
			{
				function()
					t:go()
				end,
				"attempt to call missing method 'go' of table",
			},
			{
				function()
					return 1 + none
				end,
				"attempt to perform arithmetic (add) on number and nil",
			},
			{
				function()
					return -t
				end,
				"attempt to perform arithmetic (unm) on table",
			},
			{
				function()
					return t .. "x"
				end,
				"attempt to concatenate table with string",
			},
			{
				function()
					return none < 1
				end,
				"attempt to compare nil < number",
			},
			{
				function()
					return 1 >= "2"
				end,
				"attempt to compare string <= number",
			},
			{
				function()
					return #none
				end,
				"attempt to get length of a nil value",
			},
			{
				function()
					return math.floor(none)
				end,
				"invalid argument #1 to 'floor' (number expected, got nil)",
			},
			{
				function()
					return ("x"):bad()
				end,
				"attempt to index string with 'bad'",
			},
		} :: { any }
	do
		expectEq(reason(case[1]), case[2])
	end
end

tests["errors carry the line that failed"] = function()
	local line = debug.info(1, "l") + 2
	local text = message(function()
		local x = nil :: any; x.y = 1
	end)
	expectEq(string.match(text, ":(%d+):"), tostring(line))
	local at = debug.info(1, "l") + 6
	text = message(function()
		local t = { a = {} } :: any
		return t
			.a
			.b
			.c
	end)
	expectEq(string.match(text, ":(%d+):"), tostring(at))
end

tests["error levels and values"] = function()
	expectEq(message(error, "plain", 0), "plain")
	local thrown = { code = 5 }
	expectEq(message(error, thrown), thrown)
	expectEq(message(error), nil)
	local function check()
		error("bad", 2)
	end
	local line = debug.info(1, "l") + 2
	local text = message(function()
		check()
	end)
	expectEq(string.match(text, ":(%d+): bad$"), tostring(line))
	expectEq(message(assert, false), "assertion failed!")
	expectEq(message(assert, nil, "why"), "why")
	expectEq({ assert(1, 2, 3) }, { 1, 2, 3 })
end

tests["pcall and xpcall"] = function()
	expectEq({ pcall(function(a, b)
		return a + b, "x"
	end, 1, 2) }, { true, 3, "x" })
	local ok, trace = xpcall(function()
		error("deep")
	end, debug.traceback)
	expect(not ok)
	expect(string.find(trace, "deep"), "the traceback keeps the message")
	expect(string.find(trace, "errors.test"), "the traceback names the file")
	expectEq({ xpcall(function(v)
		return v
	end, print, 7) }, { true, 7 })
	expectEq({ xpcall(function()
		error("x", 0)
	end, function(e)
		return e .. "!", 2
	end) }, { false, "x!", 2 })
	local depth = 0
	local function forever()
		depth += 1
		return forever() + 1
	end
	expect(string.find(message(forever), "stack overflow"))
end

tests["index metamethods"] = function()
	local log = {}
	local base = { inherited = 1 }
	local proxy = setmetatable({}, {
		__index = function(_, k)
			table.insert(log, k)
			return base[k]
		end,
		__newindex = function(t, k, v)
			rawset(t, k, v * 2)
		end,
	})
	expectEq(proxy.inherited, 1)
	proxy.x = 5
	expectEq(proxy.x, 10)
	proxy.x = 7
	expectEq(proxy.x, 7)
	expectEq(log, { "inherited" })
	expectEq(rawget(proxy, "inherited"), nil)
	local target = {}
	local forward = setmetatable({}, { __newindex = target })
	forward.a = 1
	expectEq({ rawget(forward, "a"), target.a }, { [2] = 1 })
end

tests["inheritance chains"] = function()
	local Animal = {}
	Animal.__index = Animal
	function Animal.new(name)
		return setmetatable({ name = name }, Animal)
	end
	function Animal:speak()
		return self.name .. " " .. self:sound()
	end
	local Dog = setmetatable({}, { __index = Animal })
	Dog.__index = Dog
	function Dog.new(name)
		return setmetatable(Animal.new(name) :: any, Dog)
	end
	function Dog:sound()
		return "woof"
	end
	expectEq(Dog.new("Rex"):speak(), "Rex woof")
	Dog.sound = function()
		return "bark"
	end
	expectEq(Dog.new("Rex"):speak(), "Rex bark")
end

tests["operator metamethods"] = function()
	local meta = {}
	local function box(v)
		return setmetatable({ v = v }, meta)
	end
	local function raw(x)
		return if type(x) == "table" then x.v else x
	end
	meta.__add = function(a, b)
		return box(raw(a) + raw(b))
	end
	meta.__sub = function(a, b)
		return box(raw(a) - raw(b))
	end
	meta.__unm = function(a)
		return box(-a.v)
	end
	meta.__idiv = function(a, b)
		return raw(a) // raw(b)
	end
	meta.__concat = function(a, b)
		return raw(a) .. "&" .. raw(b)
	end
	meta.__eq = function(a, b)
		return a.v == b.v
	end
	meta.__lt = function(a, b)
		return a.v < b.v
	end
	meta.__le = function(a, b)
		return a.v <= b.v
	end
	meta.__len = function()
		return 42
	end
	meta.__call = function(self, a, b)
		return self.v, a, b
	end
	meta.__tostring = function(self)
		return "box " .. self.v
	end
	expectEq((box(1) + 2).v, 3)
	expectEq((5 - box(2)).v, 3)
	expectEq((-box(2)).v, -2)
	expectEq(box(7) // 2, 3)
	expectEq(box(1) .. "x", "1&x")
	expectEq("x" .. box(1), "x&1")
	expect(box(1) == box(1) and box(1) ~= box(2))
	expect(not rawequal(box(1), box(1)))
	expect(box(1) < box(2) and box(2) >= box(2) and not (box(3) <= box(2)))
	expectEq(#box(1), 42)
	expectEq({ box(1)(2, 3) }, { 1, 2, 3 })
	expectEq(tostring(box(9)), "box 9")
	expectEq(`{box(9)}`, "box 9")
end

tests["protected metatables"] = function()
	local t = setmetatable({}, { __metatable = "locked" })
	expectEq(getmetatable(t), "locked")
	expectError(function()
		setmetatable(t, nil)
	end, "cannot change a protected metatable")
	expectEq(getmetatable({}), nil)
end

tests["coroutines pass values both ways"] = function()
	local co = coroutine.create(function(a, b)
		local c = coroutine.yield(a + b)
		local d, e = coroutine.yield(c * 2)
		return d + e, "end"
	end)
	expectEq({ coroutine.resume(co, 1, 2) }, { true, 3 })
	expectEq(coroutine.status(co), "suspended")
	expectEq({ coroutine.resume(co, 10) }, { true, 20 })
	expectEq({ coroutine.resume(co, 3, 4) }, { true, 7, "end" })
	expectEq(coroutine.status(co), "dead")
	expectEq({ coroutine.resume(co) }, { false, "cannot resume dead coroutine" })
end

tests["yields inside pcall, loops, methods and arguments"] = function()
	local obj = {}
	function obj:ask(q)
		return coroutine.yield(q)
	end
	local function twice(f)
		return f() + f()
	end
	local co = coroutine.wrap(function()
		local ok, err = pcall(function()
			local v = obj:ask("first")
			error("got " .. v, 0)
		end)
		coroutine.yield(ok, err)
		local sum = 0
		for i = 1, 2 do
			sum += obj:ask(i) * (obj:ask("x") + 1)
		end
		local t = { obj:ask("t1"), k = obj:ask("t2"), obj:ask("t3") }
		local both = twice(function()
			return obj:ask("n")
		end)
		return sum, t[1], t.k, t[2], both, obj:ask("a") or obj:ask("b")
	end)
	expectEq(co(), "first")
	expectEq({ co("v") }, { false, "got v" })
	expectEq(co(), 1)
	expectEq(co(2), "x")
	expectEq(co(3), 2)
	expectEq(co(4), "x")
	expectEq(co(5), "t1")
	expectEq(co("A"), "t2")
	expectEq(co("B"), "t3")
	expectEq(co("C"), "n")
	expectEq(co(1), "n")
	expectEq(co(2), "a")
	expectEq(co(false), "b")
	expectEq({ co("last") }, { 2 * 4 + 4 * 6, "A", "B", "C", 3, "last" })
end

tests["yields inside iterators"] = function()
	local co = coroutine.wrap(function()
		local total = 0
		for v in
			function()
				return coroutine.yield("next")
			end
		do
			total += v
		end
		return total
	end)
	expectEq(co(), "next")
	expectEq(co(5), "next")
	expectEq(co(6), "next")
	expectEq(co(nil), 11)
end

tests["coroutine helpers"] = function()
	local inner
	inner = coroutine.create(function()
		expectEq(coroutine.running(), inner)
		expect(coroutine.isyieldable())
		expectEq(coroutine.status(inner), "running")
		coroutine.yield()
	end)
	expectEq({ coroutine.resume(inner) }, { true })
	expectEq(coroutine.close(inner), true)
	expectEq(coroutine.status(inner), "dead")
	local bad = coroutine.wrap(function()
		error({ code = 1 })
	end)
	expectEq(message(bad).code, 1)
	expectError(function()
		coroutine.wrap(function()
			table.sort({ 2, 1 }, function()
				coroutine.yield()
				return false
			end)
		end)()
	end, "attempt to yield across metamethod/C-call boundary")
end

tests["debug.info and traceback"] = function()
	local function named() end
	expectEq(debug.info(named, "n"), "named")
	expect(string.find(debug.info(1, "s"), "errors.test"))
	local arity, vararg = debug.info(function(_a, _b, ...) end, "a")
	expectEq({ arity, vararg }, { 2, true })
	expect(string.find(debug.traceback("hello"), "^hello\n"))
end

return tests
