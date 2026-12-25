local tests = {}

tests["string basics"] = function()
	expectEq(string.sub("hello", 2, -2), "ell")
	expectEq(string.sub("hello", -3), "llo")
	expectEq(string.sub("hello", 0), "hello")
	expectEq(string.sub("hello", 4, 2), "")
	expectEq(string.rep("ab", 3, "-"), "ab-ab-ab")
	expectEq(string.reverse("abc"), "cba")
	expectEq({ string.byte("AB", 1, 2) }, { 65, 66 })
	expectEq(select("#", string.byte("", 1)), 0)
	expectEq(string.char(72, 105), "Hi")
	expectEq(string.split("a,b,,c", ","), { "a", "b", "", "c" })
	expectEq(string.split("abc", ""), { "a", "b", "c" })
	expectEq(string.lower("ÀB"), "Àb")
	expectEq(string.len("a·b"), 4)
	expectEq(string.sub("a·b", 2, 3), "·")
	expectEq(string.char(0xC2, 0xB7), "·")
end

tests["string.format"] = function()
	for _, case in
		{
			{ "%d", 3.0, "3" },
			{ "%5d|", 42, "   42|" },
			{ "%-5d|", 42, "42   |" },
			{ "%05d", -42, "-0042" },
			{ "%+d", 5, "+5" },
			{ "%.2f", 1.005, "1.00" },
			{ "%.0f", 0.5, "0" },
			{ "%.0f", 1.5, "2" },
			{ "%.1f", 0.25, "0.2" },
			{ "%6.2f|", 3.14159, "  3.14|" },
			{ "%g", 0.1, "0.1" },
			{ "%g", 1e20, "1e+20" },
			{ "%g", 100000, "100000" },
			{ "%.3g", 1234.5, "1.23e+03" },
			{ "%e", 12345.678, "1.234568e+04" },
			{ "%x", 255, "ff" },
			{ "%02X", 10, "0A" },
			{ "%s", "x", "x" },
			{ "%5s|", "ab", "   ab|" },
			{ "%.2s", "abc", "ab" },
			{ "%q", 'a"b\n', '"a\\"b\\\n"' },
			{ "%c", 65, "A" },
			{ "%%", 0, "%" },
			{ "%*", true, "true" },
			{ "%s", nil, "nil" },
			{ "%d", "7", "7" },
		} :: { any }
	do
		expectEq(string.format(case[1], case[2]), case[3] or "nil", case[1])
	end
	expectEq(string.format("%s", nil), "nil")
	expectError(function()
		return string.format("%d", "x")
	end, "number expected, got string")
	expectError(function()
		return string.format("%d")
	end, "missing argument #2 to 'format'")
end

tests["patterns: find and match"] = function()
	expectEq({ string.find("hello world", "o w") }, { 5, 7 })
	expectEq({ string.find("a.b", ".", 1, true) }, { 2, 2 })
	expectEq({ string.find("key=val", "(%w+)=(%w+)") }, { 1, 7, "key", "val" })
	expectEq(string.find("abc", "x"), nil)
	expectEq({ string.find("abc", "") }, { 1, 0 })
	expectEq(string.match("  trim  ", "^%s*(.-)%s*$"), "trim")
	expectEq(string.match("2024-01-02", "(%d+)-(%d+)-(%d+)"), "2024")
	expectEq({ string.match("abc", "()b()") }, { 2, 3 })
	expectEq(string.match("f(a(b)c)d", "%b()"), "(a(b)c)")
	expectEq(string.match("THE (quick) fox", "%f[%a]%a+%f[%A]"), "THE")
	expectEq(string.match("aaa", "a-b"), nil)
	expectEq(string.match("x=1", "[^=]+$"), "1")
	expectEq(string.match("a-b", "[a%-]+"), "a-")
	expectEq(string.match("abab", "(ab)%1"), "ab")
	expectEq(string.match("0x1F", "^0[xX](%x+)$"), "1F")
	expectEq(string.match("hello", "l+", -2), "l")
	expectEq(string.match("]", "[]]"), "]")
	expectError(function()
		return string.match("a", "[a")
	end, "malformed pattern (missing ']')")
end

tests["patterns: gsub and gmatch"] = function()
	expectEq({ string.gsub("hello", "l", "L") }, { "heLLo", 2 })
	expectEq({ string.gsub("hello", "l", "L", 1) }, { "heLlo", 1 })
	expectEq((string.gsub("a b", "(%w) (%w)", "%2 %1 %0 %%")), "b a a b %")
	expectEq((string.gsub("$name!", "%$(%w+)", { name = "Bo" })), "Bo!")
	expectEq((string.gsub("abc", "%w", function(c)
		return if c == "b" then nil else c:upper()
	end)), "AbC")
	expectEq((string.gsub("abc", "", "-")), "-a-b-c-")
	expectEq((string.gsub("aXb", "^a", "z")), "zXb")
	local words = {}
	for w in string.gmatch("one two  three", "%a+") do
		table.insert(words, w)
	end
	expectEq(words, { "one", "two", "three" })
	local pairsFound = {}
	for k, v in string.gmatch("a=1, b=2", "(%w+)=(%w+)") do
		pairsFound[k] = v
	end
	expectEq(pairsFound, { a = "1", b = "2" })
