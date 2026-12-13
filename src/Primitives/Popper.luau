--!strict
--!optimize 2
--[[
Positions a floating element (menu, popover, tooltip) relative to an anchor: side and alignment, gap, viewport flip
and edge shift, and an arrow pointing at the anchor. `Popper.Compute` performs pure rectangle math; `Popper.Attach`
subscribes to live instance geometry and returns reactive placement nodes.

```luau
local placement = Popper.Compute({ Anchor = anchorRect, Size = floatSize, Viewport = screen, Side = "bottom" })
```
]]

const Interfacer = require("../Core")
const Geometry = require("./Geometry")
const LayerHost = require("./LayerHost")
const LayoutReady = require("./LayoutReady")
const TouchControls = require("./TouchControls")
const Visible = require("./Visible")

const Compat = Interfacer.Compat
const UDim2 = Compat.UDim2
const Vector2 = Compat.Vector2

--[[
Axis-aligned rectangle in offset pixels (`x`, `y`, `width`, `height`).
]]
export type Rect = { x: number, y: number, Width: number, Height: number }
--[[
Width and height dimensions in offset pixels.
]]
export type Size = { Width: number, Height: number }
--[[
Side of the anchor where the floating element is placed (`"top"`, `"bottom"`, `"left"`, or `"right"`).
]]
export type Side = "top" | "bottom" | "left" | "right"
--[[
Alignment along the chosen `Side` (`"start"`, `"center"`, or `"end"`).
]]
export type Align = "start" | "center" | "end"

--[[
Rectangle inputs and positioning policy passed to `Popper.Compute`.
]]
export type Options = {
	--[[
	Anchor bounding rectangle in viewport space.
	]]
	Anchor: Rect,
	--[[
	Floating element size.
	]]
	Size: Size,
	--[[
	Available viewport bounds clamping placement.
	]]
	Viewport: Rect,
	--[[
	Preferred anchor side (defaults to `"bottom"`).
	]]
	Side: Side?,
	--[[
	Preferred alignment along `side` (defaults to `"center"`).
	]]
	Align: Align?,
	--[[
	Gap between anchor and floating element in pixels.
	]]
	Offset: number?,
	--[[
	Shift along the aligned edge in pixels.
	]]
	AlignOffset: number?,
	--[[
	Flips to the opposite side when the element overflows the viewport (default `true`).
	]]
	Flip: boolean?,
	--[[
	Shifts along and across the viewport to stay within `padding` edges (default `true`).
	]]
	Shift: boolean?,
	--[[
	Minimum margin in pixels kept from viewport edges.
	]]
	Padding: number?,
	--[[
	Arrow half-width in pixels; keeps the arrow base inset from the floating element's corners.
	]]
	Arrow: number?,
}

--[[
Computed coordinates, resolved `side` and `align`, optional arrow base offset, and viewport fit returned by `Popper.Compute`.
]]
export type Placement = {
	x: number,
	y: number,
	Side: Side,
	Align: Align,
	--[[
	Arrow base position relative to the floating element's top-left corner, when `Options.Arrow` is provided.
	]]
	Arrow: { x: number, y: number }?,
	--[[
	Whether the placed element lies completely inside the padded viewport bounds.
	]]
	Fits: boolean,
}

const OPPOSITE: { [string]: Side } = { top = "bottom", bottom = "top", left = "right", right = "left" }

const Popper = {}

const function IsVertical(SideLocal: Side): boolean
	return SideLocal == "top" or SideLocal == "bottom"
end

const function Clamp(Value: number, Min: number, Max: number): number
	if Max < Min then
		return Min
	end
	return math.clamp(Value, Min, Max)
end

const function Place(Opts: Options, SideLocal: Side, AlignLocal: Align): (number, number)
	const AnchorLocal, SizeLocal = Opts.Anchor, Opts.Size
	const OffsetLocal, AlignOffset = Opts.Offset or 0, Opts.AlignOffset or 0
	if IsVertical(SideLocal) then
		const YLocal = if SideLocal == "top"
			then AnchorLocal.y - SizeLocal.Height - OffsetLocal
			else AnchorLocal.y + AnchorLocal.Height + OffsetLocal
		const XLocal = if AlignLocal == "start"
			then AnchorLocal.x
			elseif AlignLocal == "end" then AnchorLocal.x + AnchorLocal.Width - SizeLocal.Width
			else AnchorLocal.x + (AnchorLocal.Width - SizeLocal.Width) / 2
		return XLocal + AlignOffset, YLocal
	end
	const XLocal = if SideLocal == "left"
		then AnchorLocal.x - SizeLocal.Width - OffsetLocal
		else AnchorLocal.x + AnchorLocal.Width + OffsetLocal
	const YLocal = if AlignLocal == "start"
		then AnchorLocal.y
		elseif AlignLocal == "end" then AnchorLocal.y + AnchorLocal.Height - SizeLocal.Height
		else AnchorLocal.y + (AnchorLocal.Height - SizeLocal.Height) / 2
	return XLocal, YLocal + AlignOffset
