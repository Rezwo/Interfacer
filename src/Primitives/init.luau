--!strict
--[[
InterfacerPrimitives: headless UI primitives and shared Roblox coordinators for Interfacer.

```luau
local press = InterfacerPrimitives.Pressable.New(button, { OnPress = save })
```
]]

const Adjust = require("@self/Adjust")
const Controllable = require("@self/Controllable")
const CoreGui = require("@self/CoreGui")
const DismissableLayer = require("@self/DismissableLayer")
const Drag = require("@self/Drag")
const Interfacer = require("./Core")
const Focus = require("@self/Focus")
const Geometry = require("@self/Geometry")
const Handles = require("@self/Handles")
const Hotkeys = require("@self/Hotkeys")
const Input = require("@self/Input")
const Interact = require("@self/Interact")
const LayerHost = require("@self/LayerHost")
const LayoutReady = require("@self/LayoutReady")
const LookupCache = require("@self/LookupCache")
const Overlay = require("@self/Overlay")
const Pointer = require("@self/Pointer")
const Popper = require("@self/Popper")
const Pressable = require("@self/Pressable")
const Swipe = require("@self/Swipe")
const TextMeasure = require("@self/TextMeasure")
const Ticker = require("@self/Ticker")
const TouchControls = require("@self/TouchControls")
const Dialog = require("@self/Dialog")
export type ModalStack = Dialog.Stack
export type Dialog = Dialog.Dialog
export type DialogOptions = Dialog.Options
export type DialogFactory = Dialog.Render
const VirtualCollection = require("@self/VirtualCollection")
const ReusableVirtualCollection = require("@self/ReusableVirtualCollection")
export type VirtualCollection = VirtualCollection.Collection
export type VirtualRow<Item> = VirtualCollection.Row<Item>
export type VirtualLayout = VirtualCollection.Layout
export type VirtualCollectionOptions<Item> = VirtualCollection.Options<Item>
export type ReusableCollection = ReusableVirtualCollection.Collection
export type ReusableCell<Item> = ReusableVirtualCollection.Cell<Item>
export type CellAssignment<Item> = ReusableVirtualCollection.Assignment<Item>
export type CellDefinition<Item> = ReusableVirtualCollection.Definition<Item>
export type ReusableCollectionOptions<Item> = ReusableVirtualCollection.Options<Item>
const Virtualizer = require("@self/Virtualizer")
const Visible = require("@self/Visible")
const WindowManager = require("@self/WindowManager")

