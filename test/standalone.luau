--!strict
-- Bare-Luau compatibility smoke suite (runs directly under `luau` without sert mocks).

assert(
	game == nil
		and workspace == nil
		and Instance == nil
		and Enum == nil
		and Color3 == nil
		and Vector3 == nil
		and UDim == nil
		and UDim2 == nil
		and TweenInfo == nil
		and task == nil,
	"standalone smoke suite must run with zero Roblox globals"
)

const Interfacer = require("../src")
assert(type(Interfacer.Compat) == "table" and table.isfrozen(Interfacer.Compat) and Interfacer.Compat.IsRoblox == false)
assert(Interfacer.Compat.TypeOf(123) == "number" and (Interfacer.Compat :: any).SetWarnHook == nil)

const function expectError(fn: () -> (), pattern: string, label: string)
	const ok, err = pcall(fn)
	assert(not ok and string.find(tostring(err), pattern, 1, true) ~= nil, `{label}: got {err}`)
end
const function callWith(fn: any, ...: any): () -> ()
	const args = { ... }
	return function()
		fn(table.unpack(args))
	end
end
const function ret(v: any)
	return function()
		return v
	end
end

-- Clock defaults to manual outside Roblox and supports opting into live mode.
local Clock, trace, waited = Interfacer.Clock, {}, false
assert(Clock.IsManual() == true and type(Clock.Now()) == "number" and type(Clock.Wall()) == "number")
const disconnectHb = Clock.Connect("Heartbeat", function(dt)
	table.insert(trace, `hb:{dt}`)
end)
Clock.Delay(0.1, function()
	table.insert(trace, "delay")
end)
Clock.Defer(function()
	table.insert(trace, "defer")
end)
coroutine.resume(coroutine.create(function()
	Clock.Wait(0.05)
	waited = true
end))
Clock.Drain()
Clock.Step(0.1, 0.05)
assert(trace[1] == "defer" and waited and table.find(trace, "delay") ~= nil and table.find(trace, "hb:0.05") ~= nil)
disconnectHb()
Clock.Reset()

Clock.Manual(false)
local deferRanSync = false
Clock.Defer(function()
	deferRanSync = true
end)
assert(not Clock.IsManual() and deferRanSync and type(Clock.Now()) == "number" and type(Clock.Wall()) == "number")
expectError(callWith(Clock.Connect, "Heartbeat", function() end), "requires Roblox RunService", "live connect")
expectError(callWith(Clock.Delay, 0.01, function() end), "requires a task scheduler", "live delay")
expectError(callWith(Clock.Wait, 0.01), "requires a task scheduler", "live wait")
Clock.Manual(true)

-- Core reactive graph, stores, control flow, and async.
const cleanupScope = Interfacer.Scope(function()
	local count, seen = Interfacer.Signal(1), 0
	const doubled = Interfacer.Computed(function()
		return count() * 2
	end)
	Interfacer.Effect(function()
		seen = doubled()
	end)
	Interfacer.Flush()
	assert(seen == 2)
	count(3)
	count(4)
	Interfacer.Flush()
	assert(seen == 8 and doubled() == 8)

	const ctx = Interfacer.Context("fallback")
	assert(ctx:Get() == "fallback" and ctx:Provide("scoped", function()
		return ctx:Get()
	end) == "scoped")
	assert(Interfacer.Safe(function(): string
		return error("boom")
	end, ret("off"))() == "off")

	const st = Interfacer.CreateStore({ Items = { "a", "b" }, Nested = { n = 10 } })
	const sum = Interfacer.Computed(function()
		return st.Nested.n + #st.Items
	end)
	st.Nested.n = 20
	assert(sum() == 22)

	const flag, arr = Interfacer.Signal(true), Interfacer.Signal({ "x", "y" })
	const shown = Interfacer.Show(flag, ret("on"), ret("off"))
	const picked = Interfacer.Switch(flag :: any)({ [true] = ret("ok") })
	const vals = Interfacer.ForValue(arr, function(_i, v)
		return string.upper(v)
	end)
	const idxs = Interfacer.ForIndex(arr, function(i, v)
		return `{i}={v}`
	end)
	const keys = Interfacer.ForKey(arr, function(v)
		return v
	end, function(i, v)
		return `{v}:{i}`
	end)
	const sel = Interfacer.Selector(Interfacer.Signal("x"))
	Interfacer.Flush()
	assert(
		shown() == "on"
			and picked() == "ok"
			and vals()[2] == "Y"
			and idxs()[2] == "2=y"
			and keys()[1] == "x:1"
			and sel("x")
	)
	flag(false)
	Interfacer.Flush()
	const res = Interfacer.Async(ret("ok"))
	Interfacer.Flush()
	assert(shown() == "off" and picked() == nil and res.Data() == "ok" and res.State() == "ready" and not res.Loading())
end)
cleanupScope:Destroy()

-- Pure-Luau motion, Oklab vectors, and Responsive defaults.
const motionScope = Interfacer.Scope(function()
	const nSpring = Interfacer.Spring(0, 4, 1)
	nSpring(10)
	const vTween = Interfacer.Tween(vector.create(0, 0, 0), { Time = 0.2, EasingStyle = "Linear" })
	vTween(vector.create(10, 20, 30))
	Clock.Step(0.1)
	assert(nSpring() > 0 and vTween().x > 0 and vTween().x < 10)
	Clock.Step(2)
	assert(math.abs(nSpring() - 10) < 1e-2 and math.abs(vTween().y - 20) < 1e-4)
end)
motionScope:Destroy()

