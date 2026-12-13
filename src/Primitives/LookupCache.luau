--!strict
--!optimize 2
--[[
Shared lookup cache for asynchronous Roblox queries (user names, catalog prices, favorites): deduplicates concurrent
in-flight lookups per slot, caches answers by key, and notifies mounted watchers when values change.

```luau
local cache = LookupCache.New() :: LookupCache.Cache<string, boolean>
local found = cache.Once(key, function()
    return service.Get(id)
end) -- yields; nil when it errored
if found ~= nil then cache.Set(key, found) end
cache.Watch(key, refresh) -- auto-cleaned under active scope
```
]]

const Interfacer = require("../Core")

--[[
Keyed lookup cache handle returned by `LookupCache.New`, with optional LRU eviction that preserves watched, kept, and
in-flight keys.
]]
export type Cache<K, V> = {
	--[[
	Returns the cached value for `key`, or `nil` if absent, refreshing its LRU recency when bounded.
	]]
	read Get: (key: K) -> V?,
	--[[
	Stores `value` under `key` (passing `nil` removes it), trims excess entries if bounded, and notifies watchers.
	]]
	read Set: (key: K, value: V?) -> (),
	--[[
	Clears all cached entries, drops pending waitlists, and notifies every active watcher.
	]]
	read Clear: () -> (),
	--[[
	Runs `finder` once per `slot` across concurrent callers, yielding until it completes and returning `nil` if it errors
	or if `clear()` runs mid-flight.
	]]
	read Once: <R>(slot: unknown, finder: () -> R) -> R?,
	--[[
	Subscribes `callback` to value changes for `key`, pins `key` against LRU eviction while active, registers automatic
	cleanup with the active Interfacer scope if present, and returns an idempotent unsubscribe function.
	]]
	read Watch: (key: K, callback: () -> ()) -> () -> (),
	--[[
	Pins `key` against LRU eviction while held and returns a release callback.
	]]
	read Keep: (key: K) -> () -> (),
	--[[
	Returns the number of cached answers currently stored.
	]]
	read Size: () -> number,
}

const HAS_TASK = (task :: any) ~= nil
const Warn: (...any) -> () = (warn :: any) or print

const function SpawnWorker(Callback: () -> ())
	if HAS_TASK then
		task.spawn(Callback)
	else
		const Succeeded, Failure = coroutine.resume(coroutine.create(Callback))
		if not Succeeded then
			Warn(Failure)
		end
	end
end

const function ResumeThread(Thread: thread, Value: any)
	if coroutine.status(Thread) ~= "suspended" then
		return
	end
	if HAS_TASK then
		task.spawn(Thread, Value)
	else
		const Succeeded, Failure = coroutine.resume(Thread, Value)
		if not Succeeded then
			Warn(Failure)
		end
	end
end

const LookupCache = {}

--- @ignore
type LruNode<K> = {
	Key: K,
	Prev: LruNode<K>?,
	Next: LruNode<K>?,
	Linked: boolean,
}

