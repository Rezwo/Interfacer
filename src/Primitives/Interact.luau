--!strict
--!optimize 2
--[[
Interaction state as read-only boolean nodes (`hover`, `press`, `selected`, `focused`) and hit tests (`pointIn`, `sunk`,
`covered`, `isViewport2D`).
]]

const Interfacer = require("../Core")
const Handles = require("./Handles")
const Input = require("./Input")
const InteractHit = require("./InteractHit")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")

const Enum = Interfacer.Compat.Enum

--[[
Engine services `press` and `selected` listen to; specs inject stand-ins via `Testing.Seam("Interact")`.
]]
export type Services = {
	--[[
	`GuiService` instance providing `SelectedObject`, `MenuIsOpen`, and `GetGuiInset`.
	]]
	GuiService: GuiService,
	--[[
	`UserInputService` instance providing pointer, touch, and keyboard state.
	]]
	UserInputService: UserInputService,
}

--[[
Configuration passed to `Interact.Hover`.
]]
export type HoverOptions = {
	--[[
	When `true`, only GUIs outside the target cover it, so a row, card, or scrolling area stays hovered over its own
	descendant buttons.
	]]
	Within: boolean?,
}

--[[
Service container passed to `Interact.Hover` (or mocked in specs), where `events` supplies an object's own pointer
signals.
]]
export type HoverServices = {
	--[[
	`GuiService` instance or test stand-in.
	]]
	GuiService: any,
	--[[
	`UserInputService` instance or test stand-in.
	]]
	UserInputService: any,
	--[[
	`RunService` instance or test stand-in.
	]]
	RunService: any,
	--[[
	Optional provider returning an object's input signal surface in place of the instance itself.
	]]
	Events: ((object: any) -> any)?,
}

const HAS_ROBLOX = Enum ~= nil and Enum.UserInputType ~= nil

const MOUSE_MOVEMENT: any = if HAS_ROBLOX then Enum.UserInputType.MouseMovement else table.freeze({})
const MOUSE_BUTTON1: any = if HAS_ROBLOX then Enum.UserInputType.MouseButton1 else table.freeze({})
const TOUCH: any = if HAS_ROBLOX then Enum.UserInputType.Touch else table.freeze({})
const STATE_END: any = if HAS_ROBLOX then Enum.UserInputState.End else table.freeze({})
const STATE_CANCEL: any = if HAS_ROBLOX then Enum.UserInputState.Cancel else table.freeze({})
const ACTIVATE_KEYS: { [any]: boolean } = if HAS_ROBLOX
	then {
		[Enum.KeyCode.ButtonA] = true,
		[Enum.KeyCode.Return] = true,
		[Enum.KeyCode.KeypadEnter] = true,
	}
	else {}

local EngineLocal: HoverServices? = nil
local HoverOverride: HoverServices? = nil

const ClearMemo = InteractHit.ClearMemo
const ClearMemoFor = InteractHit.ClearMemoFor
const GetService = InteractHit.GetService
const MenuOpen = InteractHit.MenuOpen
const GuiInset = InteractHit.GuiInset
const GuisAt = InteractHit.GuisAt
const TryConnect = InteractHit.TryConnect
const TryConnectProperty = InteractHit.TryConnectProperty
const IsPluginGui = InteractHit.IsPluginGui
const MenuBlocks = InteractHit.MenuBlocks
const Find3DCollector = InteractHit.Find3DCollector
const Is3DVisible = InteractHit.Is3DVisible
const HitRoot = InteractHit.HitRoot
const Scan = InteractHit.Scan
const IsClaimedOnRoot = InteractHit.IsClaimedOnRoot
const ClaimedAt = InteractHit.ClaimedAt
const PluginGuiOf = PluginHost.Of

const function EngineServices(): HoverServices?
	local Resolved = EngineLocal
	if Resolved == nil then
		const GuiServiceLocal = GetService("GuiService")
		if GuiServiceLocal == nil then
			return nil
		end
		const Created: HoverServices = {
			GuiService = GuiServiceLocal :: any,
			UserInputService = GetService("UserInputService"),
			RunService = GetService("RunService"),
		}
		EngineLocal = Created
		Resolved = Created
	end
	return Resolved
end

--[[
Returns `true` when `(x, y)` lies inside `object`'s inclusive axis-aligned bounds (ignoring rotation).
]]
const function PointIn(XLocal: number, YLocal: number, Object: GuiObject): boolean
	return InteractHit.PointIn(XLocal, YLocal, Object)
end

--[[
Returns `true` when `object` renders in 2D viewport or `PluginGui` space rather than inside a 3D `BillboardGui` or
`SurfaceGuiBase`.
]]
const function IsViewport2D(Object: any): boolean
	return InteractHit.IsViewport2D(Object)
end

--[[
Returns `true` when input at `(x, y)` is claimed by an `Active` or input-sinking GUI rendered above `object`, or while
the Roblox core menu is open outside a `PluginGui`.
]]
const function Sunk(XLocal: number, YLocal: number, Object: GuiObject, Token: any?): boolean
	return ClaimedAt(HoverOverride or EngineServices(), XLocal, YLocal, Object, Token, false)
end

--[[
Returns `true` when input at `(x, y)` is claimed by an `Active` or input-sinking GUI rendered above and outside
`object` (allowing descendants of `object` through).
]]
const function Covered(XLocal: number, YLocal: number, Object: GuiObject, Token: any?): boolean
	return ClaimedAt(HoverOverride or EngineServices(), XLocal, YLocal, Object, Token, true)
end

--- @ignore
type CleanFn = { Disconnect: (self: any) -> () } | () -> ()

--- @ignore
type Listener = {
	Count: number,
	Stops: { CleanFn }?,
	Open: () -> { CleanFn },
	Last: any?,
}

const function DisposeStop(Item: CleanFn)
	if type(Item) == "function" then
		Item()
	else
		Item:Disconnect()
	end
end

const function DisposeStops(List: { CleanFn })
	for _, Item in List do
		DisposeStop(Item)
	end
end

const function Retain(ListenerLocal: Listener)
	ListenerLocal.Count += 1
	if ListenerLocal.Count == 1 and ListenerLocal.Stops == nil then
		ListenerLocal.Stops = Interfacer.WithOwner(nil, ListenerLocal.Open)
	end
end

const function Release(ListenerLocal: Listener)
	ListenerLocal.Count -= 1
	const Stops = ListenerLocal.Stops
	if ListenerLocal.Count <= 0 and Stops ~= nil then
		ListenerLocal.Count = 0
		ListenerLocal.Stops = nil
		ListenerLocal.Last = nil
		ClearMemo()
		DisposeStops(Stops)
	end
end

--- @ignore
type Handler = (any) -> ()
--- @ignore
type Hub = Listener & {
	Handlers: { [Instance]: { [Handler]: true } },
	Last: Instance?,
}

--- @ignore
type Entry = {
	Object: GuiObject,
	State: Interfacer.State<boolean>,
	Within: boolean,
	Root: Instance?,
	InWorld3d: boolean?,
	Touch: InputObject?,
	HasAncestry: boolean?,
	HitRootResolved: boolean?,
	CachedHitRoot: Instance?,
	PluginGuiResolved: boolean?,
	CachedPluginGui: PluginGui?,
	Collector3dResolved: boolean?,
	Cached3DCollector: any?,
}