--[[
Read-only Interfacer reactive node holding a `T`.
]]
export type Node<T> = Interfacer.Node<T>
--[[
Plain `T`, `Node<T>`, or `() -> T` getter function accepted by reactive options.
]]
export type Reactive<T> = Interfacer.Reactive<T>
--[[
Writable Interfacer signal node holding a `T`.
]]
export type State<T> = Interfacer.State<T>
--[[
Alias for `State<T>`: a writable Interfacer signal node holding a `T`.
]]
export type Signal<T> = Interfacer.Signal<T>
--[[
Portal handle returned by `Interfacer.Portal`.
]]
export type Portal = Interfacer.Portal
--[[
Pointer drag options accepted by `Adjust.Drag`.
]]
export type AdjustDragOptions = Adjust.DragOptions
--[[
Keyboard/gamepad step options accepted by `Adjust.Keys`.
]]
export type AdjustKeyOptions = Adjust.KeyOptions
--[[
Reactive controllable state handle returned by `Controllable.Value` and `Controllable.Field`.
]]
export type Controllable<T> = Controllable.Controllable<T>
--[[
Boolean open-state handle returned by `Controllable.Open`.
]]
export type ControllableOpen = Controllable.Open
--[[
Draft text controller handle returned by `Controllable.Draft`.
]]
export type Draft = Controllable.Draft
--[[
Options accepted by `Controllable.Draft`.
]]
export type DraftOptions = Controllable.DraftOptions
--[[
Single or multi-selection value (`string | { string } | nil`) manipulated by `Controllable.List`.
]]
export type ListValue = Controllable.ListValue
--[[
Selection rules accepted by `Controllable.List` helpers.
]]
export type ListOptions = Controllable.ListOptions
--[[
CoreGui hide request descriptor accepted by `CoreGui.Hide`.
]]
export type CoreGuiRequest = CoreGui.Request
--[[
Immutable snapshot of hidden CoreGui elements exposed by `CoreGui.State`.
]]
export type CoreGuiSnapshot = CoreGui.Snapshot
--[[
Layer handle returned by `DismissableLayer.New`.
]]
export type DismissableLayer = DismissableLayer.Layer
--[[
Options accepted by `DismissableLayer.New`.
]]
export type DismissableLayerOptions = DismissableLayer.Options
--[[
Trigger reason (`"outside" | "escape"`) passed to `DismissableLayerOptions.OnDismiss`.
]]
export type DismissReason = DismissableLayer.Reason
--[[
Focus configuration accepted by `DismissableLayer.New`.
]]
export type DismissableFocus = DismissableLayer.Focus
--[[
Drag controller handle returned by `Drag.New`.
]]
export type Drag = Drag.Drag
--[[
Options accepted by `Drag.New`.
]]
export type DragOptions = Drag.Options
--[[
Screen edge (`"left" | "right" | "top" | "bottom"`) a dragged element parks against.
]]
export type DragEdge = Drag.Edge
--[[
Axis constraint type re-exported from `Drag.Axis`.
]]
export type DragAxis = Drag.Axis
--[[
Focus scope handle returned by `Focus.Scope`.
]]
export type FocusScope = Focus.ScopeHandle
--[[
Options accepted by `Focus.Scope`.
]]
export type FocusScopeOptions = Focus.ScopeOptions
--[[
Region focus handle returned by `Focus.Within`.
]]
export type FocusWithin = Focus.WithinHandle
--[[
Options accepted by `Focus.Within`.
]]
export type FocusWithinOptions = Focus.WithinOptions
--[[
Roving-focus controller handle returned by `Focus.Roving`.
]]
export type RovingFocus = Focus.RovingHandle
--[[
Options accepted by `Focus.Roving`.
]]
export type RovingFocusOptions = Focus.RovingOptions
--[[
Keyboard navigation orientation (`"vertical" | "horizontal" | "both"`) accepted by `Focus.Roving`.
]]
export type RovingOrientation = Focus.RovingOrientation
--[[
Instance-keyed handle registry returned by `Handles.New`, automatically dropping entries on `Destroying`.
]]
export type Handles<K, V> = Handles.Handles<K, V>
--[[
Registered shortcut handle returned by `Hotkeys.Bind`.
]]
export type Hotkey = Hotkeys.Binding
--[[
Options accepted by `Hotkeys.Bind`.
]]
export type HotkeysOptions = Hotkeys.Options
--[[
Parsed key-combination descriptor from `Hotkeys.Parse`.
]]
export type HotkeyCombo = Hotkeys.Combo
--[[
Registered shortcut entry exposed by `Hotkeys` introspection.
]]
export type HotkeyEntry = Hotkeys.Entry
--[[
Roblox `InputBinding` or structural binding table accepted by `Hotkeys.FromBinding`, `formatBinding`, and `applyBinding`.
]]
export type InputBindingLike = Hotkeys.InputBindingLike
--[[
Callback signature accepted by `Input.OnInputBegan` and related listeners.
]]
export type InputCallback = Input.InputCallback
--[[
Callback signature accepted by `Input.OnSelectedChanged`.
]]
export type SelectedCallback = Input.SelectedCallback
--[[
Callback signature accepted by `Input.OnWindowFocusReleased`.
]]
export type FocusLostCallback = Input.FocusLostCallback
--[[
Callback signature accepted by `Input.OnChatFocusChanged`.
]]
export type ChatFocusCallback = Input.ChatFocusCallback
--[[
Hover behavior options accepted by `Interact.Hover`.
]]
export type HoverOptions = Interact.HoverOptions
--[[
Named overlay layer tier (`"base"` through `"drag"`) managed by `LayerHost`.
]]
export type LayerName = LayerHost.LayerName
--[[
Host layer options accepted by `LayerHost`.
]]
export type LayerOptions = LayerHost.Options
--[[
Viewport edge inset record `{ left, top, right, bottom }` used by `LayerHost`.
]]
export type LayerEdges = LayerHost.Edges
--[[
Provider options accepted by `LayerHost.Provide`.
]]
export type LayerProvideOptions = LayerHost.ProvideOptions
--[[
Reserved screen inset margins `{ top, bottom, left, right }` computed by `LayerHost`.
]]
export type LayerReserve = LayerHost.Reserve
--[[
Full-layer fill frame geometry `{ position, size, inset }` computed by `LayerHost`.
]]
export type LayerFill = LayerHost.Fill
--[[
Topbar-aware fullscreen viewport bounds returned by `LayerHost.FullscreenBounds`.
]]
export type LayerFullscreenBounds = LayerHost.FullscreenBounds
--[[
Options accepted by `LayoutReady.Reveal`.
]]
export type LayoutReadyOptions = LayoutReady.Options
--[[
Shared reactive lookup cache handle returned by `LookupCache.New`.
]]
export type LookupCache<K, V> = LookupCache.Cache<K, V>
--[[
Overlay group handle returned by `Overlay.Group`.
]]
export type OverlayGroup = Overlay.Group
--[[
Options accepted by `Overlay.HoldModal`.
]]
export type OverlayHoldModalOptions = Overlay.HoldModalOptions
--[[
Axis constraint (`"x" | "y"`) accepted by `Pointer.Follow`.
]]
export type PointerAxis = Pointer.Axis
--[[
Options accepted by `Pointer.Follow`.
]]
export type PointerFollowOptions = Pointer.FollowOptions
--[[
Computed floating element placement `{ x, y, side, align, arrow }` returned by `Popper`.
]]
export type PopperPlacement = Popper.Placement
--[[
2D rectangle `{ x, y, width, height }` used by `Popper`.
]]
export type PopperRect = Popper.Rect
--[[
2D size `{ width, height }` used by `Popper`.
]]
export type PopperSize = Popper.Size
--[[
Anchor side (`"top" | "bottom" | "left" | "right"`) accepted by `Popper`.
]]
export type PopperSide = Popper.Side
--[[
Alignment along the anchor side (`"start" | "center" | "end"`) accepted by `Popper`.
]]
export type PopperAlign = Popper.Align
--[[
Stateless positioning options accepted by `Popper.Compute`.
]]
export type PopperOptions = Popper.Options
--[[
Reactive positioning options accepted by `Popper.Attach`.
]]
export type PopperAttachOptions = Popper.AttachOptions
--[[
Reactive placement handle returned by `Popper.Attach`.
]]
export type PopperAttached = Popper.Attached
--[[
Button interaction handle returned by `Pressable.New`.
]]
export type Pressable = Pressable.Pressable
--[[
Options accepted by `Pressable.New`.
]]
export type PressableOptions = Pressable.Options
--[[
Ambient configuration table accepted by `Pressable.Provide`.
]]
export type PressableConfig = Pressable.Config
--[[
Sound/haptic feedback event passed to `onFeedback` callbacks.
]]
export type FeedbackEvent = Pressable.FeedbackEvent
--[[
Hit-area dimension descriptor accepted by `Pressable` hit-target helpers.
]]
export type HitAreaTarget = Pressable.HitAreaTarget
--[[
Hit-target padding mode (`"auto" | "compact" | boolean`) accepted by `Pressable`.
]]
export type HitTargetMode = Pressable.HitTargetMode
--[[
Options accepted by `Pressable.Secondary`.
]]
export type SecondaryOptions = Pressable.SecondaryOptions
--[[
Swipe recognizer handle returned by `Swipe.New`.
]]
export type Swipe = Swipe.Swipe
--[[
Options accepted by `Swipe.New`.
]]
export type SwipeOptions = Swipe.Options
--[[
Detected swipe direction (`"left" | "right" | "up" | "down"`).
]]
export type SwipeDirection = Swipe.Direction
--[[
Allowed swipe axes (`"x" | "y" | "both"`) accepted by `Swipe.New`.
]]
export type SwipeAxis = Swipe.Axis
--[[
Text measurement options accepted by `TextMeasure`.
]]
export type TextMeasureOptions = TextMeasure.Options
--[[
Per-item text and optional typography override accepted by `TextMeasure.MaxWidth`.
]]
export type TextMeasureEntry = TextMeasure.Entry
--[[
Disconnect callback returned by `Ticker.Frame`, `Ticker.Render`, and `Ticker.Every`.
]]
export type TickerStop = Ticker.Stop
--[[
Screen-pixel bounding rectangle `{ left, top, right, bottom }` exposed by `TouchControls`.
]]
export type TouchArea = TouchControls.Area
--[[
Virtualized list/grid handle returned by `Virtualizer.Mount`.
]]
export type Virtualizer = Virtualizer.Virtualizer
--[[
Scroll alignment target (`"start" | "center" | "end" | "nearest"`) accepted by `Virtualizer` scroll helpers.
]]
export type VirtualizerAlign = Virtualizer.Align
--[[
Stateless layout calculation options accepted by `Virtualizer.Layout`.
]]
export type VirtualizerLayoutOptions = Virtualizer.LayoutOptions
--[[
Reactive virtualizer options accepted by `Virtualizer.Mount`.
]]
export type VirtualizerOptions = Virtualizer.Options
--[[
Computed list/grid layout metrics returned by `Virtualizer.Layout`.
]]
export type VirtualizerLayout = Virtualizer.Layout
--[[
1-based inclusive index span `{ first, last }` of materialized items in `Virtualizer`.
]]
export type VirtualizerRange = Virtualizer.Range
--[[
Persisted window position, size, and maximized state record used by `WindowManager`.
]]
export type WindowGeometry = WindowManager.Geometry
--[[
Registered window descriptor accepted by `WindowManager.Register`.
]]
export type WindowEntry = WindowManager.Entry
--[[
Keep-clear region record exposed by `WindowManager.Clearing`.
]]
export type WindowClear = WindowManager.Clear
--[[
Geometry persistence configuration accepted by `WindowManager.Configure`.
]]
export type WindowManagerConfig = WindowManager.Config
--[[
Window coordinator instance type returned by `WindowManager.New`.
]]
export type WindowManagerInstance = WindowManager.Manager

