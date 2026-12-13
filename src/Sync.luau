--!strict
--!optimize 2
--[[
Network-synchronized signals shared between the server and clients. Writes batch once per frame over a single
`RemoteEvent` (or `UnreliableRemoteEvent`), and clients sync automatically on join.

```luau
-- Shared
const round = Interfacer.Sync("Round", "Lobby")
const coins = Interfacer.Sync("Coins", 0)
const theme = Interfacer.Sync("Theme", "Dark", function(_player, value)
	return value == "Dark" or value == "Light" -- clients write their own per-player value by default
end)

-- Server
round("Fighting") -- every client
coins:Of(player)(250) -- only that player

-- Client
Interfacer.New "TextLabel" {
	Text = function()
		return `{round()}: {coins()} coins`
	end,
}
theme("Light") -- optimistic; rolled back if the server rejects it
```
]]

const Compat, Graph = require("./Compat"), require("./Graph")
const Instance, CompatTask, Warn = Compat.Instance, Compat.Task, Compat.Warn
const SignalMT: any = Graph._internal.SignalMT
const RawGet, RawSet, RawDestroy = SignalMT.Get, SignalMT.Set, SignalMT.Destroy
const CachedPlayers = if Compat.IsRoblox then Compat.GetService("Players") else nil

--[[
Target write scope for validated client writes on a `SyncSignal<T>`: `"player"` (default, writes to `:of(player)`) or
`"global"` (writes to the shared signal and replicates to every client).
]]
export type SyncWriteScope = "player" | "global"
--[[
Validates an untrusted client write on the server (`fn(player, value)`). `value` is typed `unknown` so validators
narrow untrusted payloads before storing. Return `true` to accept (`true, replacement` to store `replacement`), or
`false`/`nil` to reject without yielding.
]]
export type Validator<T> = (player: Player, value: unknown) -> (boolean?, ...T?)
--[[
Signal synchronized between the server and clients. Server writes replicate to all clients, and client writes run
through a server-side validator.
]]
export type SyncSignal<T = unknown> = Graph.State<T> & {
	--[[
	Returns a per-player signal on the server whose writes replicate only to `player` (returns `self` on the client).
	]]
	Of: (self: unknown, player: Player) -> Graph.State<T>,
	--[[
	Clears `player`'s per-player override on the server so they see the shared value again.
	]]
	Clear: (self: unknown, player: Player) -> (),
	--[[
	Sets the server-side validator that permits client writes (`nil` makes the signal server-only). Accepted writes
	target `self:Of(player)` by default (`"player"`); pass `"global"` to broadcast accepted client writes to all
	clients.
	]]
	Validate: (self: unknown, fn: Validator<T>?, scope: SyncWriteScope?) -> SyncSignal<T>,
	--[[
	Configures this signal to replicate over an `UnreliableRemoteEvent` instead of a reliable `RemoteEvent`.
	]]
	Unreliable: (self: unknown, enabled: boolean?) -> SyncSignal<T>,
}
--[[
Public namespace type of `Interfacer.Sync`. Call `Interfacer.Sync(key, initial?, validate?, scope?)` to declare or retrieve a
synced signal, `Interfacer.Sync.Get(key)` for read-only lookup without creating a signal, read `Interfacer.Sync.Ready` for initial
client sync completion, or call `Interfacer.Sync.Flush()` to send queued updates immediately.
]]
export type SyncNamespace = setmetatable<
	{
		--[[
		Sends all pending synced changes immediately instead of waiting for the end of the frame.
		]]
		read Flush: () -> (),
		--[[
		Returns an already-declared synced signal for `key`, or `nil` if none exists (never creates or announces a
		signal).
		]]
		read Get: (key: string) -> SyncSignal<unknown>?,
		--[[
		Read-only node that is `true` on the server and turns `true` on the client once the initial sync arrives.
		Strictly read-only at runtime (`:set`, `:update`, `:Destroy`, and call-writes throw).
		]]
		read Ready: Graph.Node<boolean>,
	},
	{
		read __call: (<T>(
			self: unknown,
			key: string,
			initial: T,
			validate: Validator<T>?,
			scope: SyncWriteScope?
		) -> SyncSignal<T>) & ((self: unknown, key: string) -> SyncSignal<unknown>),
	}
>
type Synced = { [string]: any }
type Sync = { [string]: any }
const MAX_BATCH_PAIRS, MAX_UNRELIABLE_PAIRS, VALIDATOR_DONE: any = 256, 32, table.freeze({})
const Instances: { [Sync]: true }, ReliableBuf: { any }, UnreliableBuf: { any }, ScopedBuf: { Synced } = {}, {}, {}, {}
local Default: Sync?, DirtyCount, WakeHook: (() -> ())?, ValidatorRunner: thread? = nil, 0, nil, nil
local EnsureServerRemotes: (sync: Sync) -> (any, any)

const function NewSignal(Initial: any, Metatable: any): any
	return setmetatable(Graph.Signal(Initial) :: any, Metatable)
end
const function IsReservedKey(Key: string): boolean
	return Key == "Ready" or Key == "Flush" or Key == "Get"
end
@native
const function SameValue(A: any, B: any): boolean
	return A == B or (A ~= A and B ~= B)