--- @ignore
type Tracker = Listener & {
	EnvRef: { Env: any },
	IsDefault: boolean,
	Inside: { [Entry]: true },
	World3d: { [Entry]: true },
	Touched: { [Entry]: true },
	PluginFocus: { [any]: { Count: number, Stop: CleanFn } }?,
	x: number?,
	y: number?,
}

--- @ignore
type PressEntry = {
	Held: InputObject?,
	PluginRoot: PluginGui?,
	ObjectReleaseListener: RBXScriptConnection?,
	StateListener: RBXScriptConnection?,
	Release: () -> (),
}

--- @ignore
type PressHub = {
	EnvRef: { Env: any },
	IsDefault: boolean,
	Active: { [PressEntry]: true },
	Count: number,
	NonPluginCount: number,
	Stops: { CleanFn }?,
	MenuStop: RBXScriptConnection?,
	PluginFocus: { [any]: { Count: number, Conn: RBXScriptConnection } }?,
}

--- @ignore
type Registry = {
	EnvRef: { Env: any },
	Consumers: number,
	Activate: Hub,
	Selected: Hub,
	Hover: Tracker,
	PressRelease: PressHub,
}

const Registries: { [any]: Registry } = setmetatable({}, { __mode = "k" }) :: any

const ScratchPool: { { any } } = {}
const RootHits: { [any]: { GuiObject } | false } = {}

const function BorrowScratch<T>(): { T }
	const Count = #ScratchPool
	if Count > 0 then
		const Reused = ScratchPool[Count]
		ScratchPool[Count] = nil
		return Reused :: { T }
	end
	return {}
end

const function ReturnScratch<T>(List: { T })
	table.clear(List)
	if #ScratchPool < 8 then
		table.insert(ScratchPool, List :: { any })
	end
end

const function CopySet<T>(Source: { [T]: true }): { T }
	const Out = BorrowScratch() :: { T }
	for EntryLocal in Source do
		table.insert(Out, EntryLocal)
	end
	return Out
end

const function Dispatch(HubLocal: Hub, Object: Instance?, Value: any)
	const Set = if Object ~= nil then HubLocal.Handlers[Object] else nil
	if Set == nil then
		return
	end
	const First = next(Set)
	if First == nil then
		return
	end
	if next(Set, First) == nil then
		First(Value)
		return
	end
	const List = CopySet(Set)
	for _, HandlerLocal in List do
		if Set[HandlerLocal] then
			HandlerLocal(Value)
		end
	end
	ReturnScratch(List)
end

const function HubAdd(HubLocal: Hub, Object: Instance, HandlerLocal: Handler)
	local Set = HubLocal.Handlers[Object]
	if Set == nil then
		Set = {}
		HubLocal.Handlers[Object] = Set
	end
	if not Set[HandlerLocal] then
		Set[HandlerLocal] = true
		Retain(HubLocal)
	end
end

const function HubRemove(HubLocal: Hub, Object: Instance, HandlerLocal: Handler)
	const Set = HubLocal.Handlers[Object]
	if Set == nil or not Set[HandlerLocal] then
		return
	end
	Set[HandlerLocal] = nil
	if next(Set) == nil then
		HubLocal.Handlers[Object] = nil
	end
	Release(HubLocal)
end

const function RootCursor(TrackerLocal: Tracker, Root: any): (number?, number?)
	if IsPluginGui(Root) then
		const Succeeded, At = pcall(Root.GetRelativeMousePosition, Root)
		if Succeeded and At ~= nil then
			return At.X, At.Y
		end
		return nil, nil
	end
	return TrackerLocal.x, TrackerLocal.y
end

const function LeavesMouse(Kind: any): boolean
	if Kind == nil then
		return false
	elseif TOUCH ~= nil and Kind == TOUCH then
		return true
	elseif type(Kind) ~= "userdata" and type(Kind) ~= "table" then
		return false
	end
	const NameLocal = Kind.Name
	return type(NameLocal) == "string" and string.sub(NameLocal, 1, 7) == "Gamepad"
end

const function SettleTouch(TrackerLocal: Tracker, EntryLocal: Entry)
	if EntryLocal.Touch ~= nil then
		EntryLocal.Touch = nil
		TrackerLocal.Touched[EntryLocal] = nil
		Release(TrackerLocal)
	end
	if EntryLocal.Root == nil and not EntryLocal.InWorld3d then
		EntryLocal.State:Set(false)
	end
	ClearMemo()
end

local Leave: (tracker: Tracker, entry: Entry) -> ()

const function Leave3D(TrackerLocal: Tracker, EntryLocal: Entry)
	if EntryLocal.InWorld3d then
		EntryLocal.InWorld3d = nil
		TrackerLocal.World3d[EntryLocal] = nil
		Release(TrackerLocal)
	end
	if EntryLocal.Touch == nil and EntryLocal.Root == nil then
		EntryLocal.State:Set(false)
	end
end

const function Enter3D(TrackerLocal: Tracker, EntryLocal: Entry)
	if not EntryLocal.InWorld3d then
		EntryLocal.InWorld3d = true
		TrackerLocal.World3d[EntryLocal] = true
		Retain(TrackerLocal)
	end
end

const function ReleaseRoot(TrackerLocal: Tracker, Root: any)
	const Map = TrackerLocal.PluginFocus
	if Map == nil then
		return
	end
	const Record = Map[Root]
	if Record == nil then
		return
	end
	Record.Count -= 1
	if Record.Count == 0 then
		Map[Root] = nil
		DisposeStop(Record.Stop)
	end
end

const function InvalidateEntryCache(EntryLocal: Entry)
	EntryLocal.HitRootResolved = nil
	EntryLocal.CachedHitRoot = nil
	EntryLocal.PluginGuiResolved = nil
	EntryLocal.CachedPluginGui = nil
	EntryLocal.Collector3dResolved = nil
	EntryLocal.Cached3DCollector = nil
end

const function EntryHitRoot(EntryLocal: Entry): Instance?
	if EntryLocal.HasAncestry then
		if not EntryLocal.HitRootResolved then
			EntryLocal.HitRootResolved = true
			EntryLocal.CachedHitRoot = HitRoot(EntryLocal.Object)
		end
		return EntryLocal.CachedHitRoot
	end
	return HitRoot(EntryLocal.Object)
end

const function EntryPluginGui(EntryLocal: Entry): PluginGui?
	if EntryLocal.HasAncestry then
		if not EntryLocal.PluginGuiResolved then
			EntryLocal.PluginGuiResolved = true
			EntryLocal.CachedPluginGui = PluginGuiOf(EntryLocal.Object)
		end
		return EntryLocal.CachedPluginGui
	end
	return PluginGuiOf(EntryLocal.Object)
end

const function Entry3DCollector(EntryLocal: Entry): any
	if EntryLocal.HasAncestry then
		if not EntryLocal.Collector3dResolved then
			EntryLocal.Collector3dResolved = true
			EntryLocal.Cached3DCollector = Find3DCollector(EntryLocal.Object)
		end
		return EntryLocal.Cached3DCollector
	end
	return Find3DCollector(EntryLocal.Object)
end

