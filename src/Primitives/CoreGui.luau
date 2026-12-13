--!strict
--[[
Shared refcounted owner for Roblox's CoreGui, topbar, chat, reset button, and touch controls. Snapshots the engine
state on the first request and restores it when the last holder releases. Off a client, counts still update without
calling core scripts.

```luau
local release = CoreGui.Hide({ all = true, topbar = true, chat = true })
local hold = CoreGui.Hide({ touchControls = true }) -- modal dialog: hides thumbstick and jump, then restores
```
]]

const Interfacer = require("../Core")
const Testing = require("./Testing")

const Enum = Interfacer.Compat.Enum
const NATIVE_CLIENT = game ~= nil and game:GetService("RunService"):IsClient()

--[[
Elements requested to be hidden by `CoreGui.Hide`.
]]
export type Request = {
	-- Every `Enum.CoreGuiType` at once.
	All: boolean?,
	-- Named `Enum.CoreGuiType` entries to hide selectively.
	Types: { Enum.CoreGuiType }?,
	-- The Roblox topbar.
	Topbar: boolean?,
	-- The TextChatService chat window (`ChatWindowConfiguration.Enabled`) and input bar (`ChatInputBarConfiguration.Enabled`).
	Chat: boolean?,
	-- The reset button (`SetCore("ResetButtonCallback", false)`).
	ResetButton: boolean?,
	-- Touch thumbstick and jump button (`GuiService.TouchControlsEnabled`).
	TouchControls: boolean?,
}

--[[
Immutable snapshot of CoreGui state exposed by `CoreGui.State`.
]]
export type Snapshot = {
	read Types: { [Enum.CoreGuiType]: boolean },
	read Topbar: boolean,
	read Chat: boolean,
	read ResetButton: boolean,
	read TouchControls: boolean,
}

-- `Enum.CoreGuiType.All` is an AND mask over the others, not a type of its own, so it is never set or read.
const TYPES: { Enum.CoreGuiType } = table.freeze({
	Enum.CoreGuiType.PlayerList,
	Enum.CoreGuiType.Health,
	Enum.CoreGuiType.Backpack,
	Enum.CoreGuiType.Chat,
	Enum.CoreGuiType.EmotesMenu,
	Enum.CoreGuiType.SelfView,
	Enum.CoreGuiType.Captures,
})

-- SetCore can throw while the core scripts are still starting; a few frames is long enough for them to be ready.
const RETRIES = 30

const CoreGui = {}

const function NothingHidden(): Snapshot
	const Types: { [Enum.CoreGuiType]: boolean } = {}
	return table.freeze({
		Types = table.freeze(Types),
		Topbar = false,
		Chat = false,
		ResetButton = false,
		TouchControls = false,
	})
end

const StateSignal = Interfacer.WithOwner(nil, function(): Interfacer.State<Snapshot>
	return Interfacer.Signal(NothingHidden())
end)
const HiddenSignal = Interfacer.WithOwner(nil, function(): Interfacer.State<boolean>
	return Interfacer.Signal(false)
end)

--[[
Reactive snapshot of what `CoreGui` is currently hiding (`true` means this coordinator is holding it hidden).
]]
CoreGui.State = StateSignal :: Interfacer.Node<Snapshot>

--[[
Reactive boolean node that is `true` while any `CoreGui.Hide` request is active.
]]
CoreGui.Hidden = HiddenSignal :: Interfacer.Node<boolean>

--- @ignore
type Held = {
	Types: { [Enum.CoreGuiType]: number },
	Topbar: number,
	Chat: number,
	ResetButton: number,
	TouchControls: number,
}

local HeldLocal: Held = { Types = {}, Topbar = 0, Chat = 0, ResetButton = 0, TouchControls = 0 }
local Saved: Snapshot? = nil
local SavedChatWindow = true
local SavedChatInputBar = true
local Requests = 0
local Generation = 0

const function Services(): (StarterGui, GuiService)
	return game:GetService("StarterGui"), game:GetService("GuiService")
end

--[[
	Every write into the core scripts goes through here. One refused while they start is retried on later frames in its
	own thread (callers may not yield); a newer write to the same `key` supersedes a pending retry.
]]
const Pending: { [any]: () -> () } = {}

