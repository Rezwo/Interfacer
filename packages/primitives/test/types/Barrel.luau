--!strict
--[[
	Compile-time checks: the barrel types every path it exports, and primitives accept reactive inputs and options.
	`fail/Barrel.luau` checks that bad input errors.
]]

const Interfacer = require("../../../../src/Core")
const InterfacerPrimitives = require("../../../../src/Primitives")

const _ns: InterfacerPrimitives.Namespace = InterfacerPrimitives
const _dat: Interfacer.Datatypes = Interfacer.Compat

const count: InterfacerPrimitives.Node<number> = InterfacerPrimitives.Interfacer.Signal(0)
const sig: InterfacerPrimitives.Signal<number> = InterfacerPrimitives.Interfacer.Signal(1)
const _sigVal: number = sig:Get()
const _computed: InterfacerPrimitives.Node<string> = InterfacerPrimitives.Interfacer.Computed(function(): string
	return `{count:Get()}`
end)
const _frame: Frame = InterfacerPrimitives.Interfacer.New("Frame")({ Name = _computed })

-- Interfacer 0.6.0 primitives re-exported through InterfacerPrimitives.Interfacer
const _slot: Interfacer.ClockSlot = InterfacerPrimitives.Interfacer.Clock.Slot()
const _here: Interfacer.Here = InterfacerPrimitives.Interfacer.Here()
const _taken: Interfacer.Children, _takenRest = InterfacerPrimitives.Interfacer.TakeChildren({ _frame, Name = "Keep" }, 0)

-- Pure & Core
const _checked: InterfacerPrimitives.Controllable<boolean> = InterfacerPrimitives.Controllable.Value({ DefaultValue = true }, false)
const _open: InterfacerPrimitives.ControllableOpen = InterfacerPrimitives.Controllable.Open({ Open = Interfacer.Signal(false) })
const _listOpts: InterfacerPrimitives.ListOptions = { Multiple = true }
const _listVal: InterfacerPrimitives.ListValue = InterfacerPrimitives.Controllable.List.Toggle({ "a" }, "b", _listOpts)
const _listOf: { string } = InterfacerPrimitives.Controllable.List.Of(_listVal)
const _listHas: boolean = InterfacerPrimitives.Controllable.List.Has(_listVal, "a")
const _listOrder: { string } = InterfacerPrimitives.Controllable.List.Order({ "b", "a" }, { "a", "b" })
const _listRem: InterfacerPrimitives.ListValue = InterfacerPrimitives.Controllable.List.Remove(_listVal, "a", _listOpts)
const _draftOpts: InterfacerPrimitives.DraftOptions = {
	Format = function(): string
		return "0"
	end,
}
const _draft: InterfacerPrimitives.Draft = InterfacerPrimitives.Controllable.Draft(_draftOpts)
const _handles: InterfacerPrimitives.Handles<Instance, string> = InterfacerPrimitives.Handles.New<<Instance, string>>()
const _cache: InterfacerPrimitives.LookupCache<string, number> = InterfacerPrimitives.LookupCache.New<<string, number>>(10)
const _selImg: Frame = InterfacerPrimitives.Focus.BlankSelectionImage()

-- Input, Interact, Geometry, Pointer
const _stopBegan: () -> () = InterfacerPrimitives.Input.OnInputBegan(
	function(_input: InputObject, _processed: boolean, _source: PluginGui?) end
)
const _stopEnded: () -> () = InterfacerPrimitives.Input.OnInputEnded(
	function(_input: InputObject, _processed: boolean, _source: PluginGui?) end
)
const _stopSelected: () -> () = InterfacerPrimitives.Input.OnSelectedChanged(
	function(_now: GuiObject?, _prev: GuiObject?) end
)
const _stopChatFocus: () -> () = InterfacerPrimitives.Input.OnChatFocusChanged(function(_focused: boolean) end)
const _chatFocused: Interfacer.Node<boolean> = InterfacerPrimitives.Input.ChatFocused
const _focusedBox: Interfacer.Node<TextBox?> = InterfacerPrimitives.Input.FocusedTextBox
const _typing: boolean = InterfacerPrimitives.Input.IsTyping()
const _stopWatchGui: () -> () = InterfacerPrimitives.Input.WatchPluginGui(_frame)

