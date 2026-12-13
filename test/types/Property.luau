--!strict
--[[
	Compile-time checks for `Interfacer.Property`, `Interfacer.Attribute`, `Interfacer.Tag`, `Interfacer.Changed`, `Interfacer.Ref`, and `Interfacer.Clean`: a
	property node takes the property's type, `Interfacer.Tag(inst, name)` gives `boolean`, `Interfacer.Attribute(inst, name)` gives
	`any`, and directive helpers type-check their arguments strictly. Lint type-checks this file; it is never run.
]]

const Interfacer = require("../../src")

const box = Instance.new("TextBox")

const text: Interfacer.Node<string> = Interfacer.Property(box, "Text")
const size: Interfacer.Node<Vector2> = Interfacer.Property(box, "AbsoluteSize")
const parent: Interfacer.Node<Instance?> = Interfacer.Property(box, "Parent")
const borderMode: Interfacer.Node<Enum.BorderMode> = Interfacer.Property(box, "BorderMode")
const selObj: Interfacer.Node<GuiObject?> = Interfacer.Property(box, "SelectionImageObject")
const tagged: Interfacer.Node<boolean> = Interfacer.Tag(box, "Focused")
const _name: string = Interfacer.Property(box, "Name"):Get()
const _health: number = Interfacer.Attribute(box, "Health"):Get() -- an attribute is `any`
const _terse: string = Interfacer(box, "Text"):Get()

const _attrDir: Interfacer.Directive = Interfacer.Attribute("Kind", "Input")
const _tagDir: Interfacer.Directive = Interfacer.Tag("Focused", true)
const _changedDir: Interfacer.Directive = Interfacer.Changed("Text", function(_v: string) end)
const _cleanDir: Interfacer.Directive = Interfacer.Clean(function() end)

Interfacer.Edit(box)({
	BorderMode = Interfacer.Signal(Enum.BorderMode.Inset),
	SelectionImageObject = Interfacer.Signal(nil :: GuiObject?),
	Interfacer.Attribute("Kind", "Input"),
	Interfacer.Attribute({ Level = 2, Score = Interfacer.Signal(10) }),
	Interfacer.Tag("Static"),
	Interfacer.Tag("Active", Interfacer.Model(Interfacer.Signal(true))),
	Interfacer.Tag({
		"Static2",
		Focused = true,
		Cond = Interfacer.Signal(false),
		Active = Interfacer.Model(Interfacer.Signal(true)),
	}),
	Interfacer.Changed("Text", function(_value: string) end),
	Interfacer.Changed({
		Text = function(_value: string) end,
		AbsoluteSize = function(_value: Vector2) end, -- read-only properties have listeners too
	}),
	Interfacer.Changed.Attribute("Health", function(_value: number) end),
	Interfacer.Changed.Attribute({
		Health = function(_value: number) end,
	}),
	Interfacer.Changed.Tag("Focused", function(_has: boolean) end),
	Interfacer.Changed.Tag({
		Focused = function(_has: boolean) end,
	}),
	FocusLost = function() end, -- signals connect at the top level
})

assert(text:Peek() == box.Text and tagged:Peek() == false and _health == nil)

const unionTarget: TextButton | TextLabel = Instance.new("TextButton")
const unionText: Interfacer.Node<string> = Interfacer.Property(unionTarget, "Text")
Interfacer.Edit(unionTarget)({
	Text = "Union",
})

const dynamicClass: string = "Frame"
const dynamicInst: Instance = Interfacer.New(dynamicClass)({ Name = "Dynamic" })
assert(dynamicInst.Name == "Dynamic")

const Type = require("../../src/Type")

const _mergedFrame: Frame = Interfacer.New("Frame")(Interfacer.Merge({ Name = "Merged" }, { ZIndex = 2 }))
const _mergedFrozen: Frame = Interfacer.New("Frame")(Interfacer.Merge(table.freeze({ Name = "Frozen" }), { ZIndex = 3 }))