const function Attempt(Key: any, Call: () -> ())
	if not NATIVE_CLIENT then
		return
	end
	Pending[Key] = Call
	if pcall(Call) then
		Pending[Key] = nil
		return
	end
	task.spawn(function()
		for _ = 2, RETRIES do
			-- real time: retries until the engine's CoreGui accepts the call.
			task.wait()
			if Pending[Key] ~= Call then
				return
			end
			if pcall(Call) then
				break
			end
		end
		if Pending[Key] == Call then
			Pending[Key] = nil
		end
	end)
end

-- A core value through `GetCore`, or `fallback` while the core scripts can't answer.
const function ReadCore(Name: string, Fallback: boolean): boolean
	const StarterGui = Services()
	const Succeeded, Value = pcall(function(): any
		return StarterGui:GetCore(Name)
	end)
	return if Succeeded and type(Value) == "boolean" then Value else Fallback
end

-- Whether the touch controls are on (`GuiService.TouchControlsEnabled`), or on where it can't be read.
const function ReadTouchControls(): boolean
	const _, GuiService = Services()
	const Succeeded, Value = pcall(function(): any
		return GuiService.TouchControlsEnabled
	end)
	return if Succeeded and type(Value) == "boolean" then Value else true
end

const function ReadTextChatConfigs(): (ChatWindowConfiguration?, ChatInputBarConfiguration?)
	const OkService, TextChatServiceLocal = pcall(game.GetService :: any, game, "TextChatService")
	if not OkService or TextChatServiceLocal == nil then
		return nil, nil
	end
	const OkWin, Win =
		pcall(TextChatServiceLocal.FindFirstChildOfClass, TextChatServiceLocal, "ChatWindowConfiguration")
	const OkBar, Bar =
		pcall(TextChatServiceLocal.FindFirstChildOfClass, TextChatServiceLocal, "ChatInputBarConfiguration")
	return if OkWin then Win :: ChatWindowConfiguration? else nil,
		if OkBar then Bar :: ChatInputBarConfiguration? else nil
end

const function ReadConfigEnabled(Config: Instance?, Fallback: boolean): boolean
	if Config == nil then
		return Fallback
	end
	const Succeeded, Value = pcall(function(): any
		return (Config :: any).Enabled
	end)
	return if Succeeded and type(Value) == "boolean" then Value else Fallback
end

const function ReadTextChatState(): (boolean, boolean, boolean)
	const Win, Bar = ReadTextChatConfigs()
	if Win == nil and Bar == nil then
		return true, true, true
	end
	const WinEnabled = ReadConfigEnabled(Win, true)
	const BarEnabled = ReadConfigEnabled(Bar, true)
	const AnyEnabled = (Win ~= nil and WinEnabled) or (Bar ~= nil and BarEnabled)
	return AnyEnabled, WinEnabled, BarEnabled
end

--[[
	What the game (and the player) have showing, so a player who closed their chat keeps it closed after a release.
	The reset button has no getter, so it is taken as on.
]]
const function ReadSnapshot(): (Snapshot, boolean, boolean)
	const Types: { [Enum.CoreGuiType]: boolean } = {}
	-- GetCore yields forever on a server, even in a pcall.
	if not NATIVE_CLIENT then
		for _, Kind in TYPES do
			Types[Kind] = true
		end
		return table.freeze({
			Types = table.freeze(Types),
			Topbar = true,
			Chat = true,
			ResetButton = true,
			TouchControls = true,
		}),
			true,
			true
	end
	const StarterGui = Services()
	for _, Kind in TYPES do
		const Succeeded, EnabledLocal = pcall(function(): boolean
			return StarterGui:GetCoreGuiEnabled(Kind)
		end)
		Types[Kind] = if Succeeded then EnabledLocal else true
	end
	const ChatEnabled, ChatWindowEnabled, ChatInputBarEnabled = ReadTextChatState()
	return table.freeze({
		Types = table.freeze(Types),
		Topbar = ReadCore("TopbarEnabled", true),
		Chat = ChatEnabled,
		ResetButton = true,
		TouchControls = ReadTouchControls(),
	}),
		ChatWindowEnabled,
		ChatInputBarEnabled
end

