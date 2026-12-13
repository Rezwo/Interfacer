--!strict
const Interfacer = require("../../src")

type Node<T> = Interfacer.Node<T>
type Reactive<T> = Interfacer.Reactive<T>

const name = Interfacer.Signal("Save")
const count = Interfacer.Signal(1)
const tone = Interfacer.Signal("tonal" :: "filled" | "tonal")
const tint = Interfacer.Signal(Color3.new(1, 1, 1))

type Option = { Value: string, Label: Reactive<string> }
type Props = {
	Label: Reactive<string>,
	hint: Reactive<string?>?,
	Color: Reactive<Color3 | string>?,
	variant: Reactive<"filled" | "tonal">?,
	Options: Reactive<{ Option }>?,
}
const function Button(_props: Props) end

Button({ Label = name, hint = name, Color = tint, variant = tone })
Button({ Label = "Save", variant = "filled", Options = { { Value = "a", Label = "A" } } })
Button({
	Label = function()
		return `{count()} items`
	end,
	Options = { { Value = "b", Label = name } },
})
Button({ Label = Interfacer.Computed(function()
	return "Computed"
end) })

const anyLabel: Reactive<string> = name
const maybeLabel: Reactive<string>? = nil
const _read: string = Interfacer.Read(anyLabel)
const _raw: string = Interfacer.Raw(anyLabel)
const _maybe: string? = Interfacer.Read(maybeLabel)
const _getter: number = Interfacer.Read(function()
	return count() + 1
end)
const _value: boolean = Interfacer.Read(true)
const _literal: "filled" | "tonal" = Interfacer.Read(tone)

const function doubled<A>(value: A): Node<Interfacer.Unwrap<A>>
	return Interfacer.Computed(function()
		return Interfacer.Read(value)
	end) :: any
end
const _doubled: Node<number> = doubled(count)

const _signal: Interfacer.State<number> = Interfacer.Signal(5)
const _signalAlias: Interfacer.Signal<number> = Interfacer.Signal(6)
const _isTrack: boolean = Interfacer.IsTracking()
const _isReact: boolean = Interfacer.IsReactive(_signalAlias)
const _contentNone: Content = Interfacer.Compat.Content.none
const _collected: Node<{ Instance }> = Interfacer.Collection("Frame", nil)
const _signalAsNode: Node<number> = _signal
const _terse: number = Interfacer(5)()
const _terseAsNode: Node<any> = Interfacer(0)
const _derived: Node<string> = Interfacer.Computed(function()
	return name() .. "!"
end)
const getCount, setCount = Interfacer.CreateSignal(10)
const _fastVal: number = setCount(getCount() + 1)
const fastMemo: () -> number = Interfacer.CreateMemo(function()
	return getCount() * 2
end)
const _memoVal: number = fastMemo()
Interfacer.CreateEffect(function()
	const _ = fastMemo()
end)
const nodeGetter: () -> number = Interfacer.Getter(count)
const nodeSetter: (value: number, force: boolean?) -> number = Interfacer.Setter(count)
const _nodeGetSet: number = nodeSetter(nodeGetter())
const _hereFn: Interfacer.Here = Interfacer.Here()
const _clockSlot: Interfacer.ClockSlot = Interfacer.Clock.Slot()
const _singleSel: Interfacer.Selector<number> = Interfacer.Selector(count)
const _selHit: boolean = _singleSel(1)

