import { lua, equal, near } from "./harness.mjs";

const PART = `local function part(props) local p = Instance.new(props.class or "Part") p.Anchored = true props.class = nil for k, v in props do p[k] = v end p.Parent = workspace return p end `;
export default {
	"raycast: blocks, rotation, normals, distance": () => {
		const v = lua(PART + `part({ Name = "Wall", Size = Vector3.new(2, 10, 10), CFrame = CFrame.new(10, 0, 0) * CFrame.Angles(0, math.pi / 4, 0) })
			local r = workspace:Raycast(Vector3.new(0, 0, 0), Vector3.new(20, 0, 0)) return r.Instance.Name, r.Distance, r.Normal.X, r.Material.Name`);
		equal([v[0], v[3]], ["Wall", "Plastic"]); near(v[1], 10 - Math.SQRT2, 1e-3); near(Math.abs(v[2]), Math.SQRT1_2, 1e-3);
	},
	"raycast: filters, CanQuery, starting inside": () => {
		equal(lua(PART + `local a = part({ Name = "A", Size = Vector3.new(1, 4, 4), Position = Vector3.new(5, 0, 0) }) local b = part({ Name = "B", Size = Vector3.new(1, 4, 4), Position = Vector3.new(9, 0, 0) })
			local d, p = Vector3.new(20, 0, 0), RaycastParams.new()
			local function hit(o) local r = workspace:Raycast(o or Vector3.zero, d, p) return r and r.Instance.Name or "none" end
			local out = { hit() } p.FilterDescendantsInstances = { a } table.insert(out, hit()) p.FilterType = Enum.RaycastFilterType.Include table.insert(out, hit())
			p = RaycastParams.new() a.CanQuery = false table.insert(out, hit()) a.CanQuery = true table.insert(out, hit(Vector3.new(5, 0, 0))) a.Position = Vector3.new(50, 0, 0) table.insert(out, hit())
			b:Destroy() table.insert(out, hit()) return table.concat(out, " ")`), ["A B A B B B none"]);
	},
	"raycast: wedge slope, cylinder, ball": () => {
		const v = lua(PART + `part({ class = "WedgePart", Size = Vector3.new(4, 4, 4), Position = Vector3.new(0, 2, 0) })
			local r = workspace:Raycast(Vector3.new(0, 10, 1), Vector3.new(0, -20, 0))
			part({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(10, 4, 4), Position = Vector3.new(30, 0, 0) })
			local c = workspace:Raycast(Vector3.new(30, 10, 1), Vector3.new(0, -20, 0))
			part({ Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), Position = Vector3.new(60, 0, 0) })
			local b = workspace:Raycast(Vector3.new(60, 10, 1), Vector3.new(0, -20, 0))
			return r.Position.Y, r.Normal.Y, r.Normal.Z, c.Position.Y, b.Position.Y`);
		[3, Math.SQRT1_2, -Math.SQRT1_2, Math.sqrt(3), Math.sqrt(3)].forEach((e, i) => near(v[i], e, 1e-3));
	},
	"long rays across the grid agree with a brute-force answer": () => {
		equal(lua(PART + `local rng = Random.new(3) local parts = {}
			for i = 1, 200 do parts[i] = part({ Size = Vector3.new(rng:NextNumber(1, 12), rng:NextNumber(1, 12), rng:NextNumber(1, 12)), CFrame = CFrame.new(rng:NextNumber(-150, 150), rng:NextNumber(-10, 10), rng:NextNumber(-150, 150)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0) }) end
			local only = RaycastParams.new() only.FilterType = Enum.RaycastFilterType.Include local wrong = 0
			for _ = 1, 150 do local o, d = Vector3.new(rng:NextNumber(-150, 150), rng:NextNumber(-8, 8), rng:NextNumber(-150, 150)), rng:NextUnitVector() * 250
				local r = workspace:Raycast(o, d) local best = math.huge
				for _, p in parts do only.FilterDescendantsInstances = { p } local h = workspace:Raycast(o, d, only) if h then best = math.min(best, h.Distance) end end
				if math.abs((r and r.Distance or 1e9) - math.min(best, 1e9)) > 1e-3 then wrong += 1 end end
			return wrong`), [0]);
	},
	"overlap queries": () => {
		equal(lua(PART + `part({ Name = "A", Size = Vector3.new(4, 4, 4), CFrame = CFrame.new(5, 0, 0) * CFrame.Angles(0, math.pi / 4, 0) })
			return #workspace:GetPartBoundsInRadius(Vector3.zero, 2), #workspace:GetPartBoundsInRadius(Vector3.zero, 2.5), #workspace:GetPartBoundsInBox(CFrame.new(), Vector3.new(4, 4, 4)), #workspace:GetPartBoundsInBox(CFrame.new(), Vector3.new(6, 4, 4))`), [0, 1, 0, 1]);
	},
	"humanoid walks, slides along a wall and follows a ramp": () => {
		const v = lua(PART + `part({ Size = Vector3.new(200, 2, 200), Position = Vector3.new(0, -1, 0) })
			part({ Size = Vector3.new(2, 20, 200), Position = Vector3.new(12, 10, 0) })
			local m = Instance.new("Model") local root = part({ Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1), Position = Vector3.new(0, 3, 0) }) root.Anchored = false root.Parent = m
			local h = Instance.new("Humanoid") h.HipHeight = 2 h.WalkSpeed = 10 h.Parent = m m.Parent = workspace
			h:Move(Vector3.new(1, 0, 0)) task.wait(0.5) local x1 = root.Position.X
			h:Move(Vector3.new(1, 0, 1)) task.wait(3) return x1, root.Position.X, root.Position.Y, root.Position.Z, h:GetState().Name`);
		near(v[0], 5, 0.4); if (v[1] > 11) throw new Error(`walked through the wall: ${v[1]}`); near(v[2], 3, 0.05); near(v[3], 21, 1.5); equal(v[4], "Running");
	},
	"layout: scale, anchor, list, grid, padding, aspect, UIScale": () => {
		const v = lua(`local gui = Instance.new("ScreenGui") gui.IgnoreGuiInset = true gui.ScreenInsets = Enum.ScreenInsets.None gui.Parent = game.Players.LocalPlayer.PlayerGui
			local function new(c, parent, props) local i = Instance.new(c) for k, v in props do i[k] = v end i.Parent = parent return i end
			local a = new("Frame", gui, { Size = UDim2.new(0.5, 10, 0, 100), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5) })
			local list = new("Frame", a, { Size = UDim2.fromOffset(200, 100) }) new("UIListLayout", list, { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) new("UIPadding", list, { PaddingTop = UDim.new(0, 5) })
			local one = new("Frame", list, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 2 }) local two = new("Frame", list, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 1 })
			local sq = new("Frame", gui, { Size = UDim2.fromOffset(300, 100) }) new("UIAspectRatioConstraint", sq, {})
			local big = new("Frame", gui, { Size = UDim2.fromOffset(100, 50) }) new("UIScale", big, { Scale = 2 }) local inner = new("Frame", big, { Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(5, 0) })
			local grid = new("Frame", gui, { Size = UDim2.fromOffset(210, 300) }) new("UIGridLayout", grid, { CellSize = UDim2.fromOffset(100, 40), CellPadding = UDim2.fromOffset(5, 5) }) local cells = {} for i = 1, 3 do cells[i] = new("Frame", grid, {}) end
			return a.AbsoluteSize.X, a.AbsolutePosition.X, one.AbsolutePosition.Y - a.AbsolutePosition.Y, two.AbsolutePosition.Y - a.AbsolutePosition.Y, sq.AbsoluteSize.X, big.AbsoluteSize.X, inner.AbsoluteSize.X, inner.AbsolutePosition.X, cells[3].AbsolutePosition.Y`);
		equal(v, [650, 315, 39, 5, 100, 200, 20, 10, 45]);
	},
	"layout: automatic size, text bounds, scrolling": () => {
		const v = lua(`local gui = Instance.new("ScreenGui") gui.Parent = game.Players.LocalPlayer.PlayerGui
			local s = Instance.new("ScrollingFrame") s.Size = UDim2.fromOffset(100, 100) s.CanvasSize = UDim2.new() s.AutomaticCanvasSize = Enum.AutomaticSize.Y s.Parent = gui
			local l = Instance.new("UIListLayout") l.Parent = s for _ = 1, 5 do local f = Instance.new("Frame") f.Size = UDim2.new(1, 0, 0, 50) f.Parent = s end
			s.CanvasPosition = Vector2.new(0, 999)
			local t = Instance.new("TextLabel") t.Text = "HELLO THERE" t.TextSize = 20 t.AutomaticSize = Enum.AutomaticSize.XY t.Parent = gui
			return s.AbsoluteCanvasSize.Y, s.CanvasPosition.Y, l.AbsoluteContentSize.Y, t.AbsoluteSize.X == t.TextBounds.X, t.AbsoluteSize.Y`);
		equal(v, [250, 150, 250, true, 20]);
	},
};