-- What was last written to the engine, so a change to one part doesn't write the others again. Nil until something is written.
--- @ignore
type Applied = {
	Types: { [Enum.CoreGuiType]: boolean },
	Topbar: boolean?,
	Chat: boolean?,
	ResetButton: boolean?,
	TouchControls: boolean?,
}
local AppliedLocal: Applied = { Types = {} }

const function Apply()
	local StarterGui: StarterGui = nil :: any
	local GuiService: GuiService = nil :: any
	if NATIVE_CLIENT then
		StarterGui, GuiService = Services()
	end
	const SnapshotLocal = Saved
	if SnapshotLocal == nil then
		return
	end
	const Shown: { [Enum.CoreGuiType]: boolean } = {}
	for _, Kind in TYPES do
		const Hiding = (HeldLocal.Types[Kind] or 0) > 0
		Shown[Kind] = SnapshotLocal.Types[Kind] and not Hiding
		const Target = Shown[Kind]
		local Before = AppliedLocal.Types[Kind]
		if Before == nil then
			Before = SnapshotLocal.Types[Kind]
		end
		if Target ~= Before then
			Attempt(Kind, function()
				StarterGui:SetCoreGuiEnabled(Kind, Target)
			end)
		end
		AppliedLocal.Types[Kind] = Target
	end
	const Topbar = SnapshotLocal.Topbar and HeldLocal.Topbar == 0
	if Topbar ~= (if AppliedLocal.Topbar == nil then SnapshotLocal.Topbar else AppliedLocal.Topbar) then
		Attempt("TopbarEnabled", function()
			StarterGui:SetCore("TopbarEnabled", Topbar)
		end)
	end
	AppliedLocal.Topbar = Topbar
	const ChatLocal = SnapshotLocal.Chat and HeldLocal.Chat == 0
	if ChatLocal ~= (if AppliedLocal.Chat == nil then SnapshotLocal.Chat else AppliedLocal.Chat) then
		const TargetWin = if ChatLocal then SavedChatWindow else false
		const TargetBar = if ChatLocal then SavedChatInputBar else false
		Attempt("TextChatService", function()
			const Win, Bar = ReadTextChatConfigs()
			if Win ~= nil then
				Win.Enabled = TargetWin
			end
			if Bar ~= nil then
				Bar.Enabled = TargetBar
			end
		end)
	end
	AppliedLocal.Chat = ChatLocal
	const Reset = SnapshotLocal.ResetButton and HeldLocal.ResetButton == 0
	if Reset ~= (if AppliedLocal.ResetButton == nil then SnapshotLocal.ResetButton else AppliedLocal.ResetButton) then
		Attempt("ResetButtonCallback", function()
			StarterGui:SetCore("ResetButtonCallback", Reset)
		end)
	end
	AppliedLocal.ResetButton = Reset
	const TouchLocal = SnapshotLocal.TouchControls and HeldLocal.TouchControls == 0
	if
		TouchLocal
		~= (if AppliedLocal.TouchControls == nil then SnapshotLocal.TouchControls else AppliedLocal.TouchControls)
	then
		Attempt("TouchControlsEnabled", function()
			GuiService.TouchControlsEnabled = TouchLocal
		end)
	end
	AppliedLocal.TouchControls = TouchLocal

	if Requests == 0 then
		StateSignal:Set(NothingHidden())
	else
		const HiddenTypes: { [Enum.CoreGuiType]: boolean } = {}
		for _, Kind in TYPES do
			HiddenTypes[Kind] = SnapshotLocal.Types[Kind] and not Shown[Kind]
		end
		StateSignal:Set(table.freeze({
			Types = table.freeze(HiddenTypes),
			Topbar = SnapshotLocal.Topbar and not Topbar,
			Chat = SnapshotLocal.Chat and not ChatLocal,
			ResetButton = SnapshotLocal.ResetButton and HeldLocal.ResetButton > 0,
			TouchControls = SnapshotLocal.TouchControls and not TouchLocal,
		}))
	end
	HiddenSignal:Set(Requests > 0)
end

-- Writes the counts out after a release. Once nothing is held the snapshot is dropped, so the next request takes a
-- fresh one.
const function AfterRelease()
	Apply()
	if Requests == 0 then
		Saved = nil
		SavedChatWindow = true
		SavedChatInputBar = true
		AppliedLocal = { Types = {} }
	end
