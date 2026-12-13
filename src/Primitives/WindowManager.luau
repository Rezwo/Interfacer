--!strict
--!optimize 2
--[[
Window stacking, focus tracking, geometry persistence, and keep-clear region coordinator for `Window` instances.
Supports isolated instances via `WindowManager.New()` and `WindowManager.Provide`, alongside a default shared manager.

```luau
WindowManager.Configure({
	Load = function(id)
    return settings.Windows[id]
end,
	Save = function(id, geometry) settings.Windows[id] = geometry end,
})
```
]]

const Interfacer = require("../Core")
const Geometry = require("./Geometry")
const Input = require("./Input")
const Interact = require("./Interact")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Enum = Interfacer.Compat.Enum
const Vector2 = Interfacer.Compat.Vector2

--[[
Saved window bounds and maximized state persisted by `WindowManager.Remember` and `WindowManager.Geometry`.
]]
export type Geometry = {
	-- Horizontal window position in pixels.
	x: number,
	-- Vertical window position in pixels.
	y: number,
	-- Window width in pixels.
	Width: number,
	-- Window height in pixels.
	Height: number,
	-- Whether the window was maximized when saved.
	Maximized: boolean?,
}

--[[
Registration record describing a managed window or overlay submitted to `WindowManager.Register`.
]]
export type Entry = {
	-- Returns the window's root `GuiObject`, or `nil` while unmounted.
	Element: () -> GuiObject?,
	-- Returns whether the window is currently visible on screen.
	Visible: () -> boolean,
	-- Closes the window when `WindowManager.closeAll` runs.
	Close: () -> (),
	-- Opaque handle identifying the window across focus, depth, and exclusion calls.
	Handle: unknown,
	-- Optional predicate returning `true` for non-focusable overlay entries.
	Overlay: (() -> boolean)?,
	-- Optional reader returning whether the window is currently minimized.
	Minimized: (() -> boolean)?,
	-- Optional setter used by `WindowManager.minimizeOthers` and its restore callback.
	SetMinimized: ((minimized: boolean, quiet: boolean?) -> ())?,
}

--[[
Persistence callbacks accepted by `WindowManager.Configure`.
]]
export type Config = {
	-- Optional loader queried once per uncached window ID.
	Load: ((id: string) -> Geometry?)?,
	-- Optional persistence callback invoked when remembered geometry changes.
	Save: ((id: string, geometry: Geometry) -> ())?,
}

--[[
Tracked keep-clear region registered by `WindowManager.KeepClear`.
]]
export type Clear = {
	--[[
	UI element whose bounds windows should avoid covering.
	]]
	read Object: GuiObject,
	--[[
	Reactive `AbsolutePosition` node tracked for `object`.
	]]
	read Position: Interfacer.Node<Vector2>,
	--[[
	Reactive `AbsoluteSize` node tracked for `object`.
	]]
	read Size: Interfacer.Node<Vector2>,
	--[[
	Reactive visibility node tracked for `object` (including ancestor `Visible` and `LayerCollector.Enabled`).
	]]
	read Visible: Interfacer.Node<boolean>,
}

