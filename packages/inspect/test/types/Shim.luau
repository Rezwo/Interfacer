--!strict
--[[
	Compile-time checks: modules requiring the Interfacer shim keep Interfacer's core types. `luau-lsp analyze` type-checks
	this file during lint; it is never run. `fail/Shim.luau` checks the other direction, that a shim never
	becomes `any`.
]]

const Interfacer = require("../../../../src/Core")

const count: Interfacer.State<number> = Interfacer.Signal(0)
const label: Interfacer.Reactive<string> = function()
	return `Count: {count:Get()}`
end
const _node: Interfacer.Node<number> = count
const _signal: Interfacer.Signal<number> = count
const _compat: Interfacer.Datatypes = Interfacer.Compat
const _color: Color3 = Interfacer.Compat.Color3.new()
const _phase: Interfacer.ClockPhase = "Heartbeat"
const _slot: Interfacer.ClockSlot = Interfacer.Clock.Slot()
const _scope: Interfacer.Scope, _out = Interfacer.Scope(function(): number
	Interfacer.Cleanup(function() end)
	return 1
end)
const _model: Interfacer.Model<string> = Interfacer.Model(Interfacer.Signal("hi"))
const _propVal: Interfacer.PropValue<string> = _model
const _other: Interfacer.Otherwise = Interfacer.Otherwise
const _keep = { label :: any, _node, _signal, _compat, _color, _phase, _slot, _scope, _out, _propVal, _other }
const _ = _keep

return nil