end

const function Count(RequestLocal: Request, By: number)
	if RequestLocal.All then
		for _, Kind in TYPES do
			HeldLocal.Types[Kind] = (HeldLocal.Types[Kind] or 0) + By
		end
	elseif RequestLocal.Types then
		for _, Kind in RequestLocal.Types do
			if Enum ~= nil and Kind == Enum.CoreGuiType.All then
				for _, Each in TYPES do
					HeldLocal.Types[Each] = (HeldLocal.Types[Each] or 0) + By
				end
			else
				HeldLocal.Types[Kind] = (HeldLocal.Types[Kind] or 0) + By
			end
		end
	end
	if RequestLocal.Topbar then
		HeldLocal.Topbar += By
	end
	if RequestLocal.Chat then
		HeldLocal.Chat += By
	end
	if RequestLocal.ResetButton then
		HeldLocal.ResetButton += By
	end
	if RequestLocal.TouchControls then
		HeldLocal.TouchControls += By
	end
end

const function CloneRequest(RequestLocal: Request): Request
	return {
		All = RequestLocal.All == true,
		Types = if RequestLocal.Types ~= nil then table.clone(RequestLocal.Types) else nil,
		Topbar = RequestLocal.Topbar == true,
		Chat = RequestLocal.Chat == true,
		ResetButton = RequestLocal.ResetButton == true,
		TouchControls = RequestLocal.TouchControls == true,
	}
end

--[[
Hides the elements named in `request` and returns an idempotent `release` callback. The engine's original state is
snapshotted on the first request and restored once the last request releases.
]]
function CoreGui.Hide(RequestLocal: Request): () -> ()
	const SnapshotLocal = CloneRequest(RequestLocal)
	if Requests == 0 then
		Saved, SavedChatWindow, SavedChatInputBar = ReadSnapshot()
	end
	Requests += 1
	Count(SnapshotLocal, 1)
	Apply()

	local Released = false
	const Gen = Generation
	const function Release()
		if Released or Gen ~= Generation then
			return
		end
		Released = true
		Requests -= 1
		Count(SnapshotLocal, -1)
		AfterRelease()
	end
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(Release)
	end
	return Release
end

--[[
Drops all active requests and restores the snapshotted CoreGui state immediately.
]]
function CoreGui.ReleaseAll()
	Generation += 1
	table.clear(Pending)
	if Requests == 0 then
		return
	end
	Requests = 0
	HeldLocal = { Types = {}, Topbar = 0, Chat = 0, ResetButton = 0, TouchControls = 0 }
	AfterRelease()
end

--[[
Re-reads the engine's current CoreGui state for any unheld elements while preserving active holds, so later
releases restore external changes.
]]
function CoreGui.Resync()
	if Requests == 0 then
		return
	end
	-- What the game wants is what is showing, plus whatever this owner is holding down.
	const Current, CurrentChatWindow, CurrentChatInputBar = ReadSnapshot()
	const Wanted: { [Enum.CoreGuiType]: boolean } = {}
	const Previous = Saved
	for _, Kind in TYPES do
		if (HeldLocal.Types[Kind] or 0) > 0 then
			Wanted[Kind] = if Previous then Previous.Types[Kind] else true
		else
			Wanted[Kind] = Current.Types[Kind]
		end
	end
	if HeldLocal.Chat == 0 then
		SavedChatWindow = CurrentChatWindow
		SavedChatInputBar = CurrentChatInputBar
	end
	Saved = table.freeze({
		Types = table.freeze(Wanted),
		Topbar = if HeldLocal.Topbar > 0 then (if Previous then Previous.Topbar else true) else Current.Topbar,
		Chat = if HeldLocal.Chat > 0 then (if Previous then Previous.Chat else true) else Current.Chat,
		ResetButton = if HeldLocal.ResetButton > 0
			then (if Previous then Previous.ResetButton else true)
			else Current.ResetButton,
		TouchControls = if HeldLocal.TouchControls > 0
			then (if Previous then Previous.TouchControls else true)
			else Current.TouchControls,
	})
	Apply()
end

Testing.Register("CoreGui", {
	Types = TYPES,
	Reset = CoreGui.ReleaseAll,
})

return table.freeze(CoreGui)
