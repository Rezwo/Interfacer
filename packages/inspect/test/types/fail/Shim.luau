--!strict
--[[
	Compile-fail checks for the Interfacer shim. A shim whose module type collapses to `any` switches off type checking in
	every module that requires it, yet still passes a normal analysis. Lint requires a type error on each marked line.
]]

const Interfacer = require("../../../../../src/Core")

const _fromPackage: string = Interfacer.Signal(0) -- expect-error: the package shim keeps Interfacer's types
const _badPhase: Interfacer.ClockPhase = "NotAPhase" -- expect-error: ClockPhase keeps its union
const _badReadOnlySet = (Interfacer.Signal(0) :: Interfacer.Node<number>):Set(1) -- expect-error: Node<T> is read-only
const _badRemovedType: Interfacer.Portal = 123 -- expect-error: pruned UI types are not exported

return nil