const _hoverOpts: InterfacerPrimitives.HoverOptions = { Within = true }
const _hover: Interfacer.Node<boolean> = InterfacerPrimitives.Interact.Hover(_frame, _hoverOpts)
const _pressed: Interfacer.Node<boolean> = InterfacerPrimitives.Interact.Press(_frame)
const _selected: Interfacer.Node<boolean> = InterfacerPrimitives.Interact.Selected(_frame)
const _focused: Interfacer.Node<boolean> = InterfacerPrimitives.Interact.Focused(Instance.new("TextBox"))

const _scaleOf: number = InterfacerPrimitives.Geometry.ScaleOf(_frame)
const _tracked: Interfacer.Node<Vector2> = InterfacerPrimitives.Geometry.Track(_frame, "AbsoluteSize")
const _measured: Interfacer.Node<Vector2> = InterfacerPrimitives.Geometry.Measure(_frame)
const _gViewport: Interfacer.Node<Vector2> = InterfacerPrimitives.Geometry.Viewport(_frame)
const _gViewportNow: Vector2 = InterfacerPrimitives.Geometry.ViewportNow(_frame)
const _stopSync: () -> () = InterfacerPrimitives.Geometry.OnSync(function() end)

const _slop: number = InterfacerPrimitives.Pointer.SLOP
const _isPrimary: boolean = InterfacerPrimitives.Pointer.IsPrimary(nil :: any)
const _ptrAxis: InterfacerPrimitives.PointerAxis = "x"
const _ptrOpts: InterfacerPrimitives.PointerFollowOptions = { Target = _frame, Axis = _ptrAxis }
const _stopFollow: () -> () = InterfacerPrimitives.Pointer.Follow(
	nil :: any,
	function(_pos: Vector2) end,
	function(_c: boolean) end,
	_ptrOpts
)

-- LayerHost (greenfield options)
const _layer: InterfacerPrimitives.LayerName = "modal"
const _layerOpts: InterfacerPrimitives.LayerOptions = { Base = count, Insets = Enum.ScreenInsets.DeviceSafeInsets }
const _modalHost: Instance = InterfacerPrimitives.LayerHost.Get(_layer, _layerOpts)
const _backdrop: Instance = InterfacerPrimitives.LayerHost.Backdrop("modal", 1000)
const _portal: InterfacerPrimitives.Portal = InterfacerPrimitives.LayerHost.Portal("popover", _frame, { Base = 100 })
const _base: InterfacerPrimitives.Reactive<number>? = InterfacerPrimitives.LayerHost.ProvideBase(count, function()
	return InterfacerPrimitives.LayerHost.CurrentBase()
end)
const _provideOpts: InterfacerPrimitives.LayerProvideOptions = { Base = count }
const _providedVal: number = InterfacerPrimitives.LayerHost.Provide(_frame, function(): number
	return 1
end, _provideOpts)

-- Pressable & Adjust
const _btn = Instance.new("TextButton")
const _pressCfg: InterfacerPrimitives.PressableConfig = {
	HitTarget = 48,
	OnFeedback = function(_ev: InterfacerPrimitives.FeedbackEvent) end,
}
const _press: InterfacerPrimitives.Pressable = InterfacerPrimitives.Pressable.Provide(
	_pressCfg,
	function(): InterfacerPrimitives.Pressable
		const _isCfg: boolean = InterfacerPrimitives.Pressable.Configured()
		InterfacerPrimitives.Pressable.EmitFeedback({ Kind = "press", Sound = true, Haptics = false })
		const _hitMode: InterfacerPrimitives.HitTargetMode = "compact"
		const _targetNode: Interfacer.Node<number> = InterfacerPrimitives.Pressable.Target(_btn, _hitMode)
		const _ = _targetNode
		const hitTarget: InterfacerPrimitives.HitAreaTarget = function(): number
			return 24
		end
		const area = InterfacerPrimitives.Pressable.HitArea(hitTarget, false, "auto", 44)
		return InterfacerPrimitives.Pressable.New(_btn, {
			HitArea = area,
			SyncInteractable = true,
			OnPress = function() end,
		})
	end
)
const _secOpts: InterfacerPrimitives.SecondaryOptions = {
	OnSecondary = function(_pos: Vector2) end,
	LongPress = true,
}
const _stopSecondary: () -> () = InterfacerPrimitives.Pressable.Secondary(_frame, _secOpts)
const _dragging: Interfacer.Node<boolean>, _stopAdjustDrag: () -> () = InterfacerPrimitives.Adjust.Drag({
	Targets = { _frame },
	Area = _frame,
	OnMove = function(_pos: Vector2) end,
	OnStart = function() end,
	OnFeedback = function(_ev: InterfacerPrimitives.FeedbackEvent) end,
})
const _stopAdjustKeys: () -> () = InterfacerPrimitives.Adjust.Keys(Interfacer.Signal(true), function(_x: number, _y: number) end)

