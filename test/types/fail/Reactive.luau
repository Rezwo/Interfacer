--!strict
--[[
	Compile-fail checks for reactive values. Lint requires a type error on every marked line and on no other line, so a
	`Reactive` or `Node` that quietly widens to `any` fails lint even though a normal analysis would pass.
]]

const Interfacer = require("../../../src")

type Props = { Label: Interfacer.Reactive<string>, Count: Interfacer.Reactive<number>? }
const function Label(_props: Props) end

const name = Interfacer.Signal("Save")
const count = Interfacer.Signal(1)
const function five(): number
	return 5
end
const function toText(id: number): string
	return tostring(id)
end
const function frame(): Frame
	return Interfacer.New("Frame")({})
end

Label({ Label = count }) -- expect-error: a number node is not a string
Label({ Label = "Save", Count = name }) -- expect-error: a string node is not a number
Label({ Label = five }) -- expect-error: the getter returns a number
const _read: number = Interfacer.Read(name) -- expect-error: read keeps the node's type
const _getter: string = Interfacer.Read(five) -- expect-error: read keeps the getter's type
const _node: Interfacer.Node<number> = name -- expect-error: nodes are not interchangeable across types
const _context: number = Interfacer.Context("dark"):Get() -- expect-error: the context holds a string
const _spring: string = Interfacer.Spring(count)() -- expect-error: a spring keeps its target's type
const _async: number? = Interfacer.Async(count, toText).Data() -- expect-error: data is a string
const _shown: Interfacer.Node<TextLabel?> = Interfacer.Show(count, frame) -- expect-error: show keeps the branch type
Interfacer.Cleanup(5) -- expect-error: a number cannot be cleaned up
name:Set(5) -- expect-error: a signal's writes are checked
Interfacer.Computed(five):OnObserved(5) -- expect-error: a hook takes a function
const _picked = Interfacer.Split({ Label = "a", Size = 1 } :: { Label: string, Size: number }, { Label = true }).Size -- expect-error: Size is not in the group
const getCount, setCount = Interfacer.CreateSignal(1)
const _badFastGet: string = getCount() -- expect-error: createSignal getter returns number
setCount("not a number") -- expect-error: createSignal setter checks value type
const _badNodeGet: string = Interfacer.Getter(count)() -- expect-error: Interfacer.Getter preserves node type
Interfacer.Getter(123) -- expect-error: Interfacer.Getter expects a Node<T>
Interfacer.Setter(name)(123) -- expect-error: Interfacer.Setter checks value type
const readOnlyNode = Interfacer.Computed(five)
readOnlyNode:Set(10) -- expect-error: computed Node<T> is read-only (no :set)
readOnlyNode(10) -- expect-error: computed Node<T> is read-only (no call-write)
count("bad") -- expect-error: State<number> call-write checks value type
const _badSelKey: boolean = Interfacer.Selector(count)("wrong") -- expect-error: selector key matches source type
Interfacer.Model("not a node") -- expect-error: model requires a writable node
const function badNumToStr(cur: number): string
	return tostring(cur)
end
count:Update(badNumToStr) -- expect-error: functional update return must match State<T>
const function takesStr(cur: string): string
	return cur
end
const _badOn = Interfacer.On(count, takesStr) -- expect-error: Interfacer.On unwraps dependency type
type TypedSig = { Connect: (self: any, fn: (value: number) -> ()) -> () -> () }
const typedSig: TypedSig = nil :: any
const _badFromSig: Interfacer.Node<string?> = Interfacer.FromSignal(typedSig) -- expect-error: fromSignal preserves signal payload type
const mergedRo = Interfacer.Merge({ Label = "Hi" }, { Count = 1 })
mergedRo.Count = 2 -- expect-error: merged props table is read-only
const _badFb = Interfacer.ForValue(function()
	return { 1 }
end, function(_i, v: number)
	return v
end, "not a fn") -- expect-error: fallback must be a function

const function _badNumToStr(_n: number): string
	return "wrong"
end
const _badSpring = Interfacer.Spring(0)
const _badSpringSet = _badSpring:Set("wrong") -- expect-error: set expects number | Node<number>
const _badSpringUpdate = _badSpring:Update(_badNumToStr) -- expect-error: update fn must return number | Node<number>
const _badCompatPriv = Interfacer.Compat.SetWarnHook -- expect-error: setWarnHook is internal to Compat
const optStr = Interfacer.Signal(nil :: string?)
optStr(123) -- expect-error: State<string?> call-write rejects number
count:Set(nil) -- expect-error: State<number>:set rejects nil
Interfacer.Signal(0)(nil, true) -- expect-error: State<number> call-write rejects nil with force
Interfacer.Spring(0)(nil, true) -- expect-error: Spring<number> call-write rejects nil with force
Interfacer.Tween(0)(nil, true) -- expect-error: Tween<number> call-write rejects nil with force
Interfacer(0):Set(1) -- expect-error: Interfacer(...) returns read-only Node<number>
const _badFluxCall: Interfacer.Node<string> = Interfacer(123) -- expect-error: Interfacer(123) returns Node<number>