--[[
Window coordinator interface returned by `WindowManager.New` and `WindowManager.Current`.
]]
export type Manager = {
	--[[
	Handle of the frontmost visible non-overlay window, or `nil` when none is visible.
	]]
	read Focused: Interfacer.Node<unknown>,
	--[[
	Monotonic revision counter incremented whenever stacking order or visibility changes.
	]]
	read Version: Interfacer.Node<number>,
	--[[
	Reactive array of currently registered keep-clear regions.
	]]
	read Clearing: Interfacer.Node<{ Clear }>,
	--[[
	Registers `object` as a keep-clear region and returns a cleanup callback.
	]]
	read KeepClear: (object: GuiObject) -> () -> (),
	--[[
	Registers a window `Entry` and returns an unregister callback.
	]]
	read Register: (entry: Entry) -> () -> (),
	--[[
	Brings `handle` to the top of the stacking order and updates focus.
	]]
	read Focus: (handle: unknown) -> (),
	--[[
	Returns the 1-based z-stack index of `handle` among non-overlay entries (`0` if absent).
	]]
	read Depth: (handle: unknown) -> number,
	--[[
	Re-syncs entry plugin hosts and recomputes `focused` and `version`.
	]]
	read Refresh: () -> (),
	--[[
	Returns all registered handles in back-to-front stacking order.
	]]
	read Windows: () -> { unknown },
	--[[
	Returns visible `GuiObject` elements for all registered windows other than `handle`.
	]]
	read Others: (handle: unknown) -> { GuiObject },
	--[[
	Closes every visible non-overlay window.
	]]
	read CloseAll: () -> (),
	--[[
	Returns visible `GuiObject` elements for registered overlay entries.
	]]
	read Overlays: () -> { GuiObject },
	--[[
	Returns `count + 1` above all non-overlay windows for layering overlays cleanly above windows.
	]]
	read Ceiling: () -> number,
	--[[
	Minimizes all visible non-overlay windows except `except` and returns a restore callback.
	]]
	read MinimizeOthers: (except: unknown) -> () -> (),
	--[[
	Returns cached or loaded `Geometry` for `id`, or `nil` if unknown.
	]]
	read Geometry: (id: string) -> Geometry?,
	--[[
	Caches `geometry` for `id` and invokes `config.Save` when changed.
	]]
	read Remember: (id: string, geometry: Geometry) -> (),
	--[[
	Replaces persistence callbacks for this manager.
	]]
	read Configure: (options: Config) -> (),
	--[[
	Tears down all entries, keep-clear regions, input listeners, and owned signals.
	]]
	read Destroy: (self: unknown) -> (),
}

const PluginGuiOf = PluginHost.Of

const function IsOverlay(EntryLocal: Entry): boolean
	return EntryLocal.Overlay ~= nil and EntryLocal.Overlay()
end