end

-- How far the element pokes out of the viewport on the side's own axis.
const function MainOverflow(Opts: Options, SideLocal: Side, XLocal: number, YLocal: number): number
	const Viewport, SizeLocal, Padding = Opts.Viewport, Opts.Size, Opts.Padding or 0
	if SideLocal == "top" then
		return math.max(0, Viewport.y + Padding - YLocal)
	elseif SideLocal == "bottom" then
		return math.max(0, YLocal + SizeLocal.Height - (Viewport.y + Viewport.Height - Padding))
	elseif SideLocal == "left" then
		return math.max(0, Viewport.x + Padding - XLocal)
	end
	return math.max(0, XLocal + SizeLocal.Width - (Viewport.x + Viewport.Width - Padding))
end

--[[
Computes a `Placement` for `opts.Size` against `opts.Anchor` inside `opts.Viewport`, applying optional viewport flip,
edge shift, and arrow positioning.
]]
function Popper.Compute(Opts: Options): Placement
	local SideLocal: Side = Opts.Side or "bottom"
	const AlignLocal: Align = Opts.Align or "center"
	const Viewport, SizeLocal, Padding = Opts.Viewport, Opts.Size, Opts.Padding or 0
	local XLocal, YLocal = Place(Opts, SideLocal, AlignLocal)

	if Opts.Flip ~= false then
		const Overflow = MainOverflow(Opts, SideLocal, XLocal, YLocal)
		if Overflow > 0 then
			const Flipped = OPPOSITE[SideLocal]
			const Fx, Fy = Place(Opts, Flipped, AlignLocal)
			if MainOverflow(Opts, Flipped, Fx, Fy) < Overflow then
				SideLocal, XLocal, YLocal = Flipped, Fx, Fy
			end
		end
	end

	if Opts.Shift ~= false then
		XLocal = Clamp(XLocal, Viewport.x + Padding, Viewport.x + Viewport.Width - Padding - SizeLocal.Width)
		YLocal = Clamp(YLocal, Viewport.y + Padding, Viewport.y + Viewport.Height - Padding - SizeLocal.Height)
	end

	local ArrowLocal
	if Opts.Arrow then
		const Half = Opts.Arrow
		const AnchorLocal = Opts.Anchor
		if IsVertical(SideLocal) then
			const Ax = if SizeLocal.Width < 2 * Half
				then SizeLocal.Width / 2
				else Clamp(AnchorLocal.x + AnchorLocal.Width / 2 - XLocal, Half, SizeLocal.Width - Half)
			ArrowLocal = {
				x = Ax,
				y = if SideLocal == "top" then SizeLocal.Height else 0,
			}
		else
			const Ay = if SizeLocal.Height < 2 * Half
				then SizeLocal.Height / 2
				else Clamp(AnchorLocal.y + AnchorLocal.Height / 2 - YLocal, Half, SizeLocal.Height - Half)
			ArrowLocal = {
				x = if SideLocal == "left" then SizeLocal.Width else 0,
				y = Ay,
			}
		end
	end

	const Fits = XLocal >= Viewport.x + Padding
		and YLocal >= Viewport.y + Padding
		and XLocal + SizeLocal.Width <= Viewport.x + Viewport.Width - Padding
		and YLocal + SizeLocal.Height <= Viewport.y + Viewport.Height - Padding

	return { x = XLocal, y = YLocal, Side = SideLocal, Align = AlignLocal, Arrow = ArrowLocal, Fits = Fits }
end