-- LayoutReady, Popper, Coordinators
const _unregGate: () -> () = InterfacerPrimitives.LayoutReady.RegisterGate(function(): boolean
	return false
end)
const _ready: Interfacer.Node<boolean> = InterfacerPrimitives.LayoutReady.Reveal(_frame, Interfacer.Signal(true), {
	WaitFor = function(): boolean
		return false
	end,
})
const _popperRect: InterfacerPrimitives.PopperRect = { x = 0, y = 0, Width = 100, Height = 40 }
const _placement: InterfacerPrimitives.PopperPlacement = InterfacerPrimitives.Popper.Compute({
	Anchor = _popperRect,
	Size = { Width = 80, Height = 40 },
	Viewport = { x = 0, y = 0, Width = 1000, Height = 600 },
})
const _attachedPopper: InterfacerPrimitives.PopperAttached = InterfacerPrimitives.Popper.Attach(_frame, _frame)
const _anchorVis: Interfacer.Node<boolean> = _attachedPopper.AnchorVisible
const _foremostModal: Interfacer.Node<GuiObject?> = InterfacerPrimitives.Overlay.ForemostModal
const _group: InterfacerPrimitives.OverlayGroup = InterfacerPrimitives.Overlay.Group()
const _stamp: number = InterfacerPrimitives.Overlay.OpenStamp()
const _goneWatch: Interfacer.Node<nil> = InterfacerPrimitives.Overlay.WhenGone(Interfacer.Signal(nil :: Frame?), function() end)
const _holdModalOpts: InterfacerPrimitives.OverlayHoldModalOptions = {
	Close = function() end,
	Group = _group,
	Opened = _stamp,
}
InterfacerPrimitives.Overlay.HoldModal(Interfacer.Signal(false), _frame, _holdModalOpts)

const _dimLayer: InterfacerPrimitives.DismissableLayer = InterfacerPrimitives.DismissableLayer.New(_frame, {
	OnDismiss = function(_reason: InterfacerPrimitives.DismissReason) end,
})
const _roving: InterfacerPrimitives.RovingFocus = InterfacerPrimitives.Focus.Roving(_frame, {
	Items = function(): { any }
		return {}
	end,
})
const _focusWithin: InterfacerPrimitives.FocusWithin = InterfacerPrimitives.Focus.Within(_frame)
const _focusScope: InterfacerPrimitives.FocusScope = InterfacerPrimitives.Focus.Scope(_frame, { Restore = true })
const _drag: InterfacerPrimitives.Drag = InterfacerPrimitives.Drag.New({
	Size = function(): Vector2
		return Vector2.new(10, 10)
	end,
	Area = function(): Vector2
		return Vector2.new(100, 100)
	end,
})
const _swipe: InterfacerPrimitives.Swipe = InterfacerPrimitives.Swipe.New(_frame, { Axis = "x", OnSwipe = function() end })
const _hotkey: InterfacerPrimitives.Hotkey = InterfacerPrimitives.Hotkeys.Bind("Ctrl+K", function() end)
const _bindingLike: InterfacerPrimitives.InputBindingLike = {
	KeyCode = Enum.KeyCode.K,
	PrimaryModifier = Enum.KeyCode.LeftControl,
	SecondaryModifier = Enum.KeyCode.LeftShift,
}
const _fromBind: InterfacerPrimitives.HotkeyCombo? = InterfacerPrimitives.Hotkeys.FromBinding(_bindingLike)
const _fmtBind: string? = InterfacerPrimitives.Hotkeys.FormatBinding(_bindingLike)
const _appliedBind: boolean = InterfacerPrimitives.Hotkeys.ApplyBinding(_bindingLike, "Ctrl+Shift+K")