const function CreateManager(Owned: boolean): (Manager, () -> ())
	const Order: { Entry } = {}
	const Entries: { [Entry]: true } = {}
	const Remembered: { [string]: Geometry } = {}
	local ConfigLocal: Config = {}
	const Depths: { [any]: number } = {}
	local DepthsVersion = -1
	const ClearDisposers: { [Clear]: () -> () } = {}
	const EntryWatches: { [Entry]: () -> () } = {}
	const EntryElements: { [Entry]: GuiObject? } = {}
	const EntryPlugins: { [Entry]: PluginGui? } = {}
	local InputStop: (() -> ())? = nil
	local Destroyed = false

	const function MakeSignals(): (Interfacer.State<unknown>, Interfacer.State<number>, Interfacer.State<{ Clear }>)
		return Interfacer.Signal(nil :: unknown), Interfacer.Signal(0), Interfacer.Signal({} :: { Clear })
	end
	local FocusedSignal: Interfacer.State<unknown>, VersionSignal: Interfacer.State<number>, ClearingSignal: Interfacer.State<{ Clear }>
	if Owned then
		FocusedSignal, VersionSignal, ClearingSignal = MakeSignals()
	else
		FocusedSignal, VersionSignal, ClearingSignal = Interfacer.WithOwner(nil, MakeSignals)
	end

	const function Changed()
		if Destroyed then
			return
		end
		local Front: any = nil
		for Index = #Order, 1, -1 do
			const EntryLocal = Order[Index]
			if EntryLocal.Visible() and not IsOverlay(EntryLocal) then
				Front = EntryLocal.Handle
				break
			end
		end
		FocusedSignal:Set(Front)
		VersionSignal:Update(function(Count)
			return Count + 1
		end)
	end

	const function Focus(HandleLocal: unknown)
		for Index, EntryLocal in Order do
			if EntryLocal.Handle == HandleLocal then
				if Index ~= #Order then
					table.remove(Order, Index)
					table.insert(Order, EntryLocal)
				end
				Changed()
				return
			end
		end
	end

	const function Hit(EntryLocal: Entry, XLocal: number, YLocal: number, Source: PluginGui?): boolean
		const Element = EntryLocal.Element()
		if Element == nil or not EntryLocal.Visible() or not Interact.IsViewport2D(Element) then
			return false
		end
		const CachedPlugin = if EntryElements[EntryLocal] == Element
			then EntryPlugins[EntryLocal]
			else PluginGuiOf(Element)
		if CachedPlugin ~= Source then
			return false
		end
		if not Interact.PointIn(XLocal, YLocal, Element) then
			return false
		end
		return Visible.InClip(Element, Vector2.new(XLocal, YLocal))
	end

	const function OnPress(InputLocal: InputObject, _processed: boolean, Source: PluginGui?)
		const Kind = InputLocal.UserInputType
		if Kind ~= Enum.UserInputType.MouseButton1 and Kind ~= Enum.UserInputType.Touch then
			return
		end
		const XLocal, YLocal = InputLocal.Position.X, InputLocal.Position.Y
		for _, EntryLocal in Order do
			if IsOverlay(EntryLocal) and Hit(EntryLocal, XLocal, YLocal, Source) then
				return
			end
		end
		for Index = #Order, 1, -1 do
			const EntryLocal = Order[Index]
			if not IsOverlay(EntryLocal) and Hit(EntryLocal, XLocal, YLocal, Source) then
				const Element = EntryLocal.Element() :: GuiObject
				if
					type((Element :: any).FindFirstAncestorWhichIsA) == "function"
					and Interact.Covered(XLocal, YLocal, Element, InputLocal)
				then
					return
				end
				if EntryLocal.Handle ~= FocusedSignal:Peek() then
					Focus(EntryLocal.Handle)
				end
				return
			end
		end
	end

	const function Listen()
		if InputStop ~= nil or Destroyed then
			return
		end
		InputStop = Interfacer.WithOwner(nil, function(): () -> ()
			return Input.OnInputBegan(OnPress)
		end)
	end

	const function Unlisten()
		if InputStop ~= nil and #Order == 0 then
			const Stop = InputStop
			InputStop = nil
			Stop()
		end
	end

	const function UnsyncEntry(EntryLocal: Entry)
		const Stop = EntryWatches[EntryLocal]
		if Stop ~= nil then
			EntryWatches[EntryLocal] = nil
			Stop()
		end
		EntryPlugins[EntryLocal] = nil
		EntryElements[EntryLocal] = nil
	end

	const function SyncEntry(EntryLocal: Entry)
		const Element = EntryLocal.Element()
		const NextPlugin = PluginGuiOf(Element)
		if
			Element == EntryElements[EntryLocal]
			and NextPlugin == EntryPlugins[EntryLocal]
			and EntryWatches[EntryLocal] ~= nil
		then
			return
		end
		UnsyncEntry(EntryLocal)
		EntryElements[EntryLocal] = Element
		EntryPlugins[EntryLocal] = NextPlugin
		if Element == nil then
			return
		end
		local PluginStop: (() -> ())? = if NextPlugin ~= nil
			then Interfacer.WithOwner(nil, function(): () -> ()
				return Input.WatchPluginGui(NextPlugin)
			end)
			else nil
		const AncestrySig = (Element :: any).AncestryChanged
		local AncestryConn: RBXScriptConnection? = if AncestrySig ~= nil
			then AncestrySig:Connect(function()
				SyncEntry(EntryLocal)
			end)
			else nil
		EntryWatches[EntryLocal] = function()
			if AncestryConn ~= nil then
				AncestryConn:Disconnect()
				AncestryConn = nil
			end
			if PluginStop ~= nil then
				PluginStop()
				PluginStop = nil
			end
		end
	end

	const function KeepClear(Object: GuiObject): () -> ()
		if Destroyed then
			return function() end
		end
		const Scope, ClearLocal = Interfacer.WithOwner(nil, function()
			return Interfacer.Scope(function(): Clear
				return table.freeze({
					Object = Object,
					Position = Geometry.Track(Object, "AbsolutePosition"),
					Size = Geometry.Track(Object, "AbsoluteSize"),
					Visible = Visible.New(Object),
				})
			end)
		end)
		local DestroyingConn: any = nil
		local Disposed = false
		const function Release()
			if Disposed then
				return
			end
			Disposed = true
			if DestroyingConn ~= nil then
				DestroyingConn:Disconnect()
				DestroyingConn = nil
			end
			ClearDisposers[ClearLocal] = nil
			if not Destroyed then
				const Now = table.clone(ClearingSignal:Peek())
				const Index = table.find(Now, ClearLocal)
				if Index then
					table.remove(Now, Index)
					ClearingSignal:Set(Now)
				end
			end
			ClearLocal.Position:Destroy()
			ClearLocal.Size:Destroy()
			Scope:Destroy()
		end
		ClearDisposers[ClearLocal] = Release
		const List = table.clone(ClearingSignal:Peek())
		table.insert(List, ClearLocal)
		ClearingSignal:Set(List)
		const DestroySig = (Object :: any).Destroying
		if DestroySig ~= nil then
			const OnceFn = DestroySig.Once
			DestroyingConn = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> any)(DestroySig, Release)
				else DestroySig:Connect(Release)
		end
		if Interfacer.GetOwner() ~= nil then
			Interfacer.Cleanup(Release)
		end
		return Release
	end

	const function Register(EntryLocal: Entry): () -> ()
		if Destroyed then
			return function() end
		end
		if not Entries[EntryLocal] then
			Entries[EntryLocal] = true
			table.insert(Order, EntryLocal)
			Listen()
			SyncEntry(EntryLocal)
			Changed()
		end
		const function Unregister()
			if Entries[EntryLocal] then
				Entries[EntryLocal] = nil
				UnsyncEntry(EntryLocal)
				const Index = table.find(Order, EntryLocal)
				if Index then
					table.remove(Order, Index)
				end
				Unlisten()
				Changed()
			end
		end
		if Interfacer.GetOwner() ~= nil then
			Interfacer.Cleanup(Unregister)
		end
		return Unregister
	end

	const function Depth(HandleLocal: unknown): number
		const Version = VersionSignal:Get()
		if Version ~= DepthsVersion then
			DepthsVersion = Version
			table.clear(Depths)
			local CountLocal = 0
			for _, EntryLocal in Order do
				if not IsOverlay(EntryLocal) then
					CountLocal += 1
					Depths[EntryLocal.Handle] = CountLocal
				end
			end
		end
		return Depths[HandleLocal] or 0
	end

	const function Refresh()
		for _, EntryLocal in table.clone(Order) do
			if Entries[EntryLocal] then
				SyncEntry(EntryLocal)
			end
		end
		Changed()
	end

	const function Windows(): { unknown }
		const List: { unknown } = {}
		for _, EntryLocal in Order do
			table.insert(List, EntryLocal.Handle)
		end
		return List
	end

	const function Others(HandleLocal: unknown): { GuiObject }
		const List = {}
		for _, EntryLocal in Order do
			const Element = EntryLocal.Element()
			if EntryLocal.Handle ~= HandleLocal and Element and EntryLocal.Visible() then
				table.insert(List, Element)
			end
		end
		return List
	end

	const function CloseAll()
		if Destroyed then
			return
		end
		for _, EntryLocal in table.clone(Order) do
			if Entries[EntryLocal] and EntryLocal.Visible() and not IsOverlay(EntryLocal) then
				pcall(EntryLocal.Close)
			end
		end
	end

	const function Overlays(): { GuiObject }
		const List: { GuiObject } = {}
		for _, EntryLocal in Order do
			const Element = EntryLocal.Element()
			if Element and IsOverlay(EntryLocal) and EntryLocal.Visible() then
				table.insert(List, Element)
			end
		end
		return List
	end

	const function Ceiling(): number
		local CountLocal = 0
		for _, EntryLocal in Order do
			if not IsOverlay(EntryLocal) then
				CountLocal += 1
			end
		end
		return CountLocal + 1
	end

	const function MinimizeOthers(Except: unknown): () -> ()
		if Destroyed then
			return function() end
		end
		const Was: { { Entry: Entry, SetMinimized: (boolean, boolean?) -> (), Minimized: boolean } } = {}
		for _, EntryLocal in table.clone(Order) do
			if
				not Entries[EntryLocal]
				or EntryLocal.Handle == Except
				or IsOverlay(EntryLocal)
				or not EntryLocal.Visible()
			then
				continue
			end
			const MinimizedFn = EntryLocal.Minimized
			const SetMinimized = EntryLocal.SetMinimized
			if MinimizedFn == nil or SetMinimized == nil then
				continue
			end
			table.insert(Was, { Entry = EntryLocal, SetMinimized = SetMinimized, Minimized = MinimizedFn() == true })
			pcall(SetMinimized, true, true)
		end
		local Restored = false
		const function Restore()
			if Restored or Destroyed then
				return
			end
			Restored = true
			for _, Previous in Was do
				if not Destroyed and Entries[Previous.Entry] then
					pcall(Previous.SetMinimized, Previous.Minimized, nil)
				end
			end
		end
		if Interfacer.GetOwner() ~= nil then
			Interfacer.Cleanup(Restore)
		end
		return Restore
	end

	const function GeometryLocal(Id: string): Geometry?
		local Known = Remembered[Id]
		if Known == nil and ConfigLocal.Load then
			const Loaded = ConfigLocal.Load(Id)
			if Loaded ~= nil then
				Known = table.clone(Loaded)
				Remembered[Id] = Known
			end
		end
		return if Known ~= nil then table.clone(Known) else nil
	end

	const function Remember(Id: string, Value: Geometry)
		const Known = Remembered[Id]
		if
			Known
			and Known.x == Value.x
			and Known.y == Value.y
			and Known.Width == Value.Width
			and Known.Height == Value.Height
			and Known.Maximized == Value.Maximized
		then
			return
		end
		const Copy = table.clone(Value)
		Remembered[Id] = Copy
		if ConfigLocal.Save then
			ConfigLocal.Save(Id, table.clone(Copy))
		end
	end

	const function Configure(Options: Config)
		ConfigLocal = table.clone(Options)
	end

	const function ResetState()
		if not Owned then
			Destroyed = false
		end
		for _, Dispose in table.clone(ClearDisposers) do
			Dispose()
		end
		table.clear(ClearDisposers)
		for EntryLocal in table.clone(EntryWatches) do
			UnsyncEntry(EntryLocal)
		end
		table.clear(EntryPlugins)
		table.clear(EntryElements)
		if not Destroyed then
			ClearingSignal:Set({})
		end
		table.clear(Order)
		table.clear(Entries)
		table.clear(Remembered)
		table.clear(Depths)
		DepthsVersion = -1
		ConfigLocal = {}
		if InputStop ~= nil then
			const Stop = InputStop
			InputStop = nil
			Stop()
		end
		if not Destroyed then
			Changed()
		end
	end

	const function DestroyLocal(_self: any?)
		if not Owned then
			ResetState()
			return
		end
		if Destroyed then
			return
		end
		Destroyed = true
		ResetState()
		FocusedSignal:Destroy()
		VersionSignal:Destroy()
		ClearingSignal:Destroy()
	end

	const ManagerLocal: Manager = table.freeze({
		Focused = FocusedSignal :: Interfacer.Node<unknown>,
		Version = VersionSignal :: Interfacer.Node<number>,
		Clearing = ClearingSignal :: Interfacer.Node<{ Clear }>,
		KeepClear = KeepClear,
		Register = Register,
		Focus = Focus,
		Depth = Depth,
		Refresh = Refresh,
		Windows = Windows,
		Others = Others,
		CloseAll = CloseAll,
		Overlays = Overlays,
		Ceiling = Ceiling,
		MinimizeOthers = MinimizeOthers,
		Geometry = GeometryLocal,
		Remember = Remember,
		Configure = Configure,
		Destroy = DestroyLocal,
	})
	return ManagerLocal, ResetState