end
const function CheckWriteScope(Scope: any, Level: number): SyncWriteScope?
	if Scope ~= nil and Scope ~= "player" and Scope ~= "global" then
		error(`Interfacer.Sync: write scope must be "player" or "global", got {tostring(Scope)}`, Level)
	end
	return Scope
end
@native
const function MarkDirty(SyncLocal: Sync)
	if not SyncLocal._dirty and not SyncLocal.LocalOnly then
		SyncLocal._dirty, DirtyCount = true, DirtyCount + 1
		if DirtyCount == 1 and WakeHook ~= nil then
			WakeHook()
		end
	end
end
@native
const function ClearDirty(SyncLocal: Sync)
	if SyncLocal._dirty then
		SyncLocal._dirty, DirtyCount = false, DirtyCount - 1
	end
end
@native
const function PushEntry(Rn: number, Un: number, Entry: Synced, Value: any): (number, number)
	if Entry._unreliable then
		UnreliableBuf[Un + 1], UnreliableBuf[Un + 2] = Entry._id, Value
		return Rn, Un + 2
	end
	ReliableBuf[Rn + 1], ReliableBuf[Rn + 2] = Entry._id, Value
	return Rn + 2, Un
end
@native
const function NodeValue(SignalValue: any): any
	const Inner = rawget(SignalValue, 1)
	return if Inner ~= nil then Inner[1] else nil
end
@native
const function ValueFor(Entry: Synced, PlayerLocal: any): any
	const Own = Entry._own
	return NodeValue(if Own ~= nil then Own[PlayerLocal] or Entry else Entry)
end
@native
const function MarkPlayer(SyncLocal: Sync, Entry: Synced, PlayerLocal: any, MapKey: string)
	if SyncLocal.LocalOnly then
		return
	end
	const Map = SyncLocal[MapKey]
	const Dirty = Map[PlayerLocal] or {}
	Map[PlayerLocal], Dirty[Entry], SyncLocal.DirtyPlayers[PlayerLocal] = Dirty, true, true
	MarkDirty(SyncLocal)
end
const function ReadyReadOnly()
	error("Interfacer.Sync.ready is read-only", 2)
end
@native
const function CallLocal(self: any, V: any?, F: boolean?): any
	return if V == nil and not F then RawGet(self) else self:Set(V, F)
end
@native
const function Written(SyncLocal: Sync, Entry: Synced, PlayerLocal: any?)
	if not SyncLocal.IsServer then
		SyncLocal.OutDirty[Entry] = true
		if SyncLocal.Joined then
			MarkDirty(SyncLocal)
		end
		return
	elseif SyncLocal.Validating == Entry and (PlayerLocal == nil or PlayerLocal == SyncLocal.ValidatingPlayer) then
		SyncLocal.Wrote = true
	end
	if SyncLocal.LocalOnly then
		return
	elseif PlayerLocal == nil then
		SyncLocal.GlobalDirty[Entry] = true
		MarkDirty(SyncLocal)
	else
		MarkPlayer(SyncLocal, Entry, PlayerLocal, "PlayerDirty")
	end
end
const function Drop(Entry: Synced, PlayerLocal: any): boolean
	const Own = Entry._own
	const Mine = Own and Own[PlayerLocal]
	if Own == nil or Mine == nil then
		return false
	end
	Own[PlayerLocal], Entry._ownCount, Mine._owner = nil, Entry._ownCount - 1, nil
	Entry._own = if Entry._ownCount == 0 then nil else Own
	RawDestroy(Mine)
	return true
end

const ReadyMT: any = table.clone(SignalMT)
ReadyMT.__index, ReadyMT.Set, ReadyMT.Update = ReadyMT, ReadyReadOnly, ReadyReadOnly
ReadyMT.__call = function(self: any, V: any?, F: boolean?): any
	return if V == nil and not F then RawGet(self) else ReadyReadOnly()
end
ReadyMT.Destroy = function()
	error("Interfacer.Sync.ready cannot be destroyed directly", 2)
end
table.freeze(ReadyMT)
const function Update(self: any, Callback: ((any) -> any)?): any
	if Callback == nil then
		self:Set(NodeValue(self), true)
	elseif type(Callback) ~= "function" then
		error(`Interfacer.Sync:update expected a function or nil, got {typeof(Callback)}`, 2)
	else
		const Cur = self:Peek()
		self:Set(if Graph.IsTracking()
			then Graph.Untrack(function()
				return Callback(Cur)
			end)
			else Callback(Cur))
	end
	return self
end
@native
const function SetSynced(self: Synced, Value: any, Force: boolean?): any
	if rawget(self :: any, 1) == nil then
		return RawSet(self, Value, Force)
	end
	const Old, PlayerLocal = NodeValue(self), self._player
	const Owner: Synced? = if PlayerLocal ~= nil then self._owner else self
	RawSet(self, Value, Force)
	if Owner ~= nil then
		const SyncLocal = Owner._sync
		if
			SyncLocal.IsServer
			and SyncLocal.Validating == Owner
			and (PlayerLocal == nil or PlayerLocal == SyncLocal.ValidatingPlayer)
		then
			SyncLocal.Wrote = true
		end
		Owner._touched = if PlayerLocal == nil then true else Owner._touched
		if Force or not SameValue(Old, Value) then
			Written(SyncLocal, Owner, PlayerLocal)
		end
	end
	return Value