const function RetainRoot(TrackerLocal: Tracker, Root: any)
	if not IsPluginGui(Root) then
		return
	end
	const Existing = TrackerLocal.PluginFocus
	local Map: { [any]: { Count: number, Stop: CleanFn } }
	if Existing ~= nil then
		Map = Existing
	else
		Map = {}
		TrackerLocal.PluginFocus = Map
	end
	const Record = Map[Root]
	if Record ~= nil then
		Record.Count += 1
		return
	end
	if TrackerLocal.IsDefault then
		const Stop = Interfacer.WithOwner(nil, function(): CleanFn
			return Input.WatchPluginGui(Root)
		end)
		Map[Root] = { Count = 1, Stop = Stop }
		return
	end
	const Succeeded, Connection = pcall(function(): any
		const SignalValue = Root.WindowFocusReleased
		if SignalValue == nil then
			return nil
		end
		return SignalValue:Connect(function()
			if next(TrackerLocal.Inside) ~= nil then
				const List = CopySet(TrackerLocal.Inside)
				for _, EntryLocal in List do
					if TrackerLocal.Inside[EntryLocal] and EntryLocal.Root == Root then
						Leave(TrackerLocal, EntryLocal)
					end
				end
				ReturnScratch(List)
			end
			ClearMemoFor(Root)
		end)
	end)
	if Succeeded and Connection ~= nil then
		Map[Root] = { Count = 1, Stop = Connection :: RBXScriptConnection }
	end
end

const function AttachRoot(TrackerLocal: Tracker, EntryLocal: Entry, Root: Instance)
	const PrevRoot = EntryLocal.Root
	if PrevRoot == Root then
		return
	end
	EntryLocal.Root = Root
	RetainRoot(TrackerLocal, Root)
	if PrevRoot == nil then
		TrackerLocal.Inside[EntryLocal] = true
		Retain(TrackerLocal)
	else
		ReleaseRoot(TrackerLocal, PrevRoot)
		ClearMemoFor(PrevRoot)
	end
end

Leave = function(TrackerLocal: Tracker, EntryLocal: Entry)
	const PrevRoot = EntryLocal.Root
	if PrevRoot ~= nil then
		ClearMemoFor(PrevRoot)
		EntryLocal.Root = nil
		TrackerLocal.Inside[EntryLocal] = nil
		ReleaseRoot(TrackerLocal, PrevRoot)
		Release(TrackerLocal)
	end
	if EntryLocal.Touch == nil and not EntryLocal.InWorld3d then
		EntryLocal.State:Set(false)
	end
end

