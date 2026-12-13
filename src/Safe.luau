--!strict
--!optimize 2
--[[
Structured reactive error boundaries (`Interfacer.Safe`). Call `reset()` asynchronously or from an event handler, not
synchronously while `fallback` is executing.
]]

type GraphHooks = {
	read Computed: ((any) -> any, any) -> any,
	read Signal: (any) -> any,
	read OnDestroy: (any, (any) -> ()) -> (),
	read RunProtected: (() -> any) -> (boolean, any, any),
	read Recover: (any, (unknown, () -> ()) -> any, unknown, () -> ()) -> any,
	read Warn: (...any) -> (),
}

const function Noop() end
const function Create(Hooks: GraphHooks)
	return function(TryFn: () -> any, Fallback: any, Equals: any): any
		local Retries: any, ResetFn: (() -> ())?, Destroyed, Recovering = nil, nil, false, false
		return Hooks.Computed(function()
			const Succeeded, Result, Owner = Hooks.RunProtected(TryFn)
			if Succeeded then
				return Result
			elseif Owner == nil then
				return nil
			elseif type(Fallback) ~= "function" then
				return Fallback
			end
			if Retries == nil and not Destroyed then
				const RetryNode = Hooks.Signal(0)
				Retries = RetryNode
				ResetFn = function()
					if Destroyed then
						return
					elseif Recovering then
						Hooks.Warn(
							"[Interfacer] Interfacer.Safe: reset() called synchronously inside fallback; call reset() asynchronously or from an event handler"
						)
					else
						RetryNode:Set(RetryNode:Peek() + 1)
					end
				end
				Hooks.OnDestroy(Owner, function()
					Destroyed = true
					RetryNode:Destroy()
				end)
			end
			if Retries ~= nil then
				Retries:Get()
			end
			Recovering = true
			const OkRecover, Recovered = pcall(Hooks.Recover, Owner, Fallback, Result, ResetFn or Noop)
			Recovering = false
			if not OkRecover then
				error(Recovered, 0)
			end
			return Recovered
		end, Equals)
	end
end

return table.freeze({
	--- @ignore
	Create = Create,
})
