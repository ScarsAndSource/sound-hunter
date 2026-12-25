import { parse } from "../../tools/luau/index.mjs";
import { checkAst, createWorld } from "../../tools/roblox/index.mjs";
import { lua, equal, raises, near } from "./harness.mjs";

export default {
	"unknown members are errors": () => {
		raises(`Instance.new("Part").Colour = Color3.new()`, "did you mean Color");
		raises(`return Instance.new("Prat")`, "Unable to create an Instance");
		raises(`return Instance.new("Path2D").Transparency`, "not a valid member");
		raises(`game:GetService("RunServce")`, "not a valid Service name");
		raises(`game:GetService("Lighting").Technology = Enum.Technology.Future`, "lacking capability");
	},
	"wrong types and read-only members are errors": () => {
		raises(`Instance.new("Part").Size = 3`, "Vector3 expected, got number");
		raises(`Instance.new("Frame").Size = nil`, "UDim2 expected, got nil");
		raises(`Instance.new("Part").Mass = 3`, "read only");
		raises(`Instance.new("Beam").Attachment0 = Instance.new("Part")`, "Attachment expected, got Part");
		raises(`Instance.new("Part").Material = Enum.EasingStyle.Quad`, "Enum.Material expected");
	},
	"tree: clone, destroy, events, tags": () => {
		equal(lua(`
			local seen = {}
			local folder = Instance.new("Folder") folder.Parent = workspace
			folder.DescendantAdded:Connect(function(d) table.insert(seen, "+" .. d.Name) end)
			folder.ChildRemoved:Connect(function(d) table.insert(seen, "-" .. d.Name) end)
			local model = Instance.new("Model") local part = Instance.new("Part") part.Parent = model model.PrimaryPart = part part:AddTag("x")
			model.Parent = folder
			local copy = model:Clone()
			table.insert(seen, tostring(copy.PrimaryPart == copy.Part and copy.PrimaryPart ~= part))
			table.insert(seen, tostring(#game:GetService("CollectionService"):GetTagged("x")))
			model:Destroy()
			table.insert(seen, tostring(pcall(function() model.Parent = folder end)))
			return table.concat(seen, " ")`), ["+Model +Part true 1 -Model false"]);
		raises(`local a, b = Instance.new("Folder"), Instance.new("Folder") b.Parent = a a.Parent = b`, "circular");
	},
	"WaitForChild wakes, and times out": () => {
		equal(lua(`task.delay(0.5, function() local f = Instance.new("Folder") f.Name = "Late" f.Parent = workspace end)
			return workspace:WaitForChild("Late").Name, workspace:WaitForChild("Never", 0.2) == nil`), ["Late", true]);
	},
	"scheduler order and timing": () => {
		const [order, waited, cancelled] = lua(`
			local out = {}
			task.defer(function() table.insert(out, "defer") end)
			task.spawn(function() table.insert(out, "spawn") end)
			table.insert(out, "body")
			local t = task.delay(0.1, function() out.bad = true end)
			task.cancel(t)
			local start = os.clock()
			task.wait(1)
			return table.concat(out, " "), os.clock() - start, out.bad == nil`);
		equal([order, cancelled], ["spawn body defer", true]);
		near(waited, 1, 0.02);
	},
	"signals: once, wait, disconnect": () => {
		equal(lua(`local e = Instance.new("BindableEvent") local n = 0
			e.Event:Once(function() n += 1 end) local c = e.Event:Connect(function() n += 10 end)
			e:Fire() e:Fire() c:Disconnect() e:Fire()
			task.delay(0.1, function() e:Fire("hello") end)
			return n, e.Event:Wait()`), [21, "hello"]);
	},
	"tweens animate and complete": () => {
		const [mid, finish, state] = lua(`local f = Instance.new("Frame") local T = game:GetService("TweenService")
			local tween = T:Create(f, TweenInfo.new(1, Enum.EasingStyle.Linear), { BackgroundTransparency = 1 }) tween:Play()
			task.wait(0.5) local mid = f.BackgroundTransparency
			return mid, (tween.Completed:Wait() and f.BackgroundTransparency), tween.PlaybackState.Name`);
		near(mid, 0.5, 0.04); equal([finish, state], [1, "Completed"]);
		raises(`game:GetService("TweenService"):Create(Instance.new("Frame"), TweenInfo.new(1), { Colour = 1 })`, "no property named 'Colour'");
	},
	"joints carry their parts": () => {
		equal(lua(`local a, b = Instance.new("Part"), Instance.new("Part") local m = Instance.new("Motor6D")
			m.Part0 = a m.Part1 = b m.C0 = CFrame.new(0, 2, 0) m.Parent = a
			a.CFrame = CFrame.new(10, 0, 0) return b.Position.X, b.Position.Y`), [10, 2]);
	},
	"static checks find the same mistakes": () => {
		const found = checkAst(parse(`Kit.New("Frame", { Sise = 1, Size = Vector2.new() }) local p = Instance.new("Part") p.Colour = 1 return Enum.Foo`, "t"), "t").map((m) => m.rule);
		equal(found, ["unknown-property", "wrong-type", "unknown-property", "unknown-enum"]);
	},
	"data stores: failures reach pcall, paging, update": () => {
		const world = createWorld({ start: false });
		world.startServer({ run: false });
		world.data.failNext = 1;
		equal(lua(`local D = game:GetService("DataStoreService") local s = D:GetDataStore("a")
			local ok = pcall(function() s:SetAsync("k", { list = { 1, 2 } }) end)
			local ok2 = pcall(function() s:SetAsync("k", { list = { 1, 2 } }) end)
			local v = s:UpdateAsync("k", function(old) old.n = 5 return old end)
			local bad = pcall(function() s:SetAsync("k", { Vector3.zero }) end)
			local o = D:GetOrderedDataStore("b") for i = 1, 7 do o:SetAsync("u" .. i, i) end
			local pages = o:GetSortedAsync(false, 3) local first = pages:GetCurrentPage()[1].key pages:AdvanceToNextPageAsync()
			return ok, ok2, v.n, #s:GetAsync("k").list, bad, first, pages:GetCurrentPage()[1].value`, { world, machine: world.server }), [false, true, 5, 2, false, "u7", 4]);
	},
};