const function _checkUnionAndSubclass(
	unionProps: Type.Properties<Frame | TextLabel>,
	btnProps: Type.Properties<TextButton>
)
	const _bg: Interfacer.PropValue<Color3>? = unionProps.BackgroundColor3
	const _text: Interfacer.PropValue<string>? = btnProps.Text
	return _bg, _text
end

const NULLABLE_OWN = {
	Tag = Interfacer.Prop(nil :: string?),
	opt = Interfacer.Prop() :: Interfacer.Reactive<number>?,
}
const nullableOwn, nullableRest =
	Interfacer.Split({ Name = "N", Tag = "abc" } :: Interfacer.Props<"Frame", typeof(NULLABLE_OWN)>, NULLABLE_OWN)
const _tagVal: string? = nullableOwn.Tag
const _optVal: Interfacer.Reactive<number>? = nullableOwn.opt
const _restName: Interfacer.PropValue<string>? = nullableRest.Name

const _onComputed: Interfacer.Node<number> = Interfacer.Computed(Interfacer.On(Interfacer.Signal(1), function(v: number): number
	return v + 1
end))
const _refFrameSignal = Interfacer.Signal(nil :: Frame?)
const _refInstanceSignal = Interfacer.Signal(nil :: Instance?)
const _withTypedRefs = Interfacer.New("Frame")({
	Interfacer.Ref(_refFrameSignal),
	LayoutOrder = _onComputed,
})
const _withInstanceRef = Interfacer.New("Frame")({ Interfacer.Ref(_refInstanceSignal) })
const _withCallbackRef = Interfacer.New("Frame")({
	Interfacer.Ref(function(frame: Frame)
		const _ = frame.BackgroundTransparency
	end),
})
const _tweenCfg: Interfacer.TweenConfig = { Time = 0.25, DelayTime = 0.1 }
const _phase: Interfacer.ClockPhase = "RenderStepped"
const _scaleMode: Interfacer.ScaleMode = "width"
const _bps: Interfacer.Breakpoints = { Phone = 600, Tablet = 900 }
const _respCfg: Interfacer.ResponsiveConfig = {
	Reference = Vector2.new(1920, 1080),
	Mode = "min",
	Min = 0.75,
	Max = 1.5,
	Breakpoints = _bps,
}
const _respPartial: Interfacer.ResponsivePartialConfig = { Mode = "width", Min = 0.5 }

const _layoutList: { Instance } = {}
table.insert(_layoutList, Interfacer.Gradient({}))
table.insert(_layoutList, Interfacer.Stroke({}))
const _hoverCheckFrame = Interfacer.New("Frame")({
	NextSelectionLeft = Interfacer.Computed(function(): GuiObject?
		return nil
	end),
})

type RoleName =
	"primary"
	| "onPrimary"
	| "primaryContainer"
	| "onPrimaryContainer"
	| "secondary"
	| "onSecondary"
	| "secondaryContainer"
	| "onSecondaryContainer"
	| "tertiary"
	| "onTertiary"
	| "surface"
	| "onSurface"
	| "surfaceVariant"
	| "onSurfaceVariant"
	| "outline"
	| "outlineVariant"
	| "error"
	| "onError"

const SPLIT_OWN = Interfacer.Own({
	role = Interfacer.Prop("surface" :: Interfacer.Reactive<RoleName>),
	Color = Interfacer.Prop() :: Interfacer.Reactive<RoleName | Color3>?,
	variant = Interfacer.Prop() :: Interfacer.Reactive<"small" | "medium" | "large" | "center">?,
	Disabled = Interfacer.Prop(false :: Interfacer.Reactive<boolean>),
})
const function _SplitUnionComp(props: Interfacer.Props<"Frame", typeof(SPLIT_OWN)>): Frame
	const own, rest = Interfacer.Split(props, SPLIT_OWN)
	return Interfacer.New("Frame")({
		rest,
		{ Name = own.role },
	})
end