const boolSig = Interfacer.Signal(true)
const v3Sig = Interfacer.Signal(Vector3.one)
const _badOpStrAdd = name + 5 -- expect-error: cannot add string node and number
const _badOpStrAddRev = 5 + name -- expect-error: cannot add number and string node
const _badOpBoolCat = boolSig .. "!" -- expect-error: cannot concatenate boolean node and string
const _badOpBoolCatRev = "hi" .. boolSig -- expect-error: cannot concatenate string and boolean node
const _badOpV3Str = v3Sig + "nope" -- expect-error: cannot add Vector3 node and string
const _badOpV3Mod = v3Sig % 2 -- expect-error: cannot modulo Vector3 node
const _badOpUnmBool = -boolSig -- expect-error: cannot negate boolean node
const _badOpUnmStr = -name -- expect-error: cannot negate string node
const _badOpNumStr = count + "bad" -- expect-error: cannot add number node and string
const _badOpBoolCmp = boolSig < true -- expect-error: cannot compare boolean node

Interfacer.Cleanup({ bogus = 123 }) -- expect-error: plain non-cleanable record rejected
Interfacer.Cleanup({ 123 }) -- expect-error: array of numbers is not Cleanable
Interfacer.Dispose({ bogus = 123 }) -- expect-error: dispose rejects non-cleanable record
Interfacer.Dispose(5) -- expect-error: dispose rejects primitive number

const function badMemoReqPrev(prev: number): number
	return prev + 1
end
const function badMemoWrongPrev(_prev: string?): number
	return 1
end
const function badEffectArg(_x: number) end
const function okOne(): number
	return 1
end

const _badMemoReqPrev = Interfacer.Computed(badMemoReqPrev) -- expect-error: prev must be optional
const _badMemoWrongPrev = Interfacer.Computed(badMemoWrongPrev) -- expect-error: prev type must match return type
const _badEffectArg = Interfacer.Effect(badEffectArg) -- expect-error: effect callback cannot require a non-nil argument
const _badEffectRet: Interfacer.Node<number> = Interfacer.Effect(function() end) -- expect-error: effect returns Node<nil>

const _badOnDict = Interfacer.On({ a = count }, okOne) -- expect-error: Interfacer.On rejects dictionary dependencies
const _badSwitchNoOtherwise: Interfacer.Node<Frame> = Interfacer.Switch(name)({ a = frame }) -- expect-error: missing Interfacer.Otherwise keeps return nullable

const _badStorePrim = Interfacer.CreateStore(5) -- expect-error: Interfacer.CreateStore requires a table
const _numStore = Interfacer.CreateStore({ 1, 2 })
Interfacer.Store.Insert(_numStore, "bad") -- expect-error: Store.insert enforces element type

const _badFluxCallNumProp = Interfacer(42, "Name") -- expect-error: Interfacer(number, string) is rejected

const dictSig = Interfacer.Signal({ a = 1 } :: { [string]: number })
const function badDictIdxFn(_k: number, _v: Interfacer.Node<number>): number
	return 1
end
const function badDictValFn(_k: Interfacer.Node<string>, _v: string): number
	return 1
end
const function badKeyOfStr(v: string): string
	return v
end
const function okKeyMap(_i: Interfacer.Node<number>, _v: Interfacer.Node<number>): number
	return 1
end
const _badDictForIndex = Interfacer.ForIndex(dictSig, badDictIdxFn) -- expect-error: dictionary key is string, not number
const _badDictForValue = Interfacer.ForValue(dictSig, badDictValFn) -- expect-error: dictionary value is number, not string
const _badListForKey = Interfacer.ForKey(Interfacer.Signal({ 1, 2 }), badKeyOfStr, okKeyMap) -- expect-error: forKey keyOf item is number, not string

const closedMode = Interfacer.Signal("a" :: "a" | "b")
const function badSwitchPrim(_x: number): Frame
	return frame()
end
const function badSwitchRet(_v: () -> number): Frame
	return frame()
end
const _badSwitchKey = Interfacer.Switch(closedMode)({ c = frame }) -- expect-error: 'c' is not in 'a' | 'b'
const _badSwitchParamPrim = Interfacer.Switch(closedMode)({ a = badSwitchPrim }) -- expect-error: switch branch receives getter () -> key, not number
const _badSwitchParamRet = Interfacer.Switch(closedMode)({ a = badSwitchRet }) -- expect-error: switch branch getter returns 'a', not number

return nil