end

const DefaultManager, ResetDefault = CreateManager(false)
const ManagerContext: Interfacer.Context<Manager> = Interfacer.Context(DefaultManager)

const WindowManager = {}

--[[
Creates an isolated `WindowManager` instance owned by the active Interfacer scope.
]]
function WindowManager.New(): Manager
	const ManagerLocal = CreateManager(true)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(ManagerLocal)
	end
	return ManagerLocal
end

--[[
Runs `fn` with `manager` bound as the active `WindowManager` context and returns its result.
]]
function WindowManager.Provide<R>(ManagerLocal: Manager, Callback: () -> R): R
	return ManagerContext:Provide(ManagerLocal, Callback)
end

--[[
Returns the `Manager` active in the current Interfacer context, or the default shared manager.
]]
function WindowManager.Current(): Manager
	return ManagerContext:Get()
end

--[[
Registers `object` as a keep-clear region on the current manager and returns an idempotent release function.
Automatically cleans up on `object` destruction or active Interfacer scope teardown.
]]
function WindowManager.KeepClear(Object: GuiObject): () -> ()
	return ManagerContext:Get().KeepClear(Object)
end

--[[
Registers a window `entry` on the current manager and returns an unregister callback bound to the active Interfacer scope.
]]
function WindowManager.Register(EntryLocal: Entry): () -> ()
	return ManagerContext:Get().Register(EntryLocal)
