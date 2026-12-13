--!strict
--[[
Event-driven screen visibility queries and reactive nodes for Roblox instances. Checks `GuiObject.Visible` and
`LayerCollector.Enabled` up the ancestry chain (and clipping bounds for `Visible.OnScreen`) without frame polling.
Headless environments have no screen, so `now` and `onScreen` return `true` and `new` starts `true`.

```luau
local shown = Visible.New(frame) -- Node<boolean>, owned by the caller's scope
if Visible.Now(button) then ... end
if Visible.OnScreen(anchor) then ... end
```
]]

const Interfacer = require("../Core")

const IS_ROBLOX = game ~= nil
const Vector2 = Interfacer.Compat.Vector2

const Visible = {}

const function IsVisibleLocal(Object: Instance, Root: Instance?): boolean
	if IS_ROBLOX then
		return Visible.Now(Object, Root)
	end
	local Current: Instance? = Object
	while Current ~= nil and Current ~= Root do
		const IsALocal = (Current :: any).IsA
		if type(IsALocal) == "function" then
			if Current:IsA("GuiObject") then
				if not (Current :: GuiObject).Visible then
					return false
				end
			elseif Current:IsA("LayerCollector") then
				if not (Current :: LayerCollector).Enabled then
					return false
				end
			end
		elseif (Current :: any).Visible == false then
			return false
		end
		Current = (Current :: any).Parent
	end
	return true
end

const function ComputeClipBounds(
	Object: GuiObject,
	Root: Instance?,
	AllowEdgeTouch: boolean
): (boolean, number, number, number, number)
	if Object == nil or not IsVisibleLocal(Object, Root) then
		return false, 0, 0, 0, 0
	end
	const Position: Vector2? = (Object :: any).AbsolutePosition
	const Size: Vector2? = (Object :: any).AbsoluteSize
	if Position == nil or Size == nil then
		return false, 0, 0, 0, 0
	end
	local Left: number, Top: number = Position.X, Position.Y
	local Right: number, Bottom: number = Left + Size.X, Top + Size.Y
	const NonZeroX, NonZeroY = Size.X > 0, Size.Y > 0
	local Current: Instance? = (Object :: any).Parent
	while Current ~= nil do
		const IsALocal = (Current :: any).IsA
		if type(IsALocal) ~= "function" then
			break
		end
		if Current:IsA("LayerCollector") then
			break
		end
		if Current:IsA("GuiObject") then
			const Gui = Current :: GuiObject
			if Gui.ClipsDescendants or Gui:IsA("ScrollingFrame") or Gui:IsA("CanvasGroup") then
				const IsScrolling = Gui:IsA("ScrollingFrame")
				const Window: Vector2 = if IsScrolling
					then (Gui :: ScrollingFrame).AbsoluteWindowSize
					else Gui.AbsoluteSize
				if not (IsScrolling and Window.X <= 0 and Window.Y <= 0) then
					const At: Vector2 = Gui.AbsolutePosition
					Left = math.max(Left, At.X)
					Top = math.max(Top, At.Y)
					Right = math.min(Right, At.X + Window.X)
					Bottom = math.min(Bottom, At.Y + Window.Y)
					if
						Right < Left
						or Bottom < Top
						or (not AllowEdgeTouch and ((NonZeroX and Right <= Left) or (NonZeroY and Bottom <= Top)))
					then
						return false, 0, 0, 0, 0
					end
				end
			end
		end
		if Current == Root then
			break
		end
		Current = Current.Parent
	end
	if
		Current ~= nil
		and type((Current :: any).IsA) == "function"
		and Current:IsA("LayerCollector")
		and (Root == nil or Current == Root)
	then
		const ViewSize: Vector2? = (Current :: any).AbsoluteSize
		if ViewSize ~= nil and ViewSize.X > 0 and ViewSize.Y > 0 then
			const ViewPos: Vector2? = (Current :: any).AbsolutePosition
			if ViewPos ~= nil then
				Left = math.max(Left, ViewPos.X)
				Top = math.max(Top, ViewPos.Y)
				Right = math.min(Right, ViewPos.X + ViewSize.X)
				Bottom = math.min(Bottom, ViewPos.Y + ViewSize.Y)
				if
					Right < Left
					or Bottom < Top
					or (not AllowEdgeTouch and ((NonZeroX and Right <= Left) or (NonZeroY and Bottom <= Top)))
				then
					return false, 0, 0, 0, 0
				end
			end
		end
	end
	return true, Left, Top, Right, Bottom
end

--[[
Returns `true` if `object` is currently visible. With `root`, only ancestors strictly below `root` are checked; without
`root`, `object` must reside in `game` under an enabled `LayerCollector`.
]]
function Visible.Now(Object: Instance, Root: Instance?): boolean
	if not IS_ROBLOX then
		return true
	end
	local Layered = false
	local Current: Instance? = Object
	while Current ~= nil and Current ~= Root do
		if Current:IsA("GuiObject") then
			if not Current.Visible then
				return false
			end
		elseif Current:IsA("LayerCollector") then
			if not Current.Enabled then
				return false
			end
			Layered = true
		end
		Current = Current.Parent
	end
	if Root ~= nil then
		return Current == Root
	end
	return Layered and Object:IsDescendantOf(game)
