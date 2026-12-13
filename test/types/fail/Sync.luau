--!strict
--[[
	Compile-fail checks for Interfacer.Sync: a synced signal keeps its value type like `Interfacer.Signal`.
]]

const Interfacer = require("../../../src")

const coins = Interfacer.Sync("Coins", 0)
coins:Set("not a number") -- expect-error: a number signal takes numbers
const _name: string = coins() -- expect-error: reads keep the value type
const _player: Interfacer.State<string> = coins:Of((nil :: any) :: Player) -- expect-error: per-player keeps the type
coins:Validate(function(_, _value)
	return true, "not a number" -- expect-error: validator replacement keeps the value type
end)
coins:Validate(function(_, value)
	return true, math.clamp(value, 0, 10) -- expect-error: untrusted validator input is unknown
end)
const _missing = Interfacer.Sync.Typo -- expect-error: __index auto-minting was removed
coins:Validate(function(_, _value)
	return true
end, "invalid") -- expect-error: write scope must be "player" or "global"
const _dynNum: Interfacer.SyncSignal<number> = Interfacer.Sync("Dynamic") -- expect-error: 1-arg Interfacer.Sync returns SyncSignal<unknown>
const _getNum: Interfacer.SyncSignal<number>? = Interfacer.Sync.Get("Dynamic") -- expect-error: Interfacer.Sync.get returns SyncSignal<unknown>?

return {}
