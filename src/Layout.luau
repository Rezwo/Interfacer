--!strict
--!optimize 2
--[[
Layout instance helpers with reactive arguments: `padding`, `corner`, `stroke`, `list`, `grid`, `flex`, `scale`,
`gradient`, `aspectRatio`, `sizeConstraint`, `textSizeConstraint`, and `shadow`. Each helper is exported directly on `Interfacer`.

```luau
Interfacer.New "Frame" { Interfacer.List { Gap = 8, Align = "center" }, Interfacer.Corner(12) }
```
]]

const Compat = require("./Compat")
const Edit = require("./Edit")
const Graph = require("./Graph")

const Construct: (className: string, props: Props) -> any = Edit._internal.Construct
const CleanDir = Edit.Clean
const Typeof, Warn = Compat.TypeOf, Compat.Warn
const Computed, IsDynamic, IsNode, New = Graph.Computed, Graph._internal.IsDynamic, Graph.IsNode, Graph._internal.New
const Read: (source: any) -> any = Graph.Read

--- @ignore
type Props = { [any]: any }
--- @ignore
type EnumMap = { [string]: EnumItem }
--- @ignore
export type Reactive<T> = Graph.Reactive<T>

--[[
Pixel or `UDim` length accepted by layout and padding helpers (`number` resolves as pixel offset).
]]
export type Length = number | UDim

--[[
Static or reactive `Length` accepted by layout helper properties.
]]
export type ReactiveLength = Reactive<number> | Reactive<UDim>

--[[
Static side-based inset table accepted by `Interfacer.Padding`.
]]
export type Insets = { Top: Length?, Bottom: Length?, Left: Length?, Right: Length?, x: Length?, y: Length? }

--[[
Short alignment keyword (`"start"`, `"center"`, or `"end"`) accepted by `Interfacer.List`, `Interfacer.Grid`, and `Interfacer.Flex`.
]]
export type Align = "start" | "center" | "end"

--[[
Extended flex alignment keyword accepted by `Interfacer.List`.
]]
export type FlexAlign = Align | "between" | "around" | "evenly" | "stretch" | "fill" | "none"

--[[
Line cross-axis alignment keyword accepted by `Interfacer.List` and `Interfacer.Flex`.
]]
export type LineAlign = Align | "stretch" | "automatic"

--[[
Layout axis direction (`"x"` or `"y"`) accepted by `Interfacer.List` and `Interfacer.Grid`.
]]
export type Direction = "x" | "y"

--[[
Flex sizing mode keyword accepted by `Interfacer.Flex`.
]]
export type FlexMode = "fill" | "grow" | "shrink" | "none" | "custom"

--[[
Configuration table for `Interfacer.Flex` (`UIFlexItem`).
]]
export type FlexConfig = {
	Mode: Reactive<FlexMode | Enum.UIFlexMode>?,
	Grow: Reactive<number>?,
	Shrink: Reactive<number>?,
	LineAlign: Reactive<LineAlign | Enum.ItemLineAlignment>?,
}

--[[
Side-based static or reactive padding configuration table for `Interfacer.Padding` (`UIPadding`).
]]
export type PaddingSides = {
	Top: ReactiveLength?,
	Bottom: ReactiveLength?,
	Left: ReactiveLength?,
	Right: ReactiveLength?,
	x: ReactiveLength?,
	y: ReactiveLength?,
}

--[[
Configuration table for `Interfacer.List` (`UIListLayout`).
]]
export type ListConfig = {
	Gap: ReactiveLength?,
	Direction: Reactive<Direction | Enum.FillDirection>?,
	Align: Reactive<FlexAlign>?,
	Justify: Reactive<FlexAlign>?,
	HorizontalAlign: Reactive<FlexAlign | Enum.HorizontalAlignment | Enum.UIFlexAlignment>?,
	VerticalAlign: Reactive<FlexAlign | Enum.VerticalAlignment | Enum.UIFlexAlignment>?,
	LineAlign: Reactive<LineAlign | Enum.ItemLineAlignment>?,
	Wraps: Reactive<boolean>?,
}