end

--[[
Brings the window matching `handle` to the front of the stacking order on the current manager and updates focus.
]]
function WindowManager.Focus(HandleLocal: unknown)
	ManagerContext:Get().Focus(HandleLocal)
end

--[[
Returns the 1-based z-stack depth of `handle` among non-overlay entries on the current manager, or `0` if unregistered.
]]
function WindowManager.Depth(HandleLocal: unknown): number
	return ManagerContext:Get().Depth(HandleLocal)
end

--[[
Re-syncs plugin host watchers for registered windows on the current manager and recomputes focus and version state.
]]
function WindowManager.Refresh()
	ManagerContext:Get().Refresh()
end

--[[
Returns all registered window handles on the current manager in back-to-front stacking order.
]]
function WindowManager.Windows(): { unknown }
	return ManagerContext:Get().Windows()
end

--[[
Returns visible `GuiObject` elements for all registered windows other than `handle` on the current manager.
]]
function WindowManager.Others(HandleLocal: unknown): { GuiObject }
	return ManagerContext:Get().Others(HandleLocal)
end

--[[
Closes every visible non-overlay window registered on the current manager.
]]
function WindowManager.CloseAll()
	ManagerContext:Get().CloseAll()
end

--[[
Returns visible `GuiObject` elements for registered overlay entries on the current manager.
]]
function WindowManager.Overlays(): { GuiObject }
	return ManagerContext:Get().Overlays()