end

--- @ignore
const SyncMT: any = table.clone(SignalMT)
--- @ignore
const PlayerMT: any = table.clone(SignalMT)
SyncMT.__index, SyncMT.__call, SyncMT.Update, SyncMT.Set = SyncMT, CallLocal, Update, SetSynced
PlayerMT.__index, PlayerMT.__call, PlayerMT.Update, PlayerMT.Set = PlayerMT, CallLocal, Update, SetSynced
function SyncMT.Destroy()
	error("Interfacer.Sync: synced signals cannot be destroyed directly", 2)
end
@native
function SyncMT.Of(self: Synced, PlayerLocal: any): any
	const SyncLocal = self._sync
	if not SyncLocal.IsServer then
		return self
	elseif PlayerLocal == nil then
		error("Interfacer.Sync:of expects a Player, got nil", 2)
	end
	const Own = self._own
	if Own and Own[PlayerLocal] then
		return Own[PlayerLocal]
	elseif SyncLocal.Gone[PlayerLocal] then
		error(`Interfacer.Sync: {PlayerLocal} left; "{self._key}" has no value for them anymore`, 2)
	elseif Compat.IsRoblox and SyncLocal == Default and not SyncLocal.LocalOnly then
		const PlayersLocal = Compat.GetService("Players")
		if
			typeof(PlayerLocal) ~= "Instance"
			or not (PlayerLocal :: Instance):IsA("Player")
			or (PlayersLocal ~= nil and not (PlayerLocal :: Instance):IsDescendantOf(PlayersLocal))
		then
			error(`Interfacer.Sync: {tostring(PlayerLocal)} is not an active Player for "{self._key}"`, 2)
		end
	end
	const NodeLocal: Synced, Map = NewSignal(NodeValue(self), PlayerMT), Own or {}
	NodeLocal._owner, NodeLocal._player, self._own, Map[PlayerLocal], self._ownCount =
		self, PlayerLocal, Map, NodeLocal, self._ownCount + 1
	if SyncLocal.GlobalDirty[self] then
		MarkPlayer(SyncLocal, self, PlayerLocal, "PlayerDirty")
	end
	return NodeLocal
end
function SyncMT.Clear(self: Synced, PlayerLocal: any)
	const SyncLocal = self._sync
	if SyncLocal.IsServer and SyncLocal.Validating == self and PlayerLocal == SyncLocal.ValidatingPlayer then
		SyncLocal.Wrote = true
	end
	if Drop(self, PlayerLocal) then
		Written(SyncLocal, self, PlayerLocal)
	end
end
function PlayerMT.Destroy(self: Synced)
	if self._owner then
		SyncMT.Clear(self._owner, self._player)
	else
		RawDestroy(self)
	end
end
function SyncMT.Validate(self: Synced, Callback: Validator<any>?, Scope: SyncWriteScope?): any
	self._validator, self._writeScope = Callback, CheckWriteScope(Scope, 3) or "player"
	return self
end
function SyncMT.Unreliable(self: Synced, Enabled: boolean?): any
	self._unreliable = Enabled ~= false
	return self
end
table.freeze(SyncMT)
table.freeze(PlayerMT)