const InterfacerPrimitives = table.freeze({
	--[[
	Shared `Interfacer` reactive core singleton re-exported for downstream primitives and apps.
	]]
	Interfacer = Interfacer,
	--[[
	Pointer drag and keyboard/gamepad step handlers for continuous value controls.
	]]
	Adjust = Adjust,
	--[[
	Controlled, uncontrolled, open-state, draft-text, and selection-list state helpers for component props.
	]]
	Controllable = Controllable,
	--[[
	Refcounted owner for Roblox CoreGui, topbar, chat, reset button, and touch controls.
	]]
	CoreGui = CoreGui,
	--[[
	Per-surface dismissal stack for menus, popovers, drawers, and dialogs.
	]]
	DismissableLayer = DismissableLayer,
	--[[
	Bounded pointer drag controller with screen-edge snapping.
	]]
	Drag = Drag,
	--[[
	Gamepad focus scoping (`scope`), region focus tracking (`within`), and roving focus (`roving`).
	]]
	Focus = Focus,
	--[[
	Scaled UI geometry measurement and synchronous refresh coordinator.
	]]
	Geometry = Geometry,
	--[[
	Instance-keyed handle registry for component `.of(instance)` lookups, automatically dropping entries on `Destroying`.
	]]
	Handles = Handles,
	--[[
	Scoped keyboard and gamepad shortcut registry with priority, typing guards, and `InputBinding` bridge helpers.
	]]
	Hotkeys = Hotkeys,
	--[[
	Shared Roblox and `PluginGui` input multiplexer with deduplication.
	]]
	Input = Input,
	--[[
	Reactive hover, press, selection, and focus nodes plus 2D GUI hit tests.
	]]
	Interact = Interact,
	--[[
	Z-ordered `ScreenGui` layer hosts and safe-area geometry helpers.
	]]
	LayerHost = LayerHost,
	--[[
	First-frame layout settle gate to prevent unstyled or mispositioned paint frames.
	]]
	LayoutReady = LayoutReady,
	--[[
	Shared deduplicated reactive cache for asynchronous lookups.
	]]
	LookupCache = LookupCache,
	--[[
	Global modal stack, float coordination, and overlay group lifecycle manager.
	]]
	Overlay = Overlay,
	--[[
	Low-level mouse and touch gesture follower with scroll-lock coordination.
	]]
	Pointer = Pointer,
	--[[
	Anchor-relative floating placement solver with flip, shift, and arrow positioning.
	]]
	Popper = Popper,
	--[[
	Unified button press, hover, disabled, long-press, repeat, secondary action, and feedback behavior.
	]]
	Pressable = Pressable,
	--[[
	Directional touch and pointer swipe gesture recognizer.
	]]
	Swipe = Swipe,
	--[[
	Cached `TextService:GetTextBoundsAsync` text measurement helpers.
	]]
	TextMeasure = TextMeasure,
	--[[
	Shared frame-heartbeat coordinator for continuous animations and timers.
	]]
	Ticker = Ticker,
	--[[
	Reactive screen-space rectangles for Roblox touch controls and on-screen keyboard.
	]]
	TouchControls = TouchControls,
	--[[
	Virtualized scrolling list and grid range/offset calculator.
	]]
	Virtualizer = Virtualizer,
	ModalStack = Dialog.ModalStack,
	Dialog = Dialog.New,
	VirtualCollection = VirtualCollection.New,
	ReusableVirtualCollection = ReusableVirtualCollection.New,
	--[[
	Reactive on-screen, clip-aware, and ancestry visibility tracker for `GuiObject` hierarchies.
	]]
	Visible = Visible,
	--[[
	Window stacking, focus, geometry persistence, and keep-clear region coordinator.
	]]
	WindowManager = WindowManager,
})

--[[
Exact type of the `InterfacerPrimitives` module namespace (`typeof(InterfacerPrimitives)`).
]]
export type Namespace = typeof(InterfacerPrimitives)

return InterfacerPrimitives
