--!strict
--[[
	Compile-fail checks for the InterfacerPrimitives barrel. Lint requires a type error on each marked line.
]]

const InterfacerPrimitives = require("../../../../../src/Primitives")

-- Touch a real export first so missing-key checks stay active across large barrel tables.
const _helper = InterfacerPrimitives.LayerHost.nonexistent -- expect-error: LayerHost has no such member
const _missing = InterfacerPrimitives.nonexistent -- expect-error: barrel has no such export
const _noMaterial = InterfacerPrimitives.Material -- expect-error: Material does not exist here
const _noTheme = InterfacerPrimitives.Theme -- expect-error: Theme belongs in Material, not InterfacerPrimitives
const _noTesting = InterfacerPrimitives.Testing -- expect-error: Testing is internal and not exported on the public barrel
const _noCompat = InterfacerPrimitives.Compat -- expect-error: Compat was removed; use Interfacer.Compat
const _noPresence = InterfacerPrimitives.Presence -- expect-error: Presence was removed
const _noFocusPressed = InterfacerPrimitives.Focus.Pressed -- expect-error: Focus.pressed lives on Testing seam
const _noLayerHostMeasure = InterfacerPrimitives.LayerHost.Measure -- expect-error: pruned Geometry re-export from LayerHost
const _noLayerHostDisplay = InterfacerPrimitives.LayerHost.ProvideDisplay -- expect-error: provideDisplay moved to Testing
const _noDragPointer = InterfacerPrimitives.Drag.pointer -- expect-error: pruned Pointer re-export from Drag

const _noChildren = InterfacerPrimitives.Children -- expect-error: Children moved to Interfacer.TakeChildren
const _noClockSlot = InterfacerPrimitives.ClockSlot -- expect-error: ClockSlot moved to Interfacer.Clock.slot
const _noHere = InterfacerPrimitives.Here -- expect-error: Here moved to Interfacer.Here
const _noSurfaceFade = InterfacerPrimitives.SurfaceFade -- expect-error: SurfaceFade moved up to Material
const _noSearch = InterfacerPrimitives.Search -- expect-error: Search moved up to Material
const _noTransient = InterfacerPrimitives.Transient -- expect-error: Transient moved up to Material
const _noOverlayGroup = InterfacerPrimitives.OverlayGroup -- expect-error: OverlayGroup folded into Overlay
const _noSelectionImage = InterfacerPrimitives.SelectionImage -- expect-error: SelectionImage folded into Focus
const _noPathGuard = InterfacerPrimitives.PathGuard -- expect-error: PathGuard moved up to Material
const _noInsetSpace = InterfacerPrimitives.Overlay.insetSpace -- expect-error: insetSpace moved up to Material
const _noHotkeyRecorder = InterfacerPrimitives.Hotkeys.recorder -- expect-error: Hotkeys.recorder moved up to material-tools
const _noWindowMinimized = InterfacerPrimitives.WindowManager.Minimized -- expect-error: WindowManager has no minimized presenter

-- Deleted non-UI utilities and absorbed standalone modules
const _noUserLookup = InterfacerPrimitives.UserLookup -- expect-error: UserLookup was removed
const _noFuzzy = InterfacerPrimitives.Fuzzy -- expect-error: Fuzzy was removed
const _noDateMath = InterfacerPrimitives.DateMath -- expect-error: DateMath was removed
const _noFrameBudget = InterfacerPrimitives.FrameBudget -- expect-error: FrameBudget was removed
const _noVariants = InterfacerPrimitives.Variants -- expect-error: Variants was removed
const _noFormat = InterfacerPrimitives.Format -- expect-error: Format was removed
const _noSecondary = InterfacerPrimitives.Secondary -- expect-error: Secondary folded into Pressable.secondary
const _noValueList = InterfacerPrimitives.ValueList -- expect-error: ValueList folded into Controllable.list
const _noDraft = InterfacerPrimitives.Draft -- expect-error: Draft folded into Controllable.draft
const _noFocusScope = InterfacerPrimitives.FocusScope -- expect-error: FocusScope folded into Focus.scope
const _noFocusWithin = InterfacerPrimitives.FocusWithin -- expect-error: FocusWithin folded into Focus.within
const _noRovingFocus = InterfacerPrimitives.RovingFocus -- expect-error: RovingFocus folded into Focus.roving

