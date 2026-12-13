--!strict
--!optimize 2
--[[
Maps an `Instance` to the component handle kept beside it, backing lookups such as `Pressable.Of(button)` and
`Swipe.Of(frame)`. Reads and writes use plain indexing, and each entry drops when its instance fires `Destroying`.

```luau
local pressables: Handles.Handles<TextButton, Pressable.Pressable> = Handles.New()
pressables[button] = pressable
```

A weak-keyed table cannot hold Roblox instances reliably because the engine caches userdata wrappers weakly and can
collect a live instance's entry before the next lookup. Keys here stay strong until `Destroying` fires, so an instance
abandoned without `:Destroy()` remains retained.
]]

const Handles = {}
const Warn: (string) -> () = (warn :: any) or print

--[[
Strong-keyed `Instance -> V` lookup table created by `Handles.New()` whose entries are removed automatically on
`Destroying`.
]]
export type Handles<K, V> = { [K]: V }

--- @ignore
type Entry = { Value: any, Stop: (() -> ())? }

--- @ignore
type DestroyWatcher = {
	Conn: any?,
	SingleCb: (() -> ())?,
	SingleCount: number,
	Callbacks: { [() -> ()]: number }?,
}

const DestroyWatchers: { [any]: DestroyWatcher } = {}

const function Noop() end

const function FireDestroy(InstanceLocal: any)
	const Watcher = DestroyWatchers[InstanceLocal]
	if Watcher == nil then
		return
	end
	DestroyWatchers[InstanceLocal] = nil
	if Watcher.Conn ~= nil then
		Watcher.Conn:Disconnect()
		Watcher.Conn = nil
	end
	const SingleCb = Watcher.SingleCb
	if SingleCb ~= nil then
		const Count = Watcher.SingleCount
		Watcher.SingleCb = nil
		Watcher.SingleCount = 0
		for _ = 1, Count do
			const Succeeded, Failure = pcall(SingleCb)
			if not Succeeded then
				Warn(`[InterfacerPrimitives] Destroying callback failed: {Failure}`)
			end
		end
		return
	end
	const Callbacks = Watcher.Callbacks
	if Callbacks == nil then
		return
	end
	while true do
		const CallbackFunction = next(Callbacks)
		if CallbackFunction == nil then
			break
		end
		const Count = Callbacks[CallbackFunction]
		Callbacks[CallbackFunction] = nil
		for _ = 1, Count do
			const Succeeded, Failure = pcall(CallbackFunction)
			if not Succeeded then
				Warn(`[InterfacerPrimitives] Destroying callback failed: {Failure}`)
			end
		end
	end
end

--[[
Shares a single `Destroying` connection per `instance` across callers, returning an idempotent unwatch callback.
]]
function Handles.OnDestroying(InstanceLocal: unknown, Callback: () -> ()): () -> ()
	const DestroySig = if InstanceLocal ~= nil then (InstanceLocal :: any).Destroying else nil
	if DestroySig == nil then
		return Noop
	end
	const Watcher = DestroyWatchers[InstanceLocal]
	if Watcher == nil then
		const Created: DestroyWatcher = {
			Conn = nil,
			SingleCb = Callback,
			SingleCount = 1,
			Callbacks = nil,
		}
		DestroyWatchers[InstanceLocal] = Created
		const function OnDestroy()
			FireDestroy(InstanceLocal)
		end
		const OnceFn = DestroySig.Once
		Created.Conn = if type(OnceFn) == "function"
			then (OnceFn :: (any, () -> ()) -> any)(DestroySig, OnDestroy)
			else DestroySig:Connect(OnDestroy)
	else
		const Cbs = Watcher.Callbacks
		if Cbs ~= nil then
			Cbs[Callback] = (Cbs[Callback] or 0) + 1
		elseif Watcher.SingleCb == Callback then
			Watcher.SingleCount += 1
		elseif Watcher.SingleCb == nil then
			Watcher.SingleCb = Callback
			Watcher.SingleCount = 1
		else
			const Promoted: { [() -> ()]: number } = {
				[Watcher.SingleCb :: () -> ()] = Watcher.SingleCount,
				[Callback] = 1,
			}
			Watcher.SingleCb = nil
			Watcher.SingleCount = 0
			Watcher.Callbacks = Promoted
		end
	end
	local Active = true
	return function()
		if not Active then
			return
		end
		Active = false
		const Current = DestroyWatchers[InstanceLocal]
		if Current == nil then
			return
		end
		const Cbs = Current.Callbacks
		if Cbs == nil then
			if Current.SingleCb ~= Callback then
				return
			end
			if Current.SingleCount <= 1 then
				Current.SingleCb = nil
				Current.SingleCount = 0
				DestroyWatchers[InstanceLocal] = nil
				if Current.Conn ~= nil then
					Current.Conn:Disconnect()
					Current.Conn = nil
				end
			else
				Current.SingleCount -= 1
			end
			return
		end
		const Count = Cbs[Callback]
		if Count == nil then
			return
		end
		if Count <= 1 then
			Cbs[Callback] = nil
			if next(Cbs) == nil then
				DestroyWatchers[InstanceLocal] = nil
				if Current.Conn ~= nil then
					Current.Conn:Disconnect()
					Current.Conn = nil
				end
			end
		else
			Cbs[Callback] = Count - 1
		end
	end