--[[
Reactive positioning options passed to `Popper.Attach`.
]]
export type AttachOptions = {
	--[[
	Reactive preferred anchor side.
	]]
	Side: Interfacer.Reactive<Side>?,
	--[[
	Reactive alignment along `side`.
	]]
	Align: Interfacer.Reactive<Align>?,
	--[[
	Reactive pixel gap between anchor and floating element.
	]]
	Offset: Interfacer.Reactive<number>?,
	--[[
	Reactive pixel shift along the aligned edge.
	]]
	AlignOffset: Interfacer.Reactive<number>?,
	--[[
	Reactive flag toggling viewport flip on overflow.
	]]
	Flip: Interfacer.Reactive<boolean>?,
	--[[
	Reactive flag toggling viewport edge shifting.
	]]
	Shift: Interfacer.Reactive<boolean>?,
	--[[
	Reactive minimum pixel margin from viewport edges.
	]]
	Padding: Interfacer.Reactive<number>?,
	--[[
	Reactive arrow half-width in pixels.
	]]
	Arrow: Interfacer.Reactive<number>?,
}

--[[
Reactive attachment handle returned by `Popper.Attach`.
]]
export type Attached = {
	--[[
	Live computed `Placement` node driven by anchor, element, and viewport geometry.
	]]
	read Placement: Interfacer.Node<Placement>,
	--[[
	Offset position of the floating element in its parent, assuming `AnchorPoint = (0, 0)`.
	]]
	read Position: Interfacer.Node<UDim2>,
	--[[
	Anchor point aligned to the edge facing the anchor; bind together with `anchored` in place of `position` so resizing
	surfaces stay anchored while placement settles.
	]]
	read AnchorPoint: Interfacer.Node<Vector2>,
	--[[
	Offset position paired with `anchorPoint` in the floating element's parent.
	]]
	read Anchored: Interfacer.Node<UDim2>,
	--[[
	Becomes `true` once the floating element has settled with nonzero layout dimensions inside its `LayerCollector`.
	]]
	read Ready: Interfacer.Node<boolean>,
	--[[
	Reactive boolean node tracking whether the anchor is currently visible with a non-empty clipped rectangle across
	ancestor `ClipsDescendants`, `ScrollingFrame`, `CanvasGroup`, and `LayerCollector` bounds.
	]]
	read AnchorVisible: Interfacer.Node<boolean>,
	--[[
	Disconnects geometry watchers and tears down all derived placement nodes.
	]]
	read Destroy: (self: unknown) -> (),
}

-- `object`'s rectangle in the space whose origin is at `origin` on screen and where an offset pixel measures `scale`.
const function RectIn(Object: GuiBase2d, Origin: Vector2, Scale: number): Rect
	const SafeScale = if Scale > 0 then Scale else 1
	const Position, SizeLocal = Object.AbsolutePosition, Object.AbsoluteSize
	return {
		x = (Position.X - Origin.X) / SafeScale,
		y = (Position.Y - Origin.Y) / SafeScale,
		Width = SizeLocal.X / SafeScale,
		Height = SizeLocal.Y / SafeScale,
	}
end

const EMPTY: Rect = { x = 0, y = 0, Width = 0, Height = 0 }

const function SameRect(A: Rect, B: Rect): boolean
	return A.x == B.x and A.y == B.y and A.Width == B.Width and A.Height == B.Height
end

const function SameSize(A: Size, B: Size): boolean
	return A.Width == B.Width and A.Height == B.Height
end

const function SamePlacement(A: Placement, B: Placement): boolean
	if A.x ~= B.x or A.y ~= B.y or A.Side ~= B.Side or A.Align ~= B.Align or A.Fits ~= B.Fits then
		return false
	end
	const Aa, Ba = A.Arrow, B.Arrow
	if Aa == Ba then
		return true
	elseif Aa == nil or Ba == nil then
		return false
	end
	return Aa.x == Ba.x and Aa.y == Ba.y
end

const function ViewportHostOf(Element: GuiObject): GuiBase2d?
	const Frame = LayerHost.HostOf(Element) or Element:FindFirstAncestorWhichIsA("LayerCollector")
	if Frame ~= nil and Frame:IsA("GuiBase2d") then
		return Frame
	end
	return nil
end