--[[
Configuration table for `Interfacer.Grid` (`UIGridLayout`).
]]
export type GridConfig = {
	Cell: Reactive<number | Vector2 | UDim2>?,
	Gap: Reactive<number | Vector2 | UDim2>?,
	Fill: Reactive<Direction | Enum.FillDirection>?,
	Align: Reactive<Align | Enum.HorizontalAlignment | Enum.VerticalAlignment>?,
	Justify: Reactive<Align | Enum.HorizontalAlignment | Enum.VerticalAlignment>?,
	MaxCells: Reactive<number>?,
}

--[[
Configuration table for `Interfacer.Stroke` (`UIStroke`).
]]
export type StrokeConfig = {
	Thickness: Reactive<number>?,
	Color: Reactive<Color3>?,
	Transparency: Reactive<number>?,
	Mode: Reactive<"contextual" | "border" | Enum.ApplyStrokeMode>?,
	Joins: Reactive<"round" | "bevel" | "miter" | Enum.LineJoinMode>?,
	Position: Reactive<"inner" | "center" | "outer" | Enum.BorderStrokePosition>?,
	Offset: Reactive<number | UDim>?,
	Sizing: Reactive<"fixed" | "scaled" | Enum.StrokeSizingMode>?,
}

--[[
Corner radius configuration table for `Interfacer.Corner` (`UICorner`), accepting uniform or per-corner overrides.
]]
export type CornerSides = {
	Radius: ReactiveLength?,
	TopLeft: ReactiveLength?,
	TopRight: ReactiveLength?,
	BottomLeft: ReactiveLength?,
	BottomRight: ReactiveLength?,
	Top: ReactiveLength?,
	Bottom: ReactiveLength?,
	Left: ReactiveLength?,
	Right: ReactiveLength?,
}

--[[
Configuration table for `Interfacer.Gradient` (`UIGradient`).
]]
export type GradientConfig = {
	Color: Reactive<Color3 | ColorSequence | { Color3 } | { ColorSequenceKeypoint }>?,
	Transparency: Reactive<number | NumberSequence | { number } | { NumberSequenceKeypoint }>?,
	Rotation: Reactive<number>?,
	Offset: Reactive<Vector2>?,
	Enabled: Reactive<boolean>?,
	Type: Reactive<"linear" | "radial" | "conical" | "elliptical" | Enum.GradientType>?,
	Scale: Reactive<number>?,
	TileMode: Reactive<"clamp" | "repeat" | "mirror" | Enum.GradientTileMode>?,
}

--[[
Configuration table for `Interfacer.SizeConstraint` (`UISizeConstraint`).
]]
export type SizeConstraintConfig = {
	Min: Reactive<Vector2>?,
	Max: Reactive<Vector2>?,
	MinWidth: Reactive<number>?,
	MinHeight: Reactive<number>?,
	MaxWidth: Reactive<number>?,
	MaxHeight: Reactive<number>?,
}

--[[
Configuration table for `Interfacer.TextSizeConstraint` (`UITextSizeConstraint`).
]]
export type TextSizeConstraintConfig = { Min: Reactive<number>?, Max: Reactive<number>? }

--[[
Configuration table for `Interfacer.Shadow` (`UIShadow`).
]]
export type ShadowConfig = {
	BlurRadius: ReactiveLength?,
	Color: Reactive<Color3>?,
	Transparency: Reactive<number>?,
	Offset: Reactive<number | Vector2 | UDim2>?,
	Spread: Reactive<number | Vector2 | UDim2>?,
	Mode: Reactive<"shape" | "text" | Enum.ApplyShadowMode>?,
	Inset: Reactive<boolean>?,
	ShowBehindParent: Reactive<boolean>?,
	ZIndex: Reactive<number>?,
	Enabled: Reactive<boolean>?,
}