const _winMgr: InterfacerPrimitives.WindowManagerInstance = InterfacerPrimitives.WindowManager.New()
const _winCfg: InterfacerPrimitives.WindowManagerConfig = {
	Load = function(_id: string): InterfacerPrimitives.WindowGeometry?
		return nil
	end,
	Save = function(_id: string, _g: InterfacerPrimitives.WindowGeometry) end,
}
const _curMgr: InterfacerPrimitives.WindowManagerInstance = InterfacerPrimitives.WindowManager.Provide(
	_winMgr,
	function(): InterfacerPrimitives.WindowManagerInstance
		InterfacerPrimitives.WindowManager.Configure(_winCfg)
		return InterfacerPrimitives.WindowManager.Current()
	end
)
const _ceiling: number = InterfacerPrimitives.WindowManager.Ceiling()
const _bounds: Vector2 = InterfacerPrimitives.TextMeasure.Bounds("hi", { Size = 16 })
const _tmEntries: { InterfacerPrimitives.TextMeasureEntry } = {
	{ Text = "One", Options = { Size = 14 } },
	{ Text = "Two" },
}
const _maxWEntries: Interfacer.Node<number> = InterfacerPrimitives.TextMeasure.MaxWidth(_tmEntries)
const _scroller = Instance.new("ScrollingFrame")
const _vlayout: InterfacerPrimitives.VirtualizerLayout = InterfacerPrimitives.Virtualizer.Layout({ Count = 10, Size = 20 })
const _virtMounted: InterfacerPrimitives.Virtualizer = InterfacerPrimitives.Virtualizer.Mount(_scroller, {
	Count = 10,
	Size = 20,
	MaxPool = 32,
	Render = function(_index: Interfacer.Node<number?>): GuiObject
		return _frame
	end,
})
const _onScreen: boolean = InterfacerPrimitives.Visible.Now(_frame)
const _clipMin: Vector2?, _clipMax: Vector2? = InterfacerPrimitives.Visible.ClipRect(_frame)
const _inClip: boolean = InterfacerPrimitives.Visible.InClip(_frame, Vector2.new(5, 5))
const _clipped: Interfacer.Node<boolean> = InterfacerPrimitives.Visible.Clipped(_frame)
const _touchAreas: Interfacer.Node<{ InterfacerPrimitives.TouchArea }> = InterfacerPrimitives.TouchControls.Areas()
const _touchOrigin: Vector2 = InterfacerPrimitives.TouchControls.Origin()
const _touchKeyboard: Interfacer.Node<InterfacerPrimitives.TouchArea?> = InterfacerPrimitives.TouchControls.Keyboard()
const _touchAreasNow: { InterfacerPrimitives.TouchArea } = InterfacerPrimitives.TouchControls.AreasNow()
const _touchKeyboardNow: InterfacerPrimitives.TouchArea? = InterfacerPrimitives.TouchControls.KeyboardNow()
const _coreRelease: () -> () = InterfacerPrimitives.CoreGui.Hide({ Chat = true })
const _tickerStop: InterfacerPrimitives.TickerStop = InterfacerPrimitives.Ticker.Frame(nil, function() end)

-- Exported option & helper type checks
const _dimOpts: InterfacerPrimitives.DismissableLayerOptions = {
	OnDismiss = function() end,
	Focus = { Ready = Interfacer.Signal(true) },
}
const _rovingOpts: InterfacerPrimitives.RovingFocusOptions = {
	Items = function(): { any }
		return {}
	end,
}
const _fwOpts: InterfacerPrimitives.FocusWithinOptions = { Except = { _frame } }
const _fsOpts: InterfacerPrimitives.FocusScopeOptions = { AutoFocus = true, Trap = true }
const _dragOpts: InterfacerPrimitives.DragOptions = {
	Size = function(): Vector2
		return Vector2.zero
	end,
	Area = function(): Vector2
		return Vector2.new(100, 100)
	end,
}
const _swipeOpts: InterfacerPrimitives.SwipeOptions = { Axis = "x", OnSwipe = function() end }
const _hkOpts: InterfacerPrimitives.HotkeysOptions = { Description = "Open" }
const _popSize: InterfacerPrimitives.PopperSize = { Width = 100, Height = 40 }
const _popOpts: InterfacerPrimitives.PopperOptions = {
	Anchor = { x = 0, y = 0, Width = 10, Height = 10 },
	Size = _popSize,
	Viewport = { x = 0, y = 0, Width = 800, Height = 600 },
}
const _popAttachOpts: InterfacerPrimitives.PopperAttachOptions = { Side = "bottom", Align = "start" }
const _vLayoutOpts: InterfacerPrimitives.VirtualizerLayoutOptions = { Count = 10, Size = 20 }
const _vOpts: InterfacerPrimitives.VirtualizerOptions = {
	Count = 10,
	Size = function(): number
		return 20
	end,
	MaxPool = 24,
	Render = function(_index: Interfacer.Node<number?>): GuiObject
		return _frame
	end,
}
const _vVarOpts: InterfacerPrimitives.VirtualizerOptions = {
	Count = 10,
	RowSize = function(row: number): number
		return 20 + row
	end,
	Render = function(_index: Interfacer.Node<number?>): GuiObject
		return _frame
	end,
}
const _cleanHandles: { Interfacer.Cleanable } = {
	_draft,
	_press,
	_attachedPopper,
	_dimLayer,
	_roving,
	_focusWithin,
	_focusScope,
	_drag,
	_swipe,
	_hotkey,
	_winMgr,
	_virtMounted,
}
_draft:Destroy()
_press:Destroy()
_attachedPopper:Destroy()
_dimLayer:Destroy()
_roving:Destroy()
_focusWithin:Destroy()
_focusScope:Destroy()
_drag:Destroy()
_swipe:Destroy()
_hotkey:Destroy()
_winMgr:Destroy()
_virtMounted:Destroy()
InterfacerPrimitives.Overlay.Hold(Interfacer.Signal(true), function()
	return function() end
end)