const frame = Interfacer.New("Frame")({})
const _shown: Node<Frame?> = Interfacer.Show(count, function()
	return Interfacer.New("Frame")({})
end)
const _either: Node<(Frame | TextLabel)?> = Interfacer.Show(count, function()
	return Interfacer.New("Frame")({})
end, function()
	return Interfacer.New("TextLabel")({})
end)
const _presence: Node<Frame?> = Interfacer.Presence(count, function(_visible: Node<boolean>, done: () -> ())
	done()
	return Interfacer.New("Frame")({})
end)
const _picked: Node<number | string> = Interfacer.Pick(count, 1, name)
const _fallback: Node<string> = Interfacer.Fallback(maybeLabel, "Untitled")
const _mapped: Node<{ string }> = Interfacer.ForValue(function()
	return { "a", "b" }
end, function(_index, value: string)
	return string.upper(value)
end)
const _indexed: Node<{ number }> = Interfacer.ForIndex(Interfacer.Signal({ 1, 2 }), function(_index, item: Node<number>)
	return item() * 2
end)
type KeyedRow = { Id: number, Label: string }
const _keyed: Node<{ string }> = Interfacer.ForKey(Interfacer.Signal({ { Id = 1, Label = "A" } } :: { KeyedRow }), function(row)
	return row.Id
end, function(index: Node<number>, row: Node<KeyedRow>)
	return `{index()}:{row().Label}`
end)
const spring = Interfacer.Spring(count, 4)
const _spring: number = spring()
spring:Impulse(2)
const _springOptOut: Interfacer.Spring<number> = Interfacer.Spring(count, 4, 1, nil, false)
const _springReduced: Interfacer.Spring<number> = Interfacer.Spring(0, nil, nil, nil, true)
const _tween: Node<number> = Interfacer.Tween(function()
	return count() * 10
end)

const theme = Interfacer.Context("dark")
const _theme: string = theme:Get()
const _provided: number = theme:Provide("light", function()
	return 1
end)
const profile = Interfacer.Async(count, function(id: number, previous: string?): string
	return previous or tostring(id)
end)
const _data: string? = profile.Data()
const once = Interfacer.Async(function(): number
	return 1
end)
const _once: number? = once.Data()
const queryAsync = Interfacer.Async(function()
	return { region = "US", page = 1 }
end, function(query)
	return `{query.region}:{query.page}`
end)
const _queryData: string? = queryAsync.Data()
const maybeUser = Interfacer.Signal(nil :: { Name: string }?)
const _shownUser: Node<Frame?> = Interfacer.Show(maybeUser, function(user)
	const _name: string = user().Name
	return Interfacer.New("Frame")({})
end)
const _keyedUser: Node<(TextBox | TextLabel)?> = Interfacer.ShowKeyed(maybeUser, function(user)
	const draft = Interfacer.Signal(user().Name)
	return Interfacer.New("TextBox")({ Text = Interfacer.Model(draft) })
end, function(falsyUser)
	const _rawUser: { Name: string }? = falsyUser()
	return Interfacer.New("TextLabel")({})
end)
const _pad = Interfacer.Padding(function()
	return { x = 8, y = UDim.new(0, 4) }
end)
const selected = Interfacer.Selector(name)
const _isSelected: boolean = selected("Save")

const model = Interfacer.Model(name)
const _modelNode: Node<any>? = Interfacer.ModelNode(model)
const _isModel: boolean = Interfacer.IsModel(model)
type SplitProps = { Label: string, hint: string?, Name: string }
const splitProps: SplitProps = { Label = "Save", Name = "Button" }
const OWN: { "label" | "hint" } = { "label", "hint" }
const own, rest = Interfacer.Split(splitProps, OWN)
const _own: string = own.Label
const _hint: string? = own.hint
const _rest: string = rest.Name
const SCHEMA = { Label = Interfacer.Prop() :: string, hint = Interfacer.Prop() :: string? }
const schemaOwn, schemaRest = Interfacer.Split(splitProps, SCHEMA)
const _schemaLabel: string = schemaOwn.Label
const _schemaHint: string? = schemaOwn.hint
const _schemaRest: string = schemaRest.Name
const inlineOwn = Interfacer.Split({ Label = "Inline", Name = "Btn" }, SCHEMA)
const _inlineLabel: string = inlineOwn.Label
const _inlineHint: string? = inlineOwn.hint
const loose = Interfacer.Split(splitProps, { "label" })
const _loose: string? = loose.Label
const cloned: SplitProps = Interfacer.Split(splitProps)
const _clonedLabel: string = cloned.Label
const g1, g2, gRest = Interfacer.Split(splitProps, { "label" }, { "hint" })
const _g1: string? = g1.Label
const _g2: string? = g2.hint
const _gRest: string? = gRest.Name

const state: Interfacer.State<string> = Interfacer.Signal("idle")
state:Set("busy")
const _asNode: Node<string?> = state
Interfacer.Dispose({ name, frame, function() end })

state:OnObserved(function() end)
const hooked: Node<number> = Interfacer.Computed(function(): number
	return 2
end)
hooked:OnObserved(function() end)
hooked:OnUnobserved(function() end)
assert(hooked:Peek() == 2)