-- Optional capacity bounds warm answers; watched, kept and in-flight keys survive until released.
const function Build<K, V>(Capacity: number?, OnEvict: ((key: K, value: V) -> ())?): Cache<K, V>
	assert(Capacity == nil or (Capacity >= 1 and Capacity % 1 == 0), "capacity must be a positive integer")
	const Answers: { [K]: V } = {}
	const Waiting: { [any]: { thread } } = {}
	const Watchers: { [K]: { [() -> ()]: number } } = {}
	const Kept: { [K]: number } = {}
	const LruNodes: { [K]: LruNode<K> } = {}
	local Head: LruNode<K>? = nil
	local Tail: LruNode<K>? = nil
	local Count, Generation = 0, 0

	const function UnlinkNode(Node: LruNode<K>)
		if not Node.Linked then
			return
		end
		Node.Linked = false
		const Previous = Node.Prev
		const NextNode = Node.Next
		if Previous ~= nil then
			Previous.Next = NextNode
		else
			Head = NextNode
		end
		if NextNode ~= nil then
			NextNode.Prev = Previous
		else
			Tail = Previous
		end
		Node.Prev = nil
		Node.Next = nil
	end

	const function AppendTail(Node: LruNode<K>)
		if Node.Linked then
			if Node == Tail then
				return
			end
			UnlinkNode(Node)
		end
		Node.Linked = true
		Node.Prev = Tail
		Node.Next = nil
		if Tail ~= nil then
			Tail.Next = Node
		else
			Head = Node
		end
		Tail = Node
	end

	const function IsPinned(Key: K): boolean
		return Watchers[Key] ~= nil or Kept[Key] ~= nil or Waiting[Key] ~= nil
	end

	const function SyncNode(Key: K, MoveToTail: boolean)
		if Capacity == nil then
			return
		end
		if Answers[Key] == nil then
			const Existing = LruNodes[Key]
			if Existing ~= nil then
				UnlinkNode(Existing)
				LruNodes[Key] = nil
			end
			return
		end
		local Node: LruNode<K>? = LruNodes[Key]
		if Node == nil then
			const Created: LruNode<K> = { Key = Key, Prev = nil, Next = nil, Linked = false }
			LruNodes[Key] = Created
			Node = Created
		end
		const Resolved = Node :: LruNode<K>
		if IsPinned(Key) then
			UnlinkNode(Resolved)
		elseif MoveToTail or not Resolved.Linked then
			AppendTail(Resolved)
		end
	end

	const function Trim()
		if Capacity == nil then
			return
		end
		while Count > Capacity do
			const Oldest = Head
			if Oldest == nil then
				return
			end
			const EvictedKey = Oldest.Key
			const EvictedValue = Answers[EvictedKey]
			UnlinkNode(Oldest)
			LruNodes[EvictedKey] = nil
			Answers[EvictedKey] = nil :: any
			Count -= 1
			const EvictFn = OnEvict
			if EvictFn ~= nil and EvictedValue ~= nil then
				EvictFn(EvictedKey, EvictedValue)
			end
		end
	end

	const function Notify(Key: K)
		const Set = Watchers[Key]
		if Set then
			for CallbackLocal in table.clone(Set) do
				if Set[CallbackLocal] ~= nil then
					CallbackLocal()
				end
			end
		end
	end

	return table.freeze({
		Get = function(Key: K): V?
			const Value = Answers[Key]
			if Value ~= nil then
				SyncNode(Key, true)
			end
			return Value
		end,
		Set = function(Key: K, Value: V?)
			if Answers[Key] == nil and Value ~= nil then
				Count += 1
			elseif Answers[Key] ~= nil and Value == nil then
				Count -= 1
			end
			Answers[Key] = Value :: any
			SyncNode(Key, Value ~= nil)
			Trim()
			Notify(Key)
		end,
		Clear = function()
			Generation += 1
			table.clear(Answers)
			table.clear(Waiting)
			table.clear(LruNodes)
			Head = nil
			Tail = nil
			Count = 0
			for Key in table.clone(Watchers) do
				Notify(Key)
			end
		end,
		Once = function<R>(Slot: unknown, Finder: () -> R): R?
			const Queue = Waiting[Slot]
			if Queue then
				table.insert(Queue, coroutine.running())
				return coroutine.yield()
			end
			const Leader = coroutine.running()
			local Settled = false
			local Result: any = nil
			const ActiveQueue: { thread } = { Leader }
			const CallGen = Generation
			Waiting[Slot] = ActiveQueue
			SyncNode(Slot :: any, false)
			SpawnWorker(function()
				const Succeeded, Found = pcall(Finder)
				const Stale = CallGen ~= Generation
				const Value = if Succeeded and not Stale then Found else nil
				if not Stale and Waiting[Slot] == ActiveQueue then
					Waiting[Slot] = nil
					SyncNode(Slot :: any, false)
				end
				Result = Value
				Settled = true
				if not Stale then
					Trim()
				end
				for _, Thread in ActiveQueue do
					ResumeThread(Thread, Value)
				end
			end)
			if Settled then
				return Result
			end
			return coroutine.yield()
		end,
		Watch = function(Key: K, CallbackLocal: () -> ()): () -> ()
			local Set = Watchers[Key]
			if Set == nil then
				Set = {}
				Watchers[Key] = Set
			end
			Set[CallbackLocal] = (Set[CallbackLocal] or 0) + 1
			SyncNode(Key, false)
			local Active = true
			const function Stop()
				if not Active then
					return
				end
				Active = false
				const Current = Watchers[Key]
				if Current ~= nil then
					const Remaining = (Current[CallbackLocal] or 1) - 1
					Current[CallbackLocal] = if Remaining > 0 then Remaining else nil
					if next(Current) == nil then
						Watchers[Key] = nil
					end
				end
				SyncNode(Key, false)
				Trim()
			end
			if Interfacer.GetOwner() ~= nil then
				Interfacer.Cleanup(Stop)
			end
			return Stop
		end,
		Keep = function(Key: K): () -> ()
			Kept[Key] = (Kept[Key] or 0) + 1
			SyncNode(Key, false)
			local Active = true
			return function()
				if not Active then
					return
				end
				Active = false
				const Remaining = (Kept[Key] or 1) - 1
				Kept[Key] = if Remaining > 0 then Remaining else nil
				SyncNode(Key, false)
				Trim()
			end
		end,
		Size = function(): number
			return Count
		end,
	})
end

--[[
Creates a new keyed lookup cache. When `capacity` is provided (a positive integer), cached answers beyond `capacity`
are evicted in LRU order while watched, kept, and in-flight keys stay pinned.
]]
LookupCache.New = Build

return table.freeze(LookupCache)
