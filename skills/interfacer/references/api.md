# Interfacer API index

Surface at 303c0604. The root is callable. Use the loaders for optional libraries. Each companion exposes the same Core namespace as Interfacer. The root additionally supplies both loaders.

## Core and loaders

Exports in src/init.luau

`Compat`, `Clock`, `Color`, `Defaults`, `Find`, `Flags`, `Motion`, `Responsive`, `Store`, `Sync`, `Signal`, `Computed`, `Effect`, `Getter`, `Setter`, `CreateSignal`, `CreateMemo`, `CreateEffect`, `Scope`, `Here`, `Flush`, `Cleanup`, `Dispose`, `GetOwner`, `WithOwner`, `Read`, `Raw`, `Untrack`, `IsNode`, `IsReactive`, `IsTracking`, `On`, `Listen`, `Context`, `BindContext`, `Async`, `Selector`, `CreateStore`, `Split`, `SplitOwn`, `TakeChildren`, `Prop`, `Own`, `Merge`, `Safe`, `Property`, `Collection`, `FromSignal`, `Model`, `IsModel`, `ModelNode`, `Portal`, `Attribute`, `Tag`, `Changed`, `Ref`, `Clean`, `Show`, `ShowKeyed`, `Switch`, `Otherwise`, `Presence`, `Pick`, `Fallback`, `ForValue`, `ForIndex`, `ForKey`, `Spring`, `Tween`, `Padding`, `Corner`, `Stroke`, `AspectRatio`, `List`, `Grid`, `Flex`, `Scale`, `Gradient`, `SizeConstraint`, `TextSizeConstraint`, `Shadow`, `Mount`, `Edit`, `New`, `LoadPrimitives`, `LoadInspect`

Exported types

`Node`, `State`, `Signal`, `Scope`, `Here`, `Reactive`, `Unwrap`, `Owner`, `Cleanable`, `Props`, `Merge`, `Child`, `Children`, `Component`, `Partial`, `Pick`, `Omit`, `Portal`, `Directive`, `Selection`, `Model`, `PropValue`, `Otherwise`, `DefaultProp`, `Async`, `AsyncState`, `Context`, `Selector`, `Spring`, `Tween`, `TweenConfig`, `ClockPhase`, `ClockSlot`, `SyncSignal`, `SyncWriteScope`, `SyncValidator`, `SyncNamespace`, `Datatypes`, `ScaleMode`, `Breakpoint`, `Breakpoints`, `ResponsiveConfig`, `ResponsivePartialConfig`, `Input`, `Platform`, `TextSize`, `DisplaySize`, `Length`, `ReactiveLength`, `Insets`, `Align`, `FlexAlign`, `LineAlign`, `Direction`, `FlexMode`, `FlexConfig`, `PaddingSides`, `CornerSides`, `ListConfig`, `GridConfig`, `StrokeConfig`, `GradientConfig`, `SizeConstraintConfig`, `TextSizeConstraintConfig`, `ShadowConfig`, `Namespace`

## LoadPrimitives()

Exports in src/Primitives/init.luau

`Interfacer`, `Adjust`, `Controllable`, `CoreGui`, `DismissableLayer`, `Drag`, `Focus`, `Geometry`, `Handles`, `Hotkeys`, `Input`, `Interact`, `LayerHost`, `LayoutReady`, `LookupCache`, `Overlay`, `Pointer`, `Popper`, `Pressable`, `Swipe`, `TextMeasure`, `Ticker`, `TouchControls`, `Virtualizer`, `ModalStack`, `Dialog`, `VirtualCollection`, `ReusableVirtualCollection`, `Visible`, `WindowManager`

Exported types

`ModalStack`, `Dialog`, `DialogOptions`, `DialogFactory`, `VirtualCollection`, `VirtualRow`, `VirtualLayout`, `VirtualCollectionOptions`, `ReusableCollection`, `ReusableCell`, `CellAssignment`, `CellDefinition`, `ReusableCollectionOptions`, `Node`, `Reactive`, `State`, `Signal`, `Portal`, `AdjustDragOptions`, `AdjustKeyOptions`, `Controllable`, `ControllableOpen`, `Draft`, `DraftOptions`, `ListValue`, `ListOptions`, `CoreGuiRequest`, `CoreGuiSnapshot`, `DismissableLayer`, `DismissableLayerOptions`, `DismissReason`, `DismissableFocus`, `Drag`, `DragOptions`, `DragEdge`, `DragAxis`, `FocusScope`, `FocusScopeOptions`, `FocusWithin`, `FocusWithinOptions`, `RovingFocus`, `RovingFocusOptions`, `RovingOrientation`, `Handles`, `Hotkey`, `HotkeysOptions`, `HotkeyCombo`, `HotkeyEntry`, `InputBindingLike`, `InputCallback`, `SelectedCallback`, `FocusLostCallback`, `ChatFocusCallback`, `HoverOptions`, `LayerName`, `LayerOptions`, `LayerEdges`, `LayerProvideOptions`, `LayerReserve`, `LayerFill`, `LayerFullscreenBounds`, `LayoutReadyOptions`, `LookupCache`, `OverlayGroup`, `OverlayHoldModalOptions`, `PointerAxis`, `PointerFollowOptions`, `PopperPlacement`, `PopperRect`, `PopperSize`, `PopperSide`, `PopperAlign`, `PopperOptions`, `PopperAttachOptions`, `PopperAttached`, `Pressable`, `PressableOptions`, `PressableConfig`, `FeedbackEvent`, `HitAreaTarget`, `HitTargetMode`, `SecondaryOptions`, `Swipe`, `SwipeOptions`, `SwipeDirection`, `SwipeAxis`, `TextMeasureOptions`, `TextMeasureEntry`, `TickerStop`, `TouchArea`, `Virtualizer`, `VirtualizerAlign`, `VirtualizerLayoutOptions`, `VirtualizerOptions`, `VirtualizerLayout`, `VirtualizerRange`, `WindowGeometry`, `WindowEntry`, `WindowClear`, `WindowManagerConfig`, `WindowManagerInstance`, `Namespace`

## LoadInspect()

Exports in src/Inspect/init.luau

`Interfacer`, `ValueTypes`, `ExplorerTypes`, `InstanceTree`, `InstanceProperties`

Exported types

`Value`, `AssetKind`, `Bounds`, `ValueTypeOptions`, `ValueType`, `Codec`, `Parts`, `Flags`, `ExplorerNode`, `ExplorerAdapterBase`, `ExplorerAdapter`, `ArrangeOptions`, `PropertyInfo`, `PropertyAdapterBase`, `PropertyAdapter`, `PropertySectionGroup`, `AttributeNameStrings`, `InstanceTreeOptions`, `InstanceTreeAdapter`, `InstancePropertiesTreeOptions`, `InstancePropertiesOptions`, `InstancePropertiesAdapter`, `Namespace`
