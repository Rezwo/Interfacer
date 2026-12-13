--!strict
--!optimize 2
--[[
Reactive UI library for Roblox and Luau with fine-grained signals, declarative instances, layout, motion,
`Interfacer.Clock`, and `Interfacer.Sync`.

```luau
const count = Interfacer.Signal(0)
const button = Interfacer.New "TextButton" {
	Text = function()
		return `Clicks: {count()}`
	end,
	Activated = function()
		count(count() + 1)
	end,
}
```
]]

const Async = require("./Async")
const Bind = require("./Bind")
const ClockModule = require("./Clock")
const ColorModule = require("./Color")
const CompatModule = require("./Compat")
const Conditional = require("./Conditional")
const Edit = require("./Edit")
const FlagsModule = require("./Flags")
const Frame = require("./Frame")
const Graph = require("./Graph")
const Layout = require("./Layout")
const MotionModule = require("./Motion")
const ResponsiveModule = require("./Responsive")
const StoreModule = require("./Store")
const SyncModule = require("./Sync")
const Type = require("./Type")

Frame.Init()

--[[
Read-only reactive node holding `T` (a computed or effect).
]]
export type Node<T> = Graph.Node<T>
--[[
Writable signal node holding `T`.
]]
export type State<T> = Graph.State<T>
--[[
Alias for `State<T>`: a writable signal node holding `T`.
]]
export type Signal<T> = Graph.State<T>
--[[
Cleanup scope created by `Interfacer.Scope`.
]]
export type Scope = Graph.Scope
--[[
Captured scope runner returned by `Interfacer.Here()`.
]]
export type Here = Graph.Here
--[[
Plain `T`, `Node<T>`, or `() -> T` getter function.
]]
export type Reactive<T> = Graph.Reactive<T>
--[[
Extracts the underlying value type `T` from a `Node<T>`, getter `() -> T`, or plain `T`.
]]
export type Unwrap<T> = Graph.Unwrap<T>
--[[
Owner handle from `Interfacer.GetOwner`, passed to `Interfacer.WithOwner`.
]]
export type Owner = Graph.Owner
--[[
Value that `Interfacer.Cleanup` or `Interfacer.Dispose` can tear down.
]]
export type Cleanable = Graph.Cleanable
--[[
Property table accepted by `Interfacer.New(className)` (typed properties, events, directives, and numeric children), with a
component's own props from `Extra` merged in.
]]
export type Props<ClassName, Extra = {}> = Type.Merge<Type.Properties<Type.Resolve<ClassName>>, Extra>
--[[
Merges component prop table types `Base` and `Extra` (`Extra` overrides matching keys in `Base`).
]]
export type Merge<Base, Extra> = Type.Merge<Base, Extra>
--[[
Any value a property table accepts at a numeric index (`Instance`, node, portal, directive, action callback, or nested
table).
]]
export type Child = Type.Child
--[[
Array of `Child` entries accepted in component props or instance construction tables.
]]
export type Children = Type.Children
--[[
Component function that builds an instance from its props.
]]
export type Component<P, I = Instance> = (props: P) -> I
--[[
`T` with every property optional.
]]
export type Partial<T> = Edit.Partial<T>
--[[
Subset of properties from `T` extracted into a `Interfacer.Split` group `G`.
]]
export type Pick<T, G> = Edit.Pick<T, G>
--[[
Remaining properties of `T` not claimed by `Interfacer.Split` group `G`.
]]
export type Omit<T, G> = Edit.Omit<T, G>
--[[
Portal handle returned by `Interfacer.Portal(target, children)`.
]]
export type Portal = Type.Portal
--[[
Directive descriptor returned by `Interfacer.Attribute`, `Interfacer.Tag`, `Interfacer.Changed`, `Interfacer.Ref`, or `Interfacer.Clean`.
]]
export type Directive = Type.Directive
--[[
Descriptor returned by `Interfacer.Find.*` selectors and embedded as a child entry in `Interfacer.New` or `Interfacer.Edit` tables.
]]
export type Selection = Edit.Selection
--[[
Two-way binding descriptor returned by `Interfacer.Model(signal)` for writable properties, `Interfacer.Attribute` attributes, and
`Interfacer.Tag` entries.
]]
export type Model<T> = Type.Model<T>
--[[
Value accepted by a writable instance property in `Interfacer.New` / `Interfacer.Edit` tables (`Reactive<T> | Model<T>`).
]]
export type PropValue<T> = Type.PropValue<T>
--[[
Unique sentinel key type of `Interfacer.Otherwise` used for catch-all branches in `Interfacer.Switch`.
]]
export type Otherwise = Conditional.Otherwise
--[[
Schema marker returned by `Interfacer.Prop(default)` for optional defaulted component props.
]]
export type DefaultProp<T> = Type.DefaultProp<T>
--[[
Async resource returned by `Interfacer.Async`.
]]
export type Async<T> = Async.Async<T>
--[[
Lifecycle state of an `Async<T>` resource (`"unresolved"`, `"pending"`, `"ready"`, `"refreshing"`, or `"errored"`).
]]
export type AsyncState = Async.AsyncState
--[[
Dynamic-scoped context handle returned by `Interfacer.Context`.
]]
export type Context<T> = Graph.Context<T>
--[[
Keyed O(1) reactive selector returned by `Interfacer.Selector`.
]]
export type Selector<K> = Conditional.Selector<K>
--[[
Reactive spring animation node returned by `Interfacer.Spring`.
]]
export type Spring<T> = MotionModule.Spring<T>
--[[
Reactive tween animation node returned by `Interfacer.Tween`.
]]
export type Tween<T> = MotionModule.Tween<T>
--[[
Table configuration accepted by `Interfacer.Tween` in place of `TweenInfo`.
]]
export type TweenConfig = MotionModule.TweenConfig
--[[
Frame phase accepted by `Interfacer.Clock.connect`.
]]
export type ClockPhase = ClockModule.Phase
--[[
Single-slot timer handle returned by `Interfacer.Clock.slot()`.
]]
export type ClockSlot = ClockModule.Slot
--[[
Network-synchronized signal created on `Interfacer.Sync`.
]]
export type SyncSignal<T = unknown> = SyncModule.SyncSignal<T>
--[[
Target write scope for validated client writes on a `SyncSignal<T>` (`"player"` or `"global"`).
]]
export type SyncWriteScope = SyncModule.SyncWriteScope
--[[
Server-side validation callback for client writes on a `SyncSignal<T>`.
]]
export type SyncValidator<T> = SyncModule.Validator<T>
--[[
Namespace type of `Interfacer.Sync`.
]]
export type SyncNamespace = SyncModule.SyncNamespace
--[[
Read-only cross-runtime datatypes table exposed as `Interfacer.Compat`.
]]
export type Datatypes = CompatModule.Datatypes
--[[
Axis policy used by `Interfacer.Responsive.scale` and `scaleOf`.
]]
export type ScaleMode = ResponsiveModule.ScaleMode
--[[
Viewport width bracket reported by `Interfacer.Responsive.breakpoint`.
]]
export type Breakpoint = ResponsiveModule.Breakpoint
--[[
Pixel width thresholds for `"phone"` and `"tablet"` breakpoints.
]]
export type Breakpoints = ResponsiveModule.Breakpoints
--[[
Global responsive defaults table exposed as `Interfacer.Responsive.config`.
]]
export type ResponsiveConfig = ResponsiveModule.Config
--[[
Per-call override configuration accepted by `Interfacer.Responsive.scaleOf` and `breakpointOf`.
]]
export type ResponsivePartialConfig = ResponsiveModule.PartialConfig
--[[
Most recent input modality reported by `Interfacer.Responsive.input`.
]]
export type Input = ResponsiveModule.Input
--[[
Detected device platform reported by `Interfacer.Responsive.platform`.
]]
export type Platform = ResponsiveModule.Platform
--[[
Player preferred text size reported by `Interfacer.Responsive.textSize`.
]]
export type TextSize = ResponsiveModule.TextSize
--[[
Viewport display size category reported by `Interfacer.Responsive.displaySize`.
]]
export type DisplaySize = ResponsiveModule.DisplaySize
--[[
Pixel or `UDim` length accepted by layout and padding helpers.
]]
export type Length = Layout.Length
--[[
Static or reactive `Length` accepted by layout helper properties.
]]
export type ReactiveLength = Layout.ReactiveLength
--[[
Static side-based inset table accepted by `Interfacer.Padding`.
]]
export type Insets = Layout.Insets
--[[
Short alignment keyword (`"start"`, `"center"`, `"end"`) for layout helpers.
]]
export type Align = Layout.Align
--[[
Extended flex alignment keyword accepted by `Interfacer.List`.
]]
export type FlexAlign = Layout.FlexAlign
--[[
Line cross-axis alignment keyword for `Interfacer.List` and `Interfacer.Flex`.
]]
export type LineAlign = Layout.LineAlign
--[[
Layout axis direction (`"x"` or `"y"`) accepted by `Interfacer.List` and `Interfacer.Grid`.
]]
export type Direction = Layout.Direction
--[[
Flex sizing mode keyword accepted by `Interfacer.Flex`.
]]
export type FlexMode = Layout.FlexMode
--[[
Configuration table for `Interfacer.Flex` (`UIFlexItem`).
]]
export type FlexConfig = Layout.FlexConfig
--[[
Side-based static or reactive padding configuration table for `Interfacer.Padding`.
]]
export type PaddingSides = Layout.PaddingSides
--[[
Corner radius configuration table for `Interfacer.Corner`.
]]
export type CornerSides = Layout.CornerSides
--[[
Configuration table for `Interfacer.List` (`UIListLayout`).
]]
export type ListConfig = Layout.ListConfig
--[[
Configuration table for `Interfacer.Grid` (`UIGridLayout`).
]]
export type GridConfig = Layout.GridConfig
--[[
Configuration table for `Interfacer.Stroke` (`UIStroke`).
]]
export type StrokeConfig = Layout.StrokeConfig
--[[
Configuration table for `Interfacer.Gradient` (`UIGradient`).
]]
export type GradientConfig = Layout.GradientConfig
--[[
Configuration table for `Interfacer.SizeConstraint` (`UISizeConstraint`).
]]
export type SizeConstraintConfig = Layout.SizeConstraintConfig
--[[
Configuration table for `Interfacer.TextSizeConstraint` (`UITextSizeConstraint`).
]]
export type TextSizeConstraintConfig = Layout.TextSizeConstraintConfig
--[[
Configuration table for `Interfacer.Shadow` (`UIShadow`).
]]
export type ShadowConfig = Layout.ShadowConfig