const a, b = Interfacer.WithOwner(nil, function(): (number, string)
	return 1, "two"
end)
const _a: number = a
const _b: string = b

const updatedCount: Interfacer.State<number> = count:Update(function(cur: number): number
	return cur + 1
end)
const updatedSet: number = count(12)
const _updatedSpring: Interfacer.Spring<number> = spring:Update(function(cur: number)
	return cur + 5
end)

const button = Interfacer.New("TextButton")({})
const activatedNode: Node<InputObject?> = Interfacer.FromSignal(button.Activated)
const downNode: Node<number> = Interfacer.FromSignal(button.MouseButton1Down, 0)
type CustomSignal<T> = { Connect: (self: CustomSignal<T>, listener: (payload: T) -> ()) -> () -> () }
const customSignal: CustomSignal<string> = nil :: any
const customMaybe: Node<string?> = Interfacer.FromSignal(customSignal)
const customSeeded: Node<string> = Interfacer.FromSignal(customSignal, "idle")

const retriedSafe: Node<number> = Interfacer.Safe(function()
	return count()
end, function(_err, reset)
	reset()
	return 0
end)
const staticSafe: Node<number> = Interfacer.Safe(function()
	return count()
end, 0)

const prevMemo = Interfacer.Computed(function(prev: number?): number
	return (prev or 0) + count()
end)

const onSingle: Node<number?> = Interfacer.Computed(Interfacer.On(count, function(cur: number, prev: number?, acc: number?)
	return (acc or 0) + cur - (prev or 0)
end))
const onTuple: Node<(number | string)?> =
	Interfacer.Computed(Interfacer.On({ count, name }, function(cur: { number | string }, _prev: { number | string }?)
		return cur[1]
	end))
const _onEffect = Interfacer.Effect(Interfacer.On(count, function(cur: number)
	return cur + 1
end))

const tweenObj: Interfacer.Tween<number> = Interfacer.Tween(count, TweenInfo.new(0.2))
const _setTween: number = tweenObj:Set(10)
const _setSpring: number = spring:Set(10)
const _snappedTween: Interfacer.Tween<number> = tweenObj:Snap():Snap(5)
const _snappedSpring: Interfacer.Spring<number> = spring:Snap():Snap(10)

const _flexNum: UIFlexItem = Interfacer.Flex(1)
const _flexCustom: UIFlexItem = Interfacer.Flex("custom")
const _flexCfg: UIFlexItem = Interfacer.Flex({ Mode = "custom", Grow = 2, shrink = 1, LineAlign = "center" })
const _flexSig: UIFlexItem = Interfacer.Flex(count)
const _scaleDefault: UIScale = Interfacer.Scale()
const _scaleSig: UIScale = Interfacer.Scale(count)

const _mappedFallback: Node<{ string | number }> = Interfacer.ForValue(function()
	return { "a", "b" }
end, function(_index, value)
	return string.upper(value)
end, function()
	return 0
end)
const _indexedFallback: Node<{ number | string }> = Interfacer.ForIndex(
	Interfacer.Signal({ 1, 2 }),
	function(_index, item: Node<number>)
		return item() * 2
	end,
	function()
		return "empty"
	end
)
const _keyedFallback: Node<{ string | boolean }> = Interfacer.ForKey(
	Interfacer.Signal({ { Id = 1, Label = "A" } } :: { KeyedRow }),
	function(row)
		return row.Id
	end,
	function(index: Node<number>, row: Node<KeyedRow>)
		return `{index()}:{row().Label}`
	end,
	function()
		return false
	end
)

const _compat: Interfacer.Datatypes = Interfacer.Compat
const _compatIsRoblox: boolean = Interfacer.Compat.IsRoblox
const _compatType: string = Interfacer.Compat.TypeOf(1)
const _compatColor: Color3 = Interfacer.Compat.Color3.new(1, 0, 0)