const _leakedCtrlProps: InterfacerPrimitives.ControllableProps<boolean> = nil :: any -- expect-error: *Props aliases are not exported
const _leakedOpenProps: InterfacerPrimitives.OpenProps = nil :: any -- expect-error: *Props aliases are not exported
const _leakedSearchProps: InterfacerPrimitives.SearchProps = nil :: any -- expect-error: *Props aliases are not exported

const _badLayerName = InterfacerPrimitives.LayerHost.Get("notALayer") -- expect-error: unknown LayerName
const _badLayerOpts = InterfacerPrimitives.LayerHost.Get("window", "bad") -- expect-error: options is Options?
const _badLayerInsets = InterfacerPrimitives.LayerHost.Get("window", { Insets = "topbar" }) -- expect-error: insets is Enum.ScreenInsets

const _badProvide = InterfacerPrimitives.Pressable.Provide({ HitTarget = "big" }, function() end) -- expect-error: hitTarget is Reactive<number>
const _badFeedbackKind = InterfacerPrimitives.Pressable.EmitFeedback({ Kind = "bounce", Sound = true, Haptics = false }) -- expect-error: kind is "press" | "hover"

const _badGate = InterfacerPrimitives.LayoutReady.RegisterGate("pending") -- expect-error: gate is () -> boolean
const _badSecondary = InterfacerPrimitives.Pressable.Secondary(Instance.new("Frame"), {
	OnSecondary = function() end,
	LongPress = 0.5, -- expect-error: longPress is boolean?
})
const _badPointer = InterfacerPrimitives.Pointer.Follow(nil :: any, function() end, nil, { Axis = "z" }) -- expect-error: axis is PointerAxis

const _badAdjust = InterfacerPrimitives.Adjust.Drag({
	Targets = {},
	Area = Instance.new("Frame"),
	OnMove = function() end,
	OnStart = 123, -- expect-error: onStart is () -> ()
})

const _badFwOpts: InterfacerPrimitives.FocusWithinOptions = { Except = Instance.new("Frame") } -- expect-error: except is { GuiObject }?
const _badFsOpts: InterfacerPrimitives.FocusScopeOptions = { Trap = "yes" } -- expect-error: trap is boolean?
const _badPopAttachOpts: InterfacerPrimitives.PopperAttachOptions = { Side = "diagonal" } -- expect-error: side is PopperSide?
const _badTrackProp: number = InterfacerPrimitives.Geometry.Track(Instance.new("Frame"), "Name"):Get() -- expect-error: Frame.Name is string, not number
const _badMaxPool: InterfacerPrimitives.VirtualizerOptions = {
	Count = 10,
	Size = 20,
	MaxPool = "many", -- expect-error: maxPool is number?
	Render = function()
		return Instance.new("Frame")
	end,
}

const _ = {
	_helper,
	_missing,
	_noMaterial,
	_noTheme,
	_noTesting,
	_noCompat,
	_noPresence,
	_noFocusPressed,
	_noLayerHostMeasure,
	_noLayerHostDisplay,
	_noDragPointer,
	_noChildren,
	_noClockSlot,
	_noHere,
	_noSurfaceFade,
	_noSearch,
	_noTransient,
	_noOverlayGroup,
	_noSelectionImage,
	_noPathGuard,
	_noInsetSpace,
	_noHotkeyRecorder,
	_noWindowMinimized,
	_noUserLookup,
	_noFuzzy,
	_noDateMath,
	_noFrameBudget,
	_noVariants,
	_noFormat,
	_noSecondary,
	_noValueList,
	_noDraft,
	_noFocusScope,
	_noFocusWithin,
	_noRovingFocus,
	_leakedCtrlProps,
	_leakedOpenProps,
	_leakedSearchProps,
	_badLayerName,
	_badLayerOpts,
	_badLayerInsets,
	_badProvide,
	_badFeedbackKind,
	_badGate,
	_badSecondary,
	_badPointer,
	_badAdjust,
	_badFwOpts,
	_badFsOpts,
	_badPopAttachOpts,
	_badTrackProp,
	_badMaxPool,
}

return nil
