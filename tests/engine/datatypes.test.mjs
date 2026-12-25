import { lua, near, equal, raises } from "./harness.mjs";

const all = (values, expected, e) => expected.forEach((v, i) => near(values[i], v, e, `value ${i + 1}`));

export default {
	"yaw matches LookVector": () => {
		const [x, y, z, ex, ez] = lua(`local yaw = 0.7 local l = CFrame.Angles(0, yaw, 0).LookVector return l.X, l.Y, l.Z, -math.sin(yaw), -math.cos(yaw)`);
		all([x, y, z], [ex, 0, ez]);
	},
	"euler orders round trip": () => {
		all(lua(`return CFrame.fromEulerAnglesYXZ(0.3, 0.7, -0.2):ToEulerAnglesYXZ()`), [0.3, 0.7, -0.2]);
		all(lua(`return CFrame.Angles(0.3, 0.7, -0.2):ToEulerAnglesXYZ()`), [0.3, 0.7, -0.2]);
		all(lua(`return CFrame.fromOrientation(0.4, -2, 0.1):ToOrientation()`), [0.4, -2, 0.1]);
	},
	"known rotation matrix": () => {
		// Rx(90 degrees) turns up into back.
		all(lua(`local u = CFrame.Angles(math.pi / 2, 0, 0) * Vector3.yAxis return u.X, u.Y, u.Z`), [0, 0, 1]);
		all(lua(`local u = CFrame.Angles(0, math.pi / 2, 0) * Vector3.xAxis return u.X, u.Y, u.Z`), [0, 0, -1]);
	},
	"inverse, object space and points": () => {
		all(lua(`local a, b = CFrame.new(1, 2, 3) * CFrame.Angles(0.2, 0.4, 0.6), CFrame.new(-4, 5, 6) * CFrame.Angles(1, 0, 2)
			local r = a * a:ToObjectSpace(b) local d = (r.Position - b.Position).Magnitude
			local p = a:PointToObjectSpace(a * Vector3.new(7, 8, 9)) return d, p.X, p.Y, p.Z, (a * a:Inverse()).Position.Magnitude`), [0, 7, 8, 9, 0], 1e-3);
	},
	"lookAt, axis angle, lerp": () => {
		all(lua(`local c = CFrame.lookAt(Vector3.new(1, 0, 0), Vector3.new(1, 0, 10)) return c.LookVector.Z, c.RightVector.X, c.UpVector.Y`), [1, -1, 1]);
		all(lua(`local axis, angle = CFrame.fromAxisAngle(Vector3.new(0, 2, 0), 1.2):ToAxisAngle() return axis.Y, angle`), [1, 1.2]);
		all(lua(`local c = CFrame.new():Lerp(CFrame.new(10, 0, 0) * CFrame.Angles(0, 1, 0), 0.5) local _, y = c:ToEulerAnglesYXZ() return c.X, y`), [5, 0.5]);
		all(lua(`local c = CFrame.lookAt(Vector3.zero, Vector3.new(0, 5, 0)) return c.LookVector.Y, c.RightVector:Dot(c.UpVector)`), [1, 0]);
	},
	"vectors": () => {
		equal(lua(`return Vector3.new(1, 2, 3) + Vector3.one == Vector3.new(2, 3, 4), 2 * Vector3.new(1, 2, 3) == Vector3.new(2, 4, 6), Vector3.xAxis:Cross(Vector3.yAxis) == Vector3.zAxis, -Vector3.one == Vector3.new(-1, -1, -1)`), [true, true, true, true]);
		equal(lua(`return Vector3.new(0.1, 0, 0).X == 0.1, tostring(Vector3.new(1, 2.5, -3)), typeof(Vector3.zero)`), [false, "1, 2.5, -3", "Vector3"]);
		raises(`return Vector3.new(1, 2, 3) + 1`, "attempt to perform arithmetic");
		raises(`return Vector3.new("a")`, "invalid argument #1");
		raises(`local v = Vector3.new() v.X = 3`, "cannot be assigned");
	},
	"colours and sequences": () => {
		equal(lua(`return Color3.fromRGB(255, 128, 0):ToHex(), Color3.fromHex("#3df5ff"):ToHex(), Color3.fromHSV(0, 1, 1):ToHex()`), ["ff8000", "3df5ff", "ff0000"]);
		all(lua(`return Color3.fromRGB(10, 200, 90):ToHSV()`), [0.4035, 0.95, 0.7843], 1e-3);
		raises(`return NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.9, 1) })`, "time of 1");
		raises(`local k = {} for i = 0, 20 do k[i + 1] = NumberSequenceKeypoint.new(i / 20, 0) end return NumberSequence.new(k)`, "too many keypoints");
	},
	"enums, fonts and random": () => {
		equal(lua(`return Enum.KeyCode.E.Value, tostring(Enum.Material.Neon), Enum.KeyCode.E.Name, #Enum.EasingStyle:GetEnumItems()`), [101, "Enum.Material.Neon", "E", 11]);
		raises(`return Enum.Material.Noen`, "did you mean Neon");
		raises(`return Font.new("rbxasset://fonts/families/Osvald.json")`, "does not exist");
		equal(lua(`local a, b = Random.new(5), Random.new(5) local n = a:NextInteger(1, 6) return a:NextNumber() == (b:NextInteger(1, 6) and b:NextNumber()), n >= 1 and n <= 6`), [true, true]);
	},
};
