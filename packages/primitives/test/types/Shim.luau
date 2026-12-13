--!strict
--[[
	Compile-time checks: modules requiring the Interfacer shim and `Interfacer.Compat` keep full types.
	`luau-lsp analyze` type-checks this file during lint; it is never run.
]]

const Interfacer = require("../../../../src/Core")

const count: Interfacer.Node<number> = Interfacer.Signal(0)
const label: Interfacer.Reactive<string> = function()
	return `Count: {count:Get()}`
end
const _props: Interfacer.Props<"TextLabel", { tone: "muted"? }> = { Text = label, tone = "muted" }
const _children: Interfacer.Children = { Interfacer.New("Frame")({}) }
const _compat: Interfacer.Datatypes = Interfacer.Compat
const _color: Color3 = Interfacer.Compat.Color3.new()
const _syncScope: Interfacer.SyncWriteScope = "player"
const _model: Interfacer.Model<string> = Interfacer.Model(Interfacer.Signal("hi"))
const _propVal: Interfacer.PropValue<string> = _model
const _other: Interfacer.Otherwise = Interfacer.Otherwise

const _ = { _props, _children, _compat, _color, _syncScope, _propVal, _other }

return nil