end

-- Iterates the live keys; `next(map)` and `table.clear(map)` see only the empty proxy, so `isEmpty` and
-- `clear` below stand in for them.
const function Iterate(Map: any): () -> (Instance?, any)
	const Entries: { [Instance]: Entry } = getmetatable(Map).Entries
	local Key: Instance? = nil
	return function(): (Instance?, any)
		const NextKey, EntryLocal = next(Entries, Key :: any)
		Key = NextKey
		if NextKey == nil then
			return nil, nil
		end
		return NextKey, (EntryLocal :: Entry).Value
	end
end

--[[
Creates a strong-keyed instance map whose entries drop automatically when their key instance fires `Destroying`.
Supports `[]` indexing and `for k, v in map` iteration; use `Handles.IsEmpty` and `Handles.Clear` instead of `next` or
`table.clear`.
]]
function Handles.New<K, V>(): Handles<K, V>
	const Entries: { [Instance]: Entry } = {}

	return setmetatable({}, {
		Entries = Entries,

		__index = function(_, Key: Instance): any
			const EntryLocal = Entries[Key]
			return if EntryLocal ~= nil then EntryLocal.Value else nil
		end,

		__newindex = function(_, Key: Instance, Value: any)
			const EntryLocal = Entries[Key]
			if Value == nil then
				if EntryLocal ~= nil then
					if EntryLocal.Stop ~= nil then
						EntryLocal.Stop()
					end
					Entries[Key] = nil
				end
				return
			end
			if EntryLocal ~= nil then
				EntryLocal.Value = Value
				return
			end
			const Created: Entry = {
				Value = Value,
				Stop = nil,
			}
			Entries[Key] = Created
			-- Captures `key`, matching the strong table entry above: both end at `Destroying`.
			Created.Stop = Handles.OnDestroying(Key, function()
				if Entries[Key] == Created then
					Entries[Key] = nil
				end
			end)
		end,

		__iter = Iterate,
	}) :: any
end

--[[
Returns `true` when `map` currently holds no live entries (since `next(map)` sees only the empty proxy table).
]]
function Handles.IsEmpty<K, V>(Map: Handles<K, V>): boolean
	for _ in Iterate(Map) do
		return false
	end
	return true
end

--[[
Removes all entries from `map`, disconnecting their `Destroying` watchers and releasing held instance references.
]]
function Handles.Clear<K, V>(Map: Handles<K, V>)
	const Entries: { [Instance]: Entry } = getmetatable(Map :: any).Entries
	while true do
		const Key = next(Entries)
		if Key == nil then
			break
		end
		(Map :: any)[Key] = nil
	end
end

return table.freeze(Handles)