const function StepTracker(TrackerLocal: Tracker)
	ClearMemo()
	const CurEnv: HoverServices? = TrackerLocal.EnvRef.Env
	const OpenLocal = MenuOpen(CurEnv)
	if OpenLocal then
		if next(TrackerLocal.Touched) ~= nil then
			const List = CopySet(TrackerLocal.Touched)
			for _, EntryLocal in List do
				if TrackerLocal.Touched[EntryLocal] and EntryPluginGui(EntryLocal) == nil then
					SettleTouch(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
		if next(TrackerLocal.World3d) ~= nil then
			const List = CopySet(TrackerLocal.World3d)
			for _, EntryLocal in List do
				if TrackerLocal.World3d[EntryLocal] and EntryPluginGui(EntryLocal) == nil then
					Leave3D(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
	elseif next(TrackerLocal.World3d) ~= nil then
		const List = CopySet(TrackerLocal.World3d)
		for _, EntryLocal in List do
			if TrackerLocal.World3d[EntryLocal] then
				const Collector = Entry3DCollector(EntryLocal)
				if not Is3DVisible(EntryLocal.Object, Collector) then
					Leave3D(TrackerLocal, EntryLocal)
				end
			end
		end
		ReturnScratch(List)
	end
	if next(TrackerLocal.Inside) ~= nil then
		table.clear(RootHits)
		const List = CopySet(TrackerLocal.Inside)
		for _, EntryLocal in List do
			if not TrackerLocal.Inside[EntryLocal] then
				continue
			end
			const PrevRoot: any = EntryLocal.Root
			if PrevRoot == nil then
				continue
			end
			const Root: any = EntryHitRoot(EntryLocal)
			if Root == nil then
				Leave(TrackerLocal, EntryLocal)
				continue
			end
			AttachRoot(TrackerLocal, EntryLocal, Root)
			if OpenLocal and not IsPluginGui(Root) then
				EntryLocal.State:Set(false)
				continue
			end
			local CachedList = RootHits[Root]
			if CachedList == nil then
				const Rx, Ry = RootCursor(TrackerLocal, Root)
				const Queried = if Rx ~= nil then GuisAt(Root, Rx, Ry :: number) else nil
				CachedList = if Queried ~= nil then Queried else false
				RootHits[Root] = CachedList
			end
			if CachedList == false then
				if EntryLocal.Touch == nil and not EntryLocal.InWorld3d then
					EntryLocal.State:Set(false)
				end
				continue
			end
			const Found, Claimed = Scan(CachedList :: { GuiObject }, EntryLocal.Object, EntryLocal.Within)
			if not Found then
				Leave(TrackerLocal, EntryLocal)
			elseif EntryLocal.Touch == nil then
				EntryLocal.State:Set(not Claimed)
			end
		end
		ReturnScratch(List)
		table.clear(RootHits)
	end
end

const function ConnectTracker(TrackerLocal: Tracker): { CleanFn }
	const Env = TrackerLocal.EnvRef.Env
	if Env == nil then
		return {}
	end
	TrackerLocal.x, TrackerLocal.y = nil, nil
	const Uis = Env.UserInputService
	const function ClearViewportMouse()
		if next(TrackerLocal.Inside) ~= nil then
			const List = CopySet(TrackerLocal.Inside)
			for _, EntryLocal in List do
				if TrackerLocal.Inside[EntryLocal] and not IsPluginGui(EntryLocal.Root) then
					Leave(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
		if next(TrackerLocal.World3d) ~= nil then
			const List = CopySet(TrackerLocal.World3d)
			for _, EntryLocal in List do
				if TrackerLocal.World3d[EntryLocal] then
					Leave3D(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
		ClearMemo()
	end
	const function ClearAllMouse()
		ClearViewportMouse()
		if next(TrackerLocal.Inside) ~= nil then
			const List = CopySet(TrackerLocal.Inside)
			for _, EntryLocal in List do
				if TrackerLocal.Inside[EntryLocal] then
					Leave(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
	end
	const OnHeartbeat = Env.RunService.Heartbeat:Connect(function()
		StepTracker(TrackerLocal)
	end)
	const OnChanged = Uis.InputChanged:Connect(function(Changed: InputObject)
		if Changed.UserInputType == MOUSE_MOVEMENT then
			TrackerLocal.x, TrackerLocal.y = Changed.Position.X, Changed.Position.Y
		end
	end)
	const function HandleTouchEnded(Ended: InputObject)
		if Ended.UserInputType == TOUCH and next(TrackerLocal.Touched) ~= nil then
			const List = CopySet(TrackerLocal.Touched)
			for _, EntryLocal in List do
				if TrackerLocal.Touched[EntryLocal] and EntryLocal.Touch == Ended then
					SettleTouch(TrackerLocal, EntryLocal)
				end
			end
			ReturnScratch(List)
		end
	end
	const OnLastInput = Uis.LastInputTypeChanged:Connect(function(Kind: any)
		if LeavesMouse(Kind) then
			ClearAllMouse()
		end
	end)
	if TrackerLocal.IsDefault then
		const OnEnded: CleanFn = Input.OnInputEnded(function(Ended: InputObject)
			HandleTouchEnded(Ended)
		end)
		const OnFocusReleased: CleanFn = Input.OnWindowFocusReleased(function(Source: PluginGui?)
			if Source == nil then
				ClearViewportMouse()
				return
			end
			if next(TrackerLocal.Inside) ~= nil then
				const List = CopySet(TrackerLocal.Inside)
				for _, EntryLocal in List do
					if TrackerLocal.Inside[EntryLocal] and EntryLocal.Root == Source then
						Leave(TrackerLocal, EntryLocal)
					end
				end
				ReturnScratch(List)
			end
			ClearMemoFor(Source)
		end)
		return { OnHeartbeat, OnChanged, OnEnded, OnLastInput, OnFocusReleased }
	end
	const OnEnded = Uis.InputEnded:Connect(HandleTouchEnded)
	const OnFocusReleased = Uis.WindowFocusReleased:Connect(ClearViewportMouse)
	return { OnHeartbeat, OnChanged, OnEnded, OnLastInput, OnFocusReleased }
end

const function MatchesHeld(Current: InputObject?, InputLocal: InputObject): boolean
	if Current == nil then
		return false
	elseif InputLocal == Current then
		return true
	end
	const Kind = Current.UserInputType
	return Kind ~= TOUCH and InputLocal.UserInputType == Kind and InputLocal.KeyCode == Current.KeyCode
end

const function RetainPressPluginFocus(HubLocal: PressHub, PluginRoot: PluginGui)
	const Existing = HubLocal.PluginFocus
	local Map: { [any]: { Count: number, Conn: RBXScriptConnection } }
	if Existing ~= nil then
		Map = Existing
	else
		Map = {}
		HubLocal.PluginFocus = Map
	end
	const Record = Map[PluginRoot]
	if Record ~= nil then
		Record.Count += 1
		return
	end
	const Connection = TryConnect(PluginRoot, "WindowFocusReleased", function()
		if next(HubLocal.Active) == nil then
			return
		end
		const List = CopySet(HubLocal.Active)
		for _, EntryLocal in List do
			if HubLocal.Active[EntryLocal] and EntryLocal.PluginRoot == PluginRoot then
				EntryLocal.Release()
			end
		end
		ReturnScratch(List)
	end)
	if Connection ~= nil then
		Map[PluginRoot] = { Count = 1, Conn = Connection }
	end
end

const function ReleasePressPluginFocus(HubLocal: PressHub, PluginRoot: PluginGui)
	const Map = HubLocal.PluginFocus
	if Map == nil then
		return
	end
	const Record = Map[PluginRoot]
	if Record == nil then
		return
	end
	Record.Count -= 1
	if Record.Count <= 0 then
		Map[PluginRoot] = nil
		Record.Conn:Disconnect()
	end
end

const function OpenPressGlobal(HubLocal: PressHub)
	const CurEnv = HubLocal.EnvRef.Env
	if CurEnv == nil or HubLocal.Stops ~= nil then
		return
	end
	if HubLocal.IsDefault then
		const StopEnded = Interfacer.WithOwner(nil, function()
			return Input.OnInputEnded(function(Ended: InputObject)
				if next(HubLocal.Active) == nil then
					return
				end
				const List = CopySet(HubLocal.Active)
				for _, EntryLocal in List do
					if HubLocal.Active[EntryLocal] and MatchesHeld(EntryLocal.Held, Ended) then
						EntryLocal.Release()
					end
				end
				ReturnScratch(List)
			end)
		end)
		const StopFocus = Interfacer.WithOwner(nil, function()
			return Input.OnWindowFocusReleased(function(Source: PluginGui?)
				if next(HubLocal.Active) == nil then
					return
				end
				const List = CopySet(HubLocal.Active)
				for _, EntryLocal in List do
					if HubLocal.Active[EntryLocal] and (Source == nil or Source == EntryLocal.PluginRoot) then
						EntryLocal.Release()
					end
				end
				ReturnScratch(List)
			end)
		end)
		HubLocal.Stops = { StopEnded, StopFocus }
		return
	end
	const Stops: { CleanFn } = {}
	const Uis = CurEnv.UserInputService
	const EndedConn: CleanFn = Uis.InputEnded:Connect(function(Ended: InputObject)
		if next(HubLocal.Active) == nil then
			return
		end
		const List = CopySet(HubLocal.Active)
		for _, EntryLocal in List do
			if HubLocal.Active[EntryLocal] and MatchesHeld(EntryLocal.Held, Ended) then
				EntryLocal.Release()
			end
		end
		ReturnScratch(List)
	end)
	Stops[1] = EndedConn
	const FocusConn: CleanFn? = TryConnect(Uis, "WindowFocusReleased", function()
		if next(HubLocal.Active) == nil then
			return
		end
		const List = CopySet(HubLocal.Active)
		for _, EntryLocal in List do
			if HubLocal.Active[EntryLocal] then
				EntryLocal.Release()
			end
		end
		ReturnScratch(List)
	end)
	if FocusConn ~= nil then
		Stops[#Stops + 1] = FocusConn
	end
	HubLocal.Stops = Stops
end

const function OpenPressMenu(HubLocal: PressHub)
	const CurEnv = HubLocal.EnvRef.Env
	if CurEnv == nil or HubLocal.MenuStop ~= nil then
		return
	end
	const GuiServiceLocal: any = CurEnv.GuiService
	if GuiServiceLocal == nil or type(GuiServiceLocal.GetPropertyChangedSignal) ~= "function" then
		return
	end
	const Succeeded, SignalValue = pcall(GuiServiceLocal.GetPropertyChangedSignal, GuiServiceLocal, "MenuIsOpen")
	if not Succeeded or SignalValue == nil then
		return
	end
	HubLocal.MenuStop = SignalValue:Connect(function()
		const ActiveEnv = HubLocal.EnvRef.Env
		if ActiveEnv == nil or not MenuOpen(ActiveEnv) or next(HubLocal.Active) == nil then
			return
		end
		const List = CopySet(HubLocal.Active)
		for _, EntryLocal in List do
			if HubLocal.Active[EntryLocal] and EntryLocal.PluginRoot == nil then
				EntryLocal.Release()
			end
		end
		ReturnScratch(List)
	end)
end

const function PressHubAdd(HubLocal: PressHub, EntryLocal: PressEntry)
	if HubLocal.Active[EntryLocal] then
		return
	end
	HubLocal.Active[EntryLocal] = true
	HubLocal.Count += 1
	if HubLocal.Count == 1 then
		OpenPressGlobal(HubLocal)
	end
	if EntryLocal.PluginRoot ~= nil then
		if not HubLocal.IsDefault then
			RetainPressPluginFocus(HubLocal, EntryLocal.PluginRoot)
		end
	else
		HubLocal.NonPluginCount += 1
		if HubLocal.NonPluginCount == 1 then
			OpenPressMenu(HubLocal)
		end
	end
end

const function PressHubRemove(HubLocal: PressHub, EntryLocal: PressEntry, PrevPlugin: PluginGui?)
	if not HubLocal.Active[EntryLocal] then
		return
	end
	HubLocal.Active[EntryLocal] = nil
	HubLocal.Count -= 1
	if PrevPlugin ~= nil then
		if not HubLocal.IsDefault then
			ReleasePressPluginFocus(HubLocal, PrevPlugin)
		end
	else
		HubLocal.NonPluginCount -= 1
		if HubLocal.NonPluginCount <= 0 then
			HubLocal.NonPluginCount = 0
			if HubLocal.MenuStop ~= nil then
				HubLocal.MenuStop:Disconnect()
				HubLocal.MenuStop = nil
			end
		end
	end
	if HubLocal.Count <= 0 then
		HubLocal.Count = 0
		if HubLocal.Stops ~= nil then
			const Stops = HubLocal.Stops
			HubLocal.Stops = nil
			DisposeStops(Stops)
		end
	end
end

const function DropIdleRegistry(Reg: Registry)
	if
		Reg.Consumers <= 0
		and Reg.Activate.Count == 0
		and Reg.Selected.Count == 0
		and Reg.Hover.Count == 0
		and Reg.PressRelease.Count == 0
	then
		const E = Reg.EnvRef.Env
		if E ~= nil and E ~= EngineLocal then
			Registries[E] = nil
		end
	end
end

const function RegistryFor(Env: any): Registry
	local RegistryLocal = Registries[Env]
	if RegistryLocal ~= nil then
		return RegistryLocal
	end

	const EnvRef: { Env: any } = setmetatable({ Env = Env }, { __mode = "v" }) :: any
	const IsDefault = Env == EngineLocal
	const Activate: any = { Handlers = {}, Count = 0 }
	Activate.Open = function(): { CleanFn }
		const CurEnv = EnvRef.Env
		if CurEnv == nil then
			return {}
		end
		if IsDefault then
			const Stop = Interfacer.WithOwner(nil, function(): CleanFn
				return Input.OnInputBegan(function(InputLocal: InputObject)
					const ActiveEnv = EnvRef.Env
					if ActiveEnv ~= nil and ACTIVATE_KEYS[InputLocal.KeyCode] and not Input.IsTyping() then
						const Target = ActiveEnv.GuiService.SelectedObject
						if Target ~= nil and not MenuBlocks(ActiveEnv, Target) then
							Dispatch(Activate, Target, InputLocal)
						end
					end
				end)
			end)
			return { Stop }
		end
		const UserInput = CurEnv.UserInputService
		const OnInputBegan = UserInput.InputBegan:Connect(function(InputLocal: InputObject)
			const ActiveEnv = EnvRef.Env
			if ActiveEnv ~= nil and ACTIVATE_KEYS[InputLocal.KeyCode] and UserInput:GetFocusedTextBox() == nil then
				const Target = ActiveEnv.GuiService.SelectedObject
				if Target ~= nil and not MenuBlocks(ActiveEnv, Target) then
					Dispatch(Activate, Target, InputLocal)
				end
			end
		end)
		return { OnInputBegan }
	end

	const Selected: any = { Handlers = {}, Count = 0 }
	Selected.Open = function(): { CleanFn }
		const CurEnv = EnvRef.Env
		if CurEnv == nil then
			return {}
		end
		const GuiServiceLocal = CurEnv.GuiService
		if IsDefault then
			Selected.Last = GuiServiceLocal.SelectedObject
			const Stop = Interfacer.WithOwner(nil, function(): CleanFn
				return Input.OnSelectedChanged(function(Now: GuiObject?, Previous: GuiObject?)
					Selected.Last = Now
					Dispatch(Selected, Previous, false)
					Dispatch(Selected, Now, true)
				end)
			end)
			return { Stop }
		end
		Selected.Last = GuiServiceLocal.SelectedObject
		const OnSelectedChanged = GuiServiceLocal:GetPropertyChangedSignal("SelectedObject"):Connect(function()
			const Now = GuiServiceLocal.SelectedObject
			const Last = Selected.Last
			if Now ~= Last then
				Selected.Last = Now
				Dispatch(Selected, Last, false)
				Dispatch(Selected, Now, true)
			end
		end)
		return { OnSelectedChanged }
	end

	const TrackerLocal: any =
		{ EnvRef = EnvRef, IsDefault = IsDefault, Inside = {}, World3d = {}, Touched = {}, Count = 0 }
	TrackerLocal.Open = function(): { CleanFn }
		return ConnectTracker(TrackerLocal)
	end

	const PressRelease: PressHub = {
		EnvRef = EnvRef,
		IsDefault = IsDefault,
		Active = {},
		Count = 0,
		NonPluginCount = 0,
		Stops = nil,
		MenuStop = nil,
		PluginFocus = nil,
	}

	RegistryLocal = {
		EnvRef = EnvRef,
		Consumers = 0,
		Activate = Activate,
		Selected = Selected,
		Hover = TrackerLocal,
		PressRelease = PressRelease,
	}
	Registries[Env] = RegistryLocal
	return RegistryLocal
end

const function Expose(
	StateLocal: Interfacer.State<boolean>,
	Object: Instance,
	OnRelease: () -> (),
	Reg: Registry?,
	PinEnv: any?
): Interfacer.Node<boolean>
	if Reg ~= nil then
		Reg.Consumers += 1
	end
	local Settled = false
	local StopDestroy: (() -> ())? = nil
	const function Settle()
		if Settled then
			return
		end
		Settled = true
		const Stop = StopDestroy
		if Stop ~= nil then
			StopDestroy = nil
			const StopFn: () -> () = Stop
			StopFn()
		end
		PinEnv = nil
		OnRelease()
		if Reg ~= nil then
			Reg.Consumers -= 1
			DropIdleRegistry(Reg)
		end
	end
	if (Object :: any).Destroying ~= nil then
		StopDestroy = Handles.OnDestroying(Object, Settle)
	end
	StateLocal:OnDestroy(Settle)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(StateLocal)
	end
	return StateLocal :: Interfacer.Node<boolean>
end

const function Enter(TrackerLocal: Tracker, EntryLocal: Entry, XLocal: number?, YLocal: number?)
	const Root = EntryHitRoot(EntryLocal)
	if Root == nil then
		if EntryLocal.Root ~= nil then
			Leave(TrackerLocal, EntryLocal)
		end
		const Collector = Entry3DCollector(EntryLocal)
		if
			Is3DVisible(EntryLocal.Object, Collector)
			and not (MenuOpen(TrackerLocal.EnvRef.Env) and EntryPluginGui(EntryLocal) == nil)
		then
			Enter3D(TrackerLocal, EntryLocal)
		elseif EntryLocal.InWorld3d then
			Leave3D(TrackerLocal, EntryLocal)
		end
		return
	end
	if EntryLocal.InWorld3d then
		Leave3D(TrackerLocal, EntryLocal)
	end
	AttachRoot(TrackerLocal, EntryLocal, Root)
	if IsPluginGui(Root) then
		return
	end
	if XLocal ~= nil then
		TrackerLocal.x, TrackerLocal.y = XLocal, YLocal
	elseif TrackerLocal.x == nil then
		const CurEnv = TrackerLocal.EnvRef.Env
		if CurEnv ~= nil then
			const Succeeded, At: any = pcall(CurEnv.UserInputService.GetMouseLocation, CurEnv.UserInputService)
			if Succeeded and At ~= nil then
				const Ix, Iy = GuiInset(CurEnv)
				TrackerLocal.x, TrackerLocal.y = At.X - Ix, At.Y - Iy
			end
		end
	end
end

--- @ignore
type ObjectMux = {
	BeganConn: RBXScriptConnection?,
	AncestryConn: RBXScriptConnection?,
	B1: ((InputObject) -> ())?,
	B2: ((InputObject) -> ())?,
	BExtra: { (InputObject) -> () }?,
	A1: (() -> ())?,
	A2: (() -> ())?,
	AExtra: { () -> () }?,
	Refs: number,
}

const ObjectMuxes: { [any]: ObjectMux } = setmetatable({} :: any, { __mode = "k" }) :: any

const function AcquireMux(Events: any): ObjectMux
	local Mux = ObjectMuxes[Events]
	if Mux == nil then
		const Created: ObjectMux = {
			BeganConn = nil,
			AncestryConn = nil,
			B1 = nil,
			B2 = nil,
			BExtra = nil,
			A1 = nil,
			A2 = nil,
			AExtra = nil,
			Refs = 0,
		}
		ObjectMuxes[Events] = Created
		Mux = Created
	end
	Mux.Refs += 1
	return Mux
end

const function MuxAddBegan(Events: any, Mux: ObjectMux, Callback: (InputObject) -> ())
	if Mux.BeganConn == nil then
		Mux.BeganConn = Events.InputBegan:Connect(function(InputLocal: InputObject)
			const F1 = Mux.B1
			if F1 ~= nil then
				F1(InputLocal)
			end
			const F2 = Mux.B2
			if F2 ~= nil then
				F2(InputLocal)
			end
			const Extra = Mux.BExtra
			if Extra ~= nil and #Extra > 0 then
				const Snapshot = table.clone(Extra)
				for Index = 1, #Snapshot do
					const CallbackFunction = Snapshot[Index]
					if table.find(Extra, CallbackFunction) ~= nil then
						CallbackFunction(InputLocal)
					end
				end
			end
		end)
	end
	if Mux.B1 == nil then
		Mux.B1 = Callback
	elseif Mux.B2 == nil then
		Mux.B2 = Callback
	else
		local Extra = Mux.BExtra
		if Extra == nil then
			Extra = { Callback }
			Mux.BExtra = Extra
		else
			table.insert(Extra, Callback)
		end
	end
end

const function MuxRemoveBegan(Mux: ObjectMux, Callback: (InputObject) -> ())
	if Mux.B1 == Callback then
		Mux.B1 = nil
	elseif Mux.B2 == Callback then
		Mux.B2 = nil
	elseif Mux.BExtra ~= nil then
		const Idx = table.find(Mux.BExtra, Callback)
		if Idx ~= nil then
			table.remove(Mux.BExtra, Idx)
		end
	end
	if Mux.B1 == nil and Mux.B2 == nil and (Mux.BExtra == nil or #Mux.BExtra == 0) then
		const Connection = Mux.BeganConn
		if Connection ~= nil then
			Mux.BeganConn = nil
			Connection:Disconnect()
		end
	end
end

const function MuxAddAncestry(Object: any, Mux: ObjectMux, Callback: () -> ()): boolean
	if Mux.AncestryConn == nil then
		Mux.AncestryConn = TryConnect(Object, "AncestryChanged", function()
			const F1 = Mux.A1
			if F1 ~= nil then
				F1()
			end
			const F2 = Mux.A2
			if F2 ~= nil then
				F2()
			end
			const Extra = Mux.AExtra
			if Extra ~= nil and #Extra > 0 then
				const Snapshot = table.clone(Extra)
				for Index = 1, #Snapshot do
					const CallbackFunction = Snapshot[Index]
					if table.find(Extra, CallbackFunction) ~= nil then
						CallbackFunction()
					end
				end
			end
		end)
		if Mux.AncestryConn == nil then
			return false
		end
	end
	if Mux.A1 == nil then
		Mux.A1 = Callback
	elseif Mux.A2 == nil then
		Mux.A2 = Callback
	else
		local Extra = Mux.AExtra
		if Extra == nil then
			Extra = { Callback }
			Mux.AExtra = Extra
		else
			table.insert(Extra, Callback)
		end
	end
	return true
end

const function MuxRemoveAncestry(Mux: ObjectMux, Callback: () -> ())
	if Mux.A1 == Callback then
		Mux.A1 = nil
	elseif Mux.A2 == Callback then
		Mux.A2 = nil
	elseif Mux.AExtra ~= nil then
		const Idx = table.find(Mux.AExtra, Callback)
		if Idx ~= nil then
			table.remove(Mux.AExtra, Idx)
		end
	end
	if Mux.A1 == nil and Mux.A2 == nil and (Mux.AExtra == nil or #Mux.AExtra == 0) then
		const Connection = Mux.AncestryConn
		if Connection ~= nil then
			Mux.AncestryConn = nil
			Connection:Disconnect()
		end
	end
end

const function ReleaseMux(Events: any, Mux: ObjectMux)
	Mux.Refs -= 1
	if Mux.Refs <= 0 then
		if Mux.BeganConn ~= nil then
			Mux.BeganConn:Disconnect()
			Mux.BeganConn = nil
		end
		if Mux.AncestryConn ~= nil then
			Mux.AncestryConn:Disconnect()
			Mux.AncestryConn = nil
		end
		if ObjectMuxes[Events] == Mux then
			ObjectMuxes[Events] = nil
		end
	end
end

const function _hoverWith(Object: GuiObject, Env: HoverServices?, Options: HoverOptions?): Interfacer.Node<boolean>
	const Within = Options ~= nil and Options.Within == true
	const Hovering = Interfacer.Signal(false)
	const Events: any = if Env ~= nil and Env.Events ~= nil then Env.Events(Object) else Object
	const EntryLocal: Entry = { Object = Object, State = Hovering, Within = Within }
	const Reg = if Env ~= nil then RegistryFor(Env) else nil
	const TrackerLocal = if Reg ~= nil then Reg.Hover else nil

	const function Track(InputLocal: InputObject)
		const Kind = InputLocal.UserInputType
		if Kind ~= MOUSE_MOVEMENT and Kind ~= TOUCH then
			return
		end
		if Kind == TOUCH and EntryLocal.Touch ~= nil and EntryLocal.Touch ~= InputLocal then
			return
		end
		const Pos = InputLocal.Position
		const Blocked = MenuOpen(Env) and EntryPluginGui(EntryLocal) == nil
		const Hit = EntryHitRoot(EntryLocal)
		const Collector3d = if Hit == nil then Entry3DCollector(EntryLocal) else nil
		const Vis3d = Collector3d == nil or Is3DVisible(Object, Collector3d)
		const On = not Blocked and Vis3d and not IsClaimedOnRoot(Hit, Pos.X, Pos.Y, Object, InputLocal, Within)
		Hovering:Set(On)
		if Kind == MOUSE_MOVEMENT then
			if TrackerLocal ~= nil then
				if Hit ~= nil or On then
					Enter(TrackerLocal, EntryLocal, Pos.X, Pos.Y)
				elseif EntryLocal.InWorld3d then
					Leave3D(TrackerLocal, EntryLocal)
				end
			end
		elseif Kind == TOUCH then
			if On and EntryLocal.Touch == nil then
				EntryLocal.Touch = InputLocal
				if TrackerLocal ~= nil then
					TrackerLocal.Touched[EntryLocal] = true
					Retain(TrackerLocal)
				end
			elseif not On and EntryLocal.Touch ~= nil then
				if TrackerLocal ~= nil then
					SettleTouch(TrackerLocal, EntryLocal)
				else
					EntryLocal.Touch = nil
				end
			end
		end
	end

	const Mux = AcquireMux(Events)
	MuxAddBegan(Events, Mux, Track)
	const OnChanged: RBXScriptConnection = Events.InputChanged:Connect(Track)
	const OnEnded: RBXScriptConnection = Events.InputEnded:Connect(function(InputLocal: InputObject)
		const Kind = InputLocal.UserInputType
		if Kind == MOUSE_MOVEMENT then
			if TrackerLocal ~= nil then
				Leave(TrackerLocal, EntryLocal)
				Leave3D(TrackerLocal, EntryLocal)
			else
				Hovering:Set(false)
			end
		elseif Kind == TOUCH then
			if EntryLocal.Touch ~= nil and EntryLocal.Touch ~= InputLocal then
				return
			end
			if TrackerLocal ~= nil and EntryLocal.Touch ~= nil then
				SettleTouch(TrackerLocal, EntryLocal)
			else
				EntryLocal.Touch = nil
			end
			Hovering:Set(false)
		end
	end)
	const function OnHoverAncestry()
		InvalidateEntryCache(EntryLocal)
	end
	const HasHoverAncestry = MuxAddAncestry(Object, Mux, OnHoverAncestry)
	if HasHoverAncestry then
		EntryLocal.HasAncestry = true
	end
	local OnEnter: RBXScriptConnection? = nil
	local OnLeave: RBXScriptConnection? = nil
	if TrackerLocal ~= nil then
		const Tracking: Tracker = TrackerLocal
		const MouseEnterLocal: any = Events.MouseEnter
		const MouseLeaveLocal: any = Events.MouseLeave
		if MouseEnterLocal ~= nil then
			OnEnter = MouseEnterLocal:Connect(function(Mx: number?, My: number?)
				const CurEnv = Tracking.EnvRef.Env
				if CurEnv ~= nil and not LeavesMouse(CurEnv.UserInputService:GetLastInputType()) then
					if EntryHitRoot(EntryLocal) == nil then
						return
					end
					if Mx ~= nil and My ~= nil then
						const Ix, Iy = GuiInset(CurEnv)
						Enter(Tracking, EntryLocal, Mx - Ix, My - Iy)
					else
						Enter(Tracking, EntryLocal)
					end
				end
			end) :: RBXScriptConnection
		end
		if MouseLeaveLocal ~= nil then
			OnLeave = MouseLeaveLocal:Connect(function()
				Leave(Tracking, EntryLocal)
				Leave3D(Tracking, EntryLocal)
			end) :: RBXScriptConnection
		end
	end

	return Expose(Hovering, Object, function()
		MuxRemoveBegan(Mux, Track)
		if HasHoverAncestry then
			MuxRemoveAncestry(Mux, OnHoverAncestry)
		end
		ReleaseMux(Events, Mux)
		OnChanged:Disconnect()
		OnEnded:Disconnect()
		const EnterConn = OnEnter
		if EnterConn ~= nil then
			OnEnter = nil
			EnterConn:Disconnect()
		end
		const LeaveConn = OnLeave
		if LeaveConn ~= nil then
			OnLeave = nil
			LeaveConn:Disconnect()
		end
		if TrackerLocal ~= nil then
			if EntryLocal.Touch ~= nil then
				SettleTouch(TrackerLocal, EntryLocal)
			end
			Leave(TrackerLocal, EntryLocal)
			Leave3D(TrackerLocal, EntryLocal)
		end
		Hovering:Set(false)
	end, Reg, Env)
end

--[[
Returns a caller-owned read-only boolean node that is `true` while a pointer or touch contact is over `object` and
uncovered (`options.Within` ignores descendant blockers inside `object`).
]]
const function Hover(Object: GuiObject, Options: HoverOptions?): Interfacer.Node<boolean>
	return _hoverWith(Object, HoverOverride or EngineServices(), Options)
end

const function UseHoverServices(Env: HoverServices?): HoverServices?
	const PreviousLocal = HoverOverride
	HoverOverride = Env
	return PreviousLocal
end

const function _pressWith(Object: GuiObject, Env: Services?): Interfacer.Node<boolean>
	const Pressed = Interfacer.Signal(false)
	local PluginFocusListener: RBXScriptConnection? = nil
	local HasAncestry = false
	local HitRootResolved = false
	local CachedHitRoot: Instance? = nil
	local PluginGuiResolved = false
	local CachedPluginGui: PluginGui? = nil

	const function PressHitRoot(): Instance?
		if HasAncestry then
			if not HitRootResolved then
				HitRootResolved = true
				CachedHitRoot = HitRoot(Object)
			end
			return CachedHitRoot
		end
		return HitRoot(Object)
	end

	const function PressPluginGui(): PluginGui?
		if HasAncestry then
			if not PluginGuiResolved then
				PluginGuiResolved = true
				CachedPluginGui = PluginGuiOf(Object)
			end
			return CachedPluginGui
		end
		return PluginGuiOf(Object)
	end

	const IsDefault = Env ~= nil and Env == EngineLocal
	const Reg = if Env ~= nil then RegistryFor(Env) else nil
	const PressHubLocal = if Reg ~= nil then Reg.PressRelease else nil

	local EntryLocal: PressEntry? = nil
	const function ReleasePress()
		const Pe = EntryLocal
		if Pe == nil or Pe.Held == nil then
			return
		end
		Pe.Held = nil
		const PrevPlugin = Pe.PluginRoot
		Pe.PluginRoot = nil
		if Pe.ObjectReleaseListener ~= nil then
			Pe.ObjectReleaseListener:Disconnect()
			Pe.ObjectReleaseListener = nil
		end
		if Pe.StateListener ~= nil then
			Pe.StateListener:Disconnect()
			Pe.StateListener = nil
		end
		if PluginFocusListener ~= nil then
			PluginFocusListener:Disconnect()
			PluginFocusListener = nil
		end
		if PressHubLocal ~= nil then
			PressHubRemove(PressHubLocal, Pe, PrevPlugin)
		end
		Pressed:Set(false)
	end

	const function Hold(InputLocal: InputObject)
		const InitState = (InputLocal :: any).UserInputState
		if InitState ~= nil and (InitState == STATE_END or InitState == STATE_CANCEL) then
			return
		end
		local Pe = EntryLocal
		if Pe ~= nil and Pe.Held ~= nil then
			return
		end
		const PluginRoot = PressPluginGui()
		if MenuOpen(Env) and PluginRoot == nil then
			return
		end
		if Pe == nil then
			const Created: PressEntry = {
				Held = InputLocal,
				PluginRoot = PluginRoot,
				ObjectReleaseListener = nil,
				StateListener = nil,
				Release = ReleasePress,
			}
			EntryLocal = Created
			Pe = Created
		else
			Pe.Held = InputLocal
			Pe.PluginRoot = PluginRoot
		end
		const ActivePe = Pe :: PressEntry
		Pressed:Set(true)
		if PressHubLocal ~= nil then
			PressHubAdd(PressHubLocal, ActivePe)
		elseif PluginRoot ~= nil then
			PluginFocusListener = TryConnect(PluginRoot, "WindowFocusReleased", ReleasePress)
		end
		if Env == nil or PluginRoot ~= nil then
			ActivePe.ObjectReleaseListener = Object.InputEnded:Connect(function(Ended: InputObject)
				if MatchesHeld(ActivePe.Held, Ended) then
					ReleasePress()
				end
			end)
		end
		if type((InputLocal :: any).GetPropertyChangedSignal) == "function" then
			ActivePe.StateListener = TryConnectProperty(InputLocal, "UserInputState", function()
				const StateLocal = InputLocal.UserInputState
				if StateLocal == STATE_END or StateLocal == STATE_CANCEL then
					ReleasePress()
				end
			end)
		end
	end

	local SyncPluginWatch: (() -> ())? = nil
	local StopPluginWatch: (() -> ())? = nil
	if IsDefault then
		SyncPluginWatch, StopPluginWatch = PluginHost.Watch(Object)
	end
	const Mux = AcquireMux(Object)
	local OnPressAncestry: (() -> ())? = nil
	if Env ~= nil then
		const function InvalidatePress()
			HitRootResolved = false
			CachedHitRoot = nil
			PluginGuiResolved = false
			CachedPluginGui = nil
			if SyncPluginWatch ~= nil then
				SyncPluginWatch()
			end
		end
		if MuxAddAncestry(Object, Mux, InvalidatePress) then
			HasAncestry = true
			OnPressAncestry = InvalidatePress
		end
	end

	const function OnPressBegan(InputLocal: InputObject)
		const Kind = InputLocal.UserInputType
		if Kind == MOUSE_BUTTON1 or Kind == TOUCH then
			const PositionLocal = InputLocal.Position
			const Blocked = MenuOpen(Env) and PressPluginGui() == nil
			if
				not Blocked
				and not IsClaimedOnRoot(PressHitRoot(), PositionLocal.X, PositionLocal.Y, Object, InputLocal, false)
			then
				Hold(InputLocal)
			end
		end
	end
	MuxAddBegan(Object, Mux, OnPressBegan)
	const HubLocal = if Reg ~= nil then Reg.Activate else nil
	const HoldHandler: any = Hold
	if HubLocal ~= nil then
		HubAdd(HubLocal, Object, HoldHandler)
	end

	return Expose(Pressed, Object, function()
		MuxRemoveBegan(Mux, OnPressBegan)
		const AncFn = OnPressAncestry
		if AncFn ~= nil then
			OnPressAncestry = nil
			MuxRemoveAncestry(Mux, AncFn)
		end
		ReleaseMux(Object, Mux)
		const StopWatch = StopPluginWatch
		if StopWatch ~= nil then
			StopPluginWatch = nil
			SyncPluginWatch = nil
			StopWatch()
		end
		if HubLocal ~= nil then
			HubRemove(HubLocal, Object, HoldHandler)
		end
		ReleasePress()
	end, Reg, Env)
end

--[[
Returns a caller-owned read-only boolean node that is `true` while `object` is held down by primary mouse press, touch,
or an activation key (`ButtonA`, `Return`, or `KeypadEnter`) while selected.
]]
const function Press(Object: GuiObject): Interfacer.Node<boolean>
	return _pressWith(Object, EngineServices() :: Services?)
end

const function Noop() end

const function _selectedWith(Object: GuiObject, Env: Services?): Interfacer.Node<boolean>
	if Env == nil then
		return Expose(Interfacer.Signal(false), Object, Noop)
	end
	const GuiServiceLocal = Env.GuiService
	const IsSelected = Interfacer.Signal(GuiServiceLocal.SelectedObject == Object)
	const Reg = RegistryFor(Env)
	const HubLocal = Reg.Selected
	const function Follow(On: any)
		IsSelected:Set(On == true)
	end
	HubAdd(HubLocal, Object, Follow)

	return Expose(IsSelected, Object, function()
		HubRemove(HubLocal, Object, Follow)
		IsSelected:Set(false)
	end, Reg, Env)
end

--[[
Returns a caller-owned read-only boolean node tracking whether `object` is currently `GuiService.SelectedObject`.
]]
const function Selected(Object: GuiObject): Interfacer.Node<boolean>
	return _selectedWith(Object, EngineServices() :: Services?)
end

--[[
Returns a caller-owned read-only boolean node tracking whether `textBox` currently has keyboard focus.
]]
const function FocusedLocal(TextBoxLocal: TextBox): Interfacer.Node<boolean>
	const IsFocusedLocal = Interfacer.Signal(TextBoxLocal:IsFocused())
	const OnFocused = TextBoxLocal.Focused:Connect(function()
		IsFocusedLocal:Set(true)
	end)
	const OnFocusLost = TextBoxLocal.FocusLost:Connect(function()
		IsFocusedLocal:Set(false)
	end)
	const Connections: { CleanFn } = { OnFocused, OnFocusLost }

	return Expose(IsFocusedLocal, TextBoxLocal, function()
		DisposeStops(Connections)
		table.clear(Connections)
		IsFocusedLocal:Set(false)
	end)
end

const function ClearStops(Bucket: { Stops: { CleanFn }?, Count: number })
	if Bucket.Stops ~= nil then
		DisposeStops(Bucket.Stops)
		Bucket.Stops = nil
	end
	Bucket.Count = 0
end

const function Reset()
	ClearMemo()
	table.clear(RootHits)
	HoverOverride = nil
	EngineLocal = nil
	for _, Reg in Registries do
		ClearStops(Reg.Activate)
		table.clear(Reg.Activate.Handlers)
		ClearStops(Reg.Selected)
		table.clear(Reg.Selected.Handlers)
		for EntryLocal in Reg.Hover.Inside do
			EntryLocal.Root = nil
			EntryLocal.State:Set(false)
		end
		for EntryLocal in Reg.Hover.World3d do
			EntryLocal.InWorld3d = nil
			EntryLocal.State:Set(false)
		end
		for EntryLocal in Reg.Hover.Touched do
			EntryLocal.Touch = nil
			EntryLocal.State:Set(false)
		end
		ClearStops(Reg.Hover)
		if Reg.Hover.PluginFocus ~= nil then
			for _, Record in Reg.Hover.PluginFocus do
				DisposeStop(Record.Stop)
			end
			Reg.Hover.PluginFocus = nil
		end
		table.clear(Reg.Hover.Inside)
		table.clear(Reg.Hover.World3d)
		table.clear(Reg.Hover.Touched)
		if next(Reg.PressRelease.Active) ~= nil then
			const List = CopySet(Reg.PressRelease.Active)
			for _, EntryLocal in List do
				EntryLocal.Release()
			end
			ReturnScratch(List)
		end
		ClearStops(Reg.PressRelease)
		if Reg.PressRelease.MenuStop ~= nil then
			Reg.PressRelease.MenuStop:Disconnect()
			Reg.PressRelease.MenuStop = nil
		end
		if Reg.PressRelease.PluginFocus ~= nil then
			for _, Record in Reg.PressRelease.PluginFocus do
				Record.Conn:Disconnect()
			end
			Reg.PressRelease.PluginFocus = nil
		end
		table.clear(Reg.PressRelease.Active)
		Reg.PressRelease.NonPluginCount = 0
	end
	table.clear(Registries)
	for _, Mux in ObjectMuxes do
		if Mux.BeganConn ~= nil then
			Mux.BeganConn:Disconnect()
			Mux.BeganConn = nil
		end
		if Mux.AncestryConn ~= nil then
			Mux.AncestryConn:Disconnect()
			Mux.AncestryConn = nil
		end
	end
	table.clear(ObjectMuxes)
end

Testing.Register("Interact", {
	Reset = Reset,
	HoverWith = _hoverWith,
	UseHoverServices = UseHoverServices,
	UseEngine = function(ServicesLocal: any)
		EngineLocal = ServicesLocal
	end,
	PressWith = _pressWith,
	SelectedWith = _selectedWith,
})

return table.freeze({
	PointIn = PointIn,
	Sunk = Sunk,
	Covered = Covered,
	IsViewport2D = IsViewport2D,

	Hover = Hover,
	Press = Press,
	Selected = Selected,
	Focused = FocusedLocal,
})
