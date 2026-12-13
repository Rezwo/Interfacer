--!strict
--[[
	Compile-time checks for `Interfacer.Sync`: shared signals, validators, per-player `:of` / `:clear`, `:unreliable`,
	`Interfacer.Sync.ready`, and `Interfacer.Unwrap`. Lint type-checks this file; it is never run.
]]

const Interfacer = require("../../src")

type Node<T> = Interfacer.Node<T>
type Reactive<T> = Interfacer.Reactive<T>

const coins = Interfacer.Sync("Coins", 0)
const name = Interfacer.Sync("Name", "Kohl")
const theme = Interfacer.Sync("Theme", "Dark", function(_player: Player, value: unknown)
	return value == "Dark" or value == "Light"
end)
const dynamic: Interfacer.SyncSignal<unknown> = Interfacer.Sync("Dynamic")
const lookup: Interfacer.SyncSignal<unknown>? = Interfacer.Sync.Get("Dynamic")
const volume: Interfacer.SyncSignal<number> = Interfacer.Sync("Volume", 5, function(_, value): (boolean?, ...number?)
	if type(value) ~= "number" or value ~= value then
		return false
	end
	return true, math.clamp(value, 0, 10)
end, "global")

const n: number = coins()
const s: string = name:Get()
const t: string = theme:Peek()
coins:Set(5)
name:Set("Kohl2")
dynamic("anything")
assert(coins() == 5 and name() == "Kohl2", "synced")

const function forPlayer(player: Player)
	const own: Interfacer.State<number> = coins:Of(player)
	own:Set(10)
	coins:Clear(player)
end

const chained: Interfacer.SyncSignal<number> = coins:Unreliable(true):Validate(function(_, value)
	if type(value) ~= "number" or value ~= value then
		return false
	end
	return true, math.clamp(value, 0, 100)
end, "player")

const asNode: Node<number> = coins
const label: Reactive<string> = name
const unwrapped: Interfacer.Unwrap<Interfacer.SyncSignal<number>> = 1
const doubled = Interfacer.Computed(function()
	return coins() * 2
end)
Interfacer.Sync.Flush()
const ready: boolean = Interfacer.Sync.Ready()
assert(coins:Peek() == 5)
const updatedCoins: Interfacer.SyncSignal<number> = coins:Update(function(cur: number): number
	return cur + 1
end)

const target = Interfacer.Sync("Target", nil :: Player?)
const currentTarget: Player? = target()
target:Set(nil)

return {
	ready,
	n,
	s,
	t,
	forPlayer,
	chained,
	asNode,
	label,
	unwrapped,
	doubled,
	volume,
	updatedCoins,
	lookup,
	target,
	currentTarget,
}
