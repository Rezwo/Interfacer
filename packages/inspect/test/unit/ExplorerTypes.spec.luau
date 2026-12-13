--!nonstrict
--[[
	ExplorerTypes, category grouping, property intersection, attribute validation, barrel surface, Testing seam
	registry, and Interfacer.Compat datatype checks.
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
const ExplorerTypes = InterfacerInspect.ExplorerTypes
const Testing = Helpers.Testing
const expect = Helpers.expect
const test = Helpers.test

const function ids(list): { string }
	const result = {}
	for _, entry in list do
		table.insert(result, entry.Id)
	end
	return result
end

const function info(name: string, kind: string, extra: { [string]: any }?)
	const made = { Name = name, Category = "Data", Type = { Kind = kind } }
	for key, value in extra or {} do
		made[key] = value
	end
	return made
end

test("explorer types · sentinels and sibling arrange", function()
	expect.eq(ExplorerTypes.ROOT, "\0root")
	expect.eq(ExplorerTypes.ATTRIBUTES, "\0attributes")
	expect.eq(ExplorerTypes.TAGS, "\0tags")
	expect.eq(ExplorerTypes.GONE, "Instance no longer exists")

	const list = {
		{ Id = "W.Camera", Name = "Camera", ClassName = "Camera" },
		{ Id = "W.Map", Name = "Map", ClassName = "Model" },
		{ Id = "W.Base", Name = "Base", ClassName = "Part" },
		{ Id = "W.Assets", Name = "Assets", ClassName = "Folder" },
	}
	expect.eq(ids(ExplorerTypes.Arrange(list)), { "W.Camera", "W.Map", "W.Base", "W.Assets" }, "the adapter's order")
	const byName = function(a, b)
		return a.Name < b.Name
	end
	const hidden = function(node)
		return node.ClassName == "Camera"
	end
	expect.eq(
		ids(ExplorerTypes.Arrange(list, { Sort = byName, Hidden = hidden })),
		{ "W.Assets", "W.Base", "W.Map" },
		"sorted, the camera kept out of sight"
	)
	expect.eq(
		ids(ExplorerTypes.Arrange(list, { Sort = byName, Hidden = hidden, ShowHidden = true })),
		{ "W.Assets", "W.Base", "W.Camera", "W.Map" },
		"and shown when asked"
	)
	const broken = function()
		error("no order", 0)
	end
	expect.eq(#ExplorerTypes.Arrange(list, { Sort = broken, Hidden = broken }), 4, "a check that errors keeps it all")
end)

test("explorer types · merge intersects shared properties, enum forms, classNames, and numeric bounds", function()
	expect.eq(ExplorerTypes.Merge({}), {})

	const single = { info("Name", "string") }
	expect.eq(ExplorerTypes.Merge({ single, single }), single, "duplicate lists deduplicate")

	const firstRange = { Kind = "number", Min = 0, Max = 10 }
	const firstOpacity = info("Opacity", "number", { Type = firstRange })
	const merged = ExplorerTypes.Merge({
		{
			info("Name", "string"),
			info("Size", "Vector3"),
			info("Shape", "EnumItem", { Type = { Kind = "EnumItem", Enum = "PartType" } }),
			info("Material", "EnumItem", { Type = { Kind = "EnumItem", Enum = "Material" } }),
			info("Target", "Instance", { Type = { Kind = "Instance", ClassName = "Part" } }),
			firstOpacity,
			info("Disjoint", "number", { Type = { Kind = "number", Min = 0, Max = 4 } }),
			info("Deprecated", "boolean"),
			info("OnlyFirst", "number"),
		},
		{
			info("Name", "string"),
			info("Size", "Vector3", { ReadOnly = "Not here." }),
			info("Shape", "EnumItem", { Type = { Kind = "EnumItem", Enum = "Material" } }),
			info("Material", "EnumItem", { Type = { Kind = "EnumItem", Enum = Compat.Enum.Material } }),
			info("Target", "Instance", { Type = { Kind = "Instance", ClassName = "Model" } }),
			info("Opacity", "number", { Type = { Kind = "number", Min = 2, Max = 8, Integer = true } }),
			info("Disjoint", "number", { Type = { Kind = "number", Min = 5, Max = 10 } }),
			info("Deprecated", "boolean", { Deprecated = "Use NewProp" }),
		},
	})
	expect.eq(#merged, 5, "compatible Name, Size, Material, Opacity, Deprecated survive; mismatched/disjoint drop")
	expect.eq(merged[1].Name, "Name")
	expect.eq(merged[2].ReadOnly, "Not here.", "what one cannot write, none can")
	expect.eq(merged[3].Name, "Material", "string enum and Enum object match via ValueTypes.enumOf")
	expect.eq(merged[4].Name, "Opacity")
	expect.eq(merged[4].Type.Min, 2)
	expect.eq(merged[4].Type.Max, 8)
	expect.eq(merged[4].Type.Integer, true)
	expect.eq(firstRange.Min, 0, "merge clones input type before intersecting bounds")
	expect.eq(firstRange.Max, 10)
	expect.eq(firstRange.Integer, nil)
	expect.eq(merged[5].Deprecated, "Use NewProp", "what one deprecates hides with them")
end)

test("explorer types · merge intersects and preserves optional, asset, maxLength, step, and multiline", function()
	const leftOpt = { Kind = "Instance", ClassName = "Part", Optional = true }
	const rightNonOpt = { Kind = "Instance", ClassName = "Part" }
	const leftImg = { Kind = "ContentId", Asset = "image" }
	const rightAudio = { Kind = "ContentId", Asset = "audio" }
	const leftText = { Kind = "string", MaxLength = 20, Multiline = true }
	const rightText = { Kind = "string", MaxLength = 8 }
	const leftStep = { Kind = "number", Step = 0.5 }
	const rightStep = { Kind = "number", Step = 1 }

	const mergedAB = ExplorerTypes.Merge({
		{
			info("RefSame", "Instance", { Type = { Kind = "Instance", ClassName = "Part", Optional = true } }),
			info("RefMismatch", "Instance", { Type = leftOpt }),
			info("RefFalse", "Instance", { Type = { Kind = "Instance", ClassName = "Part", Optional = true } }),
			info("ImgSame", "ContentId", { Type = { Kind = "ContentId", Asset = "image" } }),
			info("ImgMismatch", "ContentId", { Type = leftImg }),
			info("ImgOnlyFirst", "ContentId", { Type = { Kind = "ContentId", Asset = "image" } }),
			info("TextA", "string", { Type = leftText }),
			info("TextMultiSame", "string", { Type = { Kind = "string", Multiline = true } }),
			info("TextMultiFalse", "string", { Type = { Kind = "string", Multiline = true } }),
			info("StepSame", "number", { Type = { Kind = "number", Step = 0.25 } }),
			info("StepMismatch", "number", { Type = leftStep }),
			info("StepOnlyFirst", "number", { Type = { Kind = "number", Step = 0.5 } }),
		},
		{
			info("RefSame", "Instance", { Type = { Kind = "Instance", ClassName = "Part", Optional = true } }),
			info("RefMismatch", "Instance", { Type = rightNonOpt }),
			info("RefFalse", "Instance", { Type = { Kind = "Instance", ClassName = "Part", Optional = false } }),
			info("ImgSame", "ContentId", { Type = { Kind = "ContentId", Asset = "image" } }),
			info("ImgMismatch", "ContentId", { Type = rightAudio }),
			info("ImgOnlyFirst", "ContentId", { Type = { Kind = "ContentId" } }),
			info("TextA", "string", { Type = rightText }),
			info("TextMultiSame", "string", { Type = { Kind = "string", Multiline = true } }),
			info("TextMultiFalse", "string", { Type = { Kind = "string", Multiline = false } }),
			info("StepSame", "number", { Type = { Kind = "number", Step = 0.25 } }),
			info("StepMismatch", "number", { Type = rightStep }),
			info("StepOnlyFirst", "number", { Type = { Kind = "number" } }),
		},
	})

	const byName = {}
	for _, entry in mergedAB do
		byName[entry.Name] = entry
	end

	expect.eq(byName.RefSame.Type.Optional, true)
	expect.eq(byName.RefMismatch.Type.Optional, nil, "mismatched optional drops rather than inheriting first")
	expect.eq(byName.RefFalse.Type.Optional, false, "explicit optional = false propagates")
	expect.eq(byName.ImgSame.Type.Asset, "image")
	expect.eq(byName.ImgMismatch.Type.Asset, nil, "mismatched asset kinds clear")
	expect.eq(byName.ImgOnlyFirst.Type.Asset, nil, "single-sided asset clears")
	expect.eq(byName.TextA.Type.MaxLength, 8, "strictest maxLength wins")
	expect.eq(byName.TextA.Type.Multiline, nil, "single-sided multiline clears")
	expect.eq(byName.TextMultiSame.Type.Multiline, true)
	expect.eq(byName.TextMultiFalse.Type.Multiline, false)
	expect.eq(byName.StepSame.Type.Step, 0.25)
	expect.eq(byName.StepMismatch.Type.Step, nil, "mismatched step clears")
	expect.eq(byName.StepOnlyFirst.Type.Step, nil, "single-sided step clears")

	-- Reverse order preserves the same maxLength without mutating inputs.
	const mergedBA = ExplorerTypes.Merge({
		{ info("TextB", "string", { Type = { Kind = "string" } }) },
		{ info("TextB", "string", { Type = { Kind = "string", MaxLength = 12 } }) },
	})
	expect.eq(mergedBA[1].Type.MaxLength, 12, "maxLength from later selection is enforced")
	expect.eq(leftOpt.Optional, true, "input type tables stay unmutated")
	expect.eq(leftImg.Asset, "image")
	expect.eq(leftText.MaxLength, 20)
	expect.eq(leftText.Multiline, true)
	expect.eq(leftStep.Step, 0.5)
end)

test("explorer types · group orders sections by Studio CATEGORIES or custom order", function()
	expect(table.find(ExplorerTypes.CATEGORIES, "Appearance") ~= nil)
	expect(table.find(ExplorerTypes.CATEGORIES, "Data") ~= nil)

	const loose = info("Loose", "string")
	loose.Category = nil
	const sections = ExplorerTypes.Group({
		info("Custom", "string", { Category = "Zeta" }),
		info("Anchored", "boolean", { Category = "Behavior" }),
		info("Color", "Color3", { Category = "Appearance" }),
		info("Name", "string", { Category = "Data" }),
		loose,
		info("Extra", "string", { Category = "Alpha" }),
	})
	const order = {}
	for _, section in sections do
		table.insert(order, section.Category)
	end
	expect.eq(
		order,
		{ "Appearance", "Data", "Behavior", "Other", "Zeta", "Alpha" },
		"Studio's categories first (nil falls back to Other), then unknown categories in first-seen order"
	)
	expect.eq(sections[1].Items[1].Name, "Color")
	expect.eq(sections[4].Items[1].Name, "Loose")

	const custom = ExplorerTypes.Group({
		info("A", "string", { Category = "Second" }),
		info("B", "string", { Category = "First" }),
	}, { "First", "Second" })
	expect.eq(custom[1].Category, "First")
	expect.eq(custom[2].Category, "Second")
end)

test("explorer types · validateAttributeName enforces Roblox naming rules and custom messages", function()
	expect.eq(ExplorerTypes.NAME_LIMIT, 100)
	expect.eq(ExplorerTypes.ValidateAttributeName("Speed_2.A-1/x"), nil)
	expect(ExplorerTypes.ValidateAttributeName("") ~= nil, "empty rejected")
	expect(ExplorerTypes.ValidateAttributeName("has space") ~= nil, "spaces rejected")
	expect(ExplorerTypes.ValidateAttributeName("RBXThing") ~= nil, "RBX prefix rejected")
	expect(ExplorerTypes.ValidateAttributeName(string.rep("a", 101)) ~= nil, "at most 100")

	const customStrings = {
		NameEmpty = "Empty!",
		TooLong = function(limit: number): string
			return `Max {limit}`
		end,
		NameCharacters = "Bad chars!",
		NameReserved = "Reserved!",
	}
	expect.eq(ExplorerTypes.ValidateAttributeName("", customStrings), "Empty!")
	expect.eq(ExplorerTypes.ValidateAttributeName(string.rep("a", 101), customStrings), "Max 100")
	expect.eq(ExplorerTypes.ValidateAttributeName("bad name", customStrings), "Bad chars!")
	expect.eq(ExplorerTypes.ValidateAttributeName("RBXFoo", customStrings), "Reserved!")
end)

test("flux inspect · barrel, Interfacer.Compat datatypes, and Testing seam registry", function()
	expect(InterfacerInspect.Interfacer ~= nil)
	expect(InterfacerInspect.Interfacer.Compat == Compat)
	expect.eq((InterfacerInspect :: any).Testing, nil, "Testing is internal to test suites")
	expect.eq((InterfacerInspect :: any).PropertySections, nil, "PropertySections merged into ExplorerTypes")
	expect(InterfacerInspect.ValueTypes ~= nil)
	expect(InterfacerInspect.ExplorerTypes ~= nil)
	expect(InterfacerInspect.InstanceTree ~= nil)
	expect(InterfacerInspect.InstanceProperties ~= nil)

	for _, name in
		{
			"Color3",
			"UDim",
			"UDim2",
			"Vector2",
			"Vector3",
			"CFrame",
			"Rect",
			"NumberRange",
			"Font",
			"TweenInfo",
			"Enum",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"NumberSequence",
			"NumberSequenceKeypoint",
		}
	do
		expect(Compat[name] ~= nil, `Compat exposes {name}`)
	end

	const order = {}
	Testing.Register("SpecFirst", {
		Reset = function()
			table.insert(order, "first")
		end,
		ping = function()
			return "ok"
		end,
	})
	Testing.Register("SpecSecond", {
		Reset = function()
			table.insert(order, "second")
		end,
	})
	expect.eq(Testing.Has("SpecFirst"), true)
	expect.eq(Testing.Has("SpecMissing"), false)
	expect.eq(Testing.Seam("SpecFirst").ping(), "ok")
	expect.throws(function()
		Testing.Seam("SpecMissing")
	end)
	Testing.Reset()
	expect.eq(order, { "second", "first" }, "resets run in reverse registration order")
end)

test("explorer types · merge intersects numeric type.name independent of selection order", function()
	const doubleType = { Kind = "number", Name = "double" }
	const floatType = { Kind = "number", Name = "float" }
	const intType = { Kind = "number", Name = "int", Integer = true }
	const int64Type = { Kind = "number", Name = "int64", Integer = true }

	const mergedDF = ExplorerTypes.Merge({
		{ info("Speed", "number", { Type = doubleType }) },
		{ info("Speed", "number", { Type = floatType }) },
	})
	const mergedFD = ExplorerTypes.Merge({
		{ info("Speed", "number", { Type = floatType }) },
		{ info("Speed", "number", { Type = doubleType }) },
	})
	expect.eq(mergedDF[1].Type.Name, "float", "double + float tightens to float")
	expect.eq(mergedFD[1].Type.Name, "float", "float + double stays float")
	expect.eq(doubleType.Name, "double", "input double ValueType is not mutated")
	expect.eq(
		InterfacerInspect.ValueTypes.Parse("1e39", mergedDF[1].Type),
		false,
		"merged double+float enforces 32-bit float range"
	)
	expect.eq(
		InterfacerInspect.ValueTypes.Parse("1e39", mergedFD[1].Type),
		false,
		"merged float+double enforces 32-bit float range"
	)

	const mergedDD = ExplorerTypes.Merge({
		{ info("Precise", "number", { Type = doubleType }) },
		{ info("Precise", "number", { Type = { Kind = "number", Name = "double" } }) },
	})
	expect.eq(mergedDD[1].Type.Name, "double", "matching double preserves name")
	expect.eq(InterfacerInspect.ValueTypes.Parse("1e39", mergedDD[1].Type), true, "double+double allows values > float32 max")

	const mergedIntDiff = ExplorerTypes.Merge({
		{ info("Id", "number", { Type = intType }) },
		{ info("Id", "number", { Type = int64Type }) },
	})
	expect.eq(mergedIntDiff[1].Type.Name, nil, "differing non-float numeric names clear type.name")
	expect.eq(mergedIntDiff[1].Type.Integer, true)

	const mergedIntFloat = ExplorerTypes.Merge({
		{ info("Mixed", "number", { Type = intType }) },
		{ info("Mixed", "number", { Type = floatType }) },
	})
	expect.eq(mergedIntFloat[1].Type.Name, "float", "int + float tightens name to float")
	expect.eq(mergedIntFloat[1].Type.Integer, true, "int + float preserves integer constraint")
end)