const Oklab, lab: any = Interfacer.Color.Oklab, vector.create(0.5, 0.1, -0.05)
const lighter = Oklab.Lighten(lab, 0.2)
assert(lighter.X > 0.69 and Oklab.Saturate(lab, 0.1).Y ~= lab.Y and Oklab.RotateHue(lab, 90).Z ~= lab.Z)
assert(Oklab.Grayscale(lab).Y == 0 and math.abs(Oklab.Mix(lab, lighter, 0.5).X - 0.6) < 1e-5)
assert(Interfacer.Responsive.Viewport:Get().X == 1920 and Interfacer.Responsive.Scale:Get() == 1)
assert(Interfacer.Responsive.Breakpoint:Get() == "desktop" and type(Interfacer.Responsive.Platform:Get()) == "string")

-- Roblox-only boundaries fail fast outside Roblox.
expectError(function()
	Interfacer.New("Frame")({})
end, "requires a Roblox environment", "Interfacer.New")
expectError(function()
	Interfacer.Edit({} :: any)({})
end, "requires a Roblox environment", "Interfacer.Edit")
expectError(function()
	Interfacer.Sync("server", 0)
end, "Interfacer.Sync needs Roblox", "Interfacer.Sync(key)")
expectError(function()
	const _ = Interfacer.Sync.Ready
end, "Interfacer.Sync needs Roblox", "Interfacer.Sync.ready")
for _, name in
	string.split(
		"Padding,Corner,Stroke,AspectRatio,List,Grid,Flex,Scale,Gradient,SizeConstraint,TextSizeConstraint,Shadow",
		","
	)
do
	expectError(callWith((Interfacer :: any)[name]), "requires a Roblox environment", `Interfacer.{name}`)
end
expectError(function()
	Interfacer.Here()
end, "must be called inside a reactive", "Interfacer.Here() outside owner")
local hereRan = 0
local hereFn: ((() -> ...any) -> ...any)? = nil
const hereScope = Interfacer.Scope(function()
	hereFn = Interfacer.Here()
	Interfacer.Cleanup(function()
		hereRan += 1
	end)
end)
assert(hereFn ~= nil)
hereFn(function()
	Interfacer.Cleanup(function()
		hereRan += 10
	end)
end)
hereScope:Destroy()
assert(hereRan == 11, "Interfacer.Here() attaches cleanups to its captured owning scope")

-- Clock.slot():Destroy(), splitOwn, takeChildren, and merge in standalone Luau
local slotFired = 0
const slot = Interfacer.Clock.Slot()
slot.Delay(1, function()
	slotFired += 1
end)
assert(slot.Active(), "Clock.slot() active before Destroy")
slot:Destroy()
assert(not slot.Active(), "Clock.slot():Destroy() cancels scheduled timer")
Interfacer.Clock.Step(2)
assert(slotFired == 0, "destroyed Clock.slot() timer never fires")

const OWN_SCHEMA = Interfacer.Own({ Gap = Interfacer.Prop(8), Label = Interfacer.Prop() :: string? })
const splitOwnOut, splitOwnRest = Interfacer.SplitOwn({ Label = "Hi", extra = 42 } :: any, OWN_SCHEMA)
assert(
	splitOwnOut.Gap == 8 and splitOwnOut.Label == "Hi" and splitOwnRest.extra == 42,
	"Interfacer.SplitOwn works standalone"
)

const childSig = Interfacer.Signal("child")
const actionFn = function() end
const takenKids, takenRest = Interfacer.TakeChildren({ childSig, actionFn, Name = "Card" })
assert(
	#takenKids == 1 and takenKids[1] == childSig and takenRest.Name == "Card" and takenRest[2] == actionFn,
	"Interfacer.TakeChildren filters standalone"
)

const merged = Interfacer.Merge({ a = 1, b = 2 }, { b = 20, c = 3 })
assert(table.isfrozen(merged) and merged.a == 1 and merged.b == 20 and merged.c == 3, "Interfacer.Merge snapshots standalone")
const function expectColorCallerError(fn: () -> (), label: string)
	const ok, err = pcall(fn)
	assert(not ok, `expected error for {label}`)
	const text = tostring(err)
	assert(string.find(text, "Interfacer.Color requires Roblox Color3", 1, true) ~= nil, `{label}: {text}`)
	assert(string.find(text, "Color.luau", 1, true) == nil, `{label} blamed Color.luau instead of caller: {text}`)
end

assert((Interfacer.Compat :: any).Color3 == nil)
const fakeColor: any = vector.create(0.5, 0.5, 0.5)
for _, name in string.split("Luminance,Readable,Contrast", ",") do
	expectColorCallerError(callWith((Interfacer.Color :: any)[name], fakeColor, fakeColor), name)
end
expectColorCallerError(callWith(Interfacer.Color.Lighten, fakeColor, 0.1), "Color.lighten")
for _, name in string.split("FromLinear,ToLinear", ",") do
	expectColorCallerError(callWith((Interfacer.Color.SRGB :: any)[name], fakeColor), `sRGB.{name}`)
	expectColorCallerError(callWith((Oklab :: any)[name], lab), `Oklab.{name}`)
end
expectColorCallerError(callWith(Oklab.FromRGB, fakeColor), "Oklab.FromRGB")
expectColorCallerError(callWith(Oklab.ToRGB, lab), "Oklab.toRGB")
print("standalone ok")
