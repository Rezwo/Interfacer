--!nonstrict
--[[
	ValueTypes: pure schema, codecs, parsers, formatters, NaN-safe equality, defaults, parts, flags, and
	`ValueTypes.CFrame` constructors.
]]

local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerInspect.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const Compat = Helpers.Compat
const InterfacerInspect = Helpers.InterfacerInspect
const ValueTypes = InterfacerInspect.ValueTypes

const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect

const Color3 = Compat.Color3
const CFrame = Compat.CFrame
const Enum = Compat.Enum
const Font = Compat.Font
const NumberRange = Compat.NumberRange
const Rect = Compat.Rect
const TweenInfo = Compat.TweenInfo
const UDim = Compat.UDim
const UDim2 = Compat.UDim2
const Vector2 = Compat.Vector2
const Vector3 = Compat.Vector3
const ColorSequence = Compat.ColorSequence
const NumberSequence = Compat.NumberSequence

const function same(a: unknown, b: unknown, why: string?)
	expect(ValueTypes.Equal(a, b), `{why or "values differ"}: {tostring(a)} vs {tostring(b)}`)
end

test("value types · numbers format cleanly and typed text parses by kind", function()
	expect.eq(ValueTypes.Format(3), "3")
	expect.eq(ValueTypes.Format(-0), "0", "-0 normalizes to 0")
	expect.eq(ValueTypes.Format(0.1 + 0.2), "0.3", "three places, trailing zeros gone")
	expect.eq(ValueTypes.Format(-0.0004), "-0.0004", "a small number keeps three figures")
	expect.eq(ValueTypes.Format(1e15), "1e+15", "huge magnitudes avoid integer overflow format")
	expect.eq(ValueTypes.Format(0 / 0), "nan")
	expect.eq(ValueTypes.Format(math.huge), "inf")
	expect.eq(ValueTypes.Format(-math.huge), "-inf")
	expect.eq(ValueTypes.Format(-0.00001), "-1e-05")
	expect.eq(ValueTypes.Format(true), "true")
	expect.eq(ValueTypes.Format(false), "false")
	expect.eq(ValueTypes.Format(nil, { Kind = "Instance" }), "None", "no reference reads None")

	const number = ValueTypes.TypeFor("float")
	expect.eq(number.Kind, "number")
	expect.eq(ValueTypes.Typed(number), true)
	expect.eq(select(2, ValueTypes.Parse(" 2.5 ", number)), 2.5)
	expect.eq(ValueTypes.Parse("abc", number), false, "text that isn't a number")
	expect.eq(ValueTypes.Parse("nan", number), false, "nor NaN")
	expect.eq(ValueTypes.Parse("inf", number), false, "nor infinity")
	const int = ValueTypes.TypeFor("int")
	expect.eq(int.Integer, true)
	expect.eq(int.Name, "int", "Roblox's own name stays with it")
	expect.eq(ValueTypes.Parse("1.5", int), false, "an int takes whole numbers")
	expect.eq(ValueTypes.Parse(tostring(2 ^ 31), int), false, "within its range")
	expect.eq(ValueTypes.Parse(tostring(-(2 ^ 31) - 1), int), false, "lower bound enforced")
	expect.eq(select(2, ValueTypes.Parse("-7", int)), -7)

	const bool = ValueTypes.TypeFor("bool")
	expect.eq(ValueTypes.Typed(bool), false)
	expect.eq(select(2, ValueTypes.Parse("yes", bool)), true)
	expect.eq(select(2, ValueTypes.Parse("Off", bool)), false)
	expect.eq(ValueTypes.Parse("maybe", bool), false)
	const text = ValueTypes.TypeFor("string", { MaxLength = 4 })
	expect.eq(select(2, ValueTypes.Parse(" ab ", text)), " ab ", "a string keeps its spaces")
	expect.eq(ValueTypes.Parse("abcde", text), false, "and its length")

	expect.eq(ValueTypes.TypeFor("OptionalCoordinateFrame").Kind, "CFrame")
	expect.eq(ValueTypes.TypeFor("OptionalCoordinateFrame").Optional, true)
	expect.eq(ValueTypes.Editable({ Kind = "ProtectedString" }), false, "a script's source only reads")
	expect.eq(ValueTypes.Editable({ Kind = "Vector3" }), true)
end)

