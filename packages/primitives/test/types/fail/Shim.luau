--!strict
--[[
	Compile-fail checks for the Interfacer and InterfacerPrimitives shims. Lint requires a type error on each marked line.
]]

const Interfacer = require("../../../../../src/Core")
const InterfacerPrimitives = require("../../../../../src/Primitives")

const _fromPackage: string = Interfacer.Signal(0) -- expect-error: the package shim keeps Interfacer's types
const _fromBarrel: string = InterfacerPrimitives.Pressable -- expect-error: the barrel keeps its types
const _badPhase: Interfacer.ClockPhase = "NotAPhase" -- expect-error: ClockPhase keeps its union
const _badPortal: Interfacer.Portal = 123 -- expect-error: Portal is not any

const _ = { _fromPackage, _fromBarrel, _badPhase, _badPortal }

return nil
