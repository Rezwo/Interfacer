--!strict
--!optimize 2
--[[
Polymorphic resource teardown (`clean`, `isCleanable`, `register`, `kindOf`) shared by `Graph` cleanup scopes and
`Interfacer.Dispose`. Handles sparse numeric arrays (`{ nil, fn }`) while leaving plain non-numeric record tables untouched.
]]

const Compat = require("./Compat")
const IS_ROBLOX, CompatTypeof = Compat.IsRoblox, Compat.TypeOf

--- @within Interfacer
--- @private
export type CleanableAtom =
	(() -> ())
	| ((oldValue: any) -> ())
	| ((oldValue: any, destroyed: boolean) -> ())
	| thread
	| Instance
	| RBXScriptConnection
	| { read Destroy: (self: any) -> () }
	| { read destroy: (self: any) -> () }
	| { read Disconnect: (self: any) -> () }
	| { read disconnect: (self: any) -> () }

--[[
Value that `Interfacer.Cleanup` or `Interfacer.Dispose` can tear down: a callback, thread, `Instance`, `RBXScriptConnection`,
`:Destroy()`/`:Disconnect()` object, or dense/sparse numeric array of cleanables. Plain non-numeric record tables are
left untouched.
]]
export type Cleanable =
	(() -> ())
	| ((oldValue: any) -> ())
	| ((oldValue: any, destroyed: boolean) -> ())
	| thread
	| Instance
	| RBXScriptConnection
	| { read Destroy: (self: any) -> () }
	| { read destroy: (self: any) -> () }
	| { read Disconnect: (self: any) -> () }
	| { read disconnect: (self: any) -> () }
	| { read [number]: Cleanable }

--- @within Interfacer
--- @private
export type function CheckCleanable(T: type, AllowNil: type): type
	const OkNil = AllowNil:is("singleton") and AllowNil:value() == true
	const Seen: { [type]: boolean } = {}
	const function IsClean(X: type, NilOk: boolean, Depth: number): boolean
		if Seen[X] or Depth > 12 then
			return true
		end
		if X:is("any") or X:is("never") or X:is("function") or X:is("thread") or X:is("negation") then
			return true
		elseif X:is("nil") then
			return NilOk
		elseif X:is("extern") then
			local Cur: type? = X
			while Cur and Cur:is("extern") do
				for Key in Cur:properties() do
					const Count = Key:value()
					if Count == "Destroy" or Count == "Disconnect" then
						return true
					end
				end
				Cur = Cur:readparent()
			end
			return false
		elseif X:is("union") then
			Seen[X] = true
			for _, P in X:components() do
				if not IsClean(P, NilOk, Depth + 1) then
					return false
				end
			end
			return true
		elseif X:is("intersection") then
			Seen[X] = true
			for _, P in X:components() do
				if IsClean(P, NilOk, Depth + 1) then
					return true
				end
			end
			return false
		elseif X:is("table") then
			Seen[X] = true
			for _, Key in { "Destroy", "destroy", "Disconnect", "disconnect" } do
				const M = X:readproperty(types.singleton(Key))
				if M and M:is("function") then
					return true
				end
			end
			for _ in X:properties() do
				return false
			end
			const Index = X:indexer()
			if Index then
				return Index.index:is("number") and IsClean(Index.readresult, true, Depth + 1)
			end
			return true
		end
		return false
	end
	if IsClean(T, OkNil, 0) then
		return types.unknown
	end
	return if OkNil then types.optional(CleanableAtom) else CleanableAtom
end

@native
const function KindOf(ValueLocal: any): string
	const Kind = typeof(ValueLocal)
	return if Kind == "table" and not IS_ROBLOX then CompatTypeof(ValueLocal) else Kind
end

const RawDestroy: (Instance) -> () = if IS_ROBLOX
	then (game :: { Destroy: (Instance) -> () }).Destroy
	else function(I: Instance)
		I:Destroy()
	end
const function IndexKey(Object: any, KeyLocal: any): any
	return Object[KeyLocal]
end

const Registry: { [any]: (obj: any) -> () } = setmetatable({}, { __mode = "k" })
const TEARDOWN_KEYS = { "Destroy", "destroy", "Disconnect", "disconnect" }
const CleanSeen: { [any]: boolean } = {}

const function TeardownOf(Object: any): ((obj: any) -> ())?
	for _, Key in TEARDOWN_KEYS do
		const Callback = Object[Key]
		if type(Callback) == "function" then
			return Callback
		end
	end
	return nil