end

--[[
Returns `count + 1` above all non-overlay windows on the current manager for layering overlays above windows.
]]
function WindowManager.Ceiling(): number
	return ManagerContext:Get().Ceiling()
end

--[[
Minimizes every visible non-overlay window except `except` on the current manager and returns an idempotent restore callback.
]]
function WindowManager.MinimizeOthers(Except: unknown): () -> ()
	return ManagerContext:Get().MinimizeOthers(Except)
end

--[[
Returns cached or `config.Load`-supplied `Geometry` for `id` on the current manager, or `nil` if none exists.
]]
function WindowManager.Geometry(Id: string): Geometry?
	return ManagerContext:Get().Geometry(Id)
end

--[[
Caches `geometry` under `id` on the current manager and calls `config.Save` when the saved values change.
]]
function WindowManager.Remember(Id: string, GeometryLocal: Geometry)
	ManagerContext:Get().Remember(Id, GeometryLocal)
end

--[[
Configures geometry persistence callbacks (`load` and `save`) on the current manager.
]]
function WindowManager.Configure(Options: Config)
	ManagerContext:Get().Configure(Options)
end

Testing.Register("WindowManager", { Reset = ResetDefault })

--- @ignore
type WindowManagerModule = typeof(WindowManager) & {
	--[[
	Handle of the frontmost visible non-overlay window on the current manager, or `nil` when none is visible.
	]]
	read Focused: Interfacer.Node<unknown>,
	--[[
	Monotonic revision counter on the current manager incremented when window order or visibility changes.
	]]
	read Version: Interfacer.Node<number>,
	--[[
	Reactive array of keep-clear regions registered on the current manager.
	]]
	read Clearing: Interfacer.Node<{ Clear }>,
}

const WindowManagerMT = table.freeze({
	__index = function(_self: any, Key: any): any
		if Key == "Focused" then
			return ManagerContext:Get().Focused
		elseif Key == "Version" then
			return ManagerContext:Get().Version
		elseif Key == "Clearing" then
			return ManagerContext:Get().Clearing
		end
		return nil
	end,
})

return (table.freeze(setmetatable(WindowManager, WindowManagerMT)) :: any) :: WindowManagerModule
