--!strict
--!optimize 2
--[[
Async resources that run a fetcher off the reactive graph and expose its progress as nodes (`data`, `error`, `loading`,
and `state`). A race guard keeps only the latest fetch result.

```luau
const profile = Interfacer.Async(userId, function(id)
	return fetchProfile(id)
end)
```
]]

const Compat = require("./Compat")
const Graph = require("./Graph")
const Type = require("./Type")

const Effect, Isolate, Raw, Read, Signal = Graph.Effect, Graph._internal.Isolate, Graph.Raw, Graph.Read, Graph.Signal
const Task = Compat.Task

--[[
Lifecycle state of an [async](https://flux.kohl.gg/guide/concepts/async) node, derived from its `.error`, `.loading`,
and whether a fetch has resolved:
- `"unresolved"`: nothing fetched yet
- `"pending"`: first fetch in flight with no resolved value
- `"refreshing"`: fetch in flight over an existing value
- `"ready"`: last fetch resolved
- `"errored"`: last fetch threw
]]
export type AsyncState = "unresolved" | "pending" | "ready" | "refreshing" | "errored"

--[[
Async resource exposing progress nodes (`data`, `error`, `loading`, `state`) and control methods (`refetch`, `mutate`,
`Destroy`).
]]
export type Async<T> = {
	Data: Graph.Node<T?>,
	Error: Graph.Node<string?>,
	Loading: Graph.Node<boolean>,
	State: Graph.Node<AsyncState>,
	--[[
	Destroys the async node and disposes its internal signals and effect.
	]]
	Destroy: (self: unknown) -> (),
	--[[
	Re-runs the fetcher with the current source value without writing the source node. Forwards an optional `refetching`
	payload to the fetcher (defaults to `true`).
	]]
	Refetch: (self: unknown, refetching: unknown?) -> (),
	--[[
	Writes `value` into `data` immediately, sets `state` to `"ready"`, and invalidates any in-flight fetch.
	]]
	Mutate: (self: unknown, value: T) -> (),
}

type Data = {
	Data: Graph.State<any>,
	Error: Graph.State<string?>,
	Loading: Graph.State<boolean>,
	State: Graph.State<AsyncState>,
	_resolved: boolean,
	_effect: Graph.Node<any>?,
	_src: any,
	_fetcher: any,
	_fetchId: number,
	_effectRan: boolean,
	_preFlushHandled: boolean,
	_preFlushInput: any,
}
const function GatedOff(Source: any, Input: any): boolean
	return Source ~= nil and (Input == nil or Input == false)
end

const function SetStatus(self: Data, Loading: boolean, Failure: string?, StateLocal: AsyncState)
	self.Loading:Set(Loading)
	self.Error:Set(Failure)
	self.State:Set(StateLocal)
end
const function RunFetcher(self: Data, Input: any, CurrentRequestIdentifier: number, Refetching: any)
	const Succeeded, Result = pcall(self._fetcher, Input, Raw(self.Data), Refetching)
	if CurrentRequestIdentifier ~= self._fetchId then
		return
	end
	if Succeeded then
		self._resolved = true
		self.Data:Set(Result)
		SetStatus(self, false, self.Error:Peek(), "ready")
	else
		SetStatus(self, false, tostring(Result), "errored")
	end
end
const function Trigger(self: Data, Input: any, Refetching: any)
	self._fetchId += 1
	SetStatus(self, true, nil, if self._resolved then "refreshing" else "pending")
	Isolate(Task.Spawn, RunFetcher, self, Input, self._fetchId, Refetching)
end

--[[
Reactive async resource handle created by `Interfacer.Async`, exposing `data`, `error`, `loading`, `state`, `refetch`,
`mutate`, and `Destroy`.
]]
const Async = {}
Async.__index = Async

const function New(SourceLocal: any, Fetcher: any, InitialValue: any): Async<any>
	const HasSrc = type(Fetcher) == "function"
	const Source, Fetch, Init =
		if HasSrc then SourceLocal else nil,
		if HasSrc then Fetcher else SourceLocal,
		if HasSrc then InitialValue else Fetcher
	const self: any = setmetatable({
		Data = Signal(Init),
		Error = Signal(nil :: string?),
		Loading = Signal(false),
		State = Signal("unresolved" :: AsyncState),
		_resolved = false,
		_effect = nil,
		_src = Source,
		_fetcher = Fetch,
		_fetchId = 0,
		_effectRan = false,
		_preFlushHandled = false,
		_preFlushInput = nil,
	}, Async)
	self._effect = Effect(function()
		const Input = Read(Source)
		if not self._effectRan then
			self._effectRan = true
			const Pre = self._preFlushInput
			if
				self._preFlushHandled
				and (
					Source == nil
					or Input == Pre
					or (type(Input) == "number" and Input ~= Input and type(Pre) == "number" and Pre ~= Pre)
				)
			then
				return
			end
		end
		if GatedOff(Source, Input) then
			self._fetchId += 1
			SetStatus(self, false, nil, if self._resolved then "ready" else "unresolved")
		else
			Trigger(self, Input, false)
		end
	end)
	if Graph.GetOwner() then
		Graph.Cleanup(self)
	end
	return self
end

--[[
Destroys the async node and disposes its internal signals and effect.
]]
function Async.Destroy(self: Data)
	const EffectNode = self._effect
	if EffectNode == nil then
		return
	end
	self._resolved, self._effect, self._src, self._fetcher, self._fetchId = false, nil, nil, nil, self._fetchId + 1
	self._effectRan, self._preFlushHandled, self._preFlushInput = false, false, nil
	self.State:Destroy()
	self.Data:Destroy()
	self.Error:Destroy()
	self.Loading:Destroy()
	EffectNode:Destroy()
end

--[[
Writes `value` into `data` immediately, sets `state` to `"ready"`, and invalidates any in-flight fetch.
]]
function Async.Mutate(self: Data, Value: any)
	if self._effect == nil then
		return
	elseif not self._effectRan then
		self._preFlushHandled, self._preFlushInput = true, Raw(self._src)
	end
	self._fetchId += 1
	self._resolved = true
	self.Data:Set(Value)
	SetStatus(self, false, nil, "ready")
end

--[[
Re-runs the fetcher with the current source value without writing the source node. Forwards an optional `refetching`
payload to the fetcher (defaults to `true`).
]]
function Async.Refetch(self: Data, Refetching: any?)
	if self._effect == nil then
		return
	end
	const Source = self._src
	const Input = Raw(Source)
	if GatedOff(Source, Input) then
		return
	elseif not self._effectRan then
		self._preFlushHandled, self._preFlushInput = true, Input
	end
	Trigger(self, Input, if Refetching == nil then true else Refetching)
end

--[[
Creates an async resource that runs `fetcher(value, previous, refetching)` off the reactive graph whenever `source`
changes (or once for source-free fetchers). A race guard keeps only the latest fetch result in `data`, `error`,
`loading`, and `state`.

```luau
const profile = Interfacer.Async(userId, function(id)
	return fetchProfile(id)
end)
```
]]
Async.New = New :: (<S, T>(
	source: S,
	fetcher: (value: Type.Truthy<Graph.Unwrap<S>>, previous: T?, refetching: unknown) -> T,
	initialValue: T?
) -> Async<T>) & (<T>(
	fetcher: (value: nil, previous: T?, refetching: unknown) -> T,
	initialValue: Graph.NonFunction<T>?
) -> Async<T>)

return table.freeze(Async)