const _anySignal: any = Interfacer.Signal(false)
const optStr = Interfacer.Signal(nil :: string?)
const _optRead: string? = optStr()
const _optWrite: string? = optStr("a")
const _optForce: string? = optStr(nil, true)
const optNum = Interfacer.Signal(nil :: number?)
const _optNumRead: number? = optNum()
const _optNumForce: number? = optNum(nil, true)
const _countForce: number = count(5, true)
const _springForce: number = spring(10, true)
const _tweenForce: number = tweenObj(10, true)
const optSpring: Interfacer.Spring<number?> = Interfacer.Spring(0 :: number?)
const _optSpringRead: number? = optSpring()
const _optSpringWrite: number? = optSpring(1)
const _optSpringForce: number? = optSpring(nil, true)
const prevFast: () -> number = Interfacer.CreateMemo(function(prev: number?): number
	return (prev or 0) + 1
end)

const _showNonNil: Node<string | number> = Interfacer.Show(count, function(v)
	return tostring(v())
end, function()
	return 0
end)
const _presVal: Node<string?> = Interfacer.Presence(Interfacer.Signal("hi" :: string?), function(_exiting, _done, val)
	const s: string = val()
	return s
end)
const _forKeyGeneric: Node<{ string }> = Interfacer.ForKey(Interfacer.Signal({ { Id = "a" } }), function(item)
	return item.Id
end, function(_idx, item: Node<{ Id: string }>)
	return item().Id
end)

-- Strict Operators<T>, NoInfer union memo, Node<nil> effect, generic Here, switch + Otherwise, Store, Async, Cleanable
const v3Sig = Interfacer.Signal(Vector3.one)
const cfSig = Interfacer.Signal(CFrame.identity)
const litStrSig = Interfacer.Signal("a" :: "a" | "b")
const _opAddNum: number = count + 1
const _opAddNumRev: number = 1 + count
const _opAddV3: Vector3 = v3Sig + Vector3.one
const _opMulV3: Vector3 = v3Sig * 2
const _opMulV3Rev: Vector3 = 2 * v3Sig
const _opMulCfV3: Vector3 = cfSig * Vector3.one
const _opMulCfCf: CFrame = cfSig * CFrame.identity
const _opCatStr: string = name .. "!"
const _opCatLit: string = litStrSig .. "!"
const _opUnmNum: number = -count
const _opUnmV3: Vector3 = -v3Sig
const _opModNum: number = count % 2
const _opCmpNum: boolean = count < count
const _opCmpStr: boolean = name <= name

const _unionMemo: Node<number | string> = Interfacer.Computed(function(prev: (number | string)?): number | string
	if prev ~= nil then
		return prev
	end
	return if count() > 0 then 1 else "zero"
end)
const _effNode: Node<nil> = Interfacer.Effect(function()
	local _ = count()
end)
const _hereScope = Interfacer.Here()
const _hereNum: number, _hereStr: string = _hereScope(function(): (number, string)
	return 1, "ok"
end)
const _switchExhaustive: Node<Frame | TextLabel> = Interfacer.Switch(litStrSig)({
	a = function(): Frame
		return Interfacer.New("Frame")({})
	end,
	[Interfacer.Otherwise] = function(): TextLabel
		return Interfacer.New("TextLabel")({})
	end,
})
const _otherKey: Interfacer.Otherwise = Interfacer.Otherwise
const _numStore = Interfacer.CreateStore({ 1, 2, 3 })
Interfacer.Store.Insert(_numStore, 4)
const _removedNum: number? = Interfacer.Store.Remove(_numStore, 1)
Interfacer.Store.Move(_numStore, 1, 2)
const _unwrappedStore: { number } = Interfacer.Store.Unwrap(_numStore)
Interfacer.Store.Reconcile(_numStore, { 10, 20 })
Interfacer.Store.Destroy(_numStore)
const _asyncHandle = Interfacer.Async(count, function(n: number): string
	return tostring(n)
end)
_asyncHandle:Refetch("manual")
const _customClean: Interfacer.Cleanable = {
	Destroy = function(_self: unknown) end,
}
Interfacer.Cleanup(_customClean)
Interfacer.Dispose({ _customClean, function() end })

-- Custom signal via Interfacer(...) call shorthand
const _callCustomMaybe: Node<string?> = Interfacer(customSignal)
const _callCustomSeeded: Node<string> = Interfacer(customSignal, "idle")
type CustomNumSig = { Connect: (self: any, fn: (v: number) -> ()) -> () -> () }
const customNumSig: CustomNumSig = nil :: any
const _callCustomNum: Node<number> = Interfacer(customNumSig, 0)