-- The safe host in the element parent's units. Keyboard bounds use physical screen pixels;
-- intersect only hosts they cover, converting to host coordinates once.
const function ViewportFor(Element: GuiObject, Origin: Vector2, Scale: number): Rect
	const Frame = ViewportHostOf(Element)
	if Frame == nil then
		return EMPTY
	end
	const View = RectIn(Frame, Origin, Scale)
	const KeyboardLocal = TouchControls.KeyboardNow()
	if KeyboardLocal then
		local ScreenOrigin: Vector2
		if LayerHost.CurrentRoot() == nil then
			const Collector: Instance? = if Frame:IsA("LayerCollector")
				then Frame
				else Frame:FindFirstAncestorWhichIsA("LayerCollector")
			if
				Collector ~= nil
				and Collector:IsA("ScreenGui")
				and (
					Collector.IgnoreGuiInset
					or (Compat.Enum ~= nil and Collector.ScreenInsets == Compat.Enum.ScreenInsets.None)
				)
			then
				ScreenOrigin = Vector2.zero
			else
				ScreenOrigin = TouchControls.Origin()
			end
		else
			ScreenOrigin = TouchControls.Origin()
		end
		const At = Frame.AbsolutePosition + ScreenOrigin
		const SizeLocal = Frame.AbsoluteSize
		if KeyboardLocal.Right > At.X and KeyboardLocal.Left < At.X + SizeLocal.X and KeyboardLocal.Bottom > At.Y then
			View.Height = math.clamp((KeyboardLocal.Top - At.Y) / Scale, 0, View.Height)
		end
	end
	return View
end

--[[
Returns the available viewport bounds for `element` in its parent's unscaled offset coordinates, clipped to any visible
on-screen keyboard.
]]
function Popper.Viewport(Element: GuiObject): Rect
	const ParentLocal = Element.Parent
	const Origin = if ParentLocal and ParentLocal:IsA("GuiBase2d") then ParentLocal.AbsolutePosition else Vector2.zero
	const RawScale = if ParentLocal then Geometry.ScaleOf(ParentLocal) else 1
	const Scale = if RawScale > 0 then RawScale else 1
	return ViewportFor(Element, Origin, Scale)
end