const _typingNode: Interfacer.Node<boolean> = InterfacerPrimitives.Input.Typing
const _chatNow: boolean = InterfacerPrimitives.Input.ChatFocusedNow()
const _maxW: Interfacer.Node<number> = InterfacerPrimitives.TextMeasure.MaxWidth({ "One", "Two" }, { Size = 14 })
const _visOnceStop: () -> () = InterfacerPrimitives.Visible.Once(Instance.new("Frame"), function() end)
const _coreState: Interfacer.Node<InterfacerPrimitives.CoreGuiSnapshot> = InterfacerPrimitives.CoreGui.State
const _coreHidden: Interfacer.Node<boolean> = InterfacerPrimitives.CoreGui.Hidden

const _ = {
	_ns,
	_dat,
	_slot,
	_here,
	_taken,
	_takenRest,
	_checked,
	_open,
	_listVal,
	_listOf,
	_listHas,
	_listOrder,
	_listRem,
	_draft,
	_handles,
	_cache,
	_selImg,
	_sigVal,
	_stopBegan,
	_stopEnded,
	_stopSelected,
	_stopChatFocus,
	_chatFocused,
	_focusedBox,
	_typing,
	_stopWatchGui,
	_hover,
	_pressed,
	_selected,
	_focused,
	_scaleOf,
	_tracked,
	_measured,
	_gViewport,
	_gViewportNow,
	_stopSync,
	_slop,
	_isPrimary,
	_ptrOpts,
	_stopFollow,
	_modalHost,
	_backdrop,
	_portal,
	_base,
	_provideOpts,
	_providedVal,
	_press,
	_stopSecondary,
	_dragging,
	_stopAdjustDrag,
	_stopAdjustKeys,
	_unregGate,
	_ready,
	_placement,
	_attachedPopper,
	_anchorVis,
	_foremostModal,
	_group,
	_stamp,
	_goneWatch,
	_dimLayer,
	_roving,
	_focusWithin,
	_focusScope,
	_drag,
	_swipe,
	_hotkey,
	_fromBind,
	_fmtBind,
	_appliedBind,
	_curMgr,
	_ceiling,
	_bounds,
	_maxWEntries,
	_vlayout,
	_virtMounted,
	_onScreen,
	_clipMin,
	_clipMax,
	_inClip,
	_clipped,
	_touchAreas,
	_touchOrigin,
	_touchKeyboard,
	_touchAreasNow,
	_touchKeyboardNow,
	_coreRelease,
	_tickerStop,
	_dimOpts,
	_rovingOpts,
	_fwOpts,
	_fsOpts,
	_dragOpts,
	_swipeOpts,
	_hkOpts,
	_secOpts,
	_popSize,
	_popOpts,
	_popAttachOpts,
	_vLayoutOpts,
	_vOpts,
	_vVarOpts,
	_cleanHandles,
	_typingNode,
	_chatNow,
	_maxW,
	_visOnceStop,
	_coreState,
	_coreHidden,
}

return nil