end

--[[
Returns the clamped visible `(min, max)` rectangle of `object` in viewport coordinates across every ancestor
`ScrollingFrame`, `CanvasGroup`, `ClipsDescendants` container, and enclosing `LayerCollector` up to `root`, or `nil`
when `object` is invisible or completely clipped away.
]]
function Visible.ClipRect(Object: GuiObject, Root: Instance?): (Vector2?, Vector2?)
	const Succeeded, Left, Top, Right, Bottom = ComputeClipBounds(Object, Root, false)
	if not Succeeded then
		return nil, nil
	end
	return Vector2.new(Left, Top), Vector2.new(Right, Bottom)
end

--[[
Returns `true` if `object` is visible and `point` (in viewport coordinates) lies within `Visible.ClipRect(object, root)`.
]]
function Visible.InClip(Object: GuiObject, Point: Vector2, Root: Instance?): boolean
	const Succeeded, Left, Top, Right, Bottom = ComputeClipBounds(Object, Root, false)
	if not Succeeded then
		return false
	end
	return Point.X >= Left and Point.X <= Right and Point.Y >= Top and Point.Y <= Bottom
end

--[[
Returns `true` if `object` is visible (`Visible.Now(object, root?)`) and its clipped rectangle intersects every
ancestor `ScrollingFrame`, `CanvasGroup`, and `ClipsDescendants` container up to `root`. Touching an edge counts as
visible; reads absolute bounds once without subscribing to changes.
]]
function Visible.OnScreen(Object: Instance, Root: Instance?): boolean
	if not IS_ROBLOX then
		return true
	elseif not Visible.Now(Object, Root) then
		return false
	elseif not Object:IsA("GuiObject") then
		return true
	end
	const Succeeded = ComputeClipBounds(Object :: GuiObject, Root, true)
	return Succeeded
end

const function ConnectDestroy(Object: Instance, OnDestroy: () -> ()): any?
	const DestroySig = (Object :: any).Destroying
	if DestroySig == nil then
		return nil
	end
	const OnceFn = DestroySig.Once
	return if type(OnceFn) == "function"
		then (OnceFn :: (any, () -> ()) -> any)(DestroySig, OnDestroy)
		else DestroySig:Connect(OnDestroy)
end

const function VisibleLocal(Object: Instance, Root: Instance?): Interfacer.Node<boolean>
	const Shown = Interfacer.Signal(Visible.Now(Object, Root))
	if not IS_ROBLOX then
		return Shown
	end
	local Watched: { [Instance]: RBXScriptConnection } = {}
	const function Clear()
		for _, Connection in Watched do
			Connection:Disconnect()
		end
		table.clear(Watched)
	end
	const function Update()
		Shown:Set(Visible.Now(Object, Root))
	end
	-- Keep existing ancestor connections intact when only a higher branch shifts.
	const function Follow()
		const NextWatched: { [Instance]: RBXScriptConnection } = {}
		local Current: Instance? = Object
		while Current ~= nil and Current ~= Root do
			const Property = if Current:IsA("GuiObject")
				then "Visible"
				elseif Current:IsA("LayerCollector") then "Enabled"
				else nil
			if Property then
				const Existing = Watched[Current]
				if Existing ~= nil then
					NextWatched[Current] = Existing
					Watched[Current] = nil
				else
					NextWatched[Current] = Current:GetPropertyChangedSignal(Property):Connect(Update)
				end
			end
			Current = Current.Parent
		end
		for _, Stale in Watched do
			Stale:Disconnect()
		end
		table.clear(Watched)
		Watched = NextWatched
		Update()
	end
	const AncestryConn = Object.AncestryChanged:Connect(Follow)
	local DestroyingConn: any = ConnectDestroy(Object, function()
		AncestryConn:Disconnect()
		Shown:Set(false)
		Clear()
	end)
	const function StopAll()
		AncestryConn:Disconnect()
		if DestroyingConn ~= nil then
			DestroyingConn:Disconnect()
			DestroyingConn = nil
		end
		Clear()
	end
	Shown:OnDestroy(StopAll)
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(StopAll)
	end
	Follow()
	return Shown
end

--[[
Creates a reactive `Interfacer.Node<boolean>` tracking whether `object` is visible (`Visible.Now(object, root?)`). Subscribes
to ancestor `Visible`, `Enabled`, and `AncestryChanged` signals without frame polling, and cleans up on `Destroying` or
active scope teardown.
]]
Visible.New = VisibleLocal

const function ConnectProp(InstanceLocal: Instance, Property: string, Callback: () -> (), List: { RBXScriptConnection })
	const Getter = (InstanceLocal :: any).GetPropertyChangedSignal
	if type(Getter) ~= "function" then
		return
	end
	const Succeeded, SignalValue = pcall(Getter, InstanceLocal, Property)
	if Succeeded and SignalValue ~= nil then
		table.insert(List, SignalValue:Connect(Callback))
	end