-- Async Truthy narrowing
const optUserId = Interfacer.Signal(nil :: string?)
const _asyncNarrowOpt = Interfacer.Async(optUserId, function(id: string): number
	return #id
end)
const falseOrStr = Interfacer.Signal(false :: false | string)
const _asyncNarrowFalse = Interfacer.Async(falseOrStr, function(s: string): number
	return #s
end)

-- forKey / forIndex / forValue with dictionary tables and nullable lists
const dictSig = Interfacer.Signal({ a = 1, b = 2 } :: { [string]: number })
const _dictForIndex: Node<{ [string]: number }> = Interfacer.ForIndex(dictSig, function(k: string, item: Node<number>)
	return #k + item()
end)
const _dictForValue: Node<{ [string]: string }> = Interfacer.ForValue(dictSig, function(k: Node<string>, v: number)
	return `{k()}:{v}`
end)
const _dictForKey: Node<{ [string]: string }> = Interfacer.ForKey(dictSig, function(v: number)
	return v
end, function(k: Node<string>, item: Node<number>)
	return `{k()}:{item()}`
end)
const nullableListSig = Interfacer.Signal(nil :: { string }?)
const _nullListForIndex: Node<{ number }> = Interfacer.ForIndex(nullableListSig, function(i: number, item: Node<string>)
	return i + #item()
end)
const _nullListForValue: Node<{ string }> = Interfacer.ForValue(nullableListSig, function(_i: Node<number>, v: string)
	return string.upper(v)
end)
const _nullListForKey: Node<{ string }> = Interfacer.ForKey(nullableListSig, function(v: string)
	return v
end, function(i: Node<number>, item: Node<string>)
	return `{i()}:{item()}`
end)

-- switch closed-union exhaustiveness, extern subtype key, and valid branch getter param
const modeSig = Interfacer.Signal("a" :: "a" | "b")
const _switchClosedUnion: Node<Frame | TextLabel> = Interfacer.Switch(modeSig)({
	a = function(v: () -> "a"): Frame
		const _k: string = v()
		return Interfacer.New("Frame")({})
	end,
	b = function(v: () -> "a" | "b"): TextLabel
		const _k: "a" | "b" = v()
		return Interfacer.New("TextLabel")({})
	end,
})
const enumItemSig = Interfacer.Signal(Enum.KeyCode.A :: EnumItem)
const _switchExternSub: Node<number?> = Interfacer.Switch(enumItemSig)({
	[Enum.KeyCode.A] = function(): number
		return 1
	end,
})

return {
	_fastVal,
	_memoVal,
	_nodeGetSet,
	prevFast,
	updatedCount,
	updatedSet,
	_updatedSpring,
	activatedNode,
	downNode,
	customMaybe,
	customSeeded,
	retriedSafe,
	staticSafe,
	prevMemo,
	onSingle,
	onTuple,
	_onEffect,
	_setTween,
	_setSpring,
	_snappedTween,
	_snappedSpring,
	_flexNum,
	_flexCustom,
	_flexCfg,
	_flexSig,
	_scaleDefault,
	_scaleSig,
	_signalAlias,
	_isTrack,
	_isReact,
	_contentNone,
	_collected,
	_mappedFallback,
	_indexedFallback,
	_keyedFallback,
	_compat :: any,
	_compatIsRoblox,
	_compatType,
	_compatColor,
	_showNonNil,
	_presVal,
	_forKeyGeneric,
	_opAddNum,
	_opAddNumRev,
	_opAddV3,
	_opMulV3,
	_opMulV3Rev,
	_opMulCfV3,
	_opMulCfCf,
	_opCatStr,
	_opCatLit,
	_opUnmNum,
	_opUnmV3,
	_opModNum,
	_opCmpNum,
	_opCmpStr,
	_unionMemo,
	_effNode,
	_hereNum,
	_hereStr,
	_switchExhaustive,
	_otherKey,
	_removedNum,
	_unwrappedStore,
	_callCustomMaybe,
	_callCustomSeeded,
	_callCustomNum,
	_asyncNarrowOpt,
	_asyncNarrowFalse,
	_dictForIndex,
	_dictForValue,
	_dictForKey,
	_nullListForIndex,
	_nullListForValue,
	_nullListForKey,
	_switchClosedUnion,
	_switchExternSub,
}