const function CreateEntry(SyncLocal: Sync, Key: string, Initial: any): Synced
	const Count = SyncLocal.Count
	const Id = if not SyncLocal.IsServer
		then nil
		elseif Count < 256 then string.char(Count)
		elseif Count < 65536 then string.pack("<I2", Count)
		else error("Interfacer.Sync: more than 65536 synced signals", 5)
	const Entry: Synced = NewSignal(Initial, SyncMT)
	Entry._sync, Entry._key, Entry._id, Entry._writeScope, Entry._unreliable, Entry._touched, Entry._ownCount, Entry._lastSent =
		SyncLocal, Key, Id, "player", false, Initial ~= nil, 0, 0
	SyncLocal.Signals[Key] = Entry
	if Id then
		SyncLocal.Count, SyncLocal.ById[Id] = Count + 1, Entry
		if not SyncLocal.LocalOnly and next(SyncLocal.Received) ~= nil then
			SyncLocal.Announce[#SyncLocal.Announce + 1] = Entry
			MarkDirty(SyncLocal)
		end
	end
	return Entry
end
const function SignalLocal(
	SyncLocal: Sync,
	Key: string,
	Initial: any,
	Validate: Validator<any>?,
	Scope: SyncWriteScope?
): Synced
	if type(Key) ~= "string" then
		error(`Interfacer.Sync: the key must be a string, got {typeof(Key)}`, 3)
	elseif IsReservedKey(Key) then
		error(`Interfacer.Sync: "{Key}" is a reserved namespace key`, 3)
	end
	const CheckedScope = CheckWriteScope(Scope, 4)
	local Entry = SyncLocal.Signals[Key]
	if Entry == nil then
		Entry = CreateEntry(SyncLocal, Key, Initial)
	elseif Initial ~= nil and not Entry._touched then
		Entry._touched = true
		RawSet(Entry, Initial)
		if SyncLocal.IsServer and not SyncLocal.LocalOnly then
			SyncLocal.GlobalDirty[Entry] = true
			MarkDirty(SyncLocal)
		end
	end
	if Validate then
		Entry._validator, Entry._writeScope = Validate, CheckedScope or "player"
	elseif CheckedScope ~= nil then
		Entry._writeScope = CheckedScope
	end
	return Entry
end
@native
const function ApplyRemote(SyncLocal: Sync, Entry: Synced?, Value: any)
	if
		Entry ~= nil
		and not SyncLocal.OutDirty[Entry]
		and not SyncLocal.PendingLink[Entry]
		and Entry._lastSent <= SyncLocal.Acked
	then
		Entry._touched = true
		RawSet(Entry, Value)
	end
end
const function Link(SyncLocal: Sync, Links: any, Handshake: boolean)
	if type(Links) ~= "table" then
		return
	end
	for Id, Data in Links do
		if type(Id) ~= "string" or type(Data) ~= "table" or type(Data[1]) ~= "string" or IsReservedKey(Data[1]) then
			continue
		end
		const Entry = SyncLocal.Signals[Data[1]] or CreateEntry(SyncLocal, Data[1], nil)
		Entry._id, SyncLocal.ById[Id] = Id, Entry
		if SyncLocal.PendingLink[Entry] then
			SyncLocal.PendingLink[Entry], SyncLocal.OutDirty[Entry] = nil, true
			if SyncLocal.Joined then
				MarkDirty(SyncLocal)
			end
		else
			ApplyRemote(SyncLocal, Entry, Data[2])
		end
	end
	if Handshake and not SyncLocal.Joined then
		SyncLocal.Joined = true
		if next(SyncLocal.OutDirty) ~= nil then
			MarkDirty(SyncLocal)
		end
		RawSet(SyncLocal.Ready, true)
	end
end
const function ValidatorLoop()
	local Callback: Validator<any>, PlayerLocal: any, Value: any = coroutine.yield()
	while true do
		Callback, PlayerLocal, Value = coroutine.yield(VALIDATOR_DONE, Callback(PlayerLocal, Value))
	end
end
const function UnpackResume(Succeeded: boolean, Tag: any, ...: any): (boolean, boolean, number, any, any)
	if not Succeeded then
		return false, false, 0, Tag, nil
	elseif Tag ~= VALIDATOR_DONE then
		return true, true, 0, nil, nil
	end
	const A, R = ...
	return true, false, select("#", ...), A, R
end
const function IsPlayerActive(SyncLocal: Sync, PlayerLocal: any): boolean
	if SyncLocal.Gone[PlayerLocal] or SyncLocal.Received[PlayerLocal] == nil then
		return false
	elseif Compat.IsRoblox and SyncLocal == Default and not SyncLocal.LocalOnly then
		return typeof(PlayerLocal) == "Instance"
			and (CachedPlayers == nil or (PlayerLocal :: Instance):IsDescendantOf(CachedPlayers))
	end
	return true
end
const function RunValidator(
	SyncLocal: Sync,
	Entry: Synced,
	ValidatorLocal: Validator<any>,
	PlayerLocal: any,
	Value: any
): (boolean, any)
	local Thread = ValidatorRunner
	ValidatorRunner = nil
	if Thread == nil then
		Thread = coroutine.create(ValidatorLoop)
		coroutine.resume(Thread :: thread)
	end
	SyncLocal.Validating, SyncLocal.ValidatingPlayer, SyncLocal.Wrote = Entry, PlayerLocal, false
	const Succeeded, Yielded, CountLocal, AcceptedLocal, Replacement =
		UnpackResume(coroutine.resume(Thread :: thread, ValidatorLocal, PlayerLocal, Value))
	SyncLocal.Validating, SyncLocal.ValidatingPlayer = nil, nil
	if Yielded then
		coroutine.close(Thread :: thread)
		if not Entry._yieldWarned then
			Entry._yieldWarned = true
			Warn(
				`[Interfacer] Sync validator for "{Entry._key}" yielded; validators must not yield, so the write is rejected`
			)
		end
		return false, nil
	elseif not Succeeded then
		Warn(`[Interfacer] Sync validator for "{Entry._key}" errored: {AcceptedLocal}`)
		return false, nil
	end
	ValidatorRunner = ValidatorRunner or Thread
	if not AcceptedLocal or SyncLocal.Wrote then
		return false, nil
	end
	return true, if CountLocal >= 2 then Replacement else Value
end
const function ApplyServer(SyncLocal: Sync, Entry: Synced, PlayerLocal: any, Value: any)
	local AcceptedLocal = false
	if Entry._validator then
		const Accept, Stored = RunValidator(SyncLocal, Entry, Entry._validator, PlayerLocal, Value)
		if not IsPlayerActive(SyncLocal, PlayerLocal) then
			return
		elseif Accept then
			AcceptedLocal = true
			(if Entry._writeScope == "global" then Entry else SyncMT.Of(Entry, PlayerLocal)):Set(Stored)
		end
	end
	if not IsPlayerActive(SyncLocal, PlayerLocal) then
		return
	elseif not SameValue(ValueFor(Entry, PlayerLocal), Value) then
		if Entry._unreliable then
			MarkPlayer(SyncLocal, Entry, PlayerLocal, "RollbackDirty")
		elseif not (AcceptedLocal and Entry._ownCount == 0 and SyncLocal.GlobalDirty[Entry]) then
			Written(SyncLocal, Entry, PlayerLocal)
		end
	else
		const Pd, Rb = SyncLocal.PlayerDirty[PlayerLocal], SyncLocal.RollbackDirty[PlayerLocal]
		if Pd then
			Pd[Entry] = nil
		end
		if Rb then
			Rb[Entry] = nil
		end
	end
end
@native
const function Receive(SyncLocal: Sync, ...: any)
	const Count, ById = select("#", ...), SyncLocal.ById
	if SyncLocal.IsServer then
		const PlayerLocal = ...
		if Count == 1 then
			if SyncLocal.Received[PlayerLocal] or SyncLocal.Gone[PlayerLocal] then
				return
			end
			SyncLocal.Received[PlayerLocal], SyncLocal.PlayerDirty[PlayerLocal], SyncLocal.RollbackDirty[PlayerLocal], SyncLocal.DirtyPlayers[PlayerLocal] =
				0, nil, nil, nil
			const Links = {}
			for Key, Entry in SyncLocal.Signals do
				Links[Entry._id] = { Key, ValueFor(Entry, PlayerLocal) }
			end
			SyncLocal.Reliable:FireClient(PlayerLocal, Links, true)
			return
		end
		const Received = SyncLocal.Received[PlayerLocal]
		if Received == nil or not IsPlayerActive(SyncLocal, PlayerLocal) then
			return
		end
		SyncLocal.Received[PlayerLocal], SyncLocal.AckDirty[PlayerLocal], SyncLocal.DirtyPlayers[PlayerLocal] =
			Received + 1, true, true
		MarkDirty(SyncLocal)
		const LastArg = math.min(Count, 1 + MAX_BATCH_PAIRS * 2)
		const SeenIndex: { [string]: number }, Entries: { Synced }, Values: { any } = {}, {}, {}
		local UniqueCount = 0
		for Index = 2, LastArg, 2 do
			const Id, Val = select(Index, ...)
			const Entry = if type(Id) == "string" then ById[Id] else nil
			if Entry then
				const Slot = SeenIndex[Id]
				if Slot ~= nil then
					Values[Slot] = Val
				else
					UniqueCount += 1
					SeenIndex[Id], Entries[UniqueCount], Values[UniqueCount] = UniqueCount, Entry, Val
				end
			end
		end
		for Index = 1, UniqueCount do
			if not IsPlayerActive(SyncLocal, PlayerLocal) then
				break
			end
			ApplyServer(SyncLocal, Entries[Index], PlayerLocal, Values[Index])
		end
		return
	elseif Count == 0 then
		return
	end
	const First, Second = ...
	if type(First) == "table" then
		Link(SyncLocal, First, Second == true)
		return
	end
	const Start = if type(First) == "number" then 2 else 1
	SyncLocal.Acked = if Start == 2 then math.max(SyncLocal.Acked, First) else SyncLocal.Acked
	if Count < Start then
		return
	elseif Count <= Start + 1 then
		const Id, Val = select(Start, ...)
		ApplyRemote(SyncLocal, if type(Id) == "string" then ById[Id] else nil, Val)
		return
	end
	const Arguments = { ... }
	for Index = Start, Count, 2 do
		ApplyRemote(
			SyncLocal,
			if type(Arguments[Index]) == "string" then ById[Arguments[Index]] else nil,
			Arguments[Index + 1]
		)
	end
end
@native
const function FireClientChunked(
	Remote: any,
	PlayerLocal: any,
	Buf: { any },
	Count: number,
	Ack: number?,
	MaxPairs: number
)
	const ChunkSpan = MaxPairs * 2
	if Ack ~= nil then
		if Count <= 1 + ChunkSpan then
			Remote:FireClient(PlayerLocal, table.unpack(Buf, 1, Count))
			return
		end
		local Index = 2
		while Index <= Count do
			const Stop = math.min(Index + ChunkSpan - 1, Count)
			Remote:FireClient(PlayerLocal, Ack, table.unpack(Buf, Index, Stop))
			Index = Stop + 1
		end
	else
		local Index = 1
		while Index <= Count do
			const Stop = math.min(Index + ChunkSpan - 1, Count)
			Remote:FireClient(PlayerLocal, table.unpack(Buf, Index, Stop))
			Index = Stop + 1
		end
	end
end
@native
const function FireAllChunked(Remote: any, Buf: { any }, Count: number, MaxPairs: number)
	const ChunkSpan = MaxPairs * 2
	local Index = 1
	while Index <= Count do
		const Stop = math.min(Index + ChunkSpan - 1, Count)
		Remote:FireAllClients(table.unpack(Buf, Index, Stop))
		Index = Stop + 1
	end
end
@native
const function FlushPlayer(SyncLocal: Sync, PlayerLocal: any, Ack: number, Sn: number, Reliable: any, Unreliable: any)
	const Dirty, Rollback, AckDirty =
		SyncLocal.PlayerDirty[PlayerLocal], SyncLocal.RollbackDirty[PlayerLocal], SyncLocal.AckDirty
	const HasDirty, HasRollback = Dirty ~= nil and next(Dirty) ~= nil, Rollback ~= nil and next(Rollback) ~= nil
	if Sn == 0 and not HasDirty and not HasRollback and not AckDirty[PlayerLocal] then
		return
	end
	ReliableBuf[1] = Ack
	local Rn, Un = 1, 0
	if HasRollback and Rollback ~= nil then
		for Entry in Rollback do
			ReliableBuf[Rn + 1], ReliableBuf[Rn + 2], Rn = Entry._id, ValueFor(Entry, PlayerLocal), Rn + 2
			if Dirty then
				Dirty[Entry] = nil
			end
		end
		table.clear(Rollback)
	end
	if HasDirty and Dirty ~= nil then
		for Entry in Dirty do
			Rn, Un = PushEntry(Rn, Un, Entry, ValueFor(Entry, PlayerLocal))
		end
	end
	for Index = 1, Sn do
		const Entry = ScopedBuf[Index]
		if (Entry._own == nil or Entry._own[PlayerLocal] == nil) and not (Dirty ~= nil and Dirty[Entry]) then
			Rn, Un = PushEntry(Rn, Un, Entry, NodeValue(Entry))
		end
	end
	if HasDirty and Dirty ~= nil then
		table.clear(Dirty)
	end
	const SendRel = Rn > 1 or AckDirty[PlayerLocal]
	if SendRel then
		AckDirty[PlayerLocal] = nil
		FireClientChunked(Reliable, PlayerLocal, ReliableBuf, Rn, Ack, MAX_BATCH_PAIRS)
	end
	if Un > 0 then
		FireClientChunked(Unreliable, PlayerLocal, UnreliableBuf, Un, nil, MAX_UNRELIABLE_PAIRS)
	end
end
@native
const function FlushAnnounced(SyncLocal: Sync, Rel: any)
	const Received, GlobalDirty, PlayerDirty, Announce =
		SyncLocal.Received, SyncLocal.GlobalDirty, SyncLocal.PlayerDirty, SyncLocal.Announce
	local AnyScoped = false
	for _, E in Announce do
		GlobalDirty[E], AnyScoped = nil, AnyScoped or E._ownCount > 0
	end
	if next(Received) ~= nil and AnyScoped then
		for PlayerLocal in Received do
			const D, Links = PlayerDirty[PlayerLocal], {}
			for _, E in Announce do
				Links[E._id] = { E._key, ValueFor(E, PlayerLocal) }
				if D then
					D[E] = nil
				end
			end
			Rel:FireClient(PlayerLocal, Links)
		end
	elseif next(Received) ~= nil then
		const Links = {}
		for _, E in Announce do
			Links[E._id] = { E._key, NodeValue(E) }
			for _, D in PlayerDirty do
				D[E] = nil
			end
		end
		Rel:FireAllClients(Links)
	end
	table.clear(Announce)
end
@native
const function FlushServer(SyncLocal: Sync)
	if not SyncLocal._dirty then
		return
	end
	local Rel, Unrel = SyncLocal.Reliable, SyncLocal.Unreliable or SyncLocal.Reliable
	if SyncLocal == Default then
		Rel, Unrel = EnsureServerRemotes(SyncLocal)
	end
	const Received, GlobalDirty = SyncLocal.Received, SyncLocal.GlobalDirty
	if #SyncLocal.Announce > 0 then
		FlushAnnounced(SyncLocal, Rel)
	end
	local Sn, HasUnscoped = 0, false
	for E in GlobalDirty do
		if E._ownCount > 0 then
			Sn += 1
			ScopedBuf[Sn] = E
		else
			HasUnscoped = true
		end
	end
	const DirtyPlayers = SyncLocal.DirtyPlayers
	if Sn > 0 or next(DirtyPlayers) ~= nil then
		for PlayerLocal in if Sn > 0 then Received else DirtyPlayers do
			if Received[PlayerLocal] ~= nil then
				FlushPlayer(SyncLocal, PlayerLocal, Received[PlayerLocal], Sn, Rel, Unrel)
			end
		end
		table.clear(DirtyPlayers)
	end
	if HasUnscoped and next(Received) ~= nil then
		local Rn, Un = 0, 0
		for E in GlobalDirty do
			if E._ownCount == 0 then
				Rn, Un = PushEntry(Rn, Un, E, NodeValue(E))
			end
		end
		table.clear(GlobalDirty)
		table.clear(ScopedBuf)
		ClearDirty(SyncLocal)
		if Rn > 0 then
			FireAllChunked(Rel, ReliableBuf, Rn, MAX_BATCH_PAIRS)
		end
		if Un > 0 then
			FireAllChunked(Unrel, UnreliableBuf, Un, MAX_UNRELIABLE_PAIRS)
		end
		table.clear(ReliableBuf)
		table.clear(UnreliableBuf)
		return
	end
	table.clear(GlobalDirty)
	table.clear(ReliableBuf)
	table.clear(UnreliableBuf)
	table.clear(ScopedBuf)
	ClearDirty(SyncLocal)
end
const function SendClientChunk(SyncLocal: Sync, Stamp: number, Count: number)
	SyncLocal.Sent = Stamp
	SyncLocal.Reliable:FireServer(table.unpack(ReliableBuf, 1, Count))
	table.clear(ReliableBuf)
end
const function OnEvent(...: any)
	Receive(Default :: Sync, ...)
end
const function FindOrCreate(Container: Instance, NameLocal: string, Class: "RemoteEvent" | "UnreliableRemoteEvent"): any
	const R = Container:FindFirstChild(NameLocal) or Instance.new(Class)
	R.Name, R.Parent = NameLocal, Container
	return R
end
const function GetKey(SyncLocal: Sync?, Key: string): any
	if type(Key) ~= "string" then
		error(`Interfacer.Sync.get: the key must be a string, got {typeof(Key)}`, 3)
	end
	return if SyncLocal then SyncLocal.Signals[Key] else nil
end
@native
const function FlushClient(SyncLocal: Sync)
	const OutDirty = SyncLocal.OutDirty
	if not SyncLocal._dirty or not SyncLocal.Joined or next(OutDirty) == nil then
		if not SyncLocal.Joined or next(OutDirty) == nil then
			ClearDirty(SyncLocal)
		end
		return
	end
	const Limit = MAX_BATCH_PAIRS * 2
	local Stamp, Count = SyncLocal.Sent, 0
	for Entry in OutDirty do
		OutDirty[Entry] = nil
		const Id = Entry._id
		if Id then
			Stamp = if Count == 0 then Stamp + 1 else Stamp
			ReliableBuf[Count + 1], ReliableBuf[Count + 2], Count, Entry._lastSent =
				Id, NodeValue(Entry), Count + 2, Stamp
			if Count >= Limit then
				SendClientChunk(SyncLocal, Stamp, Count)
				Count = 0
			end
		else
			SyncLocal.PendingLink[Entry] = true
		end
	end
	if Count > 0 then
		SendClientChunk(SyncLocal, Stamp, Count)
	end
	if next(OutDirty) == nil then
		ClearDirty(SyncLocal)
	end
end
const function Flush(SyncLocal: Sync)
	if SyncLocal.IsServer then
		FlushServer(SyncLocal)
	else
		FlushClient(SyncLocal)
	end
end
const function StepAll()
	if DirtyCount > 0 then
		for SyncLocal in Instances do
			Flush(SyncLocal)
		end
	end
end
const function PlayerRemovingLocal(SyncLocal: Sync, PlayerLocal: any)
	SyncLocal.Gone[PlayerLocal] = true
	for _, E in SyncLocal.Signals do
		Drop(E, PlayerLocal)
	end
	SyncLocal.Received[PlayerLocal], SyncLocal.AckDirty[PlayerLocal], SyncLocal.DirtyPlayers[PlayerLocal], SyncLocal.PlayerDirty[PlayerLocal], SyncLocal.RollbackDirty[PlayerLocal] =
		nil, nil, nil, nil, nil
end
const InstanceMT = table.freeze({
	__index = table.freeze({
		Signal = SignalLocal,
		Flush = Flush,
		Receive = Receive,
		PlayerRemoving = PlayerRemovingLocal,
		Start = function(SyncLocal: Sync)
			if not SyncLocal.IsServer then
				SyncLocal.Reliable:FireServer()
			end
		end,
		Destroy = function(SyncLocal: Sync)
			ClearDirty(SyncLocal)
			Instances[SyncLocal] = nil
			for _, C in SyncLocal.Connections do
				C:Disconnect()
			end
			table.clear(SyncLocal.Connections)
			Default = if Default == SyncLocal then nil else Default
			RawDestroy(SyncLocal.Ready)
		end,
	}),
})
const function NewSync(IsServerLocal: boolean, Reliable: any, Unreliable: any, LocalOnly: boolean?): Sync
	const S: any = setmetatable({}, InstanceMT)
	S.IsServer, S.Reliable, S.Unreliable, S.Signals, S.ById, S.Ready, S.Connections =
		IsServerLocal, Reliable, Unreliable, {}, {}, NewSignal(IsServerLocal, ReadyMT), {}
	S.Count, S.Received, S.Gone, S.AckDirty, S.DirtyPlayers, S.PlayerDirty, S.RollbackDirty =
		0, {}, setmetatable({}, { __mode = "k" }), {}, {}, {}, {}
	S.GlobalDirty, S.Announce, S.Wrote, S.LocalOnly, S.Joined, S.Sent, S.Acked, S.OutDirty, S.PendingLink, S._dirty =
		{}, {}, false, if LocalOnly then true else nil, false, 0, 0, {}, {}, false
	Instances[S] = true
	return S
end
const function WaitForRemote(SyncLocal: Sync, Container: Instance, NameLocal: string): any
	local Warned = false
	while Default == SyncLocal do
		const Remote = Container:WaitForChild(NameLocal, 10)
		if Remote ~= nil then
			return Remote
		elseif not Warned then
			Warned = true
			Warn(`[Interfacer] Sync timed out waiting for "{NameLocal}"; retrying while connected`)
		end
	end
	return nil
end
const function ConnectClient(SyncLocal: Sync, Container: Instance)
	const Event = WaitForRemote(SyncLocal, Container, "SyncEvent") :: RemoteEvent?
	const Uev = if Event and Default == SyncLocal
		then WaitForRemote(SyncLocal, Container, "SyncUnreliable") :: UnreliableRemoteEvent?
		else nil
	if not Event or Default ~= SyncLocal then
		return
	end
	SyncLocal.Reliable, SyncLocal.Connections[1] = Event, Event.OnClientEvent:Connect(OnEvent)
	SyncLocal.Connections[2] = if Uev then Uev.OnClientEvent:Connect(OnEvent) else nil
	Event:FireServer()
end
function EnsureServerRemotes(SyncLocal: Sync): (any, any)
	if SyncLocal.Reliable == nil or SyncLocal.Reliable.Parent ~= script then
		if SyncLocal.Connections[1] then
			SyncLocal.Connections[1]:Disconnect()
		end
		const R = FindOrCreate(script, "SyncEvent", "RemoteEvent")
		SyncLocal.Reliable, SyncLocal.Connections[1] = R, R.OnServerEvent:Connect(OnEvent)
	end
	if SyncLocal.Unreliable == nil or SyncLocal.Unreliable.Parent ~= script then
		SyncLocal.Unreliable = FindOrCreate(script, "SyncUnreliable", "UnreliableRemoteEvent")
	end
	return SyncLocal.Reliable, SyncLocal.Unreliable or SyncLocal.Reliable
end
const function GetDefault(): Sync
	if Default then
		if Default.IsServer and not Default.LocalOnly then
			EnsureServerRemotes(Default)
		end
		return Default
	end
	const Rs, PlayersLocal = Compat.GetService("RunService"), Compat.GetService("Players")
	if not Compat.IsRoblox or not Rs or not PlayersLocal then
		error("Interfacer.Sync needs Roblox; headless tests use Sync._internal.Create", 3)
	end
	const OkE, IsEditLocal = pcall(Rs.IsEdit, Rs)
	if (OkE and IsEditLocal == true) or (Rs:IsStudio() and not Rs:IsRunning()) then
		const S = NewSync(true, nil, nil, true)
		Default = S
		return S
	elseif Rs:IsServer() then
		const Event, Uev =
			FindOrCreate(script, "SyncEvent", "RemoteEvent"),
			FindOrCreate(script, "SyncUnreliable", "UnreliableRemoteEvent")
		const S = NewSync(true, Event, Uev)
		Default, S.Connections[1], S.Connections[2] =
			S, Event.OnServerEvent:Connect(OnEvent), PlayersLocal.PlayerRemoving:Connect(function(PlayerLocal: Player)
				CompatTask.Defer(PlayerRemovingLocal, S, PlayerLocal)
			end)
		return S
	end
	const S = NewSync(false, nil, nil)
	Default = S
	CompatTask.Spawn(ConnectClient, S, script)
	return S
end

const NamespaceMT = table.freeze({
	__index = function(NamespaceValue: any, Key: any): any
		return if Key == "Ready" then (rawget(NamespaceValue, "_sync") or GetDefault()).Ready else nil
	end,
	__call = function(
		NamespaceValue: any,
		Key: string,
		Initial: any,
		Validate: Validator<any>?,
		Scope: SyncWriteScope?
	): any
		return SignalLocal(rawget(NamespaceValue, "_sync") or GetDefault(), Key, Initial, Validate, Scope)
	end,
	__newindex = function(_ns: any, Key: any)
		error(`Interfacer.Sync is read-only (attempted to assign key "{tostring(Key)}")`, 2)
	end,
})
const function MakeNamespace(SyncLocal: Sync?): any
	return table.freeze(setmetatable({
		_sync = SyncLocal,
		--[[
		Sends all pending synced changes immediately instead of waiting for the end of the frame.
		]]
		Flush = function()
			const TargetLocal = SyncLocal or Default
			if TargetLocal then
				Flush(TargetLocal)
			end
		end,
		--[[
		Returns an already-declared synced signal for `key`, or `nil` if none exists (never creates or announces a
		signal).
		]]
		Get = function(Key: string): any
			return GetKey(SyncLocal or Default, Key)
		end,
	}, NamespaceMT))
end
--[[
Replicated signal namespace exposed as `Interfacer.Sync`. Call `Interfacer.Sync(key, initial?, validate?, scope?)` to declare or
retrieve a synced signal, `Interfacer.Sync.Get(key)` for read-only lookup, `Interfacer.Sync.Ready` (strictly read-only at runtime)
for initial client sync completion, and `Interfacer.Sync.Flush()` to send pending changes immediately.
]]
const Sync: any = MakeNamespace(nil)
return table.freeze({
	--[[
	Network-synchronized signals replicated from the server to clients once per frame. Call `Interfacer.Sync(key, initial?)` to
	create or look up a synced signal, `Interfacer.Sync.Get(key)` to look up without creating, `Interfacer.Sync.Ready` to wait for
	initial client sync completion, and `Interfacer.Sync.Flush()` to send pending changes immediately.
	]]
	Sync = Sync :: SyncNamespace,
	--- @ignore
	_internal = table.freeze({
		FlushAll = StepAll,
		Step = StepAll,
		Create = function(IsServerLocal: boolean, Reliable: any, Unreliable: any?): (SyncNamespace, any)
			const SyncLocal = NewSync(IsServerLocal, Reliable, Unreliable)
			return MakeNamespace(SyncLocal), SyncLocal
		end,
		HasPending = function(): boolean
			return DirtyCount > 0
		end,
		SetWake = function(Callback: (() -> ())?)
			WakeHook = Callback
		end,
	}),
})
