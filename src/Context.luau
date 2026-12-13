--!strict
--!optimize 2
--[[
Dynamic-scoped context propagation (`context`, `bindContext`) shared with `Graph` scopes and reactions.

```luau
const Theme = Interfacer.Context("dark")
Theme:Provide("light", function()
	return App {}
end)
```
]]

const Compat = require("./Compat")

type ContextFrame = { Parent: ContextFrame?, Key: any, Value: any, Tokens: { [any]: any }? }

--[[
Dynamic-scoped context handle created by `Interfacer.Context`. Read it via `:get()` and override it inside a subtree via
`:provide(value, fn)`.
]]
export type Context<T> = {
	read Default: T,
	--[[
	Returns the value from the innermost active `provide` call, or `default` when none is active. Computeds, effects,
	and scopes remember the context values active at creation.
	]]
	Get: (self: unknown) -> T,
	--[[
	Runs `fn` with this context set to `value` for all code and reactive nodes created inside `fn`, then restores the
	previous value.
	]]
	Provide: <R...>(self: unknown, value: T, fn: () -> R...) -> R...,
}

type ContextData<T> = { Default: T }

local CurCtx: ContextFrame? = nil
local OnEnter: ((nextCtx: ContextFrame?) -> any)?, OnExit: ((prevCtx: ContextFrame?, prevState: any) -> ())? = nil, nil

const function FinishContext(PrevCtx: ContextFrame?, PrevState: any, Succeeded: boolean, ...: any): ...any
	CurCtx = PrevCtx
	if OnExit ~= nil then
		OnExit(PrevCtx, PrevState)
	end
	if not Succeeded then
		error((...), 0)
	end
	return ...
end
const function RunInContext(NextCtx: ContextFrame?, Callback: (...any) -> ...any, ...: any): ...any
	const PrevCtx = CurCtx
	CurCtx = NextCtx
	return FinishContext(
		PrevCtx,
		if OnEnter ~= nil then OnEnter(NextCtx) else nil,
		xpcall(Callback, Compat.Traceback, ...)
	)
end

--[[
Dynamic-scoped context handle created by `Interfacer.Context`. Read it via `:get()` and override it inside a subtree via
`:provide(value, fn)`.
]]
const Context = {}
Context.__index = Context

--[[
Returns the value from the innermost active `provide` call, or `default` when none is active. Computeds, effects, and
scopes remember the context values active at creation.
]]
@native
function Context.Get<T>(self: ContextData<T>): T
	local Frame = CurCtx
	while Frame do
		if Frame.Key == self then
			return Frame.Value
		end
		Frame = Frame.Parent
	end
	return self.Default
end
--[[
Runs `fn` with this context set to `value` for all code and reactive nodes created inside `fn`, then restores the
previous value.
]]
function Context.Provide<T, R...>(self: ContextData<T>, Value: T, Callback: () -> R...): R...
	if type(Callback) ~= "function" then
		error("Context:provide() expects a function as its second argument", 2)
	end
	return RunInContext({ Parent = CurCtx, Key = self, Value = Value }, Callback :: any)
end
--[[
Creates a [context](https://flux.kohl.gg/guide/concepts/context) with the given `default` value for passing data down a
component tree without prop drilling.

```luau
const Theme = Interfacer.Context("dark")
Theme:Provide("light", function()
	return App {}
end)
```
]]
const function ContextLocal<T>(Default: T): Context<T>
	return table.freeze(setmetatable({ Default = Default }, Context)) :: any
end
--[[
Captures the active context stack for a deferred callback so every call sees the context values active when
`bindContext` ran (including root defaults when called outside any `provide`).
]]
const function BindContext<A..., R...>(Callback: (A...) -> R...): (A...) -> R...
	if type(Callback) ~= "function" then
		error("Interfacer.BindContext expects a function", 2)
	end
	const ContextValue = CurCtx
	return function(...: A...): R...
		if CurCtx == ContextValue then
			return Callback(...)
		end
		return RunInContext(ContextValue, Callback :: any, ...)
	end
end

table.freeze(Context)

return table.freeze({
	Context = ContextLocal,
	BindContext = BindContext,
	--- @ignore
	_internal = table.freeze({
		Current = @native function(): ContextFrame?
			return CurCtx
		end,
		SetCurrent = @native function(Frame: ContextFrame?)
			CurCtx = Frame
		end,
		SetHooks = function(EnterFn: (ContextFrame?) -> any, ExitFn: (ContextFrame?, any) -> ())
			OnEnter, OnExit = EnterFn, ExitFn
		end,
	}),
})