const FluxMT = table.freeze({
	--[[
	Creates a [signal](https://flux.kohl.gg/guide/concepts/signals) (`Interfacer(value)`),
	[computed](https://flux.kohl.gg/guide/concepts/computeds) (`Interfacer(fn)`),
	[instance property node](https://flux.kohl.gg/guide/concepts/signals#binding-from-an-instance-property)
	(`Interfacer(instance, key)`), or
	[event signal node](https://flux.kohl.gg/guide/concepts/signals#bridging-signals) (`Interfacer(signal, initial?)`).
	Returns a strictly typed read-only `Node<T>` under `--!strict`; use `Interfacer.Signal(initial)` when you need a writable
	signal.
	]]
	__call = Bind.Call,
})

const Interfacer = table.freeze(setmetatable({
	Compat = CompatModule.Public,
	Clock = ClockModule.Clock,
	Color = ColorModule.Color,
	--[[
	Mutable table of per-class default properties applied by
	[`Interfacer.New`](https://flux.kohl.gg/guide/roblox/creation#the-flux-new-function).
	]]
	Defaults = Edit.Defaults,
	Find = Edit.Find,
	Flags = FlagsModule,
	Motion = MotionModule.Motion,
	Responsive = ResponsiveModule.Responsive,
	Store = StoreModule.Store,
	--[[
	Network-synchronized signals replicated from the server to clients once per frame. Call `Interfacer.Sync(key, initial?)` to
	create or look up a synced signal, `Interfacer.Sync.get(key)` to look up without creating, `Interfacer.Sync.ready` to wait for
	initial client sync completion, and `Interfacer.Sync.flush()` to send pending changes immediately.
	]]
	Sync = SyncModule.Sync,
	Signal = Graph.Signal,
	Computed = Graph.Computed,
	Effect = Graph.Effect,
	Getter = Graph.Getter,
	Setter = Graph.Setter,
	CreateSignal = Graph.CreateSignal,
	CreateMemo = Graph.CreateMemo,
	CreateEffect = Graph.CreateEffect,
	Scope = Graph.Scope,
	Here = Graph.Here,
	Flush = Graph.Flush,
	Cleanup = Graph.Cleanup,
	Dispose = Graph.Dispose,
	GetOwner = Graph.GetOwner,
	WithOwner = Graph.WithOwner,
	Read = Graph.Read,
	Raw = Graph.Raw,
	Untrack = Graph.Untrack,
	IsNode = Graph.IsNode,
	IsReactive = Graph.IsReactive,
	IsTracking = Graph.IsTracking,
	On = Bind.On,
	Listen = Bind.Listen,
	Context = Graph.Context,
	BindContext = Graph.BindContext,
	Async = Async.New,
	Selector = Conditional.Selector,
	CreateStore = StoreModule.New,
	Split = Edit.Split,
	SplitOwn = Edit.SplitOwn,
	TakeChildren = Edit.TakeChildren,
	Prop = Edit.Prop,
	Own = Edit.Own,
	Merge = Edit.Merge,
	Safe = Graph.Safe,
	Property = Bind.Property,
	Collection = Bind.Collection,
	FromSignal = Bind.FromSignal,
	Model = Bind.Model,
	IsModel = Bind.IsModel,
	ModelNode = Bind.ModelNode,
	Portal = Edit.Portal,
	Attribute = Edit.Attribute,
	Tag = Edit.Tag,
	Changed = Edit.Changed,
	Ref = Edit.Ref,
	Clean = Edit.Clean,
	Show = Conditional.Show,
	ShowKeyed = Conditional.ShowKeyed,
	Switch = Conditional.Switch,
	Otherwise = Conditional.Otherwise,
	Presence = Conditional.Presence,
	Pick = Conditional.Pick,
	Fallback = Conditional.Fallback,
	ForValue = Conditional.ForValue,
	ForIndex = Conditional.ForIndex,
	ForKey = Conditional.ForKey,
	Spring = MotionModule.Spring,
	Tween = MotionModule.Tween,
	Padding = Layout.Padding,
	Corner = Layout.Corner,
	Stroke = Layout.Stroke,
	AspectRatio = Layout.AspectRatio,
	List = Layout.List,
	Grid = Layout.Grid,
	Flex = Layout.Flex,
	Scale = Layout.Scale,
	Gradient = Layout.Gradient,
	SizeConstraint = Layout.SizeConstraint,
	TextSizeConstraint = Layout.TextSizeConstraint,
	Shadow = Layout.Shadow,
	Mount = Edit.Mount,
	Edit = Edit.Edit,
	New = Edit.New,
}, FluxMT))

--[[
Exact type of the `Interfacer` module table (`typeof(Interfacer)`), including its `__call` metatable.
]]
export type Namespace = typeof(Interfacer)

return Interfacer