--[[
Subscribes to live geometry on `anchor` and `element`, returning reactive `placement`, `position`, `anchorPoint`,
`anchored`, and `ready` nodes in the element parent's coordinate units. Tears down on owning scope disposal or
`element` destruction.
]]
function Popper.Attach(AnchorLocal: GuiBase2d, Element: GuiObject, OptionsLocal: AttachOptions?): Attached
	const Opts: AttachOptions = OptionsLocal or {}
	const ScopeLocal, AttachedLocal = Interfacer.Scope(function(InnerScope: Interfacer.Scope): Attached
		const AnchorRect = Interfacer.Signal(EMPTY, SameRect)
		const ElementSize = Interfacer.Signal({ Width = 0, Height = 0 }, SameSize)
		const Viewport = Interfacer.Signal(EMPTY, SameRect)
		const LaidOut = Interfacer.Signal(game == nil)

		const function UpdateGeometry()
			const ParentLocal = Element.Parent
			const Origin = if ParentLocal and ParentLocal:IsA("GuiBase2d")
				then ParentLocal.AbsolutePosition
				else Vector2.zero
			const RawScale = if ParentLocal then Geometry.ScaleOf(ParentLocal) else 1
			const Scale = if RawScale > 0 then RawScale else 1
			const SizeLocal = Element.AbsoluteSize
			AnchorRect:Set(RectIn(AnchorLocal, Origin, Scale))
			const W = SizeLocal.X / Scale
			const H = SizeLocal.Y / Scale
			const PrevSize = ElementSize:Peek()
			if PrevSize.Width ~= W or PrevSize.Height ~= H then
				ElementSize:Set({ Width = W, Height = H })
			end
			Viewport:Set(ViewportFor(Element, Origin, Scale))
		end

		local Refreshing = false
		const Refresh = Interfacer.BindContext(function()
			if Refreshing or (game ~= nil and not Element:IsDescendantOf(game)) then
				return
			end
			Refreshing = true
			const Succeeded, Failure: any = (pcall :: (...any) -> (boolean, any))(Interfacer.Untrack, UpdateGeometry)
			Refreshing = false
			if not Succeeded then
				error(Failure, 0)
			end
		end)
		Refresh()

		const ParentConns: { RBXScriptConnection } = {}
		const function DisconnectParentConns()
			for _, Connection in ParentConns do
				Connection:Disconnect()
			end
			table.clear(ParentConns)
		end
		const function WatchParent()
			DisconnectParentConns()
			const ParentLocal = Element.Parent
			if ParentLocal ~= nil and ParentLocal:IsA("GuiBase2d") then
				table.insert(ParentConns, ParentLocal:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
				table.insert(ParentConns, ParentLocal:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
			end
			const Host = ViewportHostOf(Element)
			if Host ~= nil and Host ~= ParentLocal then
				table.insert(ParentConns, Host:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
				table.insert(ParentConns, Host:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
			end
		end
		WatchParent()
		Interfacer.Cleanup(DisconnectParentConns)
		Interfacer.Cleanup(AnchorLocal:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
		Interfacer.Cleanup(AnchorLocal:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
		Interfacer.Cleanup(Element:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
		Interfacer.Cleanup(Element.AncestryChanged:Connect(function()
			WatchParent()
			Refresh()
		end))
		-- And at once when the screen changes (a resize, an inset, a TV's scale): the signals above land a frame late.
		Geometry.OnSync(Refresh)
		const KeyboardLocal = TouchControls.Keyboard()
		Interfacer.Effect(Interfacer.On(KeyboardLocal, function()
			Refresh()
		end, true))

		const PlacementLocal = Interfacer.Computed(function(): Placement
			return Popper.Compute({
				Anchor = AnchorRect:Get(),
				Size = ElementSize:Get(),
				Viewport = Viewport:Get(),
				Side = Interfacer.Read(Opts.Side),
				Align = Interfacer.Read(Opts.Align),
				Offset = Interfacer.Read(Opts.Offset),
				AlignOffset = Interfacer.Read(Opts.AlignOffset),
				Flip = Interfacer.Read(Opts.Flip),
				Shift = Interfacer.Read(Opts.Shift),
				Padding = Interfacer.Read(Opts.Padding),
				Arrow = Interfacer.Read(Opts.Arrow),
			})
		end, SamePlacement)

		const AnchorPointLocal = Interfacer.Computed(function(): Vector2
			const Current = PlacementLocal:Get()
			const Along = if Current.Align == "start" then 0 elseif Current.Align == "end" then 1 else 0.5
			const SideLocal = Current.Side
			if IsVertical(SideLocal) then
				return Vector2.new(Along, if SideLocal == "top" then 1 else 0)
			end
			return Vector2.new(if SideLocal == "left" then 1 else 0, Along)
		end)

		const Position = Interfacer.Computed(function(): UDim2
			const Current = PlacementLocal:Get()
			return UDim2.fromOffset(math.round(Current.x), math.round(Current.y))
		end)

		const Anchored = Interfacer.Computed(function(): UDim2
			const Current = PlacementLocal:Get()
			const Point = AnchorPointLocal:Get()
			const SizeLocal = ElementSize:Get()
			return UDim2.fromOffset(
				math.round(Current.x + Point.X * SizeLocal.Width),
				math.round(Current.y + Point.Y * SizeLocal.Height)
			)
		end)

		const Ready = Interfacer.Computed(function(): boolean
			const SizeLocal = ElementSize:Get()
			const View = Viewport:Get()
			return LaidOut:Get() and SizeLocal.Width > 0 and SizeLocal.Height > 0 and View.Width > 0 and View.Height > 0
		end)

		local Destroyed = false
		local AnchorClipNode: Interfacer.Node<boolean>? = nil
		Interfacer.Cleanup(function()
			Destroyed = true
			if AnchorClipNode ~= nil then
				AnchorClipNode:Destroy()
				AnchorClipNode = nil
			end
		end)
		const AnchorVisible = Interfacer.Computed(function(): boolean
			if Destroyed then
				return false
			end
			if AnchorClipNode == nil then
				AnchorClipNode = Interfacer.Untrack(function(): Interfacer.Node<boolean>
					return Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
						const IsALocal = (AnchorLocal :: any).IsA
						return if type(IsALocal) == "function" and (AnchorLocal :: Instance):IsA("GuiObject")
							then Visible.Clipped(AnchorLocal :: GuiObject)
							else Visible.New(AnchorLocal)
					end)
				end)
			end
			return (AnchorClipNode :: Interfacer.Node<boolean>):Get()
		end)

		Interfacer.Cleanup(LayoutReady.New(Element, function()
			LaidOut:Set(true)
		end, { Measure = Refresh }))

		return table.freeze({
			Placement = PlacementLocal,
			Position = Position,
			AnchorPoint = AnchorPointLocal,
			Anchored = Anchored,
			Ready = Ready,
			AnchorVisible = AnchorVisible,
			Destroy = function(_self: any)
				InnerScope:Destroy()
			end,
		})
	end)
	Interfacer.Edit(Element) { Interfacer.Clean(ScopeLocal) }
	return AttachedLocal
end

return table.freeze(Popper)