type LargeRole =
	"r01"
	| "r02"
	| "r03"
	| "r04"
	| "r05"
	| "r06"
	| "r07"
	| "r08"
	| "r09"
	| "r10"
	| "r11"
	| "r12"
	| "r13"
	| "r14"
	| "r15"
	| "r16"
	| "r17"
	| "r18"
	| "r19"
	| "r20"
	| "r21"
	| "r22"
	| "r23"
	| "r24"
	| "r25"
	| "r26"
	| "r27"
	| "r28"
	| "r29"
	| "r30"
	| "r31"
	| "r32"
	| "r33"
	| "r34"
	| "r35"
	| "r36"
	| "r37"
	| "r38"
	| "r39"
	| "r40"
	| "r41"
	| "r42"
	| "r43"
	| "r44"
	| "r45"
	| "r46"
	| "r47"
	| "r48"
	| "r49"
	| "r50"
	| "r51"
	| "r52"
	| "r53"
	| "r54"
	| "r55"
	| "r56"
	| "r57"
	| "r58"
	| "r59"
	| "r60"
	| "r61"
	| "r62"
	| "r63"
	| "r64"
	| "r65"
	| "r66"
	| "r67"
	| "r68"
	| "r69"
	| "r70"
	| "r71"
	| "r72"
	| "r73"
	| "r74"
	| "r75"
	| "r76"
	| "r77"
	| "r78"
	| "r79"

const LARGE_CHILD_OWN = Interfacer.Own({
	Color = Interfacer.Prop() :: Interfacer.Reactive<LargeRole | Color3>?,
})
const function _LargeChild(props: Interfacer.Props<"Frame", typeof(LARGE_CHILD_OWN)>): Frame
	const own, rest = Interfacer.Split(props, LARGE_CHILD_OWN)
	return Interfacer.New("Frame")({ rest, { Name = own.Color and "c" or "d" } })
end

const LARGE_OWN = Interfacer.Own({
	Color = Interfacer.Prop() :: Interfacer.Reactive<LargeRole | Color3>?,
	Size = Interfacer.Prop() :: number?,
})
const function _SplitLargeUnionComp(props: Interfacer.Props<"Frame", typeof(LARGE_OWN)>): Frame
	const own, rest = Interfacer.Split(props, LARGE_OWN)
	const _s: number = own.Size or 18
	const _r: Interfacer.PropValue<string>? = rest.Name
	return Interfacer.New("Frame")({
		rest,
		_LargeChild({ Color = own.Color or "r01" :: LargeRole }),
		{ Size = UDim2.fromOffset(_s, _s) },
	})
end

const _singleCleanFrame = Interfacer.New("Frame")({ Interfacer.Clean(function() end) })
const _cleanConn = box.Changed:Connect(function() end)
const _cleanArrayFrame = Interfacer.New("Frame")({
	Interfacer.Clean(function() end, _cleanConn, { function() end }),
})
const _condFlag: boolean = true
const _nestedKids: { Frame } = { Interfacer.New("Frame")({}) }
const _stylePreset = { Name = "Preset" }
const _richChildrenFrame = Interfacer.New("Frame")({
	if _condFlag then Interfacer.New("Frame")({}) else nil,
	_nestedKids,
	_stylePreset,
	table.freeze({ Interfacer.New("Frame")({}) }),
	Interfacer.Find.Child("Title")({ Text = "Hi" }),
	table.freeze({ Name = "FrozenNested" }),
	{ Name = "InlineNested" },
	Interfacer.Merge({ Name = "A" }, { ZIndex = 2 }),
	function(inst: Instance)
		const _ = inst.Name
	end,
	function(frame: Frame)
		const _ = frame.BackgroundTransparency
	end,
})
const _partialBp = Interfacer.Responsive.BreakpointOf({ Breakpoints = { Phone = 500 } })
const SPLIT_OWN_DEF = Interfacer.Own({
	Gap = Interfacer.Prop(8),
	Label = Interfacer.Prop() :: Interfacer.Reactive<string>,
})
const function _SplitOwnOptional(props: Interfacer.Props<"Frame", typeof(SPLIT_OWN_DEF)>?): Frame
	const own, rest = Interfacer.SplitOwn(props, SPLIT_OWN_DEF)
	const _g: number = own.Gap
	const _l: Interfacer.Reactive<string>? = own.Label
	return Interfacer.New("Frame")(rest)
