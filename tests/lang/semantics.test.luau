-- The language itself: every rule here is one the game code leans on.
local tests = {}

tests["multiple results are adjusted by position"] = function()
	local function three()
		return 1, 2, 3
	end
	local function none() end
	local a, b, c, d = three()
	expectEq({ a, b, c, d }, { 1, 2, 3 })
	expectEq({ three(), three() }, { 1, 1, 2, 3 })
	expectEq({ (three()) }, { 1 })
	expectEq(select("#", none()), 0)
	expectEq(select("#", (none())), 1)
	expectEq(select("#", nil, nil), 2)
	expectEq(select(-1, 1, 2, 3), 3)
	local x, y = none()
	expect(x == nil and y == nil)
	local p, q = 1
	expect(p == 1 and q == nil)
	local first, second = three(), 10
	expect(first == 1 and second == 10)
end

tests["varargs keep nils"] = function()
	local function count(...)
		local a, b = ...
		return select("#", ...), a, b, ...
	end
	expectEq({ count(1, 2) }, { 2, 1, 2, 1, 2 })
	expectEq((count(nil, nil, nil)), 3)
	expectEq(table.pack(nil, 2, nil).n, 3)
end

tests["assignment evaluates everything first"] = function()
	local a, b = 1, 2
	a, b = b, a
	expect(a == 2 and b == 1)
	local t = { 1, 2 }
	local i = 1
	i, t[i] = i + 1, 20
	expectEq({ i, t[1], t[2] }, { 2, 20, 2 })
	t[1], t[2] = t[2], t[1]
	expectEq(t, { 2, 20 })
end