const EMPTY: any = table.freeze({})
const WarnedEnums: { [string]: boolean }, FLEX_ITEMS: { [EnumItem]: true }, E: { [string]: EnumMap } = {}, {}, {}
const ENUM_SPECS: { [string]: string } = {
	Dir = "FillDirection:x=Horizontal,y=Vertical",
	HAlign = "HorizontalAlignment:start=Left,center=Center,end=Right",
	VAlign = "VerticalAlignment:start=Top,center=Center,end=Bottom",
	FlexAlign = "UIFlexAlignment:none=None,fill=Fill,stretch=Fill,between=SpaceBetween,around=SpaceAround,evenly=SpaceEvenly",
	LineAlign = "ItemLineAlignment:automatic=Automatic,start=Start,center=Center,end=End,stretch=Stretch",
	FlexMode = "UIFlexMode:fill=Fill,grow=Grow,shrink=Shrink,none=None,custom=Custom",
	AspectType = "AspectType:fit=FitWithinMaxSize,scale=ScaleWithParentSize",
	DomAxis = "DominantAxis:width=Width,height=Height",
	StrokeMode = "ApplyStrokeMode:contextual=Contextual,border=Border",
	LineJoin = "LineJoinMode:round=Round,bevel=Bevel,miter=Miter",
	StrokePos = "BorderStrokePosition:inner=Inner,center=Center,outer=Outer",
	StrokeSize = "StrokeSizingMode:fixed=FixedSize,scaled=ScaledSize",
	GradType = "GradientType:linear=Linear,radial=Radial,conical=Conical,elliptical=Elliptical",
	GradTile = "GradientTileMode:clamp=Clamp,repeat=Repeat,mirror=Mirror",
	ShadowMode = "ApplyShadowMode:shape=Shape,text=Text",
}
local CachedEnum: any = false
local ZERO_UDIM: any, ZERO_UDIM2: any, DEF_CORNER: any, DEF_CELL: any, DEF_CELL_PAD: any, SORT_ORDER: any

const function EnsureEnv(Caller: string)
	Compat.RequireRoblox(Caller)
	const EnumLib: any = Compat.Enum
	if CachedEnum == EnumLib then
		return
	end
	CachedEnum = EnumLib
	ZERO_UDIM, ZERO_UDIM2, DEF_CORNER = Compat.UDim.new(), Compat.UDim2.new(), Compat.UDim.new(0, 8)
	DEF_CELL, DEF_CELL_PAD, SORT_ORDER =
		Compat.UDim2.fromOffset(100, 100), Compat.UDim2.fromOffset(5, 5), EnumLib.SortOrder.LayoutOrder
	for Key, Spec in ENUM_SPECS do
		const GrpName, Entries = string.match(Spec, "^([^:]+):(.+)$")
		const Grp, Map: EnumMap = if GrpName then EnumLib[GrpName] else nil, {}
		if Grp ~= nil and Entries ~= nil then
			for Alias, Member in string.gmatch(Entries, "([^=,]+)=([^=,]+)") do
				Map[Alias] = Grp[Member]
			end
		end
		E[Key] = Map
	end
	table.clear(FLEX_ITEMS)
	for _, Item in E.FlexAlign do
		FLEX_ITEMS[Item] = true
	end
end
const function ResolveEnum(Map: EnumMap, ValueLocal: any, Label: string): any
	if ValueLocal == nil or type(ValueLocal) ~= "string" then
		return ValueLocal
	end
	const Mapped = Map[ValueLocal]
	if Mapped == nil and not WarnedEnums[`{Label}:{ValueLocal}`] then
		WarnedEnums[`{Label}:{ValueLocal}`] = true
		Warn(`[Interfacer] unknown {Label} "{ValueLocal}"; falling back to default`)
	end
	return Mapped
end
const function EnumProp(Map: EnumMap, ValueLocal: any, Label: string, Default: EnumItem?): any
	if ValueLocal == nil or Default == nil then
		return nil
	elseif IsDynamic(ValueLocal) then
		return function()
			return ResolveEnum(Map, Read(ValueLocal), Label) or Default
		end
	end
	return ResolveEnum(Map, ValueLocal, Label) or Default
end
const function ToUDim(V: any): UDim
	return if type(V) == "number" then (if V == 0 and ZERO_UDIM then ZERO_UDIM else Compat.UDim.new(0, V)) else V
end
const function ToFlexAlign(V: any): EnumItem?
	return if type(V) == "string" then E.FlexAlign[V] elseif FLEX_ITEMS[V] then V else nil
end
const function IsCfgTable(V: any): boolean
	return type(V) == "table" and Typeof(V) ~= "EnumItem"