end

-- Dynamic class names, strict Find class selectors, Interfacer.Attribute/tag reads, Interfacer(...) overloads, Model/PropValue, and children
const dynClass: string = "Frame"
const _dynInst: Instance = Interfacer.New(dynClass)({ Name = "Dyn" })
const _findChildClass = Interfacer.Find.ChildClass("TextButton")({ Text = "Go" })
const _findChildIsA = Interfacer.Find.ChildIsA("GuiObject")({ Visible = true })
const _findAncClass = Interfacer.Find.AncestorClass("ScreenGui")({ Enabled = true })
const _findAncIsA = Interfacer.Find.AncestorIsA("BasePart")({ Anchored = true })
const _findDynClass = Interfacer.Find.ChildClass(dynClass)({ Name = "DynFound" })
const dynProp: string = "Name"
const _attrNode: Interfacer.Node<unknown> = Interfacer.Attribute(box, "Title")
const _tagNode: Interfacer.Node<boolean> = Interfacer.Tag(box, "Hot")
const _dynPropNode: Interfacer.Node<unknown> = Interfacer.Property(box, dynProp)
const _fluxNum: Interfacer.Node<number> = Interfacer(42)
const _fluxFn: Interfacer.Node<string> = Interfacer(function()
	return "hi"
end)
const _fluxText: Interfacer.Node<string> = Interfacer(box, "Text")
const _strSig = Interfacer.Signal("hello")
const _boolSig = Interfacer.Signal(true)
const _strModel: Interfacer.Model<string> = Interfacer.Model(_strSig)
const _modelNode: Interfacer.State<string>? = Interfacer.ModelNode(_strModel)
const _propValStatic: Interfacer.PropValue<string> = "static"
const _propValModel: Interfacer.PropValue<string> = _strModel
const _frozenNested = table.freeze({ Name = "FrozenChild" })
const _modelBox = Interfacer.New("TextBox")({
	Text = _strModel,
	Interfacer.Tag("Active", Interfacer.Model(_boolSig)),
	Interfacer.New("Frame")({}),
	function(inst: TextBox)
		inst.Name = "Actioned"
	end,
	_frozenNested,
	{ { Interfacer.New("Folder")({}) }, Interfacer.New("Frame")({}) },
	Interfacer.Portal(Interfacer.New("Folder")({}), Interfacer.New("Frame")({})),
	Interfacer.Find.ChildClass("Frame")({ Name = "FoundChild" }),
	Interfacer.Padding({ x = 12, Top = 8, Bottom = 8 }),
})

return {
	text,
	size,
	parent,
	borderMode,
	selObj,
	tagged,
	_attrDir,
	_tagDir,
	_changedDir,
	_cleanDir,
	unionText,
	_mergedFrame,
	_mergedFrozen,
	_checkUnionAndSubclass,
	_tagVal,
	_optVal,
	_restName,
	_withTypedRefs,
	_withInstanceRef,
	_withCallbackRef,
	_onComputed,
	_tweenCfg,
	_phase,
	_scaleMode,
	_bps,
	_respCfg,
	_respPartial,
	_layoutList,
	_hoverCheckFrame,
	_SplitUnionComp,
	_SplitLargeUnionComp,
	_singleCleanFrame,
	_partialBp,
	_SplitOwnOptional,
	_dynInst,
	_findChildClass,
	_findChildIsA,
	_findAncClass,
	_findAncIsA,
	_findDynClass,
	_attrNode,
	_tagNode,
	_dynPropNode,
	_fluxNum,
	_fluxFn,
	_fluxText,
	_modelNode,
	_propValStatic,
	_propValModel,
	_modelBox,
}