tests["compound assignment evaluates its target once"] = function()
	local calls = 0
	local t = { n = 1 }
	local function get()
		calls += 1
		return t
	end
	get().n += 5
	get().n *= 2
	get().n -= 2
	get().n //= 3
	get().n ^= 2
	get().n %= 5
	expectEq(t.n, 4 ^ 0 * (((((1 + 5) * 2 - 2) // 3) ^ 2) % 5))
	expectEq(calls, 6)
	local s = "a"
	s ..= "b"
	s ..= 1
	expectEq(s, "ab1")
end

tests["closures share variables, loops make fresh ones"] = function()
	local fns = {}
	for i = 1, 3 do
		fns[i] = function()
			i += 1
			return i
		end
	end
	expectEq({ fns[1](), fns[1](), fns[2](), fns[3]() }, { 2, 3, 3, 4 })
	local n = 0
	local function up()
		n += 1
	end
	local function read()
		return n
	end
	up()
	up()
	expectEq(read(), 2)
	local late
	local function call()
		return late()
	end
	late = function()
		return "late"
	end
	expectEq(call(), "late")
	local k = 0
	local kept = {}
	while k < 2 do
		k += 1
		local own = k
		table.insert(kept, function()
			own += 10
			return own
		end)
	end
	expectEq({ kept[1](), kept[1](), kept[2]() }, { 11, 21, 12 })
end

tests["parameters can be captured and changed"] = function()
	local function make(a, ...)
		local rest = { ... }
		local function bump()
			a += #rest
			return a
		end
		bump()
		return bump, a
	end
	local bump, a = make(1, "x", "y")
	expectEq({ a, bump() }, { 3, 5 })
end

tests["recursion through local functions"] = function()
	local function fib(n)
		return if n < 2 then n else fib(n - 1) + fib(n - 2)
	end
	expectEq(fib(15), 610)
	local isOdd
	local function isEven(n)
		if n == 0 then
			return true
		end
		return isOdd(n - 1)
	end
	function isOdd(n)
		if n == 0 then
			return false
		end
		return isEven(n - 1)
	end
	expect(isEven(10) and isOdd(7))
end

tests["numeric for"] = function()
	local seen = {}
	for i = 3, 1, -1 do
		table.insert(seen, i)
	end
	for i = 1, 2, 0.5 do
		table.insert(seen, i)
	end
	for _ = 1, 0 do
		table.insert(seen, "never")
	end
	local step = -2
	for i = 5, 1, step do
		i = i * 10
		table.insert(seen, i)
	end
	expectEq(seen, { 3, 2, 1, 1, 1.5, 2, 50, 30, 10 })
	expectError(function()
		for _ = 1, nil :: any do
		end
	end, "invalid 'for' limit (number expected, got nil)")
end

tests["continue and break"] = function()
	local out = {}
	for i = 1, 10 do
		if i % 2 == 0 then
			continue
		end
		if i > 7 then
			break
		end
		table.insert(out, i)
	end
	local n = 0
	while true do
		n += 1
		if n < 3 then
			continue
		end
		break
	end
	local r = 0
	repeat
		r += 1
		local done = r >= 4
		if r == 2 then
			continue
		end
		local check = function()
			return done
		end
		check()
	until done
	expectEq(out, { 1, 3, 5, 7 })
	expectEq({ n, r }, { 3, 4 })
end

tests["repeat sees the body's locals"] = function()
	local n = 0
	repeat
		local stop = n == 3
		n += 1
	until stop
	expectEq(n, 4)
end

tests["truthiness and short circuits"] = function()
	expect(0 and "")
	expectEq(nil and 1, nil)
	expectEq(false or "x", "x")
	expectEq(nil == false, false)
	local hits = 0
	local function hit(v)
		hits += 1
		return v
	end
	local _ = hit(false) and hit(true)
	_ = hit(1) or hit(2)
	expectEq(hits, 2)
	expectEq(not nil, true)
	expectEq((false and 1) == false, true)
	expectEq(1 < 2 and "yes" or "no", "yes")
	local v = if nil then 1 elseif 0 then 2 else 3
	expectEq(v, 2)
end

tests["operator precedence"] = function()
	expectEq(-2 ^ 2, -4)
	expectEq(2 ^ 3 ^ 2, 512)
	expectEq(2 ^ -1, 0.5)
	expectEq("a" .. "b" == "ab", true)
	expectEq(1 .. 2, "12")
	expectEq(2 + 3 * 4 // 5, 4)
	expectEq(-3 % 5, 2)
	expectEq(-7 // 2, -4)
	expectEq(5.5 % -2, -0.5)
	expectEq(- -2, 2)
	expectEq(1 - -1, 2)
end

tests["numbers print like the engine"] = function()
	for _, case in
		{
			{ 1, "1" },
			{ -0.5, "-0.5" },
			{ 0.1, "0.1" },
			{ 1 / 3, "0.3333333333333333" },
			{ 1e15, "1000000000000000" },
			{ 1e21, "1e+21" },
			{ 1e-7, "1e-07" },
			{ 123456789012, "123456789012" },
			{ 1e100, "1e+100" },
			{ math.huge, "inf" },
			{ -math.huge, "-inf" },
			{ 2 ^ 53, "9007199254740992" },
			{ -0.0, "-0" },
			{ 100, "100" },
		}
	do
		expectEq(tostring(case[1]), case[2])
	end
	expectEq(tostring(0 / 0), "nan")
end

tests["string and number coercion"] = function()
	expectEq("10" + 5, 15)
	expectEq("0x10" * 1, 16)
	expectEq(10 .. "", "10")
	expectEq("1" == 1, false)
	expectEq(tonumber("  12  "), 12)
	expectEq(tonumber("12a"), nil)
	expectEq(tonumber("ff", 16), 255)
	expectEq(tonumber("0b101"), 5)
	expectEq(tonumber("1e3"), 1000)
	expectEq(tonumber(""), nil)
	expectError(function()
		return "abc" + 1
	end, "attempt to perform arithmetic (add) on string and number")
end

tests["literals"] = function()
	expectEq(0xFF, 255)
	expectEq(0b1010, 10)
	expectEq(1_000_000, 1000000)
	expectEq(.5, 0.5)
	expectEq("\65\066\x43\u{44}\z
		E", "ABCDE")
	expectEq('\'"\\', "'\"\\")
	expectEq([[
line]], "line")
	expectEq([==[a]]b]==], "a]]b")
	expectEq(#"\0\0", 2)
	expectEq("\u{2588}", "\xE2\x96\x88")
	--[[ a
	comment ]]
	local x = 1 --[==[ inline ]==] + 1
	expectEq(x, 2)
end

tests["interpolated strings"] = function()
	local t = { n = 3, name = "x" }
	expectEq(`{t.name}={t.n}`, "x=3")
	expectEq(`{1 + 1}{"in" .. `ner {t.n}`}`, "2inner 3")
	expectEq(`\{{nil}\}`, "{nil}")
	expectEq(`a{({ 5 })[1]}`, "a5")
	expectEq(`none`, "none")
end

tests["tables: length and holes"] = function()
	local t = { 1, 2, 3 }
	expectEq(#t, 3)
	t[#t + 1] = 4
	t[#t] = nil
	expectEq(#t, 3)
	t[2] = nil
	expectEq(#t, 3)
	t[3] = nil
	expectEq(#t, 1)
	expectEq(#{ nil, 2 }, 2)
	expectEq(#{ nil, nil }, 0)
	expectEq(#{ n = 1 }, 0)
	local backwards = {}
	for i = 5, 1, -1 do
		backwards[i] = i
	end
	expectEq(#backwards, 5)
	local sparse = { [1] = "a", [2] = "b", [4] = "d" }
	expectEq(#sparse, 2)
	sparse[3] = "c"
	expectEq(#sparse, 4)
end

tests["tables: keys"] = function()
	local key = {}
	local t = { [key] = 1, [1.5] = 2, [true] = 3, [-1] = 4, [0] = 5, ["1"] = "string", "number" }
	expectEq({ t[key], t[1.5], t[true], t[-1], t[0] }, { 1, 2, 3, 4, 5 })
	expect(t["1"] == "string" and t[1] == "number")
	expectEq(t[2 / 2], "number")
	local count = 0
	for _ in t do
		count += 1
	end
	expectEq(count, 7)
	expectError(function()
		t[nil :: any] = 1
	end, "table index is nil")
	expectError(function()
		t[0 / 0] = 1
	end, "table index is NaN")
	expectEq(t[nil :: any], nil)
	local odd = { constructor = 1, __proto__ = 2, toString = 3, ["a b"] = 4, class = 5 }
	expectEq(odd.constructor + odd.__proto__ + odd.toString + odd["a b"] + odd.class, 15)
	expectEq(({} :: any).constructor, nil)
	expectEq(({} :: any).hasOwnProperty, nil)
end

tests["iteration survives removing entries"] = function()
	local t = {}
	for i = 1, 50 do
		t["k" .. i] = i
		t[i] = i
	end
	local seen = 0
	for k in t do
		t[k] = nil
		seen += 1
	end
	expectEq(seen, 100)
	expectEq(next(t), nil)
end

tests["iteration order of the list part"] = function()
	local t = { "a", "b", "c", x = 1 }
	local keys = {}
	for k in pairs(t) do
		table.insert(keys, k)
	end
	expectEq(keys, { 1, 2, 3, "x" })
	local list = {}
	for i, v in ipairs({ 1, 2, nil, 4 }) do
		list[i] = v
	end
	expectEq(list, { 1, 2 })
	local k, v = next({ z = 9 })
	expectEq({ k, v }, { "z", 9 })
	local walked = {}
	local at = nil
	repeat
		at = next(t, at)
		table.insert(walked, at)
	until at == nil
	expectEq(#walked, 4)
	local viaNext = 0
	for _ in next, t do
		viaNext += 1
	end
	expectEq(viaNext, 4)
end

tests["custom iterators"] = function()
	local function range(n)
		return function(limit, i)
			if i < limit then
				return i + 1, i * 2, "third"
			end
			return nil
		end, n, 0
	end
	local out = {}
	for i, double, third in range(3) do
		table.insert(out, `{i}:{double}:{third}`)
	end
	expectEq(out, { "1:0:third", "2:2:third", "3:4:third" })
	local wrapped = {}
	for v in
		coroutine.wrap(function()
			coroutine.yield(1)
			coroutine.yield(2)
		end)
	do
		table.insert(wrapped, v)
	end
	expectEq(wrapped, { 1, 2 })
	local bag = setmetatable({}, {
		__iter = function()
			return next, { a = 1 }
		end,
	})
	for k, v in bag do
		expectEq({ k, v }, { "a", 1 })
	end
	expectError(function()
		for _ in nil :: any do
		end
	end, "attempt to iterate over a nil value")
end

tests["frozen tables"] = function()
	local t = table.freeze({ a = 1, 2 })
	expect(table.isfrozen(t))
	for _, change in
		{
			function()
				t.a = 2
			end,
			function()
				t.b = 2
			end,
			function()
				t[1] = 3
			end,
			function()
				t.a += 1
			end,
			function()
				table.insert(t, 1)
			end,
		} :: { any }
	do
		expectError(change, "attempt to modify a readonly table")
	end
	expectEq(t.a, 1)
	local copy = table.clone(t)
	copy.a = 5
	expectEq(copy.a, 5)
end

tests["method calls and string methods"] = function()
	local obj = { n = 2 }
	function obj:times(k)
		return self.n * k
	end
	expectEq(obj:times(4), 8)
	expectEq(("x"):rep(3), "xxx")
	expectEq(("%d-%s"):format(1, "a"), "1-a")
	expectEq(#("abc"):upper(), 3)
	local function id(t)
		return t
	end
	expectEq(id({ 1 })[1], 1)
	expectEq(id("s"), "s")
end

tests["types are erased"] = function()
	type Pair<T> = { first: T, second: T? }
	export type Handler = (number, ...string) -> (boolean, string?)
	local pair: Pair<number> = { first = 1 }
	local function generic<T>(value: T, ...: any): (T, ...any)
		return value, ...
	end
	expectEq({ generic(pair.first :: any, 2) }, { 1, 2 })
	local type = type
	expectEq(type(pair), "table")
	local continue = 5
	continue += 1
	expectEq(continue, 6)
end

return tests