end
const function ToUDim2(V: any): UDim2
	const K = Typeof(V)
	if K == "Vector2" then
		return if V.X == 0 and V.Y == 0 and ZERO_UDIM2 then ZERO_UDIM2 else Compat.UDim2.fromOffset(V.X, V.Y)
	elseif K == "number" then
		return if V == 0 and ZERO_UDIM2 then ZERO_UDIM2 else Compat.UDim2.fromOffset(V, V)
	end
	return V
end
const function MapProp(ValueLocal: any, Default: any, Convert: ((any) -> any)?): any
	if ValueLocal == nil then
		return nil
	elseif IsDynamic(ValueLocal) then
		return function()
			const V = Read(ValueLocal)
			return if V == nil and Default ~= nil then Default elseif Convert then Convert(V) else V
		end
	end
	return if Convert then Convert(ValueLocal) else ValueLocal
end
const function FirstUDim(A: any, B: any, C: any, D: any): any
	const function Eval(): UDim
		const V1 = Read(A)
		const V2 = if V1 ~= nil then V1 else Read(B)
		const V3 = if V2 ~= nil then V2 else Read(C)
		const V4 = if V3 ~= nil then V3 else Read(D)
		return ToUDim(if V4 == nil then 0 else V4)
	end
	return if IsDynamic(A) or IsDynamic(B) or IsDynamic(C) or IsDynamic(D) then Eval else Eval()
end
const function ToSequence(V: any, SeqT: string, LeafT: string, KpT: string, KpLib: any, SeqLib: any, Empty: any): any
	const K = Typeof(V)
	if K == SeqT then
		return V
	elseif K == LeafT then
		return SeqLib.new(V)
	elseif K == "table" and #V > 0 then
		const Count = #V
		if Typeof(V[1]) == KpT then
			return if Count == 1 then SeqLib.new(V[1].Value) else SeqLib.new(V)
		elseif Count == 1 then
			return SeqLib.new(V[1])
		end
		const Kps = table.create(Count)
		for Index, Item in V do
			Kps[Index] = KpLib.new((Index - 1) / (Count - 1), Item)
		end
		return SeqLib.new(Kps)
	end
	return SeqLib.new(Empty)
end
const function AxisPair(Vec: any, XLocal: any, YLocal: any, Fb: number): any
	if Vec == nil and XLocal == nil and YLocal == nil then
		return nil
	end
	const function Eval(): Vector2
		const Base, W, H = Read(Vec), Read(XLocal), Read(YLocal)
		return Compat.Vector2.new(
			if W ~= nil then W elseif Base ~= nil then Base.X else Fb,
			if H ~= nil then H elseif Base ~= nil then Base.Y else Fb
		)
	end
	return if IsDynamic(Vec) or IsDynamic(XLocal) or IsDynamic(YLocal) then Eval else Eval()
end
const function AxisAlign(
	Dir: any,
	AlignLocal: any,
	Justify: any,
	Axis: Direction,
	Map: EnumMap,
	Pinned: any?,
	Label: string?,
	AllowFlex: boolean
): (any, any)
	if Pinned == nil and AlignLocal == nil and Justify == nil then
		return nil, nil
	end
	local ReactiveLocal: boolean?
	if Pinned ~= nil then
		ReactiveLocal = IsDynamic(Pinned)
	elseif IsDynamic(Dir) then
		ReactiveLocal = true
	else
		const A = if (Axis == "x") == (Dir == E.Dir.x) then Justify else AlignLocal
		if A ~= nil then
			ReactiveLocal = IsDynamic(A)
		end
	end
	if ReactiveLocal == nil then
		return nil, nil
	end
	const function ReadPair(): (any, string)
		if Pinned ~= nil then
			const Ov = Read(Pinned)
			if Ov ~= nil then
				return Ov, Label :: string
			end
		end
		const IsMain = (Axis == "x") == (Read(Dir) == E.Dir.x)
		return if IsMain then Read(Justify) else Read(AlignLocal), if IsMain then "justify" else "align"
	end
	if ReactiveLocal then
		return function()
			const V, Source = ReadPair()
			return if AllowFlex and ToFlexAlign(V) ~= nil then Map.start else ResolveEnum(Map, V, Source) or Map.start
		end,
			if AllowFlex
				then function()
					return ToFlexAlign((ReadPair())) or E.FlexAlign.none
				end
				else nil
	end
	const V, Source = ReadPair()
	const FlexLocal = if AllowFlex then ToFlexAlign(V) else nil
	if FlexLocal ~= nil then
		return Map.start, FlexLocal
	elseif not AllowFlex and V == nil then
		return nil, nil
	end
	return ResolveEnum(Map, V, Source) or (if AllowFlex then nil else Map.start), nil