end
const function FindTeardown(Object: any, IsTable: boolean): (((obj: any) -> ())?, boolean)
	if getmetatable(Object) == nil then
		return if IsTable then TeardownOf(Object) else nil, true
	end
	const Succeeded, Method = pcall(TeardownOf, Object)
	if Succeeded then
		return Method, true
	end
	for _, Key in TEARDOWN_KEYS do
		const RawFn = if IsTable then rawget(Object, Key) else nil
		if type(RawFn) == "function" then
			return RawFn, true
		end
		const OkK, Callback = pcall(IndexKey, Object, Key)
		if OkK and type(Callback) == "function" then
			return Callback, true
		end
	end
	return nil, false
end
-- True when `obj` has index `[1]` or any sparse numeric key (INV-36), while still rejecting pure non-numeric dicts (B008).
const function HasNumericItem(Object: any): (boolean, boolean)
	if rawget(Object, 1) ~= nil then
		return true, true
	end
	local Succeeded, First: any = true, nil
	if getmetatable(Object) ~= nil then
		Succeeded, First = pcall(IndexKey, Object, 1)
		if Succeeded and First ~= nil then
			return true, true
		end
	end
	for Key in next, Object do
		if type(Key) == "number" then
			return true, Succeeded
		end
	end
	return false, Succeeded
end
const function Protect(Callback: (...any) -> ...any, ...: any)
	const Succeeded, Failure = xpcall(Callback, Compat.Traceback, ...)
	if not Succeeded then
		Compat.Warn(`[Interfacer] cleanup error:\n{Failure}`)
	end
end
local Clean: (obj: any) -> ()
const function CleanArray(Object: any)
	if not CleanSeen[Object] then
		CleanSeen[Object] = true
		const Succeeded, Failure = pcall(function()
			for Key, Item in Object do
				if type(Key) == "number" then
					Clean(Item)
				end
			end
		end)
		CleanSeen[Object] = nil
		if not Succeeded then
			error(Failure, 0)
		end
	end
end
const function DisposeTable(Object: any)
	const M = FindTeardown(Object, true)
	if M ~= nil then
		M(Object)
	elseif HasNumericItem(Object) then
		CleanArray(Object)
	end
end
const function DisconnectConn(Connection: RBXScriptConnection)
	if Connection.Connected then
		Connection:Disconnect()
	end
end
function Clean(Object: any)
	const Kind = KindOf(Object)
	if Kind == "function" then
		Protect(Object :: () -> ())
	elseif Kind == "table" then
		const Metatable = getmetatable(Object)
		const Reg = Registry[Object] or (if Metatable ~= nil then Registry[Metatable] else nil)
		if Reg ~= nil then
			Protect(Reg, Object)
		elseif Metatable == nil and TeardownOf(Object) == nil then
			if HasNumericItem(Object) then
				CleanArray(Object)
			end
		else
			Protect(DisposeTable, Object)
		end
	elseif Kind == "Instance" then
		const Succeeded, Failure: any = (xpcall :: (...any) -> (boolean, any))(RawDestroy, Compat.Traceback, Object)
		if
			not Succeeded
			and not (IS_ROBLOX and type(Failure) == "string" and string.find(Failure, "is locked", 1, true) ~= nil)
		then
			Compat.Warn(`[Interfacer] cleanup error:\n{Failure}`)
		end
	elseif Kind == "RBXScriptConnection" then
		Protect(DisconnectConn, Object)
	elseif Kind == "userdata" then
		const Method = FindTeardown(Object, false)
		if Method ~= nil then
			Protect(Method, Object)
		end
	elseif Kind == "thread" and coroutine.status(Object :: thread) == "suspended" then
		Protect(Compat.Task.Cancel, Object :: thread)
	end
end
const function IsCleanable(Object: any): boolean
	const Kind = KindOf(Object)
	if Kind == "table" then
		const Metatable = getmetatable(Object)
		if Registry[Object] ~= nil or (Metatable ~= nil and Registry[Metatable] ~= nil) then
			return true
		end
		const Method, OkM = FindTeardown(Object, true)
		if Method ~= nil then
			return true
		end
		const HasNum, OkI = HasNumericItem(Object)
		return HasNum or (Metatable == nil and OkM and OkI and next(Object) == nil)
	elseif Kind == "userdata" then
		return FindTeardown(Object, false) ~= nil
	end
	return Kind == "function" or Kind == "Instance" or Kind == "RBXScriptConnection" or Kind == "thread"
end

return table.freeze({
	--- @ignore
	_internal = table.freeze({
		KindOf = KindOf,
		Register = function(Object: { [any]: any }, Teardown: ((obj: any) -> ())?)
			Registry[Object] = Teardown
		end,
		IsCleanable = IsCleanable,
		Clean = Clean,
	}),
})