end

tests["string.pack"] = function()
	expectEq({ string.unpack("<i2 >I2 z s1 d", string.pack("<i2 >I2 z s1 d", -2, 258, "ab", "cd", 1.5)) }, { -2, 258, "ab", "cd", 1.5, 19 })
	expectEq(string.packsize("<i4 i8"), 12)
end

tests["table editing"] = function()
	local t = { 1, 2, 3 }
	table.insert(t, 4)
	table.insert(t, 1, 0)
	expectEq(t, { 0, 1, 2, 3, 4 })
	expectEq(table.remove(t), 4)
	expectEq(table.remove(t, 1), 0)
	expectEq(table.remove(t, 9), nil)
	expectEq(t, { 1, 2, 3 })
	expectEq(table.remove({}), nil)
	expectEq(select("#", table.remove({})), 0)
	expectEq(table.concat(t, "-"), "1-2-3")
	expectEq(table.concat(t, "-", 2, 3), "2-3")
	expectEq(table.concat({}), "")
	expectError(function()
		return table.concat({ 1, {}, 3 } :: any)
	end, "invalid value (table) at index 2 in table for 'concat'")
	expectError(function()
		(table.insert :: any)(t, 1, 2, 3)
	end, "wrong number of arguments to 'insert'")
end

tests["table helpers"] = function()
	expectEq(table.create(3, "x"), { "x", "x", "x" })
	expectEq(#table.create(5), 0)
	expectEq(table.find({ "a", "b", "a" }, "a", 2), 3)
	expectEq(table.find({ "a" }, "z"), nil)
	expectEq({ table.unpack({ 1, 2, 3 }, 2) }, { 2, 3 })
	expectEq(select("#", table.unpack({}, 1, 3)), 3)
	expectEq(table.move({ 1, 2, 3 }, 1, 3, 2), { 1, 1, 2, 3 })
	expectEq(table.move({ 1, 2 }, 1, 2, 1, {}), { 1, 2 })
	local t = { 1, x = 2, [true] = 3 }
	table.clear(t)
	expectEq(next(t), nil)
	t.y = 1
	expectEq(t, { y = 1 })
	expectEq(table.maxn({ [10] = 1, 5 }), 10)
	local source = { 1, 2, k = { 3 } }
	local copy = table.clone(source)
	copy[1] = 9
	expectEq({ source[1], copy[1], copy.k == source.k }, { 1, 9, true })
end

tests["table.sort"] = function()
	local t = { 3, 1, 2, 10, -5 }
	table.sort(t)
	expectEq(t, { -5, 1, 2, 3, 10 })
	table.sort(t, function(a, b)
		return a > b
	end)
	expectEq(t, { 10, 3, 2, 1, -5 })
	local words = { "b", "a", "C" }
	table.sort(words)
	expectEq(words, { "C", "a", "b" })
	local big = {}
	for i = 1, 500 do
		big[i] = { key = (i * 7919) % 101 }
	end
	table.sort(big, function(a, b)
		return a.key < b.key
	end)
	for i = 2, 500 do
		expect(big[i - 1].key <= big[i].key)
	end
	expectError(function()
		table.sort({ 1, 1 }, function()
			return true
		end)
	end, "invalid order function for sorting")
	expectError(function()
		table.sort({ 1, "a" } :: any)
	end, "attempt to compare")
end

tests["math"] = function()
	expectEq({ math.floor(-1.5), math.ceil(-1.5), math.round(2.5), math.round(-2.5), math.round(0.49999999999999994) }, { -2, -1, 3, -3, 0 })
	expectEq({ math.sign(-3), math.sign(0), math.sign(2) }, { -1, 0, 1 })
	expectEq(math.clamp(5, 0, 3), 3)
	expectError(function()
		return math.clamp(1, 3, 0)
	end, "max must be greater than or equal to min")
	expectEq({ math.modf(-3.25) }, { -3, -0.25 })
	expectEq({ math.frexp(8) }, { 0.5, 4 })
	expectEq(math.fmod(-7, 3), -1)
	expectEq({ math.min(3, 1, 2), math.max(3, 1, 2) }, { 1, 3 })
	expectNear(math.lerp(2, 4, 0.25), 2.5)
	expectNear(math.map(5, 0, 10, 0, 1), 0.5)
	expectNear(math.log(8, 2), 3)
	expectNear(math.deg(math.pi), 180)
	expectEq(math.abs(-0.5), 0.5)
	expectEq(math.noise(1, 2, 3), 0)
	local n = math.noise(0.5, 0.25, 0.75)
	expect(n ~= 0 and math.abs(n) <= 1)
	for _ = 1, 200 do
		local r = math.random(3, 5)
		expect(r >= 3 and r <= 5 and r % 1 == 0)
		local f = math.random()
		expect(f >= 0 and f < 1)
	end
	math.randomseed(5)
	local a = math.random(1000)
	math.randomseed(5)
	expectEq(math.random(1000), a)
end

tests["bit32"] = function()
	expectEq(bit32.band(0xFF, 0x0F), 15)
	expectEq(bit32.bor(1, 2, 4), 7)
	expectEq(bit32.bxor(5, 1), 4)
	expectEq(bit32.bnot(0), 4294967295)
	expectEq({ bit32.lshift(1, 31), bit32.rshift(0x80000000, 31), bit32.lshift(1, 32) }, { 2147483648, 1, 0 })
	expectEq(bit32.arshift(0x80000000, 4), 0xF8000000)
	expectEq({ bit32.extract(0xF0, 4, 4), bit32.replace(0, 5, 4, 4) }, { 15, 80 })
	expectEq({ bit32.lrotate(0x80000001, 1), bit32.rrotate(1, 1) }, { 3, 2147483648 })
	expectEq({ bit32.countlz(1), bit32.countrz(8), bit32.byteswap(0x01020304) }, { 31, 3, 0x04030201 })
	expect(bit32.btest(3, 2) and not bit32.btest(4, 3))
	expectEq(bit32.band(-1, 255), 255)
end

tests["buffer"] = function()
	local b = buffer.create(24)
	buffer.writeu8(b, 0, 300)
	buffer.writei16(b, 1, -5)
	buffer.writef32(b, 3, 0.5)
	buffer.writef64(b, 7, math.pi)
	buffer.writeu32(b, 15, 4000000000)
	expectEq({ buffer.readu8(b, 0), buffer.readi16(b, 1), buffer.readf32(b, 3), buffer.readf64(b, 7), buffer.readu32(b, 15) }, { 44, -5, 0.5, math.pi, 4000000000 })
	expectEq(buffer.len(b), 24)
	buffer.writestring(b, 19, "héy")
	expectEq(buffer.readstring(b, 19, 4), "héy")
	expectError(function()
		buffer.readu32(b, 22)
	end, "buffer access out of bounds")
	expectError(function()
		buffer.writeu8(b, -1, 0)
	end, "buffer access out of bounds")
	local c = buffer.fromstring("abc")
	buffer.fill(c, 1, 65, 1)
	expectEq(buffer.tostring(c), "aAc")
	buffer.copy(c, 0, buffer.fromstring("xyz"), 1, 2)
	expectEq(buffer.tostring(c), "yzc")
	expectEq(typeof(c), "buffer")
end

tests["utf8"] = function()
	local s = "a·█𝄞"
	expectEq(utf8.len(s), 4)
	expectEq(#s, 10)
	expectEq({ utf8.codepoint(s, 1, -1) }, { 97, 0xB7, 0x2588, 0x1D11E })
	expectEq(utf8.char(0x2588, 0x1D11E), "█𝄞")
	expectEq(utf8.offset(s, 3), 4)
	local at = {}
	for p, c in utf8.codes(s) do
		table.insert(at, p)
		table.insert(at, c)
	end
	expectEq(at, { 1, 97, 2, 0xB7, 4, 0x2588, 7, 0x1D11E })
	local glyphs = {}
	for glyph in string.gmatch(s, utf8.charpattern) do
		table.insert(glyphs, glyph)
	end
	expectEq(glyphs, { "a", "·", "█", "𝄞" })
	expectEq({ utf8.len("\xFF") }, { [2] = 1 })
end

tests["os.date"] = function()
	expectEq(os.date("!%Y-%m-%d %H:%M:%S", 86400), "1970-01-02 00:00:00")
	expectEq(os.date("!*t", 0).year, 1970)
	expectEq(os.time({ year = 1970, month = 1, day = 2, hour = 0 }), 86400)
	expectEq(os.difftime(5, 3), 2)
end

tests["type and typeof"] = function()
	expectEq({ type(nil), type(1), type("s"), type({}), type(print), type(coroutine.running()) }, { "nil", "number", "string", "table", "function", "thread" })
	expectEq(typeof(buffer.create(1)), "buffer")
	expect(string.match(tostring({}), "^table: 0x%x+$"))
	expect(string.match(tostring(print), "^function: "))
	expectEq(rawlen({ 1, 2 }), 2)
	expect(rawequal("a", "a"))
	expectEq(select("#", unpack({ 1, 2 })), 2)
end

return tests