end
const function BindDirection(Raw: any, Label: string, Fb: EnumItem, Properties: Props): any
	if IsDynamic(Raw) then
		const Node = Computed(function(): EnumItem
			return ResolveEnum(E.Dir, Read(Raw), Label) or Fb
		end)
		Properties[1], Properties.FillDirection = CleanDir(Node), Node
		return Node
	elseif Raw ~= nil then
		const R = ResolveEnum(E.Dir, Raw, Label)
		Properties.FillDirection = if Label == "fill" then (R or Fb) else R
		return Properties.FillDirection
	end
	return if Label == "fill" then Fb else nil
end

const PADDING_SIDES: { [string]: { string } } = {
	PaddingTop = { "Top", "y" },
	PaddingBottom = { "Bottom", "y" },
	PaddingLeft = { "Left", "x" },
	PaddingRight = { "Right", "x" },
}

const Layout = {}

--[[
Creates a [`UIPadding`](https://create.roblox.com/docs/reference/engine/classes/UIPadding) from a single length, a
`{ top, bottom, left, right, x, y }` table, or a reactive source. Plain numbers resolve as pixel offsets.
]]
function Layout.Padding(ValueLocal: Reactive<Length | PaddingSides>): UIPadding
	EnsureEnv("Interfacer.Padding")
	const Properties: Props = {}
	if IsDynamic(ValueLocal) then
		const Source: any = New(ValueLocal :: any)
		for Property, Pair in PADDING_SIDES do
			const Field, Axis = Pair[1], Pair[2]
			Properties[Property] = function()
				const V = Read(Source)
				if Typeof(V) == "table" then
					const S = Read(V[Field])
					const R = if S ~= nil then S else Read(V[Axis])
					return ToUDim(if R == nil then 0 else R)
				end
				return if V == nil then ZERO_UDIM else ToUDim(V)
			end
		end
		if Source ~= ValueLocal then
			Properties[1] = CleanDir(Source)
		end
	elseif Typeof(ValueLocal) == "table" then
		const S: any = ValueLocal
		for Property, Pair in PADDING_SIDES do
			if S[Pair[1]] ~= nil or S[Pair[2]] ~= nil then
				Properties[Property] = FirstUDim(S[Pair[1]], S[Pair[2]], nil, nil)
			end
		end
	else
		const SideLocal = ToUDim(ValueLocal)
		Properties.PaddingTop, Properties.PaddingBottom, Properties.PaddingLeft, Properties.PaddingRight =
			SideLocal, SideLocal, SideLocal, SideLocal
	end
	return Construct("UIPadding", Properties)
end
--[[
Creates a [`UICorner`](https://create.roblox.com/docs/reference/engine/classes/UICorner) from an offset pixel radius, a
[`UDim`](https://create.roblox.com/docs/reference/engine/datatypes/UDim), or a per-corner
`{ topLeft, topRight, bottomLeft, bottomRight, top, bottom, left, right, radius }` table.
]]
function Layout.Corner(Radius: ReactiveLength | CornerSides?): UICorner
	EnsureEnv("Interfacer.Corner")
	const R: any = Radius
	if type(Radius) == "table" and not IsNode(Radius) and R.Offset == nil then
		return Construct("UICorner", {
			TopLeftRadius = FirstUDim(R.TopLeft, R.Top, R.Left, R.Radius),
			TopRightRadius = FirstUDim(R.TopRight, R.Top, R.Right, R.Radius),
			BottomLeftRadius = FirstUDim(R.BottomLeft, R.Bottom, R.Left, R.Radius),
			BottomRightRadius = FirstUDim(R.BottomRight, R.Bottom, R.Right, R.Radius),
		})
	end
	return Construct("UICorner", { CornerRadius = MapProp(Radius, DEF_CORNER, ToUDim) })
end
--[[
Creates a [`UIStroke`](https://create.roblox.com/docs/reference/engine/classes/UIStroke) with static or reactive
`thickness`, `color`, `transparency`, `mode`, `joins`, `position`, `offset`, and `sizing`.
]]
function Layout.Stroke(Config: StrokeConfig?): UIStroke
	EnsureEnv("Interfacer.Stroke")
	const C: StrokeConfig = Config or EMPTY
	return Construct("UIStroke", {
		Thickness = C.Thickness,
		Color = C.Color,
		Transparency = C.Transparency,
		BorderOffset = MapProp(C.Offset, ZERO_UDIM, ToUDim),
		ApplyStrokeMode = EnumProp(E.StrokeMode, C.Mode, "strokeMode", E.StrokeMode.contextual),
		LineJoinMode = EnumProp(E.LineJoin, C.Joins, "lineJoin", E.LineJoin.round),
		BorderStrokePosition = EnumProp(E.StrokePos, C.Position, "strokePosition", E.StrokePos.outer),
		StrokeSizingMode = EnumProp(E.StrokeSize, C.Sizing, "strokeSizing", E.StrokeSize.fixed),
	})
end
--[[
Creates a [`UIAspectRatioConstraint`](https://create.roblox.com/docs/reference/engine/classes/UIAspectRatioConstraint)
with `ratio`, `aspectType` (`"fit"` or `"scale"`), and `dominantAxis` (`"width"` or `"height"`).
]]
function Layout.AspectRatio(
	Ratio: Reactive<number>,
	AspectTypeLocal: Reactive<"fit" | "scale" | Enum.AspectType>?,
	DominantAxisLocal: Reactive<"width" | "height" | Enum.DominantAxis>?
): UIAspectRatioConstraint
	EnsureEnv("Interfacer.AspectRatio")
	return Construct("UIAspectRatioConstraint", {
		AspectRatio = Ratio,
		AspectType = EnumProp(E.AspectType, AspectTypeLocal, "aspectType", E.AspectType.fit),
		DominantAxis = EnumProp(E.DomAxis, DominantAxisLocal, "dominantAxis", E.DomAxis.width),
	})
end
--[[
Creates a [`UIListLayout`](https://create.roblox.com/docs/reference/engine/classes/UIListLayout) with
`SortOrder = LayoutOrder` and flexbox-style `gap`, `direction`, `align` (cross-axis), `justify` (main-axis),
`horizontalAlign`, `verticalAlign`, `lineAlign`, and `wraps` options.
]]
function Layout.List(Config: ListConfig?): UIListLayout
	EnsureEnv("Interfacer.List")
	const C: ListConfig = Config or EMPTY
	const Properties: Props = {
		SortOrder = SORT_ORDER,
		Padding = MapProp(C.Gap, ZERO_UDIM, ToUDim),
		Wraps = if IsDynamic(C.Wraps)
			then function()
				return Read(C.Wraps) == true
			end
			else C.Wraps,
		ItemLineAlignment = EnumProp(E.LineAlign, C.LineAlign, "lineAlign", E.LineAlign.automatic),
	}
	const Dir = BindDirection(C.Direction, "direction", E.Dir.y, Properties)
	Properties.HorizontalAlignment, Properties.HorizontalFlex =
		AxisAlign(Dir, C.Align, C.Justify, "x", E.HAlign, C.HorizontalAlign, "horizontalAlign", true)
	Properties.VerticalAlignment, Properties.VerticalFlex =
		AxisAlign(Dir, C.Align, C.Justify, "y", E.VAlign, C.VerticalAlign, "verticalAlign", true)
	return Construct("UIListLayout", Properties)
end
--[[
Creates a [`UIGridLayout`](https://create.roblox.com/docs/reference/engine/classes/UIGridLayout) with
`SortOrder = LayoutOrder` and `cell`, `gap`, `fill`, `align`, `justify`, and `maxCells` options.
Routes `justify` along the `fill` axis and `align` across it (matching `Interfacer.List`), and reroutes automatically when
`fill` is reactive.
]]
function Layout.Grid(Config: GridConfig?): UIGridLayout
	EnsureEnv("Interfacer.Grid")
	const C: GridConfig = Config or EMPTY
	const Properties: Props = {
		SortOrder = SORT_ORDER,
		CellSize = MapProp(C.Cell, DEF_CELL, ToUDim2),
		CellPadding = MapProp(C.Gap, DEF_CELL_PAD, ToUDim2),
		FillDirectionMaxCells = MapProp(C.MaxCells, 0),
	}
	const FillLocal = BindDirection(C.Fill, "fill", E.Dir.x, Properties)
	Properties.HorizontalAlignment = AxisAlign(FillLocal, C.Align, C.Justify, "x", E.HAlign, nil, nil, false)
	Properties.VerticalAlignment = AxisAlign(FillLocal, C.Align, C.Justify, "y", E.VAlign, nil, nil, false)
	return Construct("UIGridLayout", Properties)
end
--[[
Creates a [`UIFlexItem`](https://create.roblox.com/docs/reference/engine/classes/UIFlexItem) from `nil` (`"fill"`), a
numeric `GrowRatio` (`Custom` mode), a preset `"fill"`, `"grow"`, `"shrink"`, `"none"`, or `"custom"` keyword, or a
`{ mode?, grow?, shrink?, lineAlign? }` table.
]]
function Layout.Flex(Config: Reactive<FlexConfig | number | FlexMode | Enum.UIFlexMode>?): UIFlexItem
	EnsureEnv("Interfacer.Flex")
	const Fm, Ila = E.FlexMode, E.LineAlign
	if Config == nil then
		return Construct("UIFlexItem", { FlexMode = Fm.fill })
	elseif type(Config) == "number" then
		return Construct("UIFlexItem", { FlexMode = Fm.custom, GrowRatio = Config })
	elseif IsDynamic(Config) then
		const IsFn = type(Config) == "function"
		const Source = if IsFn then New(Config) else Config
		return Construct("UIFlexItem", {
			if IsFn then CleanDir(Source) else nil,
			FlexMode = function()
				const V = Read(Source)
				if type(V) == "number" then
					return Fm.custom
				elseif IsCfgTable(V) then
					const ModeLocal = Read(V.Mode)
					const R = if ModeLocal ~= nil then ResolveEnum(Fm, ModeLocal, "flexMode") else nil
					return R or (if Read(V.Grow) ~= nil or Read(V.Shrink) ~= nil then Fm.custom else Fm.fill)
				end
				return if V == nil then Fm.fill else ResolveEnum(Fm, V, "flexMode") or Fm.none
			end,
			GrowRatio = function()
				const V = Read(Source)
				return if type(V) == "number" then V elseif IsCfgTable(V) then Read(V.Grow) or 0 else 0
			end,
			ShrinkRatio = function()
				const V = Read(Source)
				return if IsCfgTable(V) then Read(V.Shrink) or 0 else 0
			end,
			ItemLineAlignment = function()
				const V = Read(Source)
				return if IsCfgTable(V)
					then ResolveEnum(Ila, Read(V.LineAlign), "lineAlign") or Ila.automatic
					else Ila.automatic
			end,
		})
	elseif IsCfgTable(Config) then
		const C: FlexConfig = Config :: any
		const DefMode = if C.Grow ~= nil or C.Shrink ~= nil then Fm.custom else Fm.fill
		return Construct("UIFlexItem", {
			FlexMode = if C.Mode == nil then DefMode else EnumProp(Fm, C.Mode, "flexMode", DefMode),
			GrowRatio = MapProp(C.Grow, 0),
			ShrinkRatio = MapProp(C.Shrink, 0),
			ItemLineAlignment = EnumProp(Ila, C.LineAlign, "lineAlign", Ila.automatic),
		})
	end
	return Construct("UIFlexItem", { FlexMode = ResolveEnum(Fm, Config, "flexMode") })
end
--[[
Creates a [`UIScale`](https://create.roblox.com/docs/reference/engine/classes/UIScale) with `Scale` (`1` by default).
]]
function Layout.Scale(ScaleLocal: Reactive<number>?): UIScale
	EnsureEnv("Interfacer.Scale")
	return Construct("UIScale", { Scale = if ScaleLocal == nil then 1 else ScaleLocal })
end
--[[
Creates a [`UIGradient`](https://create.roblox.com/docs/reference/engine/classes/UIGradient) from single values,
evenly spaced stop arrays, or sequences for `color` and `transparency`.
]]
function Layout.Gradient(Config: GradientConfig?): UIGradient
	EnsureEnv("Interfacer.Gradient")
	const C: GradientConfig = Config or EMPTY
	return Construct("UIGradient", {
		Color = MapProp(C.Color, nil, function(V)
			return ToSequence(
				V,
				"ColorSequence",
				"Color3",
				"ColorSequenceKeypoint",
				Compat.ColorSequenceKeypoint,
				Compat.ColorSequence,
				Compat.Color3.new(1, 1, 1)
			)
		end),
		Transparency = MapProp(C.Transparency, nil, function(V)
			return ToSequence(
				V,
				"NumberSequence",
				"number",
				"NumberSequenceKeypoint",
				Compat.NumberSequenceKeypoint,
				Compat.NumberSequence,
				0
			)
		end),
		Rotation = C.Rotation,
		Offset = C.Offset,
		Enabled = C.Enabled,
		Scale = C.Scale,
		Type = EnumProp(E.GradType, C.Type, "gradientType", E.GradType.linear),
		TileMode = EnumProp(E.GradTile, C.TileMode, "gradientTileMode", E.GradTile.clamp),
	})
end
--[[
Creates a [`UISizeConstraint`](https://create.roblox.com/docs/reference/engine/classes/UISizeConstraint) from
`min`/`max` bounds or per-axis `minWidth`, `minHeight`, `maxWidth`, and `maxHeight` overrides.
]]
function Layout.SizeConstraint(Config: SizeConstraintConfig?): UISizeConstraint
	EnsureEnv("Interfacer.SizeConstraint")
	const C: SizeConstraintConfig = Config or EMPTY
	return Construct("UISizeConstraint", {
		MinSize = AxisPair(C.Min, C.MinWidth, C.MinHeight, 0),
		MaxSize = AxisPair(C.Max, C.MaxWidth, C.MaxHeight, math.huge),
	})
end
--[[
Creates a [`UITextSizeConstraint`](https://create.roblox.com/docs/reference/engine/classes/UITextSizeConstraint)
bounding text size between `min` and `max` pixels.
]]
function Layout.TextSizeConstraint(Config: TextSizeConstraintConfig?): UITextSizeConstraint
	EnsureEnv("Interfacer.TextSizeConstraint")
	const C: TextSizeConstraintConfig = Config or EMPTY
	return Construct("UITextSizeConstraint", { MinTextSize = C.Min, MaxTextSize = C.Max })
end
--[[
Creates a [`UIShadow`](https://create.roblox.com/docs/reference/engine/classes/UIShadow) with static or reactive
`blurRadius`, `color`, `transparency`, `offset`, `spread`, `mode` (`"shape"` or `"text"`), `inset`,
`showBehindParent`, `zIndex`, and `enabled`.
]]
function Layout.Shadow(Config: ShadowConfig?): UIShadow
	EnsureEnv("Interfacer.Shadow")
	const C: ShadowConfig = Config or EMPTY
	return Construct("UIShadow", {
		BlurRadius = MapProp(C.BlurRadius, ZERO_UDIM, ToUDim),
		Color = C.Color,
		Transparency = C.Transparency,
		Offset = MapProp(C.Offset, ZERO_UDIM2, ToUDim2),
		Spread = MapProp(C.Spread, ZERO_UDIM2, ToUDim2),
		Mode = EnumProp(E.ShadowMode, C.Mode, "shadowMode", E.ShadowMode.shape),
		Inset = C.Inset,
		ShowBehindParent = if C.ShowBehindParent ~= nil then C.ShowBehindParent else false,
		ZIndex = C.ZIndex,
		Enabled = C.Enabled,
	})
end

return table.freeze(Layout)