end

--[[
Creates a reactive `Interfacer.Node<boolean>` tracking whether `object` is visible with a non-empty clipped rectangle across
ancestor `ClipsDescendants`, `ScrollingFrame`, `CanvasGroup`, and `LayerCollector` bounds up to `root`. Event-driven
with zero frame polling; cleans up on `Destroying`, node disposal, or active scope teardown.
]]
function Visible.Clipped(Object: GuiObject, Root: Instance?): Interfacer.Node<boolean>
	const function Read(): boolean
		const Succeeded = ComputeClipBounds(Object, Root, false)
		return Succeeded
	end
	const Shown = Interfacer.Signal(Read())
	const Conns: { RBXScriptConnection } = {}
	local Stopped = false
	const function Clear()
		for _, Connection in Conns do
			Connection:Disconnect()
		end
		table.clear(Conns)
	end
	const function Update()
		if not Stopped then
			Shown:Set(Read())
		end
	end
	local Follow: () -> ()
	Follow = function()
		Clear()
		if Stopped then
			return
		end
		ConnectProp(Object, "Visible", Update, Conns)
		ConnectProp(Object, "AbsolutePosition", Update, Conns)
		ConnectProp(Object, "AbsoluteSize", Update, Conns)
		local Current: Instance? = (Object :: any).Parent
		while Current ~= nil do
			const IsALocal = (Current :: any).IsA
			if type(IsALocal) ~= "function" then
				break
			end
			if Current:IsA("LayerCollector") then
				if Root == nil or Current == Root then
					ConnectProp(Current, "Enabled", Update, Conns)
					ConnectProp(Current, "AbsolutePosition", Update, Conns)
					ConnectProp(Current, "AbsoluteSize", Update, Conns)
				end
				break
			end
			if Current:IsA("GuiObject") then
				const Gui = Current :: GuiObject
				ConnectProp(Gui, "Visible", Update, Conns)
				ConnectProp(Gui, "ClipsDescendants", function()
					if not Stopped then
						Follow()
					end
				end, Conns)
				if Gui:IsA("ScrollingFrame") then
					ConnectProp(Gui, "AbsolutePosition", Update, Conns)
					ConnectProp(Gui, "AbsoluteWindowSize", Update, Conns)
					ConnectProp(Gui, "CanvasPosition", Update, Conns)
				elseif Gui.ClipsDescendants or Gui:IsA("CanvasGroup") then
					ConnectProp(Gui, "AbsolutePosition", Update, Conns)
					ConnectProp(Gui, "AbsoluteSize", Update, Conns)
				end
			end
			if Current == Root then
				break
			end
			Current = Current.Parent
		end
		Update()
	end
	local AncestryConn: RBXScriptConnection? = nil
	const AncestrySig = (Object :: any).AncestryChanged
	if AncestrySig ~= nil then
		AncestryConn = (AncestrySig:Connect(Follow) :: any) :: RBXScriptConnection
	end
	local DestroyingConn: any = ConnectDestroy(Object, function()
		Stopped = true
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		Clear()
		Shown:Set(false)
	end)
	const function StopAll()
		if Stopped then
			return
		end
		Stopped = true
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		if DestroyingConn ~= nil then
			DestroyingConn:Disconnect()
			DestroyingConn = nil
		end
		Clear()
	end
	Shown:OnDestroy(StopAll)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(StopAll)
	end
	Follow()
	return Shown
end

const function Noop() end

--[[
Invokes `fn()` once as soon as `object` is visible (`Visible.Now(object, root?)`) — immediately if already visible, or
on the first visible transition. Returns an idempotent cancel callback (also cleaned up on `Destroying` or active scope
teardown).
]]
function Visible.Once(Object: Instance, Callback: () -> (), Root: Instance?): () -> ()
	const Run = Interfacer.BindContext(Callback)
	if Visible.Now(Object, Root) then
		Run()
		return Noop
	end
	local Done = false
	const NodeLocal = Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
		return VisibleLocal(Object, Root)
	end)
	local Unlisten: (() -> ())? = nil
	local DestroyingConn: any = nil
	const function Cancel()
		if Done then
			return
		end
		Done = true
		if DestroyingConn ~= nil then
			DestroyingConn:Disconnect()
			DestroyingConn = nil
		end
		if Unlisten ~= nil then
			const Stop: () -> () = Unlisten
			Unlisten = nil
			Stop()
		end
		NodeLocal:Destroy()
	end
	DestroyingConn = ConnectDestroy(Object, Cancel)
	Unlisten = Interfacer.WithOwner(nil, function(): () -> ()
		return Interfacer.Listen(NodeLocal, function(Shown: boolean)
			if Shown and not Done then
				Cancel()
				Run()
			end
		end)
	end)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Cancel)
	end
	return Cancel
end

return table.freeze(Visible)