test("value types · codecs, NaN-safe equality, format type dispatch, and defaults", function()
	expect.eq(ValueTypes.Format(nil, { Kind = "PhysicalProperties" }), "Default", "default physics")
	expect.eq(ValueTypes.Format(nil, { Kind = "Vector3" }), "", "nil is blank for a kind without a word for it")
	expect.eq(ValueTypes.Format(nil), "")
	expect(string.find(ValueTypes.Format({}), "^table") ~= nil, "unsupported value falls back to tostring")

	expect(ValueTypes.Equal(0 / 0, 0 / 0), "two NaNs are the same number")
	expect(
		ValueTypes.Equal(Vector3.new(0 / 0, 1, 2), Vector3.new(0 / 0, 1, 2)),
		"NaN components compare equal in Vector3"
	)
	expect(ValueTypes.Equal(CFrame.new(0 / 0, 0, 0), CFrame.new(0 / 0, 0, 0)), "NaN components compare equal in CFrame")
	expect(ValueTypes.Equal(Color3.new(0 / 0, 0, 0), Color3.new(0 / 0, 0, 0)), "NaN components compare equal in Color3")
	expect(not ValueTypes.Equal(Vector3.new(0 / 0, 1, 2), Vector3.new(0, 1, 2)))
	expect(not ValueTypes.Equal(1, "1"), "values of two kinds differ")
	expect(not ValueTypes.Equal(1, 2))

	const narrowed = ValueTypes.TypeFor("int", { Min = 0, ClassName = "Part" })
	expect.eq(narrowed.Kind, "number")
	expect.eq(narrowed.Min, 0, "extra wins over what the name implies")
	expect.eq(narrowed.Max, 2 ^ 31 - 1, "and keeps the rest")
	expect.eq(ValueTypes.TypeFor("Vector3").Name, nil, "a kind's own name needs no alias")
	expect.eq(ValueTypes.TypeOf(2).Kind, "number")
	expect.eq(ValueTypes.TypeOf(Enum.Material.Neon).Kind, "EnumItem")
	expect.eq(ValueTypes.TypeOf(Enum.Material.Neon).Enum, Enum.Material)

	expect.eq(ValueTypes.EnumOf({ Kind = "EnumItem", Enum = "Material" }), Enum.Material)
	expect.eq(ValueTypes.EnumOf({ Kind = "EnumItem", Enum = "DoesNotExist" }), nil)
	expect.eq(ValueTypes.EnumOf({ Kind = "EnumItem", Enum = Enum.Axis }), Enum.Axis)
	expect(#ValueTypes.ItemsOf(Enum.Axis) > 0, "itemsOf lists enum items")
	expect.eq(ValueTypes.ItemsOf(nil), {})

	expect.eq(ValueTypes.Numbers("1, 2; 3"), { 1, 2, 3 })
	expect.eq(ValueTypes.Numbers("1, nan"), nil)
	expect.eq(ValueTypes.Exactly("1", 1), { 1 })
	expect.eq(ValueTypes.Exactly("1.5", 1, { Integer = true }), nil)
	expect.eq(ValueTypes.Exactly("10", 1, { Min = 0, Max = 5 }), nil)

	-- Kinds edited with their own controls refuse text; kinds only Roblox reads cannot be edited at all.
	expect.eq(ValueTypes.Parse("Arial", { Kind = "Font" }), false)
	expect.eq(ValueTypes.Parse("x", { Kind = "Instance" }), false)
	expect.eq(ValueTypes.Parse("x", { Kind = "BinaryString" }), false)
	expect.eq(ValueTypes.Editable({ Kind = "BinaryString" }), false)
	expect.eq(ValueTypes.Typed({ Kind = "BinaryString" }), false)
	expect(ValueTypes.Codec("Vector3") ~= nil)
	expect.eq(ValueTypes.Codec("BinaryString"), nil)
	for _, kind in ValueTypes.ATTRIBUTE_KINDS do
		expect(ValueTypes.Editable({ Kind = kind }), `an attribute's {kind} edits`)
	end

	-- Defaults, including negative max clamping.
	expect.eq(ValueTypes.Default({ Kind = "boolean" }), false)
	expect.eq(ValueTypes.Default({ Kind = "string" }), "")
	expect.eq(ValueTypes.Default({ Kind = "number", Min = 5 }), 5, "a number starts within its min bound")
	expect.eq(ValueTypes.Default({ Kind = "number", Max = -5 }), -5, "a number starts within its negative max bound")
	expect.eq(ValueTypes.Default({ Kind = "ProtectedString" }), nil)
	expect.eq(ValueTypes.Default({ Kind = "Color3" }), Color3.new(1, 1, 1))
	expect.eq(ValueTypes.Default({ Kind = "Vector2" }), Vector2.zero)
	expect.eq(ValueTypes.Default({ Kind = "Vector3" }), Vector3.zero)
	expect.eq(ValueTypes.Default({ Kind = "UDim" }), UDim.new(0, 0))
	expect.eq(ValueTypes.Default({ Kind = "UDim2" }), UDim2.new(0, 0, 0, 0))
	expect.eq(ValueTypes.Default({ Kind = "Rect" }), Rect.new(0, 0, 0, 0))
	expect.eq(ValueTypes.Default({ Kind = "CFrame" }), CFrame.identity)
	expect.eq(ValueTypes.Default({ Kind = "NumberRange" }), NumberRange.new(0, 1))
	expect.eq(ValueTypes.Default({ Kind = "ContentId" }), "")
	expect(ValueTypes.Default({ Kind = "TweenInfo" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "DateTime" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Font" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "NumberSequence" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "ColorSequence" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "BrickColor" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Ray" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Vector2int16" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Vector3int16" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Faces" }) ~= nil)
	expect(ValueTypes.Default({ Kind = "Axes" }) ~= nil)
	expect.eq(ValueTypes.Default({ Kind = "EnumItem", Enum = "Material" }), Enum.Material:GetEnumItems()[1])
end)

test("value types · headless datatype codecs, parts, flags, fonts, and asset URIs round trip", function()
	const cases = {
		{ "Vector2", Vector2.new(1, -2.5), "1, -2.5" },
		{ "Vector3", Vector3.new(1, 2, 3), "1, 2, 3" },
		{ "Vector2int16", Vector2int16.new(4, -5), "4, -5" },
		{ "Vector3int16", Vector3int16.new(1, 2, 3), "1, 2, 3" },
		{ "Color3", Color3.fromRGB(255, 128, 0), "255, 128, 0" },
		{ "BrickColor", BrickColor.new("Bright red"), "Bright red" },
		{ "UDim", UDim.new(0.5, 10), "0.5, 10" },
		{ "UDim2", UDim2.new(0.5, 10, 1, -4), "{0.5, 10}, {1, -4}" },
		{ "Rect", Rect.new(0, 1, 2, 3), "0, 1, 2, 3" },
		{ "NumberRange", NumberRange.new(1, 4), "1, 4" },
		{ "Faces", Faces.new(Enum.NormalId.Top, Enum.NormalId.Front), "Top, Front" },
		{ "Axes", Axes.new(Enum.Axis.X, Enum.Axis.Z), "X, Z" },
		{ "Ray", Ray.new(Vector3.new(0, 1, 0), Vector3.new(0, 0, -5)), "0, 1, 0; 0, 0, -5" },
		{ "Region3int16", Region3int16.new(Vector3int16.new(0, 0, 0), Vector3int16.new(4, 4, 4)), "0, 0, 0; 4, 4, 4" },
		{ "ContentId", "rbxassetid://123", "rbxassetid://123" },
		{ "Content", Compat.Content.fromUri("rbxassetid://123"), "rbxassetid://123" },
	}
	for _, case in cases do
		const kind, value, text = case[1], case[2], case[3]
		const valueType = ValueTypes.TypeFor(kind)
		expect.eq(ValueTypes.Format(value, valueType), text, `{kind} as text`)
		const ok, parsed = ValueTypes.Parse(text, valueType)
		expect(ok, `{kind} parses: {tostring(parsed)}`)
		same(parsed, value, `{kind} round trip`)
	end

	-- Content headless support via Interfacer.Compat.Content.
	expect.eq(ValueTypes.Editable({ Kind = "Content" }), true)
	expect.eq(ValueTypes.Typed({ Kind = "Content" }), true)
	expect.eq(ValueTypes.Content(""), Compat.Content.none)
	expect.eq(ValueTypes.Default({ Kind = "Content" }), Compat.Content.none)
	expect.eq(ValueTypes.Format(Compat.Content.none, { Kind = "Content" }), "")
	expect.eq(ValueTypes.Format({ Object = { ClassName = "Decal" } } :: any, { Kind = "Content" }), "Decal (in memory)")
	const okContent, parsedContent = ValueTypes.Parse("99", { Kind = "Content" })
	expect.eq(okContent, true)
	expect.eq((parsedContent :: any).Uri, "rbxassetid://99")
	same(ValueTypes.Content("rbxassetid://99"), parsedContent, "Content URI round trip")

	-- Parts round-trip.
	for _, kind in
		{
			"Vector2",
			"Vector3",
			"Vector2int16",
			"Vector3int16",
			"UDim",
			"UDim2",
			"Rect",
			"Ray",
			"NumberRange",
			"Region3int16",
		}
	do
		const p = ValueTypes.Parts(kind)
		expect(p ~= nil, `{kind} has parts`)
		local initial = ValueTypes.Default({ Kind = kind })
		if initial == nil and kind == "Region3int16" then
			initial = Region3int16.new(Vector3int16.new(0, 0, 0), Vector3int16.new(2, 2, 2))
		end
		const split = p.Split(initial)
		expect.eq(#split, p.Count)
		same(p.Join(split), initial, `{kind} parts round trip`)
	end
	const r3Parts = ValueTypes.Parts("Region3")
	expect(r3Parts ~= nil)
	const regionVal = Region3.new(Vector3.new(0, 0, 0), Vector3.new(2, 4, 6))
	expect.eq(ValueTypes.Format(regionVal), "0, 0, 0; 2, 4, 6")
	expect.eq(#r3Parts.Split(regionVal), 6)
	expect.eq(r3Parts.Join({ 0, 0, 0, 2, 4, 6 }).Size, Vector3.new(2, 4, 6))

	-- FlagKind helpers.
	const facesFlags = ValueTypes.FlagKind("Faces")
	expect(facesFlags ~= nil)
	const madeFaces = facesFlags.Make({ "Top" })
	expect.eq(facesFlags.Holds(madeFaces, "Top"), true)
	expect.eq(facesFlags.Holds(madeFaces, "Bottom"), false)
	expect.eq(ValueTypes.Format(Faces.new()), "None")
	expect.eq(select(2, ValueTypes.Parse("none", { Kind = "Faces" })), Faces.new())
	expect.eq(ValueTypes.Parse("InvalidFace", { Kind = "Faces" }), false)
	expect(ValueTypes.FlagKind("SecurityCapabilities") ~= nil)

	-- CFrame position and 12-component parsing + optional empty.
	const turned = CFrame.new(1, 2, 3) * CFrame.Angles(0, math.rad(90), 0)
	const frame = ValueTypes.TypeFor("CFrame")
	expect.eq(ValueTypes.Format(turned, frame), "1, 2, 3")
	local ok, moved = ValueTypes.Parse("4, 5, 6", frame, turned)
	expect(ok)
	same(moved.Position, Vector3.new(4, 5, 6), "the new position")
	expect(moved.LookVector:FuzzyEq(turned.LookVector, 1e-4), "and the old rotation")
	ok = ValueTypes.Parse("1, 2", frame, turned)
	expect.eq(ok, false, "two numbers aren't a position")
	expect.eq(select(2, ValueTypes.Parse("", { Kind = "CFrame", Optional = true })), nil)
	const ok12, frame12 = ValueTypes.Parse("7, 8, 9, 1, 0, 0, 0, 1, 0, 0, 0, 1", frame)
	expect(ok12)
	same(frame12.Position, Vector3.new(7, 8, 9))

	-- Colors, sequences, enums, case-insensitive BrickColor, ContentId, PhysicalProperties, DateTime, TweenInfo, Font.
	expect.eq(ValueTypes.Color("#FF8000"), Color3.fromRGB(255, 128, 0))
	expect.eq(ValueTypes.Color("bad"), nil)
	same(select(2, ValueTypes.Parse("#FF8000", { Kind = "Color3" })), Color3.fromRGB(255, 128, 0))
	expect.eq(ValueTypes.Parse("300, 0, 0", { Kind = "Color3" }), false, "channels stay within 0 to 255")
	same(select(2, ValueTypes.Parse("0.5", { Kind = "NumberSequence" })), NumberSequence.new(0.5))
	expect.eq(ValueTypes.Format(NumberSequence.new(0, 1)), "0 → 1")
	expect.eq(ValueTypes.Format(NumberSequence.new(2)), "2")
	expect.eq(ValueTypes.Parse("bad", { Kind = "NumberSequence" }), false)
	same(select(2, ValueTypes.Parse("#00FF00", { Kind = "ColorSequence" })), ColorSequence.new(Color3.new(0, 1, 0)))
	expect.eq(ValueTypes.Format(ColorSequence.new(Color3.new(1, 0, 0), Color3.new(0, 0, 1))), "#FF0000 → #0000FF")
	expect.eq(ValueTypes.Parse("nope", { Kind = "ColorSequence" }), false)

	const material = { Kind = "EnumItem", Enum = "Material" }
	expect.eq(select(2, ValueTypes.Parse("neon", material)), Enum.Material.Neon, "by name, any case")
	expect.eq(select(2, ValueTypes.Parse(tostring(Enum.Material.Glass.Value), material)), Enum.Material.Glass)
	expect.eq(ValueTypes.Parse("Arial", material), false, "not an item of another enum")
	expect.eq(select(2, ValueTypes.Parse("21", { Kind = "BrickColor" })), BrickColor.new("Bright red"))
	expect.eq(select(2, ValueTypes.Parse("bright red", { Kind = "BrickColor" })), BrickColor.new("Bright red"))
	expect.eq(select(2, ValueTypes.Parse("white", { Kind = "BrickColor" })), BrickColor.new("White"))
	expect.eq(ValueTypes.Parse("Nope", { Kind = "BrickColor" }), false, "a name BrickColor doesn't know")

	expect.eq(ValueTypes.AssetUri(""), "")
	expect.eq(ValueTypes.AssetUri("12345"), "rbxassetid://12345")
	expect.eq(ValueTypes.AssetUri("rbxasset://fonts/a.json"), "rbxasset://fonts/a.json")
	expect.eq(ValueTypes.AssetUri("https://www.roblox.com/asset/?id=42"), "rbxassetid://42")
	expect.eq(ValueTypes.AssetUri("https://www.roblox.com/library/678/thing"), "rbxassetid://678")
	expect.eq(ValueTypes.AssetUri("rbx://"), nil, "empty rbx:// scheme rejected")
	expect.eq(ValueTypes.AssetUri("rbxassetid://"), nil, "empty rbxassetid:// scheme rejected")
	expect.eq(ValueTypes.AssetUri("not an asset"), nil)
	expect.eq(select(2, ValueTypes.Parse("12345", { Kind = "ContentId" })), "rbxassetid://12345", "an id")
	expect.eq(ValueTypes.Parse("rbx://", { Kind = "ContentId" }), false)
	expect.eq(ValueTypes.Parse("not an asset", { Kind = "ContentId" }), false)

	expect.eq(ValueTypes.Format(NumberRange.new(3)), "3")
	expect.eq(select(2, ValueTypes.Parse("5", { Kind = "NumberRange" })), NumberRange.new(5, 5))
	expect.eq(select(2, ValueTypes.Parse("9, 2", { Kind = "NumberRange" })), NumberRange.new(2, 9))
	expect.eq(ValueTypes.Parse("1, 2, 3", { Kind = "NumberRange" }), false)

	expect.eq(select(2, ValueTypes.Parse("", { Kind = "PhysicalProperties", Optional = true })), nil, "default physics")
	const physics = select(2, ValueTypes.Parse("1, 0.3, 0.5", { Kind = "PhysicalProperties" }))
	expect.eq(typeof(physics), "PhysicalProperties")
	expect.near(physics.Friction, 0.3, 1e-4)
	expect(string.find(ValueTypes.Format(physics), "1, 0.3, 0.5", 1, true) ~= nil)
	const physics5 = select(2, ValueTypes.Parse("1, 0.3, 0.5, 1, 2", { Kind = "PhysicalProperties" }))
	expect.eq(typeof(physics5), "PhysicalProperties")
	expect.eq(ValueTypes.Parse("1, 2", { Kind = "PhysicalProperties" }), false)
	expect.eq(ValueTypes.PhysicsStart(physics), physics)
	expect.eq(typeof(ValueTypes.PhysicsStart(nil)), "PhysicalProperties")

	const date = select(2, ValueTypes.Parse("2026-09-25 14:30:00", { Kind = "DateTime" }))
	expect.eq(date:ToIsoDate(), "2026-09-25T14:30:00Z", "a date and time, in UTC")
	const multiSpaceDate = select(2, ValueTypes.Parse("2025-01-02   12:30:00", { Kind = "DateTime" }))
	expect.eq(multiSpaceDate:ToIsoDate(), "2025-01-02T12:30:00Z", "multi-space separator normalizes to T")
	expect.eq(select(1, ValueTypes.Parse("2026-09-25", { Kind = "DateTime" })), true)
	expect.eq(select(1, ValueTypes.Parse("now", { Kind = "DateTime" })), true)
	expect.eq(ValueTypes.Parse("not-a-date", { Kind = "DateTime" }), false)
	expect(string.find(ValueTypes.Format(date), "2026-09-25", 1, true) ~= nil)

	const region = select(2, ValueTypes.Parse("4, 4, 4; 0, 0, 0", { Kind = "Region3" }))
	same(region.Size, Vector3.new(4, 4, 4), "a region's ends in either order")

	expect.eq(ValueTypes.Format(TweenInfo.new(1, Enum.EasingStyle.Quad), { Kind = "TweenInfo" }), "1 s, Quad, Out")
	expect.eq(
		ValueTypes.Format(TweenInfo.new(2, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1, true, 0.5)),
		"2 s, Linear, In, repeats forever, reverses, after 0.5 s"
	)
	expect.eq(
		ValueTypes.Format(TweenInfo.new(1, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 3)),
		"1 s, Linear, Out, repeats 3"
	)
	expect.eq(ValueTypes.Parse("1", { Kind = "TweenInfo" }), false, "a TweenInfo is edited in its popover")

	const boldFont = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic)
	expect.eq(ValueTypes.FontName(boldFont), "GothamSSm, Bold Italic")
	expect.eq(ValueTypes.FontOf(boldFont), boldFont)
	expect.eq(typeof(ValueTypes.FontOf("not a font")), "Font")
	expect.eq(ValueTypes.Format(boldFont), "GothamSSm, Bold Italic")

	-- ValueTypes.format prioritizes `valueType.kind` and gracefully falls back on mismatch.
	const fakeInst = { Name = "CustomInst" }
	expect(string.find(
		ValueTypes.Format(fakeInst, nil, function()
			return "Path.CustomInst"
		end),
		"^table"
	) ~= nil)
	expect.eq(
		ValueTypes.Format(fakeInst, { Kind = "Instance" }, function(x: any)
			return "Path." .. x.Name
		end),
		"Path.CustomInst",
		"format honors Instance valueType with describe"
	)
	expect.eq(ValueTypes.Format("12345", { Kind = "ContentId" }), "12345")
	expect.eq(ValueTypes.Format("123", { Kind = "number" }), "123", "mismatched value falls back cleanly")

	const instCodec = ValueTypes.Codec("Instance") :: any
	expect.eq(
		instCodec.Format(fakeInst, function(x: any)
			return x.Name
		end),
		"CustomInst"
	)
	expect.eq(instCodec.Format(fakeInst), "CustomInst")
	const brokenInst = setmetatable({}, {
		__index = function()
			error("boom")
		end,
	})
	expect.eq(instCodec.Format(brokenInst), "?")
	const cidCodec = ValueTypes.Codec("ContentId") :: any
	expect.eq(cidCodec.Format("rbxassetid://1"), "rbxassetid://1")
end)

ctest(
	"value types · engine datatypes Content, Path2DControlPoint, BrickColor case-insensitivity, and attributes",
	function()
		const content = select(2, ValueTypes.Parse("99", { Kind = "Content" }))
		expect.eq(typeof(content), "Content")
		expect.eq(content.Uri, "rbxassetid://99")
		expect.eq(ValueTypes.Format(content, { Kind = "Content" }), "rbxassetid://99")
		expect.eq(ValueTypes.Content(""), Content.none)
		expect.eq(ValueTypes.Default({ Kind = "Content" }), Content.none)
		expect(ValueTypes.Equal(ValueTypes.Content("rbxassetid://99"), content))

		const pt = Path2DControlPoint.new(UDim2.fromScale(0.5, 0.25))
		const ptParts = ValueTypes.Parts("Path2DControlPoint")
		expect(ptParts ~= nil)
		expect.eq(#ptParts.Split(pt), 12)
		expect.eq(ptParts.Join(ptParts.Split(pt)).Position, pt.Position)

		const capsFlags = ValueTypes.FlagKind("SecurityCapabilities")
		expect(capsFlags ~= nil)
		expect(#capsFlags.Names() > 0)
		const emptyCaps = SecurityCapabilities.new()
		expect.eq(capsFlags.Holds(emptyCaps, "RunClientScript"), false)
		expect.eq(capsFlags.Holds(emptyCaps, "NotACapability"), false)

		-- In Roblox engine, BrickColor.new("bright red") normally returns Medium stone grey; parser must find Bright red.
		const okBright, parsedBright = ValueTypes.Parse("bright red", { Kind = "BrickColor" })
		expect.eq(okBright, true)
		expect.eq((parsedBright :: BrickColor).Name, "Bright red")

		-- SecurityCapabilities codec equal, format, and parse round-trip.
		const capsA = SecurityCapabilities.new(Enum.SecurityCapability.Plugin)
		const capsB = SecurityCapabilities.new(Enum.SecurityCapability.Plugin)
		expect(ValueTypes.Equal(capsA, capsB), "equal SecurityCapabilities")
		expect(not ValueTypes.Equal(capsA, SecurityCapabilities.new()), "different SecurityCapabilities")
		const capsText = ValueTypes.Format(capsA, { Kind = "SecurityCapabilities" })
		const okCaps, parsedCaps = ValueTypes.Parse(capsText, { Kind = "SecurityCapabilities" })
		expect.eq(okCaps, true)
		expect(ValueTypes.Equal(parsedCaps, capsA), "SecurityCapabilities round trip")

		-- 32-bit float range guard prevents Vector3(inf, 0, 0) in Roblox.
		expect.eq(ValueTypes.Parse("1e39, 0, 0", { Kind = "Vector3" }), false)
		expect.eq(ValueTypes.Parse("1e39", ValueTypes.TypeFor("float")), false)

		for _, kind in ValueTypes.ATTRIBUTE_KINDS do
			const start =
				ValueTypes.Default(if kind == "EnumItem" then { Kind = kind, Enum = "Material" } else { Kind = kind })
			expect(start ~= nil, `a new {kind} attribute starts from a value`)
			const holder = Instance.new("Folder")
			expect(pcall(holder.SetAttribute, holder, "Spec", start), `an attribute takes a {kind}`)
			holder:Destroy()
		end
	end
)

test(
	"value types · ValueTypes.CFrame.LookAt honors preferredUp, guards ±Y collinearity, zero-length, and NaN",
	function()
		const CF = ValueTypes.CFrame
		const origin = Vector3.new(3, 4, 5)

		-- +Y and -Y look vectors fall back to up = Vector3.zAxis when no preferredUp is given.
		const upLook = CF.LookAt(origin, Vector3.new(0, 10, 0))
		expect(upLook ~= nil, "+Y look vector succeeds")
		expect(CF.IsFinite(upLook), "+Y CFrame has no NaN components")
		expect(upLook.Position:FuzzyEq(origin, 1e-5))
		expect(upLook.LookVector:FuzzyEq(Vector3.yAxis, 1e-5), "+Y LookVector preserved")
		expect(upLook.UpVector:FuzzyEq(Vector3.zAxis, 1e-5), "+Y falls back to UpVector = +Z")
		expect(upLook.RightVector:FuzzyEq(Vector3.xAxis, 1e-5))

		-- Caller preferredUp is consulted BEFORE ±Y collinearity fallback.
		const preferredVertical = CF.LookAt(origin, Vector3.yAxis, Vector3.xAxis)
		expect(preferredVertical ~= nil and CF.IsFinite(preferredVertical))
		expect(preferredVertical.LookVector:FuzzyEq(Vector3.yAxis, 1e-5))
		expect(preferredVertical.UpVector:FuzzyEq(Vector3.xAxis, 1e-5), "preferredUp = +X honored along +Y look")

		const downLook = CF.LookAt(origin, -Vector3.yAxis)
		expect(downLook ~= nil, "-Y look vector succeeds")
		expect(CF.IsFinite(downLook), "-Y CFrame has no NaN components")
		expect(downLook.LookVector:FuzzyEq(-Vector3.yAxis, 1e-5), "-Y LookVector preserved")
		expect(downLook.UpVector:FuzzyEq(Vector3.zAxis, 1e-5), "-Y falls back to UpVector = +Z")
		expect(downLook.RightVector:FuzzyEq(-Vector3.xAxis, 1e-5))

		-- Editing Look/Right/Up/Orientation on an existing CFrame handles vertical ±Y and +Z transitions cleanly.
		const base = CFrame.new(1, 2, 3)
		const vertical = CF.WithLook(base, Vector3.yAxis)
		expect(vertical ~= nil and CF.IsFinite(vertical))
		const forwardAgain = CF.WithLook(vertical, Vector3.zAxis)
		expect(forwardAgain ~= nil and CF.IsFinite(forwardAgain), "recovering from UpVector = +Z")
		expect(forwardAgain.LookVector:FuzzyEq(Vector3.zAxis, 1e-5))

		const rightEdited = CF.WithRight(base, Vector3.yAxis)
		expect(rightEdited ~= nil and CF.IsFinite(rightEdited))
		const upEdited = CF.WithUp(base, Vector3.xAxis)
		expect(upEdited ~= nil and CF.IsFinite(upEdited))
		const oriented = CF.WithOrientation(base, Vector3.new(0, 90, 0))
		expect(oriented ~= nil and CF.IsFinite(oriented))

		-- Zero-length and near-zero (< 1e-6) vectors are rejected.
		expect.eq(CF.LookAt(origin, Vector3.zero), nil, "zero look vector rejected")
		expect.eq(CF.LookAt(origin, Vector3.new(0, 1e-7, 0)), nil, "sub-epsilon look vector rejected")
		expect.eq(CF.WithLook(base, Vector3.zero), nil)
		expect.eq(CF.WithRight(base, Vector3.zero), nil)
		expect.eq(CF.WithUp(base, Vector3.zero), nil)

		-- NaN and ±inf inputs are rejected across lookAt, Euler orientation, position, and text parsing.
		const nan = 0 / 0
		expect.eq(CF.LookAt(origin, Vector3.new(nan, 0, -1)), nil, "NaN look vector rejected")
		expect.eq(CF.LookAt(Vector3.new(nan, 0, 0), Vector3.zAxis), nil, "NaN origin rejected")
		expect.eq(CF.LookAt(origin, Vector3.new(math.huge, 0, 0)), nil, "infinite look vector rejected")
		expect.eq(CF.WithOrientation(base, Vector3.new(nan, 0, 0)), nil, "NaN Euler angles rejected")
		expect.eq(CF.WithPosition(base, Vector3.new(0, nan, 0)), nil, "NaN position rejected")

		const frameType = ValueTypes.TypeFor("CFrame")
		expect.eq(ValueTypes.Parse("nan, 0, 0", frameType, base), false, "NaN CFrame text rejected")
		expect.eq(
			ValueTypes.Parse("0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0", frameType, base),
			false,
			"singular zero 12-component matrix rejected"
		)
		expect.eq(
			ValueTypes.Parse("0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 1", frameType, base),
			false,
			"parallel Right/Up 12-component matrix rejected"
		)
	end
)

test(
	"value types · unavailable datatypes, pcall safety, float32 bounds, DateTime casing, and codec equality",
	function()
		-- Datatypes absent outside Roblox (Path2DControlPoint, SecurityCapabilities natively in sert; Content uses Interfacer.Compat.Content).
		for _, absent in { "Path2DControlPoint", "SecurityCapabilities" } do
			const vt = ValueTypes.TypeFor(absent)
			expect.eq(ValueTypes.Editable(vt), false, `{absent} is not editable outside Roblox`)
			expect.eq(ValueTypes.Typed(vt), false, `{absent} is not typed outside Roblox`)
			const ok, reason = ValueTypes.Parse("1", vt)
			expect.eq(ok, false)
			expect.eq(reason, "Datatype unavailable outside Roblox", `{absent} parse reports unavailable`)
			expect.eq(ValueTypes.Default(vt), nil, `{absent} default is nil when unavailable`)
		end

		-- All Roblox datatypes (both 12 Interfacer.Compat types and 13 Roblox-only types) behave identically when unavailable.
		const vtSeam = Helpers.Testing.Seam("ValueTypes")
		const robloxDatatypes = {
			"Axes",
			"BrickColor",
			"CFrame",
			"Color3",
			"ColorSequence",
			"Content",
			"DateTime",
			"EnumItem",
			"Faces",
			"Font",
			"NumberRange",
			"NumberSequence",
			"Path2DControlPoint",
			"PhysicalProperties",
			"Ray",
			"Rect",
			"Region3",
			"Region3int16",
			"SecurityCapabilities",
			"TweenInfo",
			"UDim",
			"UDim2",
			"Vector2",
			"Vector2int16",
			"Vector3",
			"Vector3int16",
		}
		for _, kind in robloxDatatypes do
			vtSeam.SetAvailable(kind, false)
			const vt = ValueTypes.TypeFor(kind)
			expect.eq(ValueTypes.Editable(vt), false, `{kind} editable=false when nil`)
			expect.eq(ValueTypes.Typed(vt), false, `{kind} typed=false when nil`)
			const ok, msg = ValueTypes.Parse("anything", vt)
			expect.eq(ok, false)
			expect.eq(msg, "Datatype unavailable outside Roblox", `{kind} parse reason when nil`)
			expect.eq(ValueTypes.Default(vt), nil, `{kind} default=nil when nil`)
		end
		Helpers.Testing.Reset()
		expect.eq(ValueTypes.Editable({ Kind = "Vector3int16" }), true, "Testing.reset restores availability")
		expect.eq(ValueTypes.Editable({ Kind = "Vector3" }), true, "Testing.reset restores Vector3 availability")

		-- Fallback format (L87) and parse (L100) wrap codec calls in pcall.
		const throwingVector = setmetatable({}, {
			__type = "Vector3",
			__index = function()
				error("broken getter")
			end,
		})
		const formattedBad = ValueTypes.Format(throwingVector)
		expect.eq(type(formattedBad), "string", "throwing tag-dispatched format falls back cleanly")

		const okBadText, errBadText = ValueTypes.Parse(nil :: any, { Kind = "Vector3" })
		expect.eq(okBadText, false, "parse catches malformed input errors cleanly")
		expect.eq(type(errBadText), "string")

		-- 32-bit float range validation across float, vectors, UDim, UDim2, Rect, Ray, Region3, CFrame, NumberRange, NumberSequence.
		const floatType = ValueTypes.TypeFor("float")
		const doubleType = ValueTypes.TypeFor("double")
		expect.eq(select(1, ValueTypes.Parse("3.4028234663852886e38", floatType)), true)
		expect.eq(ValueTypes.Parse("1e39", floatType), false, "float rejects > FLT_MAX")
		expect.eq(ValueTypes.Parse("-1e39", floatType), false, "float rejects < -FLT_MAX")
		expect.eq(select(1, ValueTypes.Parse("1e39", doubleType)), true, "double still accepts 1e39")

		const overflowCases = {
			{ { Kind = "Vector2" }, "1e39, 0" },
			{ { Kind = "Vector3" }, "1e39, 0, 0" },
			{ { Kind = "CFrame" }, "1e39, 0, 0" },
			{ { Kind = "UDim" }, "1e39, 0" },
			{ { Kind = "UDim2" }, "{1e39, 0}, {0, 0}" },
			{ { Kind = "Rect" }, "0, 0, 1e39, 0" },
			{ { Kind = "Ray" }, "1e39, 0, 0; 0, 0, -1" },
			{ { Kind = "Region3" }, "0, 0, 0; 1e39, 0, 0" },
			{ { Kind = "NumberRange" }, "0, 1e39" },
			{ { Kind = "NumberSequence" }, "1e39" },
			{ { Kind = "PhysicalProperties" }, "1e39, 0.5, 0.5" },
		}
		for _, pair in overflowCases do
			const okOver = ValueTypes.Parse(pair[2], pair[1])
			expect.eq(okOver, false, `{pair[1].Kind} rejects 32-bit float overflow`)
		end
		expect.eq(select(1, ValueTypes.Parse("3.4028234663852886e38, 0, 0", { Kind = "Vector3" })), true)

		-- Case-insensitive 't'/'z' in ISO-8601 DateTime.parse.
		for _, text in { "2026-09-25t14:30:00z", "2026-09-25T14:30:00z", "2026-09-25t14:30:00", "2026-09-25 14:30:00z" } do
			const okDate, dt = ValueTypes.Parse(text, { Kind = "DateTime" })
			expect.eq(okDate, true, `DateTime accepts {text}`)
			expect.eq(dt:ToIsoDate(), "2026-09-25T14:30:00Z", `DateTime normalizes {text}`)
		end

		-- codec.equal for Flags, BrickColor, PhysicalProperties, DateTime, TweenInfo, NumberSequence, ColorSequence, Font.
		same(
			Faces.new(Enum.NormalId.Top, Enum.NormalId.Back),
			Faces.new(Enum.NormalId.Back, Enum.NormalId.Top),
			"Faces"
		)
		expect(not ValueTypes.Equal(Faces.new(Enum.NormalId.Top), Faces.new(Enum.NormalId.Bottom)))
		same(Axes.new(Enum.Axis.X, Enum.Axis.Z), Axes.new(Enum.Axis.Z, Enum.Axis.X), "Axes")
		expect(not ValueTypes.Equal(Axes.new(Enum.Axis.X), Axes.new(Enum.Axis.Y)))
		same(BrickColor.new("Bright red"), BrickColor.new(21), "BrickColor")
		expect(not ValueTypes.Equal(BrickColor.new("Bright red"), BrickColor.new("White")))
		same(PhysicalProperties.new(1, 0.3, 0.5), PhysicalProperties.new(1, 0.3, 0.5), "PhysicalProperties")
		expect(not ValueTypes.Equal(PhysicalProperties.new(1, 0.3, 0.5), PhysicalProperties.new(2, 0.3, 0.5)))
		same(DateTime.fromIsoDate("2026-09-25T14:30:00Z"), DateTime.fromIsoDate("2026-09-25T14:30:00Z"), "DateTime")
		expect(
			not ValueTypes.Equal(
				DateTime.fromIsoDate("2026-09-25T14:30:00Z"),
				DateTime.fromIsoDate("2026-09-26T14:30:00Z")
			)
		)
		same(TweenInfo.new(1, Enum.EasingStyle.Quad), TweenInfo.new(1, Enum.EasingStyle.Quad), "TweenInfo")
		expect(not ValueTypes.Equal(TweenInfo.new(1, Enum.EasingStyle.Quad), TweenInfo.new(2, Enum.EasingStyle.Quad)))
		same(NumberSequence.new(0, 1), NumberSequence.new(0, 1), "NumberSequence")
		expect(not ValueTypes.Equal(NumberSequence.new(0, 1), NumberSequence.new(0)))
		same(ColorSequence.new(Color3.new(1, 0, 0)), ColorSequence.new(Color3.new(1, 0, 0)), "ColorSequence")
		expect(not ValueTypes.Equal(ColorSequence.new(Color3.new(1, 0, 0)), ColorSequence.new(Color3.new(0, 1, 0))))
		same(Font.fromEnum(Enum.Font.SourceSans), Font.fromEnum(Enum.Font.SourceSans), "Font")
		expect(not ValueTypes.Equal(Font.fromEnum(Enum.Font.SourceSans), Font.fromEnum(Enum.Font.Gotham)))
	end
)

test(
	"value types · Faces/Axes unknown enum names, Color3 NaN/Inf formatting, and UDim/UDim2 int32 offset bounds",
	function()
		-- Faces.make and Axes.make skip unknown enum names without inserting nil or throwing.
		const facesFlags = ValueTypes.FlagKind("Faces")
		expect(facesFlags ~= nil)
		const madeFaces = facesFlags.Make({ "Top", "NotAFace", "Front" })
		expect.eq(facesFlags.Holds(madeFaces, "Top"), true)
		expect.eq(facesFlags.Holds(madeFaces, "Front"), true)
		expect.eq(facesFlags.Holds(madeFaces, "Bottom"), false)
		expect.eq(ValueTypes.Format(facesFlags.Make({ "NotAFace", "AlsoBogus" }), { Kind = "Faces" }), "None")

		const axesFlags = ValueTypes.FlagKind("Axes")
		expect(axesFlags ~= nil)
		const madeAxes = axesFlags.Make({ "X", "NotAnAxis", "Z" })
		expect.eq(axesFlags.Holds(madeAxes, "X"), true)
		expect.eq(axesFlags.Holds(madeAxes, "Z"), true)
		expect.eq(axesFlags.Holds(madeAxes, "Y"), false)
		expect.eq(ValueTypes.Format(axesFlags.Make({ "NotAnAxis" }), { Kind = "Axes" }), "None")

		-- Color3 formatting clamps NaN / +inf / -inf cleanly instead of producing "nan" or "inf".
		const weirdColor = Color3.new(0 / 0, math.huge, -math.huge)
		expect.eq(ValueTypes.Format(weirdColor, { Kind = "Color3" }), "0, 255, 0")
		expect.eq(ValueTypes.Format(Color3.new(-0, 1e308, -1e308), { Kind = "Color3" }), "0, 255, 0")

		-- UDim and UDim2 enforce signed int32 bounds (±2147483647) on Offset while keeping float32 bounds on Scale.
		const maxOffset = 2147483647
		const okMax, udimMax = ValueTypes.Parse(`0.5, {maxOffset}`, { Kind = "UDim" })
		expect.eq(okMax, true, "UDim accepts +2147483647 offset")
		expect.eq((udimMax :: UDim).Offset, maxOffset)
		const okMin, udimMin = ValueTypes.Parse(`-0.25, {-maxOffset}`, { Kind = "UDim" })
		expect.eq(okMin, true, "UDim accepts -2147483647 offset")
		expect.eq((udimMin :: UDim).Offset, -maxOffset)
		expect.eq(ValueTypes.Parse(`0.5, {maxOffset + 1}`, { Kind = "UDim" }), false, "UDim rejects +2147483648 offset")
		expect.eq(
			ValueTypes.Parse(`0.5, {-(maxOffset + 1)}`, { Kind = "UDim" }),
			false,
			"UDim rejects -2147483648 offset"
		)
		expect.eq(ValueTypes.Parse("0.5, 1e20", { Kind = "UDim" }), false, "UDim rejects 1e20 offset")
		expect.eq(ValueTypes.Parse("1e39, 0", { Kind = "UDim" }), false, "UDim still rejects float32 overflow on Scale")

		const okU2, udim2Edge = ValueTypes.Parse(`\{0.5, {-maxOffset}}, \{1, {maxOffset}}`, { Kind = "UDim2" })
		expect.eq(okU2, true, "UDim2 accepts ±2147483647 offsets")
		expect.eq((udim2Edge :: UDim2).X.Offset, -maxOffset)
		expect.eq((udim2Edge :: UDim2).Y.Offset, maxOffset)
		expect.eq(
			ValueTypes.Parse(`\{0.5, {maxOffset + 1}}, \{0, 0}`, { Kind = "UDim2" }),
			false,
			"UDim2 rejects X.Offset > 2147483647"
		)
		expect.eq(
			ValueTypes.Parse(`\{0.5, 0}, \{0, {-(maxOffset + 1)}}`, { Kind = "UDim2" }),
			false,
			"UDim2 rejects Y.Offset < -2147483647"
		)
		expect.eq(
			ValueTypes.Parse("{1e39, 0}, {0, 0}", { Kind = "UDim2" }),
			false,
			"UDim2 still rejects float32 overflow on Scale"
		)

		-- parts.join clamps out-of-range offsets into int32 range safely.
		const udimParts = ValueTypes.Parts("UDim")
		expect(udimParts ~= nil)
		expect.eq((udimParts.Join({ 0.5, 1e20 }) :: UDim).Offset, maxOffset)
		expect.eq((udimParts.Join({ 0.5, -1e20 }) :: UDim).Offset, -maxOffset)
		const udim2Parts = ValueTypes.Parts("UDim2")
		expect(udim2Parts ~= nil)
		const joinedU2 = udim2Parts.Join({ 0, 1e20, 1, -1e20 }) :: UDim2
		expect.eq(joinedU2.X.Offset, maxOffset)
		expect.eq(joinedU2.Y.Offset, -maxOffset)
	end
)

test("value types · boolean and Instance format reject mismatched runtime types for clean fallback", function()
	const boolType = ValueTypes.TypeFor("bool")
	expect.eq(ValueTypes.Format(true, boolType), "true")
	expect.eq(ValueTypes.Format(false, boolType), "false")
	expect.eq(ValueTypes.Format(42, boolType), "42", "number under boolean schema falls back to number codec")
	expect.eq(ValueTypes.Format("hello", boolType), "hello", "string under boolean schema falls back to string codec")

	const instType = ValueTypes.TypeFor("Instance")
	const mockDescribe = function(value: any): string
		return `Inst:{value.Name}`
	end
	expect.eq(ValueTypes.Format(42, instType), "42", "number under Instance schema falls back to number codec")
	expect.eq(
		ValueTypes.Format(true, instType, mockDescribe),
		"true",
		"boolean under Instance schema falls back instead of calling describe or returning '?'"
	)
	expect.eq(
		ValueTypes.Format({ Name = "MockPart" }, instType),
		"MockPart",
		"table mock still formats via Instance codec"
	)
	expect.eq(
		ValueTypes.Format({ Name = "MockPart" }, instType, mockDescribe),
		"Inst:MockPart",
		"table mock still uses describe callback"
	)
	const lockedMock = setmetatable({}, {
		__index = function()
			error("lacking capability")
		end,
	})
	expect.eq(ValueTypes.Format(lockedMock, instType), "?", "locked Instance/table fallback still returns '?'")
end)

test("value types · PhysicalProperties AcousticAbsorption, EnumItem unavailability, and frozen FACES/AXES", function()
	-- FACES and AXES name tables are frozen.
	const facesFlags = ValueTypes.FlagKind("Faces")
	const axesFlags = ValueTypes.FlagKind("Axes")
	expect(facesFlags ~= nil and table.isfrozen(facesFlags.Names()), "Faces.names() is frozen")
	expect(axesFlags ~= nil and table.isfrozen(axesFlags.Names()), "Axes.names() is frozen")

	-- PhysicalProperties 6-component parse, format, and AcousticAbsorption equality.
	const physType = { Kind = "PhysicalProperties" }
	const ok6, parsed6 = ValueTypes.Parse("1, 0.3, 0.5, 1, 2, 0.75", physType)
	expect.eq(ok6, true, "PhysicalProperties accepts 6 finite numbers")
	expect.eq(typeof(parsed6), "PhysicalProperties")
	expect.eq(ValueTypes.Parse("1, 0.3, 0.5, 1", physType), false, "4 numbers rejected")
	expect.eq(ValueTypes.Parse("1, 0.3, 0.5, 1, 2, 0.5, 1", physType), false, "7 numbers rejected")
	expect.eq(ValueTypes.Parse("1, 0.3, 0.5, 1, 2, 1e39", physType), false, "6th float32 overflow rejected")

	const function mockPhys(absorption: any)
		return setmetatable({
			Density = 1,
			Friction = 0.3,
			Elasticity = 0.5,
			FrictionWeight = 1,
			ElasticityWeight = 2,
			AcousticAbsorption = absorption,
		}, { __type = "PhysicalProperties" })
	end
	const legacyNoAbsorption = setmetatable({
		Density = 1,
		Friction = 0.3,
		Elasticity = 0.5,
		FrictionWeight = 1,
		ElasticityWeight = 2,
	}, {
		__type = "PhysicalProperties",
		__index = function(_self, key: string)
			if key == "AcousticAbsorption" then
				error("unknown property")
			end
			return nil
		end,
	})

	expect.eq(
		ValueTypes.Format(mockPhys(0.75), physType),
		"1, 0.3, 0.5, 1, 2, 0.75",
		"non-zero AcousticAbsorption included in format"
	)
	expect.eq(
		ValueTypes.Format(mockPhys(0), physType),
		"1, 0.3, 0.5, 1, 2",
		"zero AcousticAbsorption preserves legacy 5-number format"
	)
	expect.eq(
		ValueTypes.Format(legacyNoAbsorption, physType),
		"1, 0.3, 0.5, 1, 2",
		"absent/throwing AcousticAbsorption preserves legacy 5-number format"
	)

	expect.eq(ValueTypes.Equal(mockPhys(0.75), mockPhys(0.75)), true, "matching AcousticAbsorption compares equal")
	expect.eq(ValueTypes.Equal(mockPhys(0.75), mockPhys(0.25)), false, "differing AcousticAbsorption compares unequal")
	expect.eq(
		ValueTypes.Equal(mockPhys(0.75), mockPhys(0)),
		false,
		"non-zero vs zero AcousticAbsorption compares unequal"
	)
	expect.eq(
		ValueTypes.Equal(mockPhys(0.75), legacyNoAbsorption),
		false,
		"non-zero vs absent AcousticAbsorption compares unequal"
	)
	expect.eq(
		ValueTypes.Equal(mockPhys(0), legacyNoAbsorption),
		true,
		"zero vs absent AcousticAbsorption compares equal"
	)
	expect.eq(
		ValueTypes.Equal(legacyNoAbsorption, legacyNoAbsorption),
		true,
		"two mocks without AcousticAbsorption compare equal"
	)
	expect.eq(ValueTypes.Equal(mockPhys(0 / 0), mockPhys(0 / 0)), true, "NaN AcousticAbsorption compares equal")

	-- EnumItem availability guard when Enum is unavailable.
	const vtSeam = Helpers.Testing.Seam("ValueTypes")
	vtSeam.SetAvailable("EnumItem", false)
	const enumType = { Kind = "EnumItem", Enum = "Material" }
	expect.eq(ValueTypes.Editable(enumType), false, "EnumItem is not editable when Enum is unavailable")
	expect.eq(ValueTypes.Typed(enumType), false, "EnumItem is not typed when Enum is unavailable")
	const okEnum, reasonEnum = ValueTypes.Parse("Neon", enumType)
	expect.eq(okEnum, false)
	expect.eq(reasonEnum, "Datatype unavailable outside Roblox")
	expect.eq(ValueTypes.Default(enumType), nil, "EnumItem default is nil when Enum is unavailable")
	Helpers.Testing.Reset()
	expect.eq(ValueTypes.Editable(enumType), true, "Testing.reset restores EnumItem availability")
	expect.eq(
		ValueTypes.AssetUri("https://create.roblox.com/store/asset/123456789?foo=bar"),
		"rbxassetid://123456789",
		"assetUri parses URLs with query string directly after numeric ID"
	)
end)
