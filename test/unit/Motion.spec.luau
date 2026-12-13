--!nonstrict
const env = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Motion = if game
	then require((game :: any).ReplicatedStorage.Interfacer.Motion) :: any
	else require("../../src/Motion") :: any

const Interfacer = env.Interfacer
const Compat = env.Compat
const sert = env.sert
const test = sert.test
const rtest = sert.test.roblox
const expect = sert
const expectError = sert.throws
const flush = Interfacer.Flush
const Engine = Motion.Engine
const Easing = Motion.Easing
const near = sert.near
const prop = sert.prop
const advance = Interfacer.Motion.Step

const function damping(g: any): number
	const branch = g:pick({ "critical", "under", "over" })
	return if branch == "critical" then 1 elseif branch == "under" then g:float(0.05, 0.98) else g:float(1.02, 3)
end

const function away(g: any, start: number): number
	const gap = g:float(100, 1000)
	return if g:bool() then start + gap else start - gap
end

const STYLES = string.split("Linear Sine Back Quad Quart Quint Bounce Elastic Exponential Circular Cubic", " ")
const DIRECTIONS = { "In", "Out", "InOut" }

const function info(time: number, style: string?, way: string?, repeats: number?, reverses: boolean?, delay: number?)
	const easing, direction = Compat.Enum.EasingStyle[style or "Quad"], Compat.Enum.EasingDirection[way or "Out"]
	return Compat.TweenInfo.new(time, easing, direction, repeats or 0, reverses or false, delay or 0)
end

const function springs(count: number, start: any, frequency: number, ratio: number): ...any
	const list = {}
	const scope = Interfacer.Scope(function()
		for index = 1, count do
			list[index] = Interfacer.Spring(start, frequency, ratio)
		end
	end)
	return scope, table.unpack(list)
end

const function tweenToGoal(start: any, goal: any)
	const tw = Interfacer.Tween(start, info(0, "Linear"))
	tw:Set(goal)
	flush()
	advance(0)
	return tw:Get()
end

test("motion · nil-goal fallback warns once, hydrates on first animatable value, and animates thereafter", function()
	const goal = Interfacer.Signal(nil :: number?)
	local spr
	const warnings = env.warnings(function()
		spr = Interfacer.Spring(goal, 10, 1)
	end)
	expect.eq(warnings, { "[Interfacer] Animating a nil value; following the goal until an animatable value arrives" })
	goal:Set(5)
	flush()
	expect(spr:Get() == 5, "first animatable value hydrates immediately at 5")
	spr:Set(99)
	advance(0.05)
	expect(spr:Get() > 5 and spr:Get() < 99, "subsequent imperative retarget animates smoothly")
	goal:Set(7)
	flush()
	advance(1)
	sert.near(spr:Get(), 7, 1e-2, "reactive goal still animates and settles after hydration")
	spr:Destroy()
end)

test("motion · setCurrent publishes immediately while preserving target and velocity", function()
	const scope, moving, resting = springs(2, 10, 10, 1)
	moving:SetVelocity(50)
	moving:SetCurrent(3)
	resting:SetCurrent(3)
	expect(moving:Get() == 3, "the observable value changes before another motion frame")
	advance(0.01)
	expect(moving:Get() > resting:Get() and resting:Get() > 3, "the caller's momentum is kept")
	advance(1)
	sert.near(moving:Get(), 10, 1e-2, "the spring settles on its original target, not the set value")
	scope:Destroy()
end)

test("motion · snap jumps to the value at rest", function()
	const scope, spring = springs(1, 10, 10, 1)
	spring:SetVelocity(50)
	advance(0.01)
	spring:Snap(3)
	expect(spring:Get() == 3, "the node reads the snapped value before another motion frame")
	advance(0.1)
	expect(
		spring:Get() == 3,
		`a snapped spring is at rest on the value (no velocity, no old target), got {spring:Get()}`
	)
	spring:Snap(Interfacer(7))
	expect(spring:Get() == 7, "a node argument is read")
	expectError(function()
		spring:Snap("far" :: any)
	end, "Cannot snap a number spring to a string value")
	scope:Destroy()
end)

test("motion · initialVelocity and reactive frequency/damping update while converging", function()
	const goal = Interfacer.Signal(0)
	const freq = Interfacer.Signal(10)
	const damp = Interfacer.Signal(1)
	const spr = Interfacer.Spring(goal, freq, damp, 500)
	flush()
	advance(0.02)
	expect(spr:Get() > 0, "initialVelocity moved the spring off 0")

	goal:Set(250)
	freq:Set(20)
	damp:Set(0.8)
	flush()
	advance(0.5)
	sert.near(spr(), 250, 0.5, "converged with updated frequency and damping")
	spr:Destroy()
end)

test("motion · values of the wrong type error at the call site and change nothing", function()
	const Color3, UDim2 = Compat.Color3, Compat.UDim2
	const scope, motions = Interfacer.Scope(function()
		return { Interfacer.Spring(10, 10, 1), Interfacer.Spring(Color3.new(1, 0, 0), 10, 1), Interfacer.Tween(UDim2.fromScale(0, 0)) }
	end)
	const number, color, tween = motions[1], motions[2], motions[3]
	for _, case in
		{
			{ Interfacer.Spring, true, nil, "Cannot animate a boolean value" },
			{ Interfacer.Tween, "nope", nil, "Cannot animate a string value" },
			{ number.SetCurrent, number, "far", "Cannot set a number spring's current value to a string value" },
			{ number.Impulse, number, "bad", "Cannot impulse" },
			{ number.SetVelocity, number, "bad", "Cannot set velocity" },
			{ color.Set, color, UDim2.fromScale(1, 1), "Cannot retarget a Color3 motion with a UDim2 value" },
			{ color.Snap, color, Compat.Vector3.zero, "Cannot snap a Color3 spring to a Vector3 value" },
			{ tween.Set, tween, Color3.new(0, 0, 1), "Cannot retarget a UDim2 motion with a Color3 value" },
		}
	do
		expectError(function()
			return case[1](case[2], case[3])
		end, case[4])
	end
	expect(number:Get() == 10 and color:Get() == Color3.new(1, 0, 0), "a rejected value leaves the motion alone")
	scope:Destroy()
end)

test("motion · impulse kicks a resting spring and wakes a converged one", function()
	const goal = Interfacer(0)
	const spr = Interfacer.Spring(goal, 10, 1)
	Motion.Motion.Step()
	sert.near(spr:Get(), 0, nil, "starts at rest at 0")
	spr:Impulse(500)
	advance(0.05)
	expect(spr:Get() > 0, `impulse moved the spring off rest, got {spr:Get()}`)
	advance(0.2)
	sert.near(spr:Get(), 0, 0.5, `spring returns to target after impulse, got {spr:Get()}`)

	goal:Set(50)
	flush()
	advance(0.2)
	sert.near(spr:Get(), 50, 0.5, "converged to 50")
	spr:Impulse(-300)
	advance(0.03)
	expect(spr:Get() < 50, `impulse re-woke the converged spring, got {spr:Get()}`)
	spr:Destroy()
end)

test("motion · scope teardown unregisters a spring from the engine", function()
	const sc, ms = springs(1, 0, 1, 1)
	ms(100)
	advance(0.01)
	const moved = ms:Get()
	expect(moved > 0, "the spring is live and being stepped")
	sc:Destroy()
	advance(0.1)
	expect(ms:Get() == nil and Motion.NodeToMotion[ms] == nil, "scope teardown destroys and unregisters the spring")
end)

test("motion · :set() and call-write on a destroyed motion warn and return early", function()
	const spr = Interfacer.Spring(0)
	spr:Destroy()
	const warnings = env.warnings(function()
		spr:Set(100)
		spr(200)
	end)
	expect(#warnings == 2, `warned twice on destroyed motion writes, got {#warnings}`)
	expect(spr:Get() == nil, "destroyed motion node remains stripped after :set() and call-write")
end)

test("motion · waking a sleeping motion inside step callback does not corrupt iteration", function()
	const b = Interfacer.Tween(0, info(0, "Linear"))
	const a = Interfacer.Tween(0, info(0, "Linear"))
	const motionA = Motion.NodeToMotion[a]
	const origUnpack = motionA.Unpack
	motionA.Unpack = function(arr)
		b:Set(50)
		return origUnpack(arr)
	end
	a:Set(10)
	advance(0)
	sert.near(a:Get(), 10, nil, "first tween completed")
	advance(0)
	sert.near(b:Get(), 50, nil, "woken second tween completed on subsequent step")
	a:Destroy()
	b:Destroy()
end)

prop("motion · a spring stepped by a then b lands where one step of a + b does", function(g)
	const frequency, ratio = g:float(0.2, 3), damping(g)
	const start = g:float(-1000, 1000)
	const goal, velocity = away(g, start), g:float(-2000, 2000)
	const a, b = g:float(0, 0.25), g:float(0, 0.25)
	g:note(
		"frequency %g damping %g start %g goal %g velocity %g a %g b %g",
		frequency,
		ratio,
		start,
		goal,
		velocity,
		a,
		b
	)
	const function run(steps: { number }): number
		const scope, spring = springs(1, start, frequency, ratio)
		spring(goal)
		spring:SetVelocity(velocity)
		for _, dt in steps do
			advance(dt)
		end
		const value = spring:Get()
		scope:Destroy()
		return value
	end
	sert.near(run({ a, b }), run({ a + b }), 1e-6, "step(a) + step(b) == step(a + b)")
end, { runs = 200 })

prop("motion · from rest, an underdamped spring crosses the target at its first damped half-period", function(g)
	const frequency = g:float(0.5, 5)
	const ratio = g:float(0.05, 0.95)
	const start = g:float(-1000, 1000)
	const goal = away(g, start)
	const side = if start > goal then 1 else -1
	const scope, spring = springs(1, start, frequency, ratio)
	spring(goal)
	advance(math.pi / (math.tau * frequency * math.sqrt(1 - ratio * ratio)))
	expect((spring:Get() - goal) * side < 0, `did not overshoot: {spring:Get()}`)
	scope:Destroy()
end, { runs = 100 })

prop("motion · a vector spring moves like three independent number springs", function(g)
	const frequency, ratio = g:float(0.2, 5), damping(g)
	local start, goal, velocity = {}, {}, {}
	for i = 1, 3 do
		start[i] = g:float(-1000, 1000)
		goal[i] = if g:bool(0.2) then start[i] else away(g, start[i])
		velocity[i] = g:float(-2000, 2000)
	end
	const function f32(values: { number }): { number }
		const v = vector.create(values[1], values[2], values[3])
		return { v.x, v.y, v.z }
	end
	start, goal, velocity = f32(start), f32(goal), f32(velocity)
	const origin = vector.create(start[1], start[2], start[3])
	local vec, numbers = nil, {}
	const scope = Interfacer.Scope(function()
		for i = 1, 3 do
			numbers[i] = Interfacer.Spring(start[i], frequency, ratio)
		end
		vec = Interfacer.Spring(origin, frequency, ratio)
	end)
	expect(vec:Get() == origin, `a resting vector spring is lossless, got {tostring(vec:Get())}`)

	vec(vector.create(goal[1], goal[2], goal[3]))
	vec:SetVelocity(vector.create(velocity[1], velocity[2], velocity[3]))
	for i = 1, 3 do
		numbers[i](goal[i])
		numbers[i]:SetVelocity(velocity[i])
	end
	advance(g:float(1 / 240, 0.25))
	const v = vec:Get()
	for i, component in { v.x, v.y, v.z } do
		const want = numbers[i]:Get()
		const close = math.abs(component - want) <= 2e-4 + 1e-6 * math.abs(want)
		expect(close, `component {i}: vector {component}, number {want}`)
	end
	scope:Destroy()
end, { runs = 100 })

prop("motion · impulses add: a run of impulses moves a spring like one impulse of their sum", function(g)
	const frequency, ratio = g:float(0.2, 5), damping(g)
	const rest = g:float(-1000, 1000)
	const kicks = g:list(function()
		return g:float(-2000, 2000)
	end, 1, 5)
	local sum = 0
	for _, kick in kicks do
		sum += kick
	end
	const scope, many, one = springs(2, rest, frequency, ratio)
	for _, kick in kicks do
		many:Impulse(kick)
	end
	one:Impulse(sum)
	advance(g:float(1 / 240, 0.25))
	expect(many:Get() == one:Get(), `impulses {table.concat(kicks, ", ")}: {many:Get()} vs {one:Get()}`)
	scope:Destroy()
end, { runs = 150 })

prop("motion · setVelocity replaces every earlier impulse", function(g)
	const frequency, ratio = g:float(0.2, 5), damping(g)
	const start = g:float(-1000, 1000)
	const goal = if g:bool() then start else away(g, start)
	const velocity = g:weighted({ { 1, 0 }, { 2, g:float(-2000, 2000) } })
	const kicks = g:list(function()
		return g:float(-2000, 2000)
	end, 1, 5)
	const scope, kicked, clean = springs(2, start, frequency, ratio)
	kicked(goal)
	clean(goal)
	for _, kick in kicks do
		kicked:Impulse(kick)
	end
	kicked:SetVelocity(velocity)
	clean:SetVelocity(velocity)
	advance(g:float(1 / 240, 0.25))
	expect(kicked:Get() == clean:Get(), `velocity {velocity}: {kicked:Get()} vs {clean:Get()}`)
	scope:Destroy()
end, { runs = 150 })

test("motion · impulse/setVelocity/setCurrent warn on a tween node", function()
	const tw = Interfacer.Tween(0, info(0.2)) :: any
	const warnings = env.warnings(function()
		tw:Impulse(100)
		tw:SetVelocity(100)
		tw:SetCurrent(50)
	end)
	expect(#warnings == 3, `one warning per spring-only method, got {#warnings}`)
	for index, method in { "impulse", "setVelocity", "setCurrent" } do
		expect(string.find(warnings[index], `:{method}() is only valid on a spring`, 1, true) ~= nil, warnings[index])
	end
	sert.near(tw:Get(), 0, nil, "tween value unchanged by velocity controls")
	tw:Destroy()
end)

test("motion · Vector3 spring impulse moves componentwise", function()
	const spr = Interfacer.Spring(Compat.Vector3.zero, 10, 1)
	advance(0.05)
	spr:Impulse(Compat.Vector3.new(0, 200, 0))
	advance(0.05)
	const v = spr:Get()
	expect(v.Y > 0 and math.abs(v.X) < 1e-2, `impulse hit Y only, got {tostring(v)}`)
	spr:Destroy()
end)

test("motion · a linear tween, reversing or repeating, reads its fraction of the way", function()
	for _, case in
		{
			{ "quarter-flight", info(1, "Linear"), 0.25, 25 },
			{ "0.25 s into the reverse leg", info(0.3, "Linear", "Out", 0, true), 0.55, 100 / 6 },
			{ "0.1 s into the second leg", info(0.5, "Linear", "Out", 2), 0.6, 20 },
		}
	do
		const goal = Interfacer.Signal(0)
		const tw = Interfacer.Tween(goal, case[2])
		goal:Set(100)
		flush()
		advance(case[3])
		sert.near(tw:Get(), case[4], 1e-4, `{case[1]}: want {case[4]}, got {tw:Get()}`)
		tw:Destroy()
	end
end)

test("motion · tween DelayTime holds the start until the delay elapses", function()
	const node = Interfacer.Signal(0)
	const tw = Engine.NewTween(1, "number", node)
	Engine.Snap(tw, { 0 })
	Engine.SetupTween(tw, info(0.3, "Linear", "Out", 0, false, 0.4))
	tw.Target[1] = 100

	advance(0.2)
	expect(node:Get() == 0, `no movement during DelayTime, got {node:Get()}`)
	advance(0.35)
	sert.near(node:Get(), 50, 1e-4, `half way after the delay, got {node:Get()}`)
	advance(0.3)
	expect(node:Get() == 100, `tween reached the goal after the delay, got {node:Get()}`)
	Engine.Destroy(tw)
end)

test("motion · a tween honors DelayTime from rest and skips DelayTime on mid-flight retarget", function()
	const goal = Interfacer.Signal(0)
	const infoSig = Interfacer.Signal(info(1, "Linear", "Out", 0, false, 0.5))
	const scope, tw = Interfacer.Scope(function()
		return Interfacer.Tween(goal, infoSig)
	end)
	goal:Set(100)
	flush()
	advance(0.4)
	sert.near(tw:Get(), 0, 1e-4, `still waiting during DelayTime from rest, got {tw:Get()}`)
	advance(0.6)
	sert.near(tw:Get(), 50, 1e-4, `progresses after DelayTime, got {tw:Get()}`)
	infoSig:Set(info(0.2, "Linear", "Out", 0, false, 5))
	goal:Set(200)
	flush()
	advance(0.2)
	sert.near(tw:Get(), 200, 1e-3, "mid-flight retarget skips DelayTime and completes")
	scope:Destroy()
end)

test(
	"motion · unchanged getter target does not reset an in-flight tween, and resting config updates stay asleep",
	function()
		advance(1 / 60)
		const count = Interfacer.Signal(1)
		const freq = Interfacer.Signal(4)
		const damp = Interfacer.Signal(1)
		const infoSig = Interfacer.Signal(info(1, "Linear"))
		const scope, results = Interfacer.Scope(function()
			const tw = Interfacer.Tween(function()
				return if count() > 0 then 300 else 0
			end, infoSig)
			const spr = Interfacer.Spring(10, freq, damp)
			const restingTw = Interfacer.Tween(10, infoSig)
			return { tw, spr, restingTw }
		end)
		const tw, spr, restingTw = results[1], results[2], results[3]
		const twMotion = Motion.NodeToMotion[tw]
		const sprMotion = Motion.NodeToMotion[spr]
		const restingTwMotion = Motion.NodeToMotion[restingTw]

		flush()
		expect(not Engine.IsActive(twMotion), "tween with getter target starts at rest before target changes")
		expect(not Engine.IsActive(sprMotion), "spring with reactive freq/damp starts at rest")
		expect(not Engine.IsActive(restingTwMotion), "tween with reactive TweenInfo starts at rest")

		freq:Set(8)
		damp:Set(0.9)
		infoSig:Set(info(1, "Linear"))
		flush()
		expect(not Engine.IsActive(sprMotion), "updating reactive freq/damp on a resting spring keeps it at rest")
		expect(not Engine.IsActive(restingTwMotion), "updating reactive TweenInfo on a resting tween keeps it at rest")

		count:Set(0)
		flush()
		advance(1)
		sert.near(tw:Get(), 0, 1e-4, "tween reached 0")

		count:Set(1)
		flush()
		advance(0.5)
		sert.near(tw:Get(), 150, 1e-4, "halfway to 300 at t=0.5s")

		count:Set(2)
		flush()
		advance(0.5)
		sert.near(
			tw:Get(),
			300,
			1e-4,
			"completed at t=1.0s without resetting progress when getter returned same target"
		)
		expect(not Engine.IsActive(twMotion), "finished tween is back at rest")
		scope:Destroy()
	end
)

test("motion · Easing resolves styles by name and rejects unknown ones", function()
	for _, style in STYLES do
		for _, direction in DIRECTIONS do
			const curve = Easing.Curve(style, direction)
			near(curve(0), 0, 1e-3, `{style} {direction} starts at 0`)
			sert.near(curve(1), 1, 1e-3, `{style} {direction} ends at 1`)
			expect(Easing.Get(2, style, direction) == curve(1), "get clamps alpha")
		end
	end
	expect(Easing.Get(0.25, "Linear", "In") == 0.25, "Linear is the identity")
	expectError(function()
		return Easing.Curve("Wobbly", "In")
	end, "Unknown EasingStyle Wobbly")
	expectError(function()
		return Easing.Curve("Quad", "Sideways")
	end, "Unknown EasingDirection Sideways")
end)

rtest("motion · Easing matches TweenService:GetValue for every style and direction", function()
	const TweenService = game:GetService("TweenService")
	const failures = {}
	for _, style in Enum.EasingStyle:GetEnumItems() do
		if not pcall(TweenInfo.new, 1, style) then
			continue
		end
		for _, direction in Enum.EasingDirection:GetEnumItems() do
			local worst, at = 0, 0
			for i = 0, 100 do
				const alpha = i / 100
				const err =
					math.abs(Easing.Get(alpha, style, direction) - TweenService:GetValue(alpha, style, direction))
				if not (err <= worst) then
					worst, at = err, alpha
				end
			end
			if not (worst <= 1e-6) then
				const samples = {}
				for _, alpha in { 0, 0.1, 0.25, 0.4, 0.5, 0.6, 0.75, 0.9, 1 } do
					table.insert(
						samples,
						string.format(
							"%g: %.9g/%.9g",
							alpha,
							TweenService:GetValue(alpha, style, direction),
							Easing.Get(alpha, style, direction)
						)
					)
				end
				table.insert(
					failures,
					`{style.Name} {direction.Name}: off by {worst} at {at} (want/got {table.concat(samples, ", ")})`
				)
			end
		end
	end
	expect(#failures == 0, `{#failures} curves differ:\n{table.concat(failures, "\n")}`)
end)

const function fields(...: string): (any, any) -> boolean
	const names = { ... }
	return function(got, want)
		for _, name in names do
			if not (math.abs(got[name] - want[name]) <= 3e-3) then
				return false
			end
		end
		return true
	end
end
const nearColor = fields("R", "G", "B")

const function same(got: any, goal: any): boolean
	return got == goal
end

test("motion · a tween of every Compat datatype lands on its goal", function()
	const Color3, UDim, UDim2, Vector2, Vector3 =
		Compat.Color3, Compat.UDim, Compat.UDim2, Compat.Vector2, Compat.Vector3
	const cases: { { any } } = {
		{ "number", 0, 42, same },
		{ "Vector2", Vector2.new(-3, 7), Vector2.new(12.5, -4.25), same },
		{ "Vector3", Vector3.new(-3, 7, 1), Vector3.new(12.5, -4.25, 9), same },
		{ "UDim", UDim.new(0, 0), UDim.new(0.5, 40), same },
		{ "UDim2", UDim2.new(0, 0, 0, 0), UDim2.new(0.25, 30, 0.75, -10), same },
		{ "Color3", Color3.new(0, 0, 0), Color3.new(0.9, 0.1, 0.5), nearColor },
		{
			"Color3 (primary)",
			Color3.new(0, 0, 1),
			Color3.new(1, 0, 0),
			function(got)
				return got.G >= 0 and got.B >= 0 and nearColor(got, Color3.new(1, 0, 0))
			end,
		},
	}
	for _, case in cases do
		const name, start, goal, matches = case[1], case[2], case[3], case[4]
		const got = tweenToGoal(start, goal)
		expect(Compat.TypeOf(got) == Compat.TypeOf(goal), `{name}: unpacks to a {Compat.TypeOf(got)}`)
		expect(matches(got, goal), `{name}: got {tostring(got)}, want {tostring(goal)}`)
	end
end)

test("motion · a tween of every sequence, range, Rect, and CFrame animatable type lands on its goal", function()
	const nearVal = function(a: number, b: number): boolean
		return math.abs(a - b) <= 3e-3
	end
	const function keypoints(compare: (any, any) -> boolean): (any, any) -> boolean
		return function(got, goal)
			if #got.Keypoints ~= #goal.Keypoints then
				return false
			end
			for i, k in goal.Keypoints do
				if not compare(got.Keypoints[i], k) then
					return false
				end
			end
			return true
		end
	end
	const numberKeypoint, range = fields("Time", "Value", "Envelope"), fields("Min", "Max")
	const function colorKeypoint(g: ColorSequenceKeypoint, k: ColorSequenceKeypoint): boolean
		return nearVal(g.Time, k.Time) and nearColor(g.Value, k.Value)
	end
	const function components(g: CFrame, k: CFrame): boolean
		const got, goal = { g:GetComponents() }, { k:GetComponents() }
		for i = 1, 12 do
			if not nearVal(got[i], goal[i]) then
				return false
			end
		end
		return true
	end

	const cases: { { any } } = {
		{ "Rect", Rect.new(0, 0, 1, 1), Rect.new(4, 8, 16, 32), same },
		{ "NumberRange", NumberRange.new(0, 1), NumberRange.new(3.5, 9.25), range },
		{ "NumberRange (Min == Max)", NumberRange.new(2, 2), NumberRange.new(5, 5), range },
		{
			"NumberSequenceKeypoint",
			NumberSequenceKeypoint.new(0, 0, 0),
			NumberSequenceKeypoint.new(0.4, 0.8, 0.1),
			numberKeypoint,
		},
		{
			"NumberSequence",
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0, 0),
				NumberSequenceKeypoint.new(0.5, 0.5, 0),
				NumberSequenceKeypoint.new(1, 1, 0),
			}),
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.25, 0.05),
				NumberSequenceKeypoint.new(0.4, 0.9, 0.1),
				NumberSequenceKeypoint.new(1, 0.1, 0.2),
			}),
			keypoints(numberKeypoint),
		},
		{
			"ColorSequenceKeypoint",
			ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)),
			ColorSequenceKeypoint.new(0.6, Color3.new(0.2, 0.4, 0.8)),
			colorKeypoint,
		},
		{
			"ColorSequence",
			ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(1, 0, 0)),
				ColorSequenceKeypoint.new(0.5, Color3.new(0, 1, 0)),
				ColorSequenceKeypoint.new(1, Color3.new(0, 0, 1)),
			}),
			ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(0.2, 0.4, 0.8)),
				ColorSequenceKeypoint.new(0.25, Color3.new(0.9, 0.1, 0.5)),
				ColorSequenceKeypoint.new(1, Color3.new(0.05, 0.95, 0.35)),
			}),
			keypoints(colorKeypoint),
		},
		{ "CFrame (translation)", CFrame.new(1, 2, 3), CFrame.new(5, -2, 8), components },
		{ "CFrame", CFrame.new(0, 0, 0), CFrame.new(5, -2, 8) * CFrame.Angles(0, math.rad(90), 0), components },
	}
	for _, case in cases do
		const name, start, goal, matches = case[1], case[2], case[3], case[4]
		const got = tweenToGoal(start, goal)
		expect(matches(got, goal), `{name}: got {tostring(got)}, want {tostring(goal)}`)
	end
end)

-- Color ---------------------------------------------------------------------------------------------------------------

const Color = Interfacer.Color
const Oklab = Color.Oklab
const Color3 = Compat.Color3
const Vector3 = Compat.Vector3

const function chroma(lab): number
	return math.sqrt(lab.Y ^ 2 + lab.Z ^ 2)
end

const function hueDeg(lab): number
	return math.deg(math.atan2(lab.Z, lab.Y)) % 360
end

const function color(g: any)
	const kind = g:weighted({ { 6, "random" }, { 1, "grey" }, { 1, "corner" } })
	local c
	if kind == "grey" then
		const v = g:float(0, 1)
		c = Color3.new(v, v, v)
	elseif kind == "corner" then
		c = Color3.new(g:int(0, 1), g:int(0, 1), g:int(0, 1))
	else
		c = Color3.new(g:float(0, 1), g:float(0, 1), g:float(0, 1))
	end
	g:note("%s colour %s", kind, tostring(c))
	return c
end

const function inGamut(lab, margin: number): boolean
	const linear = Oklab.ToLinear(lab, false)
	for _, channel in { linear.R, linear.G, linear.B } do
		if channel < margin or channel > 1 - margin then
			return false
		end
	end
	return true
end

prop("color · sRGB, linear and Oklab conversions round-trip", function(g)
	const c = color(g)
	near(Color.SRGB.ToLinear(Color.SRGB.FromLinear(c)), c, 1e-5, "sRGB toLinear∘fromLinear")
	near(Color.SRGB.FromLinear(Color.SRGB.ToLinear(c)), c, 1e-5, "sRGB fromLinear∘toLinear")
	near(Oklab.ToLinear(Oklab.FromLinear(c), false), c, 1e-5, "Oklab toLinear∘fromLinear")
	const lab = Oklab.FromRGB(c)
	near(Oklab.ToRGB(lab, false), c, 1e-5, "Oklab toRGB∘fromRGB")
	if c.R == c.G and c.G == c.B then
		near(chroma(lab), 0, 1e-5, "a grey sits on the achromatic axis")
	end
end, { runs = 300 })

test("color · sRGB and Oklab anchor values", function()
	const black, white = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
	near(Color.SRGB.FromLinear(black), black, 1e-7, "fromLinear black")
	near(Color.SRGB.FromLinear(white), white, 1e-7, "fromLinear white")
	near(Color.SRGB.ToLinear(black), black, 1e-7, "toLinear black")
	near(Color.SRGB.ToLinear(white), white, 1e-7, "toLinear white")
	near(Color.SRGB.FromLinear(Color3.new(0.5, 0.5, 0.5)).R, 0.7353569830, 1e-6, "sRGB encode of 0.5")
	const labWhite, labBlack = Oklab.FromLinear(white), Oklab.FromLinear(black)
	near(labWhite, Vector3.new(1, 0, 0), 1e-4, "white is L=1")
	near(labBlack, Vector3.new(0, 0, 0), 1e-6, "black is 0")
end)

prop("color · lighten shifts L alone, clamps to [0, 1], and lighten(-a) undoes lighten(a)", function(g)
	const c = color(g)
	const amount = g:float(-1.5, 1.5)
	g:note("amount %g", amount)
	const lab = Oklab.FromRGB(c)
	const lit = Oklab.Lighten(lab, amount)
	near(lit.X, math.clamp(lab.X + amount, 0, 1), 1e-6, "lighten adds to L, clamped to [0, 1]")
	near(lit.Y, lab.Y, 1e-9, "lighten keeps a")
	near(lit.Z, lab.Z, 1e-9, "lighten keeps b")

	const small = g:float(-0.2, 0.2)
	g:note("small %g", small)
	const shifted = Oklab.Lighten(lab, small)
	if lab.X + small > 0 and lab.X + small < 1 and inGamut(shifted, 1e-3) then
		near(Color.Lighten(Color.Lighten(c, small), -small), c, 1e-5, "lighten(-a) after lighten(a)")
	end
end, { runs = 300 })

prop("color · saturate moves chroma along the hue, stopping at grey", function(g)
	const c = color(g)
	const amount = g:float(-0.5, 0.5)
	g:note("amount %g", amount)
	const lab = Oklab.FromRGB(c)
	const sat = Oklab.Saturate(lab, amount)
	near(sat.X, lab.X, 1e-9, "saturate keeps L")
	const before = chroma(lab)
	if before < 1e-6 then
		near(sat.Y, lab.Y, 0, "a grey passes through (a)")
		near(sat.Z, lab.Z, 0, "a grey passes through (b)")
		return
	end
	near(chroma(sat), math.max(before + amount, 0), 1e-6, "saturate adds to chroma, bottoming out at grey")
	near(sat.Y * lab.Z, sat.Z * lab.Y, 1e-7, "saturate keeps the hue direction")
	expect(sat.Y * lab.Y >= 0 and sat.Z * lab.Z >= 0, "saturate never flips the hue")
end, { runs = 300 })

test("color · rotateHue rotates around the wheel", function()
	const lab = Oklab.FromRGB(Color3.new(0.8, 0.2, 0.2))
	const full = Oklab.RotateHue(lab, 360)
	near(full.Y, lab.Y, 1e-5, "rotateHue 360° ≈ identity (a)")
	near(full.Z, lab.Z, 1e-5, "rotateHue 360° ≈ identity (b)")
	const rot = Oklab.RotateHue(lab, 90)
	sert.near(rot.X, lab.X, 1e-9, "rotateHue preserves L")
	sert.near(chroma(rot), chroma(lab), 1e-6, "rotateHue preserves chroma")
	const dh = (hueDeg(rot) - hueDeg(lab)) % 360
	sert.near(dh, 90, 1e-3, `hue advances 90°, got {dh}`)
	const c = Color3.new(0.6, 0.3, 0.4)
	near(Color.RotateHue(c, 45), Oklab.ToRGB(Oklab.RotateHue(Oklab.FromRGB(c), 45)), 1e-6, "rotateHue")
end)

prop("color · grayscale drops chroma and keeps L", function(g)
	const c = color(g)
	const lab = Oklab.FromRGB(c)
	const grey = Oklab.Grayscale(lab)
	near(grey.X, lab.X, 0, "grayscale keeps L")
	near(grey.Y, 0, 0, "grayscale zeroes a")
	near(grey.Z, 0, 0, "grayscale zeroes b")
	const out = Color.Grayscale(c)
	near(out.R, out.G, 1e-5, "grayscale is neutral (R = G)")
	near(out.G, out.B, 1e-5, "grayscale is neutral (G = B)")
	const back = Oklab.FromRGB(out)
	near(back.X, lab.X, 1e-5, "grayscale's Color3 keeps L")
	near(chroma(back), 0, 1e-5, "grayscale's Color3 has no chroma")
end, { runs = 300 })

prop("color · mix lands on its endpoints and follows the Oklab lerp between", function(g)
	const a, b = color(g), color(g)
	const t = g:float(0, 1)
	g:note("t %g", t)
	near(Color.Mix(a, b, 0), a, 1e-5, "mix t=0 is a")
	near(Color.Mix(a, b, 1), b, 1e-5, "mix t=1 is b")
	const la, lb = Oklab.FromRGB(a), Oklab.FromRGB(b)
	near(Color.Mix(a, b, t), Oklab.ToRGB(Oklab.Mix(la, lb, t)), 1e-6, "mix is the Oklab lerp")
	near(Color.Mix(a, b, t), Color.Mix(b, a, 1 - t), 1e-5, "mix(a, b, t) is mix(b, a, 1 - t)")
end, { runs = 300, regressions = { 2666385905 } })

test("color · luminance and contrast follow WCAG", function()
	sert.near(Color.Luminance(Color3.new(1, 1, 1)), 1, 1e-6, "white luminance is 1")
	sert.near(Color.Luminance(Color3.new(0, 0, 0)), 0, 1e-6, "black luminance is 0")
	sert.near(Color.Contrast(Color3.new(1, 1, 1), Color3.new(0, 0, 0)), 21, 1e-4, "white/black contrast is 21")
end)

prop("color · contrast is symmetric and between 1 and 21; readable picks the higher", function(g)
	const a, b = color(g), color(g)
	const ab, ba = Color.Contrast(a, b), Color.Contrast(b, a)
	near(ab, ba, 0, "contrast is symmetric")
	expect(ab >= 1 and ab <= 21 + 1e-4, `contrast is in [1, 21], got {ab}`)
	near(Color.Contrast(a, a), 1, 0, "contrast with itself is 1")
	const luminance = Color.Luminance(a)
	expect(luminance >= 0 and luminance <= 1, `luminance is in [0, 1], got {luminance}`)
	const pick = Color.Readable(a, b, Color3.new(1, 1, 1))
	expect(Color.Contrast(a, pick) >= Color.Contrast(a, if pick == b then Color3.new(1, 1, 1) else b), "readable")
end, { runs = 300 })

test("color · readable picks the more legible text colour", function()
	const white = Color3.new(1, 1, 1)
	const black = Color3.new(0, 0, 0)
	expect(Color.Readable(white) == black, "black text on white")
	expect(Color.Readable(black) == white, "white text on black")
	const navy = Color3.new(0.05, 0.05, 0.3)
	expect(Color.Readable(Color3.new(0.95, 0.95, 0.8), navy, white) == navy, "picks the higher-contrast candidate")
end)

prop("color · gamut clip lands in range, keeps hue, and leaves in-gamut colours alone", function(g)
	const lab = Vector3.new(g:float(0, 1), g:float(-0.4, 0.4), g:float(-0.4, 0.4))
	g:note("lab %s", tostring(lab))
	const clipped = Oklab.ToRGB(lab, true)
	for _, channel in { clipped.R, clipped.G, clipped.B } do
		expect(channel >= -1e-6 and channel <= 1 + 1e-6, `clipped channel in range, got {clipped}`)
	end
	const back = Oklab.FromRGB(clipped)
	expect(chroma(back) <= chroma(lab) + 1e-5, "the clip only removes chroma")
	if chroma(back) > 0.02 then
		local dh = math.abs(hueDeg(lab) - hueDeg(back))
		dh = math.min(dh, 360 - dh)
		expect(dh < 0.1, `gamut clip keeps hue within 0.1°, got {dh}`)
	end
	if inGamut(lab, 1e-6) then
		near(clipped, Oklab.ToRGB(lab, false), 0, "an in-gamut colour is left alone")
	end
	const pushed = Color.Saturate(color(g), g:float(0, 0.5))
	for _, channel in { pushed.R, pushed.G, pushed.B } do
		expect(channel >= -1e-6 and channel <= 1 + 1e-6, `saturated channel in range, got {pushed}`)
	end
end, { runs = 300 })

sert.laws.codec("color · Oklab <-> sRGB Color3 codec laws", {
	gen = function(g)
		return Color3.fromRGB(g:int(0, 255), g:int(0, 255), g:int(0, 255))
	end,
	encode = function(c)
		return Oklab.FromRGB(c)
	end,
	decode = function(lab)
		const rgb = Oklab.ToRGB(lab, false)
		return Color3.fromRGB(
			math.clamp(math.round(rgb.R * 255), 0, 255),
			math.clamp(math.round(rgb.G * 255), 0, 255),
			math.clamp(math.round(rgb.B * 255), 0, 255)
		)
	end,
	eq = function(a, b)
		return math.abs(a.R - b.R) <= 1e-5 and math.abs(a.G - b.G) <= 1e-5 and math.abs(a.B - b.B) <= 1e-5
	end,
})

sert.laws.codec("color · Oklch <-> Oklab cylindrical codec laws", {
	gen = function(g)
		return Vector3.new(g:float(0.05, 0.95), g:float(0.01, 0.35), g:float(0, 359.99))
	end,
	encode = function(lch)
		const rad = math.rad(lch.Z)
		const scale = 1e6
		return Vector3.new(
			math.round(lch.X * scale) / scale,
			math.round(lch.Y * math.cos(rad) * scale) / scale,
			math.round(lch.Y * math.sin(rad) * scale) / scale
		)
	end,
	decode = function(lab)
		return Vector3.new(lab.X, chroma(lab), hueDeg(lab))
	end,
	eq = function(a, b)
		local dh = math.abs(a.Z - b.Z)
		dh = math.min(dh, 360 - dh)
		return math.abs(a.X - b.X) <= 1e-4 and math.abs(a.Y - b.Y) <= 1e-4 and dh <= 1e-2
	end,
})

sert.laws.order("color · luminance forms a strict weak order on Color3", {
	gen = color,
	lt = function(a, b)
		return Color.Luminance(a) < Color.Luminance(b)
	end,
	eq = function(a, b)
		return Color.Luminance(a) == Color.Luminance(b)
	end,
})

sert.laws.codec("color · Color3 <-> Hex string codec laws", {
	gen = function(g)
		return Color3.fromRGB(g:int(0, 255), g:int(0, 255), g:int(0, 255))
	end,
	encode = function(c)
		return c:ToHex()
	end,
	decode = function(hex)
		return Color3.fromHex(hex)
	end,
	eq = function(a, b)
		return math.abs(a.R - b.R) <= 1e-5 and math.abs(a.G - b.G) <= 1e-5 and math.abs(a.B - b.B) <= 1e-5
	end,
})

sert.laws.codec("color · sRGB <-> Linear RGB quantized codec laws", {
	gen = function(g)
		return Color3.fromRGB(g:int(0, 255), g:int(0, 255), g:int(0, 255))
	end,
	encode = function(c)
		const lin = Color.SRGB.ToLinear(c)
		const scale = 1e6
		return Color3.new(
			math.round(lin.R * scale) / scale,
			math.round(lin.G * scale) / scale,
			math.round(lin.B * scale) / scale
		)
	end,
	decode = function(lin)
		const srgb = Color.SRGB.FromLinear(lin)
		return Color3.fromRGB(
			math.clamp(math.round(srgb.R * 255), 0, 255),
			math.clamp(math.round(srgb.G * 255), 0, 255),
			math.clamp(math.round(srgb.B * 255), 0, 255)
		)
	end,
	eq = function(a, b)
		return math.abs(a.R - b.R) <= 1e-5 and math.abs(a.G - b.G) <= 1e-5 and math.abs(a.B - b.B) <= 1e-5
	end,
})

sert.laws.algebra("color · Oklab.mix midpoint (t = 0.5) commutativity and idempotence laws", {
	gen = function(g)
		return Vector3.new(g:float(0, 1), g:float(-0.3, 0.3), g:float(-0.3, 0.3))
	end,
	op = function(a, b)
		return Oklab.Mix(a, b, 0.5)
	end,
	associative = false,
	commutative = true,
	idempotent = true,
	eq = function(a, b)
		return math.abs(a.X - b.X) <= 1e-6 and math.abs(a.Y - b.Y) <= 1e-6 and math.abs(a.Z - b.Z) <= 1e-6
	end,
})

const anchorLab = Oklab.FromRGB(Color3.new(0.85, 0.25, 0.35))
sert.laws.algebra("color · Oklab.rotateHue group action associativity, commutativity, identity and inverse laws", {
	gen = function(g)
		return g:float(-360, 360)
	end,
	op = function(a, b)
		return a + b
	end,
	identity = 0,
	inverse = function(a)
		return -a
	end,
	associative = true,
	commutative = true,
	idempotent = false,
	eq = function(a, b)
		const ra = Oklab.RotateHue(anchorLab, a)
		const rb = Oklab.RotateHue(anchorLab, b)
		return math.abs(ra.X - rb.X) <= 1e-6 and math.abs(ra.Y - rb.Y) <= 1e-6 and math.abs(ra.Z - rb.Z) <= 1e-6
	end,
})

sert.laws.differential("color · Color.mix and Color.contrast match analytical Oklab & WCAG 2.1 oracle", {
	gen = sert.gen.record({
		a = color,
		b = color,
		t = sert.gen.float(0, 1),
	}),
	oracle = function(input)
		const labA = Oklab.FromRGB(input.a)
		const labB = Oklab.FromRGB(input.b)
		const mixedLab = labA + (labB - labA) * input.t
		const mixedRgb = Oklab.ToRGB(mixedLab, true)

		const function srgbChannelToLinear(c: number): number
			return if c <= 0.04045 then c / 12.92 else ((c + 0.055) / 1.055) ^ 2.4
		end
		const function relLum(c: Color3): number
			return 0.2126 * srgbChannelToLinear(c.R)
				+ 0.7152 * srgbChannelToLinear(c.G)
				+ 0.0722 * srgbChannelToLinear(c.B)
		end
		const l1, l2 = relLum(input.a), relLum(input.b)
		const hi, lo = math.max(l1, l2), math.min(l1, l2)
		const ratio = (hi + 0.05) / (lo + 0.05)
		return { Mix = mixedRgb, Contrast = ratio }
	end,
	sut = function(input)
		return {
			Mix = Color.Mix(input.a, input.b, input.t),
			Contrast = Color.Contrast(input.a, input.b),
		}
	end,
	eq = function(a, b)
		const mixClose = math.abs(a.Mix.R - b.Mix.R) <= 1e-5
			and math.abs(a.Mix.G - b.Mix.G) <= 1e-5
			and math.abs(a.Mix.B - b.Mix.B) <= 1e-5
		const contrastClose = math.abs(a.Contrast - b.Contrast) <= 1e-5
		return mixClose and contrastClose
	end,
}, { runs = 100 })

const finiteBoundary01 = sert.gen.filter(sert.gen.boundaryFloat(0, 1), function(x)
	return x == x and math.abs(x) < math.huge
end)
const finiteBoundarySigned = sert.gen.filter(sert.gen.boundaryFloat(-2, 2), function(x)
	return x == x and math.abs(x) < math.huge
end)
const finiteBoundaryDeg = sert.gen.filter(sert.gen.boundaryFloat(-720, 720), function(x)
	return x == x and math.abs(x) < math.huge
end)

prop(
	"color · boundaryFloat fuzzing across Oklab, sRGB, mix, contrast, lighten, saturate, rotateHue, grayscale upholds gamut and algebraic laws",
	function(g)
		const r1, g1, b1 = finiteBoundary01(g), finiteBoundary01(g), finiteBoundary01(g)
		const r2, g2, b2 = finiteBoundary01(g), finiteBoundary01(g), finiteBoundary01(g)
		const t = finiteBoundary01(g)
		const delta = finiteBoundarySigned(g)
		const deg = finiteBoundaryDeg(g)

		const c1 = Color3.new(math.clamp(r1, 0, 1), math.clamp(g1, 0, 1), math.clamp(b1, 0, 1))
		const c2 = Color3.new(math.clamp(r2, 0, 1), math.clamp(g2, 0, 1), math.clamp(b2, 0, 1))
		const tClamped = math.clamp(t, 0, 1)

		const function checkColor3(c: Color3, label: string)
			expect(c.R == c.R and c.G == c.G and c.B == c.B, `{label} has no NaN components`)
			expect(
				c.R >= -1e-6
					and c.R <= 1 + 1e-6
					and c.G >= -1e-6
					and c.G <= 1 + 1e-6
					and c.B >= -1e-6
					and c.B <= 1 + 1e-6,
				`{label} clamped in [0, 1]: {tostring(c)}`
			)
		end

		const function checkVec3(v: Vector3, label: string)
			expect(
				v.X == v.X
					and v.Y == v.Y
					and v.Z == v.Z
					and math.abs(v.X) < math.huge
					and math.abs(v.Y) < math.huge
					and math.abs(v.Z) < math.huge,
				`{label} is finite Vector3`
			)
		end

		const lab1 = Oklab.FromRGB(c1)
		checkVec3(lab1, "Oklab.FromRGB")
		checkColor3(Oklab.ToRGB(lab1, true), "Oklab.toRGB(gamutClip=true)")
		checkColor3(Color.SRGB.ToLinear(c1), "sRGB.toLinear")
		checkColor3(Color.SRGB.FromLinear(c1), "sRGB.fromLinear")
		checkColor3(Color.Mix(c1, c2, tClamped), "Color.mix")
		checkColor3(Color.Lighten(c1, delta), "Color.lighten")
		checkColor3(Color.Saturate(c1, delta), "Color.saturate")
		checkColor3(Color.RotateHue(c1, deg), "Color.rotateHue")
		checkColor3(Color.Grayscale(c1), "Color.grayscale")

		-- Algebraic mix invariants
		near(Color.Mix(c1, c1, tClamped), c1, 1e-4, "mix(c, c, t) == c")
		near(Color.Mix(c1, c2, 0), c1, 1e-4, "mix(a, b, 0) == a")
		near(Color.Mix(c1, c2, 1), c2, 1e-4, "mix(a, b, 1) == b")
		near(Color.Mix(c1, c2, tClamped), Color.Mix(c2, c1, 1 - tClamped), 1e-4, "mix(a, b, t) == mix(b, a, 1 - t)")

		-- Contrast & luminance invariants
		const lum = Color.Luminance(c1)
		expect(lum == lum and lum >= -1e-6 and lum <= 1 + 1e-6, `luminance in [0, 1]: {lum}`)
		const cr = Color.Contrast(c1, c2)
		const crRev = Color.Contrast(c2, c1)
		near(cr, crRev, 1e-6, "contrast(a, b) == contrast(b, a)")
		expect(cr == cr and cr >= 1 - 1e-5 and cr <= 21 + 1e-4, `contrast in [1, 21]: {cr}`)
		near(Color.Contrast(c1, c1), 1, 1e-6, "contrast(c, c) == 1")
		const rd = Color.Readable(c1)
		checkColor3(rd, "Color.readable")
		const ensured = Color.EnsureContrast(c1, c2, 4.5)
		checkColor3(ensured, "Color.ensureContrast")
		expect(
			Color.Contrast(ensured, c2) >= 4.45,
			`ensureContrast reaches target ratio: {Color.Contrast(ensured, c2)}`
		)
		if Color.Contrast(c1, c2) >= 4.5 then
			near(ensured, c1, 1e-6, "ensureContrast preserves already-readable color")
		end

		-- Hue rotation round-trip for chromatic colors
		near(Oklab.RotateHue(Oklab.RotateHue(lab1, deg), -deg), lab1, 1e-4, "Oklab.rotateHue round-trip")
		if chroma(lab1) > 1e-3 and inGamut(Oklab.RotateHue(lab1, deg), 1e-3) then
			near(
				Color.RotateHue(Color.RotateHue(c1, deg), -deg),
				c1,
				1e-4,
				"rotateHue(rotateHue(c, deg), -deg) == c for in-gamut chromatic color"
			)
		end

		-- Luminance & Oklab lightness monotonicity for lighten / darken
		const absDelta = math.abs(delta)
		const lighter = Color.Lighten(c1, absDelta)
		const darker = Color.Lighten(c1, -absDelta)
		expect(
			Oklab.FromRGB(darker).X <= lab1.X + 1e-4 and Oklab.FromRGB(lighter).X >= lab1.X - 1e-4,
			"Oklab lightness monotonicity for lighten/darken"
		)
		expect(
			Color.Luminance(darker) <= lum + 2e-3 and Color.Luminance(lighter) >= lum - 2e-3,
			"luminance monotonicity for lighten/darken"
		)
	end,
	{ runs = 120 }
)

sert.laws.differential(
	"motion · spring step matches closed-form damped harmonic oscillator ODE across damping regimes",
	{
		gen = sert.gen.record({
			Target = sert.gen.float(-50, 50),
			freq = sert.gen.float(1, 12),
			Damping = sert.gen.oneOf({
				sert.gen.float(0.15, 0.95),
				sert.gen.constant(1.0),
				sert.gen.float(1.05, 3.0),
			}),
			dt = sert.gen.float(1 / 240, 1 / 30),
			steps = sert.gen.int(1, 8),
		}),
		oracle = function(cfg: any)
			local p: number = 0
			local v: number = 0
			const target: number = cfg.Target
			const w: number = 2 * math.pi * cfg.freq
			const d: number = cfg.Damping
			const dt: number = cfg.dt
			for _ = 1, cfg.steps do
				const x0 = p - target
				if d < 1 then
					const wd = w * math.sqrt(1 - d * d)
					const exp = math.exp(-d * w * dt)
					const c = math.cos(wd * dt)
					const s = math.sin(wd * dt)
					const c2 = (v + d * w * x0) / wd
					p = target + exp * (x0 * c + c2 * s)
					v = exp * ((c2 * wd - d * w * x0) * c - (x0 * wd + d * w * c2) * s)
				elseif d == 1 then
					const exp = math.exp(-w * dt)
					const c2 = v + w * x0
					p = target + exp * (x0 + c2 * dt)
					v = exp * (c2 - w * (x0 + c2 * dt))
				else
					const s = math.sqrt(d * d - 1)
					const r1 = -w * (d - s)
					const r2 = -w * (d + s)
					const e1 = math.exp(r1 * dt)
					const e2 = math.exp(r2 * dt)
					const c2 = (v - r1 * x0) / (r2 - r1)
					const c1 = x0 - c2
					p = target + c1 * e1 + c2 * e2
					v = c1 * r1 * e1 + c2 * r2 * e2
				end
				if math.abs(p - target) < 1e-4 and math.abs(v) < 1e-4 then
					p = target
					v = 0
				end
			end
			return p
		end,
		sut = function(cfg)
			const s = Interfacer.Spring(0, cfg.freq, cfg.Damping)
			s:Set(cfg.Target)
			for _ = 1, cfg.steps do
				Interfacer.Motion.Step(cfg.dt)
			end
			const out = s:Peek()
			s:Destroy()
			Interfacer.Flush()
			return out
		end,
		eq = function(a, b)
			return math.abs(a - b) <= 1e-4
		end,
	},
	{ runs = 80 }
)

sert.laws.differential(
	"motion · tween step progression across EasingStyle, EasingDirection, repeatCount, reverses, and delayTime matches analytical time-folding oracle",
	{
		gen = sert.gen.record({
			startVal = sert.gen.float(-100, 100),
			endVal = sert.gen.float(-100, 100),
			duration = sert.gen.float(0.1, 1.5),
			style = sert.gen.pick(STYLES),
			Direction = sert.gen.pick(DIRECTIONS),
			repeatCount = sert.gen.pick({ -1, 0, 1, 2, 3 }),
			reverses = sert.gen.bool(),
			delayTime = sert.gen.oneOf({ sert.gen.constant(0), sert.gen.float(0.05, 0.5) }),
			steps = sert.gen.list(sert.gen.float(0.02, 0.4), 1, 6),
		}),
		oracle = function(cfg: any)
			const ease = Easing.Curve(cfg.style, cfg.Direction)
			local now = 0
			local startTime = cfg.delayTime
			local repeatsLeft = cfg.repeatCount
			local reversing = false
			const duration = cfg.duration
			local cur = cfg.startVal
			local active = true
			for _, dt in cfg.steps do
				now += dt
				if active and now >= startTime then
					const elapsed = now - startTime
					local alpha = if duration > 0 then elapsed / duration else 1
					while alpha >= 1 do
						if cfg.reverses and not reversing then
							reversing = true
							startTime += duration
						elseif repeatsLeft ~= 0 then
							if repeatsLeft > 0 then
								repeatsLeft -= 1
							end
							reversing = false
							startTime += duration + cfg.delayTime
							if now < startTime then
								cur = if cfg.reverses then cfg.startVal else cfg.endVal
								break
							end
						else
							active = false
							cur = if reversing then cfg.startVal else cfg.endVal
							break
						end
						alpha = (now - startTime) / duration
					end
					if active and now >= startTime then
						const eased = ease(math.clamp(if reversing then 1 - alpha else alpha, 0, 1))
						cur = cfg.startVal + (cfg.endVal - cfg.startVal) * eased
					end
				end
			end
			return cur
		end,
		sut = function(cfg: any)
			const tweenInfo = info(cfg.duration, cfg.style, cfg.Direction, cfg.repeatCount, cfg.reverses, cfg.delayTime)
			const tw = Interfacer.Tween(cfg.startVal, tweenInfo)
			tw:Set(cfg.endVal)
			for _, dt in cfg.steps do
				Interfacer.Motion.Step(dt)
			end
			const out = tw:Peek()
			tw:Destroy()
			Interfacer.Flush()
			return out
		end,
		eq = function(a, b)
			return math.abs(a - b) <= 1e-4
		end,
	},
	{ runs = 100 }
)

const finiteMotionFloat = sert.gen.filter(sert.gen.boundaryFloat(-1e3, 1e3), function(x)
	return x == x and math.abs(x) <= 1e3
end)

const function springMechEnergy(motion: any): number
	const w = math.tau * motion.Frequency
	const x = motion.Value[1] - motion.Target[1]
	const v = motion.Vel[1]
	return 0.5 * v * v + 0.5 * w * w * x * x
end

const function syncSpringState(state: any, sut: any, unforcedFromRest: boolean)
	const overPos = sut.over:Peek()
	const goal = sut.overMotion.Target[1]
	state.goal = goal
	state.unforcedFromRest = unforcedFromRest
	state.initialSign = math.sign(overPos - goal)
	state.prevOverDist = math.abs(overPos - goal)
	const e = springMechEnergy(sut.underMotion)
	state.prevUnderEnergy = e
	state.lastPeakEnergy = e
end

const function observeSpringStep(state: any, sut: any)
	if state.unforcedFromRest then
		const cur = sut.over:Peek()
		const dist = math.abs(cur - state.goal)
		const signed = (cur - state.goal) * state.initialSign
		if signed < -1e-6 then
			state.overshotFromRest = true
		end
		if dist > state.prevOverDist + 1e-5 then
			state.nonMonotonicFromRest = true
		end
		state.prevOverDist = dist
	end
	const newE = springMechEnergy(sut.underMotion)
	if newE > state.prevUnderEnergy * (1 + 1e-6) + 1e-7 then
		state.energyIncreased = true
	end
	state.prevUnderEnergy = newE
end

local pendingMotionState: any = nil
sert.model("motion · physical spring state machine across boundaryFloat goals, impulses, and damping regimes", {
	init = function()
		const state = {
			goal = 0,
			unforcedFromRest = true,
			initialSign = 0,
			prevOverDist = 0,
			overshotFromRest = false,
			nonMonotonicFromRest = false,
			prevUnderEnergy = 0,
			lastPeakEnergy = 0,
			energyIncreased = false,
		}
		pendingMotionState = state
		return state
	end,
	setup = function()
		const state = pendingMotionState
		pendingMotionState = nil
		local over, under
		const scope = Interfacer.Scope(function()
			over = Interfacer.Spring(0, 4, 1.25)
			under = Interfacer.Spring(0, 4, 0.3)
		end)
		const sut = {
			State = state,
			Scope = scope,
			over = over,
			under = under,
			overMotion = Motion.NodeToMotion[over],
			underMotion = Motion.NodeToMotion[under],
		}
		syncSpringState(state, sut, true)
		return sut
	end,
	teardown = function(sut)
		sut.Scope:Destroy()
		Interfacer.Flush()
	end,
	commands = {
		SetGoal = {
			weight = 3,
			gen = finiteMotionFloat,
			run = function(sut, goal)
				const atRest = sut.overMotion.Vel[1] == 0
				sut.over:Set(goal)
				sut.under:Set(goal)
				syncSpringState(sut.State, sut, atRest)
			end,
		},
		Impulse = {
			weight = 2,
			gen = finiteMotionFloat,
			run = function(sut, delta)
				sut.over:Impulse(delta)
				sut.under:Impulse(delta)
				syncSpringState(sut.State, sut, false)
			end,
		},
		SetVelocity = {
			weight = 2,
			gen = finiteMotionFloat,
			run = function(sut, vel)
				sut.over:SetVelocity(vel)
				sut.under:SetVelocity(vel)
				syncSpringState(sut.State, sut, vel == 0)
			end,
		},
		SetPosition = {
			weight = 2,
			gen = finiteMotionFloat,
			run = function(sut, pos)
				const atRest = sut.overMotion.Vel[1] == 0 and sut.underMotion.Vel[1] == 0
				sut.over:SetCurrent(pos)
				sut.under:SetCurrent(pos)
				syncSpringState(sut.State, sut, atRest)
			end,
		},
		Snap = {
			weight = 2,
			gen = finiteMotionFloat,
			run = function(sut, val)
				sut.over:Snap(val)
				sut.under:Snap(val)
				syncSpringState(sut.State, sut, true)
			end,
		},
		StepFrame = {
			weight = 4,
			gen = function(_state, g)
				return g:float(1 / 240, 1 / 15)
			end,
			run = function(sut, dt)
				advance(dt)
				observeSpringStep(sut.State, sut)
			end,
		},
		StepUntilSettled = {
			weight = 2,
			run = function(sut)
				const state = sut.State
				const f = sut.underMotion.Frequency
				const d = sut.underMotion.Damping
				const halfPeriod = math.pi / (math.tau * f * math.sqrt(1 - d * d))
				for _ = 1, 3 do
					const wasActive = Engine.IsActive(sut.underMotion)
					const prevPeak = state.lastPeakEnergy
					advance(halfPeriod)
					observeSpringStep(state, sut)
					const curE = springMechEnergy(sut.underMotion)
					if wasActive and prevPeak > 1e-4 and curE >= prevPeak then
						state.energyIncreased = true
					end
					state.lastPeakEnergy = curE
				end
				advance(30)
				advance(1 / 60)
				observeSpringStep(state, sut)
				syncSpringState(state, sut, true)
			end,
		},
	},
	invariants = {
		criticallyOrOverdampedNeverOvershootsFromRest = function(state)
			expect(not state.overshotFromRest, "critically or overdamped spring never overshoots from rest")
		end,
		criticallyOrOverdampedNeverMovesAwayFromRest = function(state)
			expect(not state.nonMonotonicFromRest, "critically or overdamped spring never moves away from rest")
		end,
		underdampedMechanicalEnergyNeverIncreases = function(state)
			expect(not state.energyIncreased, "underdamped mechanical energy never increases")
		end,
		valuesAndVelocitiesAreFinite = function(_state: any, sut: any)
			const op: number, up: number = sut.over:Peek(), sut.under:Peek()
			const ov: number, uv: number = sut.overMotion.Vel[1], sut.underMotion.Vel[1]
			expect(op == op and math.abs(op) < math.huge, `overdamped position finite: {op}`)
			expect(up == up and math.abs(up) < math.huge, `underdamped position finite: {up}`)
			expect(ov == ov and math.abs(ov) < math.huge, `overdamped velocity finite: {ov}`)
			expect(uv == uv and math.abs(uv) < math.huge, `underdamped velocity finite: {uv}`)
		end,
		settledSpringsMatchGoalWithZeroVelocity = function(state, sut)
			if not Engine.IsActive(sut.overMotion) then
				sert.eq(sut.over:Peek(), state.goal, "inactive overdamped spring peek == goal")
				sert.eq(sut.overMotion.Vel[1], 0, "inactive overdamped spring velocity == 0")
			end
			if not Engine.IsActive(sut.underMotion) then
				sert.eq(sut.under:Peek(), state.goal, "inactive underdamped spring peek == goal")
				sert.eq(sut.underMotion.Vel[1], 0, "inactive underdamped spring velocity == 0")
			end
		end,
	},
}, {
	runs = 100,
	length = 16,
})

test(
	"motion · static target with reactive config preserves imperative set, nil fallback methods, and sequence overshoot clamping",
	function()
		const freq = Interfacer.Signal(4)
		const spr = Interfacer.Spring(0, freq)
		spr:Set(100)
		freq:Set(8)
		Interfacer.Flush()
		Interfacer.Motion.Step(0.1)
		expect(
			spr:Peek() > 0,
			"reactive frequency update does not overwrite imperative :set(100) with initial static 0"
		)
		spr:Destroy()

		const tweenCfg = Interfacer.Signal(info(1, "Linear", "Out"))
		const tw = Interfacer.Tween(0, tweenCfg)
		tw:Set(100)
		tweenCfg:Set(info(0.5, "Linear", "Out"))
		Interfacer.Flush()
		Interfacer.Motion.Step(0.25)
		expect(tw:Peek() > 0, "reactive TweenInfo update does not overwrite imperative :set(100) with initial static 0")
		tw:Destroy()

		local nilSpr: any
		env.Compat.SetWarnHook(function() end)
		nilSpr = Interfacer.Spring(nil)
		nilSpr:Snap(42)
		expect(nilSpr:Peek() == 42, "nil-fallback spring supports :snap()")
		nilSpr:SetCurrent(7)
		expect(nilSpr:Peek() == 7, "nil-fallback spring supports :setCurrent()")
		nilSpr:Impulse(1)
		nilSpr:SetVelocity(1)
		env.Compat.SetWarnHook(nil)
		nilSpr:Destroy()

		const seqSpring = Interfacer.Spring(
			Compat.NumberSequence.new({
				Compat.NumberSequenceKeypoint.new(0, 0, 0),
				Compat.NumberSequenceKeypoint.new(0.1, 0, 0),
				Compat.NumberSequenceKeypoint.new(1, 0, 0),
			}),
			4,
			0.1
		)
		seqSpring:Set(Compat.NumberSequence.new({
			Compat.NumberSequenceKeypoint.new(0, 1, 0),
			Compat.NumberSequenceKeypoint.new(0.9, 1, 0),
			Compat.NumberSequenceKeypoint.new(1, 1, 0),
		}))
		for _ = 1, 30 do
			Interfacer.Motion.Step(1 / 60)
		end
		expect(
			Compat.TypeOf(seqSpring:Peek()) == "NumberSequence",
			"underdamped NumberSequence spring clamps keypoint times and envelopes"
		)
		seqSpring:Destroy()

		const outOfGamut = Interfacer.Color.Oklab.FromLinear(Compat.Color3.new(-1, 2, -0.5))
		expect(
			outOfGamut.X == outOfGamut.X and outOfGamut.Y == outOfGamut.Y and outOfGamut.Z == outOfGamut.Z,
			"Oklab.fromLinear handles negative channels without NaN"
		)
	end
)

rtest(
	"motion · CFrame rotation-vector packing preserves straight translation and smooth axis interpolation",
	function()
		const cfSpring = Interfacer.Spring(CFrame.new(0, 0, 0), 4, 1)
		cfSpring:Impulse(CFrame.new(10, 0, 0))
		Interfacer.Motion.Step(1 / 60)
		const _, angle = cfSpring:Peek():ToAxisAngle()
		expect(
			math.abs(angle) < 1e-5,
			`pure translation impulse on identity CFrame does not inject Y rotation: {angle}`
		)
		cfSpring:Destroy()
	end
)

test("motion · spring:update(fn) and tween:update(fn) retarget from current value and return self", function()
	const spr = Interfacer.Spring(10, 4, 1)
	expect(spr:Update(function(cur)
		return cur + 15
	end) == spr, "spring:update returns self")
	advance(0.05)
	const mid = spr:Peek()
	expect(mid > 10 and mid < 25, `spring animates toward updated goal, got {mid}`)

	const tw = Interfacer.Tween(100, info(0.2))
	expect(tw:Update(function(cur)
		return cur - 40
	end) == tw, "tween:update returns self")
	advance(0.1)
	const twMid = tw:Peek()
	expect(twMid < 100 and twMid > 60, `tween eases toward updated goal, got {twMid}`)
	advance(0.15)
	sert.near(tw:Peek(), 60, 1e-4, "tween reaches updated target")

	spr:Destroy()
	tw:Destroy()
end)

test("motion · tween:snap and 0-arg :snap jump to target and reset repeats", function()
	const tw = Interfacer.Tween(0, info(0.4, "Quad", "Out", 2, true))
	tw:Set(100)
	advance(0.1)
	expect(tw:Snap(200) == tw, "tween:snap(value) returns self")
	expect(tw:Peek() == 200, "tween:snap jumps immediately to provided value")
	advance(0.2)
	expect(tw:Peek() == 200, "tween:snap clears active animation and repeats")

	tw:Set(300)
	advance(0.5)
	expect(tw:Snap() == tw, "0-arg tween:snap() returns self")
	expect(tw:Peek() == 300, "0-arg tween:snap() snaps to current target and cancels reversing")
	advance(0.5)
	expect(tw:Peek() == 300, "0-arg tween:snap() stays settled at target")

	const spr = Interfacer.Spring(0, 4, 1)
	spr:Set(100)
	advance(0.05)
	expect(spr:Snap() == spr, "0-arg spring:snap() returns self")
	expect(spr:Peek() == 100, "0-arg spring:snap() snaps to current target")
	advance(0.2)
	expect(spr:Peek() == 100, "0-arg spring:snap() zeroes velocity at target")

	expectError(function()
		(tw :: any):Snap("bad")
	end, "Cannot snap a number tween to a string value")

	tw:Destroy()
	const warnings = env.warnings(function()
		expect(tw:Snap(10) == tw, "destroyed tween:snap still returns self")
	end)
	expect(#warnings == 1, "destroyed tween:snap emits one warning")
	expect(string.find(warnings[1], ":snap() called on a destroyed motion node", 1, true) ~= nil, warnings[1])

	local nilMotion
	env.warnings(function()
		nilMotion = Interfacer.Spring(nil :: any)
	end)
	expect(nilMotion:Snap() == nilMotion and nilMotion:Peek() == nil, "nil fallback snap() with no arg returns self")
	const okBadSnap, errBadSnap = pcall(function()
		nilMotion:Snap("ready")
	end)
	expect(
		not okBadSnap and string.find(tostring(errBadSnap), "Cannot animate a string value", 1, true) ~= nil,
		"nil fallback snap(nonAnimatable) errors consistently"
	)
	expect(nilMotion:Snap(12) == nilMotion and nilMotion:Peek() == 12, "nil fallback snap(animatable) materializes")
	nilMotion:Destroy()
	spr:Destroy()
end)

test("motion · :set and call return goal and mid-flight :update reads target untracked", function()
	const spr = Interfacer.Spring(0, 10, 1)
	const setRet = spr:Set(100)
	expect(setRet == 100, "spring:set returns goal")
	const callRet = spr(200)
	expect(callRet == 200, "spring(goal) returns goal")

	advance(0.05)
	const midVal = spr:Peek()
	expect(midVal > 0 and midVal < 200, `spring is mid-flight ({midVal})`)

	local seenTarget
	local trackedRuns = 0
	const eff = Interfacer.Effect(function()
		trackedRuns += 1
		const updRet = spr:Update(function(curTarget)
			seenTarget = curTarget
			return curTarget + 50
		end)
		expect(updRet == spr, "spring:update returns self")
	end)
	flush()
	expect(seenTarget == 200, `mid-flight spring:update reads target (200), not peek ({midVal}), got {seenTarget}`)
	advance(0.05)
	expect(trackedRuns == 1, "spring:update reads target untracked without subscribing outer effect")
	spr:Snap()
	expect(spr:Peek() == 250, "spring:update applied target 250")

	const tw = Interfacer.Tween(0, info(1, "Linear"))
	expect(tw:Set(100) == 100, "tween:set returns goal")
	advance(0.25)
	const twMid = tw:Peek()
	expect(twMid > 0 and twMid < 100, `tween is mid-flight ({twMid})`)
	local twSeen
	const twUpd = tw:Update(function(curTarget)
		twSeen = curTarget
		return curTarget + 25
	end)
	expect(twSeen == 100 and twUpd == tw, "mid-flight tween:update reads target and returns self")
	expect(tw(300) == 300, "tween(goal) returns goal")

	eff:Destroy()
	spr:Destroy()
	tw:Destroy()
end)

test(
	"motion · TweenConfig tables, ColorSequenceKeypoint gamut clipping, HDR Color3, CFrame unwrap, and keypoint count change",
	function()
		const Color3 = Compat.Color3
		const ColorSequence = Compat.ColorSequence
		const ColorSequenceKeypoint = Compat.ColorSequenceKeypoint
		const NumberSequence = Compat.NumberSequence
		const NumberSequenceKeypoint = Compat.NumberSequenceKeypoint
		const CFrame = Compat.CFrame

		-- Plain TweenConfig table & reactive config switch (honors DelayTime from rest, skips DelayTime on mid-flight retarget)
		const goal = Interfacer.Signal(0)
		const cfg = Interfacer.Signal({ Time = 0.2, EasingStyle = "Linear", EasingDirection = "Out", DelayTime = 0.05 })
		const tw = Interfacer.Tween(goal, cfg)
		goal:Set(100)
		flush()
		advance(0.05)
		sert.near(tw:Peek(), 0, 1e-4, "plain TweenConfig waits through initial DelayTime from rest")
		advance(0.1)
		sert.near(tw:Peek(), 50, 1e-2, "plain TweenConfig reaches midpoint at 50 after DelayTime")
		cfg:Set({ Time = 0.1, EasingStyle = "Linear", EasingDirection = "Out", DelayTime = 1 })
		goal:Set(200)
		flush()
		advance(0.1)
		sert.near(tw:Peek(), 200, 1e-2, "updated plain TweenConfig skips DelayTime mid-flight and completes at 200")
		tw:Destroy()
		goal:Destroy()
		cfg:Destroy()

		-- HDR Color3 preserves >1 channels vs ColorSequenceKeypoint gamut clipping
		const hdrColor =
			Interfacer.Tween(Color3.new(2, 0, 0), { Time = 0.2, EasingStyle = "Linear", EasingDirection = "Out" })
		hdrColor:Set(Color3.new(0, 2, 0))
		advance(0.1)
		const midHdr = hdrColor:Peek()
		expect(midHdr.R > 0 or midHdr.G > 0, "HDR Color3 animates smoothly")
		advance(0.1)
		const endHdr = hdrColor:Peek()
		expect(endHdr.G > 1.5, `HDR Color3 preserves >1 channel ({endHdr.G})`)
		hdrColor:Destroy()

		const kpStart = ColorSequenceKeypoint.new(0, Color3.new(2, 0, 0))
		const kpEnd = ColorSequenceKeypoint.new(0, Color3.new(0, 0, 2))
		const kpTween = Interfacer.Tween(kpStart, { Time = 0.2, EasingStyle = "Linear", EasingDirection = "Out" })
		kpTween:Set(kpEnd)
		advance(0.1)
		const midKp = kpTween:Peek().Value
		expect(
			midKp.R >= 0 and midKp.R <= 1 and midKp.G >= 0 and midKp.G <= 1 and midKp.B >= 0 and midKp.B <= 1,
			`ColorSequenceKeypoint clips channels to sRGB gamut ({midKp.R},{midKp.G},{midKp.B})`
		)
		kpTween:Destroy()

		-- CFrame antipodal 2*pi shortest arc unwrap (0 -> 350 deg unwraps to -10 deg -> midpoint near -5 deg, LookVector.Z < 0)
		const cfTween =
			Interfacer.Tween(CFrame.Angles(0, 0, 0), { Time = 0.2, EasingStyle = "Linear", EasingDirection = "Out" })
		cfTween:Set(CFrame.Angles(0, math.rad(350), 0))
		advance(0.1)
		expect(cfTween:Peek().LookVector.Z < -0.9, "CFrame tween takes short -10 deg arc instead of +350 deg")
		cfTween:Destroy()

		-- Sequence keypoint count mismatch snaps target/current and safely ignores mismatched impulse
		const seq2 = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0, 0),
			NumberSequenceKeypoint.new(1, 1, 0),
		})
		const seq3 = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0, 0),
			NumberSequenceKeypoint.new(0.5, 0.5, 0),
			NumberSequenceKeypoint.new(1, 1, 0),
		})
		const seqSpring = Interfacer.Spring(seq2, 8, 1)
		seqSpring:Impulse(seq3) -- count mismatch: safe no-op
		seqSpring:Set(seq3) -- count mismatch: snaps cleanly to 3 keypoints
		expect(#seqSpring:Peek().Keypoints == 3, "mismatched sequence target snaps cleanly to new keypoint count")
		seqSpring:Destroy()

		const cseq2 = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)),
			ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
		})
		const cseqTween = Interfacer.Tween(cseq2, { Time = 0.2, EasingStyle = "Linear", EasingDirection = "Out" })
		cseqTween:Destroy()
	end
)

test(
	"motion · quaternion CFrame shortest-arc/impulses/setCurrent, DelayTime rest vs mid-flight, HDR & zero-duration/infinite tweens",
	function()
		const CFrame = env.Compat.CFrame
		const Color3 = env.Compat.Color3
		const TweenInfo = env.Compat.TweenInfo

		-- 1. CFrame 7-arg unit quaternion shortest-arc (170° -> -170° traverses 20° through 180°, not 340°)
		const cfStart = CFrame.Angles(0, math.rad(170), 0)
		const cfGoal = CFrame.Angles(0, math.rad(-170), 0)
		const cfTween = Interfacer.Tween(cfStart, TweenInfo.new(0.2, Enum.EasingStyle.Linear))
		cfTween:Set(cfGoal)
		advance(0.1)
		const _, midYaw, _ = cfTween:Peek():ToOrientation()
		expect(math.abs(math.deg(midYaw)) > 170, `shortest arc passes through +-180°, got {math.deg(midYaw)}°`)
		advance(0.1)

		-- CFrame pure translation impulse keeps rotation fixed + perpendicular angular spin works cleanly + setCurrent antipodal alignment
		const cfSpring = Interfacer.Spring(cfStart, 4, 1)
		cfSpring:Impulse(CFrame.new(50, 0, 0))
		advance(0.05)
		expect(math.abs(cfSpring:Peek().X) > 0, "pure translation impulse moves position")
		cfSpring:SetVelocity(CFrame.Angles(0, 2, 0))
		cfSpring:SetCurrent(cfGoal) -- antipodal hemisphere alignment
		advance(0.05)
		const _, curYaw, _ = cfSpring:Peek():ToOrientation()
		expect(math.abs(math.deg(curYaw)) > 165, "setCurrent antipodal CFrame avoids full-turn unwrap")
		cfSpring:Destroy()
		cfTween:Destroy()

		-- 2. Tween DelayTime: applies from rest & between repeats, skipped on mid-flight retarget
		const infoSig = Interfacer.Signal({ Time = 0.2, EasingStyle = "Linear", DelayTime = 0.1 } :: any)
		const tGoal = Interfacer.Signal(0)
		const t = Interfacer.Tween(tGoal, infoSig)
		flush()
		tGoal:Set(100)
		flush()
		advance(0.05)
		near(t:Peek(), 0, 1e-3, "tween starting from rest respects DelayTime")
		advance(0.10) -- 0.05 past delay -> 25% active
		near(t:Peek(), 25, 1e-2, "tween begins advancing after DelayTime")
		tGoal:Set(200) -- mid-flight retarget skips DelayTime
		flush()
		advance(0.10)
		near(t:Peek(), 112.5, 1e-2, "mid-flight retarget skips DelayTime and starts moving immediately")
		-- Equal fresh config table at rest should not start or error
		advance(0.20)
		infoSig:Set({ Time = 0.2, EasingStyle = "Linear", DelayTime = 0.1 })
		flush()
		near(t:Peek(), 200, 1e-2, "settled tween ignores equal config table refresh")
		t:Destroy()
		tGoal:Destroy()
		infoSig:Destroy()

		-- 3. Reverses = true re-triggers cleanly after completing a cycle, and pause between repeats honors DelayTime
		const revGoal = Interfacer.Signal(0)
		const rev =
			Interfacer.Tween(revGoal, TweenInfo.new(0.2, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, 1, true, 0.1))
		flush()
		revGoal:Set(10)
		flush()
		advance(0.1) -- initial delay done
		advance(0.2) -- forward leg done -> 10
		near(rev:Peek(), 10, 1e-2, "forward leg peaks at 10")
		advance(0.2) -- reverse leg finishes at 0.2 -> enters 0.1s inter-repeat DelayTime before repeat 1!
		near(rev:Peek(), 0, 1e-2, "reversing leg returns to 0 and enters inter-repeat delay")
		advance(0.05) -- still inside inter-repeat delay
		near(rev:Peek(), 0, 1e-2, "stays at 0 during inter-repeat delay")
		advance(0.35) -- finishes repeat 1 forward+reverse? Let's flush out to settle
		advance(1.0)
		near(rev:Peek(), 0, 1e-2, "repeating reversing tween settles cleanly")
		revGoal:Set(20)
		flush()
		advance(0.1 + 0.2)
		near(rev:Peek(), 20, 1e-2, "retriggering completed reversing tween peaks at new goal")
		advance(1.0)
		near(rev:Peek(), 0, 1e-2, "retriggering completed reversing tween finishes reversing back to start")
		rev:Destroy()
		revGoal:Destroy()

		-- 4. Zero-duration / infinite / finite repeat tweens + math.huge step + NaN step safety
		const z1 = Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 2, false, 0.2))
		z1:Set(50)
		advance(0.3)
		near(z1:Peek(), 50, 1e-3, "zero-duration repeating tween settles cleanly during delay")
		advance(1.0)
		near(z1:Peek(), 50, 1e-3, "zero-duration repeating tween finishes")
		z1:Destroy()

		const zInf = Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, true, 0.1))
		zInf:Set(10)
		advance(0.15)
		near(zInf:Peek(), 0, 1e-3, "infinite zero-duration reversing tween cycles")
		advance(math.huge) -- hits Engine.step(math.huge) & stepTween not (elapsed < math.huge)
		zInf:Destroy()

		const infNoDelay =
			Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, true, 0))
		infNoDelay:Set(10)
		advance(0.05)
		infNoDelay:Destroy()

		advance(0 / 0)
		advance(-1)

		-- 5. HDR Color3 (> 1 components) + snap/setCurrent/HDR->sRGB clamping reset
		const cGoal = Interfacer.Signal(Color3.new(2, 0.5, 0))
		const cTween = Interfacer.Tween(cGoal, TweenInfo.new(0.2, Enum.EasingStyle.Linear))
		const cSpring = Interfacer.Spring(Color3.new(0, 0, 0), 4, 1)
		cSpring:SetCurrent(Color3.new(2, 0, 0))
		cSpring:Snap()
		near(cSpring:Peek().R, 0, 1e-2, "HDR spring snap returns to sRGB target cleanly")
		cTween:Snap(Color3.new(2, 0, 0))
		expect(cTween:Peek().R > 1, "snap preserves HDR peak")
		cGoal:Set(Color3.new(0, 1, 0))
		flush()
		advance(0.5)
		expect(cTween:Peek().R <= 1 and cTween:Peek().G > 0.9, "transitioning from HDR to sRGB clears hdr flag")
		cSpring:Destroy()
		cTween:Destroy()
		cGoal:Destroy()
	end
)

test(
	"motion · ColorSequence keypoint mismatch :setCurrent, reactive Color3 spring HDR reset, and idle tweenInfo update",
	function()
		const Color3 = env.Compat.Color3
		const ColorSequence = env.Compat.ColorSequence
		const ColorSequenceKeypoint = env.Compat.ColorSequenceKeypoint
		const TweenInfo = env.Compat.TweenInfo

		-- 1. ColorSequence spring :setCurrent with differing keypoint counts snaps cleanly
		const cs2 = ColorSequence.new(Color3.new(1, 0, 0), Color3.new(0, 0, 1))
		const cs3 = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(0, 1, 0)),
			ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 0)),
			ColorSequenceKeypoint.new(1, Color3.new(0, 0, 1)),
		})
		const csSpring = Interfacer.Spring(cs2, 4, 1)
		csSpring:SetCurrent(cs3)
		expect(#csSpring:Peek().Keypoints == 3, "setCurrent snaps when keypoint counts differ")
		csSpring:Destroy()

		-- 2. Reactive Color3 spring switching from HDR -> sRGB resets hdr flag
		const cTarget = Interfacer.Signal(Color3.new(2, 0.2, 0))
		const cSpring = Interfacer.Spring(cTarget, 8, 1)
		expect(cSpring:Peek().R > 1, "initial HDR color preserved")
		cTarget:Set(Color3.new(0, 1, 0))
		flush()
		advance(2.0)
		expect(
			cSpring:Peek().R <= 1 and cSpring:Peek().G > 0.9,
			"reactive Color3 spring clears HDR after settling on sRGB"
		)
		cSpring:Destroy()
		cTarget:Destroy()

		-- 3. Idle tween ignores reactive tweenInfo update without spuriously animating
		const infoSig = Interfacer.Signal(TweenInfo.new(0.2, Enum.EasingStyle.Linear))
		const idleTween = Interfacer.Tween(10, infoSig)
		infoSig:Set(TweenInfo.new(0.5, Enum.EasingStyle.Quad))
		flush()
		advance(0.1)
		near(idleTween:Peek(), 10, 1e-4, "settled tween stays at rest when tweenInfo changes")
		idleTween:Destroy()
		infoSig:Destroy()
	end
)

test(
	"motion · HDR channels, oblique 3D CFrame quaternions, closed-form tween cycles, math.huge, and single-axis config",
	function()
		const Color3 = env.Compat.Color3
		const CFrame = env.Compat.CFrame
		const Enum = env.Compat.Enum
		const TweenInfo = env.Compat.TweenInfo

		-- 1. All 6 HDR Color3 channels (<0 and >1) plus reversing HDR->SDR tween & :snap()
		const hdrCases = {
			{ c = Color3.new(-0.0001, 0.5, 0.5), chan = "R" },
			{ c = Color3.new(0.5, -0.0001, 0.5), chan = "G" },
			{ c = Color3.new(0.5, 0.5, -0.0001), chan = "B" },
			{ c = Color3.new(1.5, 0.5, 0.5), chan = "R" },
			{ c = Color3.new(0.5, 1.5, 0.5), chan = "G" },
			{ c = Color3.new(0.5, 0.5, 1.5), chan = "B" },
		}
		for idx, item in hdrCases do
			const c = item.c
			const revTween =
				Interfacer.Tween(Color3.new(0.5, 0.5, 0.5), { Time = 0.1, EasingStyle = "Linear", Reverses = true })
			revTween:Set(c)
			advance(0.1) -- reaches HDR target c cleanly unclamped
			const mid: any = revTween:Peek()
			near(mid[item.chan], (c :: any)[item.chan], 1e-3, `HDR channel #{idx} peak remains unclamped`)
			advance(0.2) -- reverses back to sRGB start & clears hdr
			near(revTween:Peek().R, 0.5, 1e-2, `reversing tween returns to start for #{idx}`)
			revTween:Destroy()
		end

		const sdrToHdr = Interfacer.Spring(Color3.new(0, 0, 0), 8, 1)
		sdrToHdr:SetCurrent(Color3.new(2, 0, 0))
		expect(sdrToHdr:Peek().R > 1, "setCurrent HDR activates hdr flag on sRGB spring")
		sdrToHdr:Snap(Color3.new(0, 0.5, 0))
		expect(sdrToHdr:Peek().R <= 1 and math.abs(sdrToHdr:Peek().G - 0.5) < 1e-2, "snap(sRGB) clears HDR flag")
		sdrToHdr:Destroy()

		-- 2. Oblique 3D CFrame quaternions, zero-angle velocity, and antipodal setCurrent
		const cfInit = CFrame.new(1, 2, 3) * CFrame.Angles(0.4, 1.1, -0.7)
		const cfTarget = CFrame.new(-3, 5, 1) * CFrame.Angles(-0.8, 0.5, 1.4)
		const cfSpring = Interfacer.Spring(cfInit, 8, 1)
		cfSpring:Impulse(CFrame.new(0, 0, 0)) -- zero-angle impulse
		cfSpring:Impulse(CFrame.Angles(0.5, -0.3, 0.8))
		cfSpring:SetVelocity(CFrame.new(2, 0, -1) * CFrame.Angles(0.2, 0.4, -0.6))
		advance(1 / 30)
		expect(cfSpring:Peek().Position.X > 1, "setVelocity moves CFrame translation cleanly")
		cfSpring:SetCurrent(cfTarget)
		near(cfSpring:Peek().Position.X, -3, 1e-4, "setCurrent updates CFrame position immediately")
		near(cfSpring:Peek().LookVector.Z, cfTarget.LookVector.Z, 1e-3, "setCurrent updates 3D orientation")
		cfSpring:Set(cfTarget)
		advance(2)
		near(cfSpring:Peek().LookVector.Y, cfTarget.LookVector.Y, 1e-3, "oblique 3D CFrame spring settles on target")
		cfSpring:Destroy()

		-- 3. Closed-form stepTween zero-duration, multi-repeat, inter-cycle delay, and math.huge edges
		const zFin = Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 3, false, 0.5))
		zFin:Set(10)
		advance(0.6) -- completes DelayTime + advances 0-duration step while repeats remain
		expect(zFin:Peek() == 10, "zero-duration repeating tween holds target while repeats remain")
		advance(1.5) -- completes remaining repeats cleanly at target
		expect(zFin:Peek() == 10, "zero-duration repeating tween completes at target")
		zFin:Destroy()

		const zFinRev = Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 3, true, 0.5))
		zFinRev:Set(10)
		advance(0.6)
		expect(zFinRev:Peek() == 0, "zero-duration reversing tween holds start while repeats remain")
		advance(1.5)
		expect(zFinRev:Peek() == 0, "zero-duration reversing tween completes cleanly at start")
		zFinRev:Destroy()

		const zInfDelay =
			Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, false, 0.5))
		zInfDelay:Set(5)
		advance(0.6)
		expect(zInfDelay:Peek() == 5, "zero-duration infinite tween with delay advances cycles cleanly")
		zInfDelay:Destroy()

		const zToggle = Interfacer.Tween(0, TweenInfo.new(0, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, true, 0))
		zToggle:Set(7)
		advance(0.01)
		const p1 = zToggle:Peek()
		advance(0.01)
		const p2 = zToggle:Peek()
		expect(
			(p1 == 7 and p2 == 0) or (p1 == 0 and p2 == 7),
			"zero-duration reversing infinite tween toggles endpoints"
		)
		zToggle:Destroy()

		-- Multi-cycle finite reversing tween with DelayTime: reverse leg -> inter-cycle delay -> skip fullCycles -> finish
		const cyc =
			Interfacer.Tween(0, { Time = 0.2, EasingStyle = "Linear", RepeatCount = 3, Reverses = true, DelayTime = 0.5 })
		cyc:Set(10)
		advance(0.5) -- finish DelayTime (0.5)
		expect(cyc:Peek() == 0, "initial DelayTime holds at start")
		advance(0.25) -- 0.05 into reverse leg (mid-back)
		expect(cyc:Peek() > 5 and cyc:Peek() < 10, "tween enters reverse leg after forward duration")
		advance(0.25) -- lands inside inter-cycle DelayTime (elapsed < 0 after cycle 1 reverses)
		expect(cyc:Peek() == 0, "inter-cycle DelayTime holds start value before cycle 2")
		advance(1.8) -- skip > 1 full cycle cleanly
		expect(cyc:Peek() >= 0 and cyc:Peek() <= 10, "skipping multiple full cycles clamps smoothly")
		advance(3.0)
		expect(cyc:Peek() == 0, "finite reversing tween completes cleanly at start")
		cyc:Destroy()

		-- math.huge jumps finite spring & tween to end, infinite reversing tween to start
		const infRev = Interfacer.Tween(2, { Time = 0.2, EasingStyle = "Linear", RepeatCount = -1, Reverses = true })
		infRev:Set(12)
		const finTw = Interfacer.Tween(0, { Time = 1, EasingStyle = "Linear" })
		finTw:Set(50)
		const finSp = Interfacer.Spring(0, 4, 1)
		finSp:Set(30)
		advance(math.huge)
		expect(
			infRev:Peek() == 2 and finTw:Peek() == 50 and finSp:Peek() == 30,
			"math.huge resolves finite/infinite motions cleanly"
		)
		infRev:Destroy()
		finTw:Destroy()
		finSp:Destroy()

		-- 4. Single-axis dynamic frequency/damping & active tweenInfo retiming
		const freqSig = Interfacer.Signal(2)
		const dynF = Interfacer.Spring(0, freqSig)
		dynF:Set(10)
		advance(0.05)
		const slowPos = dynF:Peek()
		freqSig:Set(12)
		flush()
		advance(0.05)
		expect(dynF:Peek() > slowPos, "increasing reactive frequency accelerates convergence")
		dynF:Destroy()
		freqSig:Destroy()

		const dampSig = Interfacer.Signal(0.2)
		const dynD = Interfacer.Spring(0, 8, dampSig)
		dynD:Set(10)
		advance(0.1)
		dampSig:Set(2.0)
		flush()
		expect(dynD:Peek() > 0, "reactive damping-only spring tracks damping updates")
		dynD:Destroy()
		dampSig:Destroy()

		const actInfo = Interfacer.Signal({ Time = 1.0, EasingStyle = "Linear" } :: any)
		const actTween = Interfacer.Tween(0, actInfo)
		actTween:Set(10)
		advance(0.2)
		actInfo:Set({ Time = 0.2, EasingStyle = "Linear" })
		flush()
		advance(0.1)
		expect(
			actTween:Peek() > 2 and actTween:Peek() <= 10,
			"changing tweenInfo mid-flight keeps advancing from current start"
		)
		actTween:Destroy()
		actInfo:Destroy()

		-- 5. Mid-flight HDR->SDR retarget preserves current HDR & non-string EasingStyle fallback
		const hdrStart = Color3.new(2.5, 0.2, 0.1)
		const hdrSp = Interfacer.Spring(hdrStart, 4, 1)
		hdrSp:Set(Color3.new(0, 1, 0)) -- SDR target while current value is still HDR
		advance(1 / 120)
		expect(hdrSp:Peek().R > 1.5, "retargeting HDR spring toward SDR keeps hdr enabled while above 1")
		hdrSp:Destroy()

		expectError(function()
			Interfacer.Tween(0, { Time = 0.1, EasingStyle = 123 :: any })
		end, "Easing")
	end
)

test("motion · Engine.step() omitted dt after reset and scope teardown destroy stateNode cleanly", function()
	const Clock = Interfacer.Clock
	Clock.Reset()
	const spNoDt = Interfacer.Spring(0, 6, 1)
	spNoDt:Set(10)
	Engine.Step()
	expect(spNoDt:Peek() == 0, "first implicit-dt step after Clock.reset uses dt = 0 cleanly")
	Engine.Step(nil)
	Engine.Step(0 / 0)
	Engine.Step(-1)
	expect(spNoDt:Peek() == spNoDt:Peek(), "invalid/omitted dt never introduces NaN")
	spNoDt:Destroy()

	const goal = Interfacer.Signal(0)
	local scopedSp: any = nil
	local scopedTw: any = nil
	local destr = 0
	const sc = Interfacer.Scope(function()
		scopedSp = Interfacer.Spring(goal, 8, 1)
		scopedTw = Interfacer.Tween(goal, { Time = 0.2, EasingStyle = "Linear" })
		scopedSp:OnDestroy(function()
			destr += 1
		end)
		scopedTw:OnDestroy(function()
			destr += 1
		end)
	end)
	expect(Motion.NodeToMotion[scopedSp] ~= nil and Motion.NodeToMotion[scopedTw] ~= nil, "registered while live")
	sc:Destroy()
	expect(destr == 2, "scope teardown destroys motion stateNodes directly")
	expect(Motion.NodeToMotion[scopedSp] == nil and Motion.NodeToMotion[scopedTw] == nil, "registry cleared")
	goal:Set(100)
	flush()
	advance(0.1)
	expect(scopedSp:Peek() == nil and scopedTw:Peek() == nil, "destroyed scoped motions do not update after teardown")
	goal:Destroy()
end)

test("color · oklabToSRGB clamps tiny negative linear rounding when clamped ~= false", function()
	const Vector3 = env.Compat.Vector3
	for _, L in { 0, 0.001, 0.25, 0.5, 0.75, 0.999, 1 } do
		const c = Interfacer.Color.Oklab.ToRGB(Vector3.new(L, 0, 0))
		expect(c.R >= 0 and c.G >= 0 and c.B >= 0, `neutral Oklab L={L} clamps non-negative channels`)
	end
	const edge = Interfacer.Color.Oklab.ToRGB(Vector3.new(0.01, -0.4, 0.4))
	expect(edge.R >= 0 and edge.G >= 0 and edge.B >= 0, "gamut-clamped Oklab edge stays non-negative")
	const mixed = Interfacer.Color.Mix(Color3.new(0, 0, 0), Color3.new(0, 0, 1), 0.5)
	expect(mixed.R >= 0 and mixed.G >= 0 and mixed.B >= 0, "Color.mix clamps tiny negative sRGB rounding")
end)

test("motion · nil fallback cleans up with owning scope and unwraps nodes in snap/setCurrent", function()
	const target = Interfacer.Signal(nil :: number?)
	const snapGoal = Interfacer.Signal(10)
	const curGoal = Interfacer.Signal(25)
	local nilSp: any = nil
	local nilTw: any = nil
	local destroyed = 0

	const sc = Interfacer.Scope(function()
		const warned = env.warnings(function()
			nilSp = Interfacer.Spring(target, 8, 1)
			nilTw = Interfacer.Tween(target, { Time = 0.2, EasingStyle = "Linear" })
		end)
		expect(#warned == 2, "nil spring and tween warn once each")
		nilSp:OnDestroy(function()
			destroyed += 1
		end)
		nilTw:OnDestroy(function()
			destroyed += 1
		end)
	end)

	nilSp:Snap(snapGoal)
	expect(nilSp:Peek() == 10, "nil fallback snap unwraps node value")
	nilSp:SetCurrent(curGoal)
	expect(nilSp:Peek() == 25, "nil fallback setCurrent unwraps node value")

	sc:Destroy()
	expect(
		destroyed == 2 and nilSp:Peek() == nil and nilTw:Peek() == nil,
		"scope teardown cleans up nil fallback nodes"
	)

	target:Destroy()
	snapGoal:Destroy()
	curGoal:Destroy()
end)

test(
	"motion · 0.6.0 regressions: reducedMotion, NaN spring params, snap+force tween, idle config wake, reverse easing, Color clamp",
	function()
		const Responsive = Interfacer.Responsive
		const prevFlag = Interfacer.Flags.ReducedMotion
		const prevRm = Responsive.ReducedMotion:Peek()

		-- 1. Flags.reducedMotion snaps new retargets & active animations, while TweenConfig.reducedMotion = false opts out
		Interfacer.Flags.ReducedMotion = true
		Responsive.ReducedMotion:Set(true)
		const rmSpring = Interfacer.Spring(0, 4, 1)
		rmSpring:Set(100)
		expect(
			rmSpring:Peek() == 100 and not Motion.Engine.HasActive(),
			"reducedMotion snaps spring without activating"
		)
		const optOutTween = Interfacer.Tween(0, { Time = 0.4, EasingStyle = "Linear", ReducedMotion = false })
		optOutTween:Set(100)
		expect(optOutTween:Peek() == 0 and Motion.Engine.HasActive(), "reducedMotion = false in TweenConfig opts out")
		advance(0.2)
		sert.near(optOutTween:Peek(), 50, 1e-2, "opted-out tween still animates smoothly")
		optOutTween:Destroy()

		-- Flipping reducedMotion true mid-flight snaps active spring on flush
		Responsive.ReducedMotion:Set(false)
		const liveSpring = Interfacer.Spring(0, 4, 1)
		liveSpring:Set(100)
		advance(0.05)
		expect(liveSpring:Peek() > 0 and liveSpring:Peek() < 100, "spring animates while reducedMotion is false")
		Responsive.ReducedMotion:Set(true)
		flush()
		expect(
			liveSpring:Peek() == 100 and not Motion.Engine.HasActive(),
			"mid-flight reducedMotion toggle snaps active spring"
		)
		liveSpring:Destroy()
		rmSpring:Destroy()
		Responsive.ReducedMotion:Set(prevRm)
		Interfacer.Flags.ReducedMotion = prevFlag
		flush()

		-- 2. NaN / Inf spring frequency & damping are sanitized instead of producing NaN
		const nanSpr = Interfacer.Spring(0, 0 / 0, math.huge)
		nanSpr:Set(10)
		advance(0.1)
		expect(nanSpr:Peek() == nanSpr:Peek() and nanSpr:Peek() > 0, "NaN/Inf spring params fall back safely")
		nanSpr:Destroy()

		-- 3. tw:snap(0) followed by goal:set(100, true) re-triggers tween cleanly
		const goal = Interfacer.Signal(100)
		const tw = Interfacer.Tween(goal, { Time = 0.2, EasingStyle = "Linear" })
		tw:Snap(0)
		expect(tw:Peek() == 0, "tween snapped to 0")
		goal:Set(100, true)
		flush()
		advance(0.1)
		sert.near(tw:Peek(), 50, 1e-2, "forced goal write after :snap() re-triggers tween")
		tw:Destroy()
		goal:Destroy()

		-- 4. Sleeping reactive config update does not call wakeHook
		local wakes = 0
		const prevWake = Motion._internal.SetWake
		prevWake(function()
			wakes += 1
		end)
		const damp = Interfacer.Signal(1)
		const idleSpr = Interfacer.Spring(0, 4, damp)
		flush()
		wakes = 0
		damp:Set(0.5)
		flush()
		expect(wakes == 0 and not Motion.Engine.HasActive(), "updating config on sleeping spring does not wake Frame")
		idleSpr:Destroy()
		damp:Destroy()
		prevWake(nil)

		-- 5. Reverse easing mirrors TweenService ease(1 - alpha)
		const quadRev = Interfacer.Tween(0, info(0.4, "Quad", "In", 0, true))
		quadRev:Set(100)
		advance(0.5) -- 0.1s into reverse leg (alpha = 0.25 -> ease(0.75) = 0.5625, not 1 - 0.0625 = 0.9375)
		sert.near(quadRev:Peek(), 56.25, 0.5, "reverse leg uses ease(1 - alpha) matching TweenService")
		quadRev:Destroy()

		-- 6. Color.oklabToSRGB clamps upper bound <= 1 and HDR negative contrast never divides by <= 0
		const overWhite = Interfacer.Color.Oklab.ToRGB(Compat.Vector3.new(1.2, 0.05, 0.05))
		expect(overWhite.R <= 1 and overWhite.G <= 1 and overWhite.B <= 1, "Oklab.toRGB clamps channels <= 1")
		const negColor = Compat.Color3.new(-2, -2, -2)
		const ratio = Interfacer.Color.Contrast(negColor, Compat.Color3.new(1, 1, 1))
		expect(ratio == ratio and ratio < math.huge and ratio >= 1, "HDR negative channels yield finite WCAG contrast")
	end
)

test(
	"motion · setCurrent reducedMotion guard, HDR->SDR Color3 reducedMotion snap, and Interfacer.Spring reducedMotion override",
	function()
		const Responsive = Interfacer.Responsive
		const Color3 = Compat.Color3
		const prevFlag = Interfacer.Flags.ReducedMotion
		const prevRm = Responsive.ReducedMotion:Peek()

		Interfacer.Flags.ReducedMotion = true
		Responsive.ReducedMotion:Set(true)
		flush()

		-- 1. setCurrent under reducedMotion leaves spring at target instead of stranding at overridden value
		const guarded = Interfacer.Spring(1, 4, 1)
		guarded:SetCurrent(0)
		expect(
			guarded:Peek() == 1 and not Motion.Engine.HasActive(),
			"setCurrent under reducedMotion keeps spring at target 1 without stranding at 0"
		)
		expectError(function()
			(guarded :: any):SetCurrent("bad")
		end, "Cannot set a number spring's current value to a string value")
		guarded:Destroy()

		-- 2. HDR -> SDR Color3 retarget under reducedMotion syncs motion.hdr from targetHdr before snap
		const hdrSpring = Interfacer.Spring(Color3.new(2, 0, 0), 4, 1)
		expect(Motion.NodeToMotion[hdrSpring].Hdr == true, "HDR Color3 spring starts with hdr = true")
		hdrSpring:Set(Color3.new(0, 1, 0))
		const snappedSpringColor = hdrSpring:Peek()
		expect(Motion.NodeToMotion[hdrSpring].Hdr == false, "HDR->SDR retarget under reducedMotion clears spring hdr")
		expect(
			snappedSpringColor.R >= 0
				and snappedSpringColor.R <= 1
				and snappedSpringColor.G >= 0.99
				and snappedSpringColor.G <= 1
				and snappedSpringColor.B >= 0
				and snappedSpringColor.B <= 1,
			"HDR->SDR spring snap under reducedMotion unpacks clamped SDR color"
		)
		hdrSpring:Destroy()

		const hdrTween = Interfacer.Tween(Color3.new(2, 0, 0), { Time = 0.2, EasingStyle = "Linear" })
		expect(Motion.NodeToMotion[hdrTween].Hdr == true, "HDR Color3 tween starts with hdr = true")
		hdrTween:Set(Color3.new(0, 0, 1))
		const snappedTweenColor = hdrTween:Peek()
		expect(
			Motion.NodeToMotion[hdrTween].Hdr == false and (Motion.NodeToMotion[hdrTween] :: any).StartHdr == false,
			"HDR->SDR retarget under reducedMotion clears tween hdr and startHdr"
		)
		expect(
			snappedTweenColor.R >= 0
				and snappedTweenColor.R <= 1
				and snappedTweenColor.G >= 0
				and snappedTweenColor.G <= 1
				and snappedTweenColor.B >= 0.99
				and snappedTweenColor.B <= 1,
			"HDR->SDR tween snap under reducedMotion unpacks clamped SDR color"
		)
		hdrTween:Destroy()

		-- 3. Interfacer.Spring 5th reducedMotion parameter: immediate & pending springs with false (opt-out) and true (force)
		const optOut = Interfacer.Spring(0, 4, 1, nil, false)
		optOut:Set(100)
		expect(optOut:Peek() == 0 and Motion.Engine.HasActive(), "spring reducedMotion = false opts out of global flag")
		advance(0.05)
		expect(optOut:Peek() > 0 and optOut:Peek() < 100, "opted-out spring animates smoothly under reducedMotion")
		optOut:SetCurrent(0)
		expect(
			optOut:Peek() == 0 and Motion.Engine.HasActive(),
			"opted-out spring honors setCurrent under reducedMotion"
		)
		Responsive.ReducedMotion:Set(false)
		flush()
		Responsive.ReducedMotion:Set(true)
		flush()
		expect(
			optOut:Peek() == 0 and Motion.Engine.HasActive(),
			"mid-flight global toggle does not snap opted-out spring"
		)
		optOut:Destroy()

		const optOutVel = Interfacer.Spring(0, 4, 1, 50, false)
		expect(Motion.Engine.HasActive(), "opted-out spring honors initialVelocity under reducedMotion")
		advance(0.05)
		expect(optOutVel:Peek() > 0, "opted-out spring moves with initialVelocity")
		optOutVel:Destroy()

		const nilOptOutTarget = Interfacer.Signal(nil :: number?)
		local pendingOptOut: any = nil
		env.warnings(function()
			pendingOptOut = Interfacer.Spring(nilOptOutTarget, 4, 1, nil, false)
		end)
		nilOptOutTarget:Set(0)
		flush()
		nilOptOutTarget:Set(100)
		flush()
		expect(
			pendingOptOut:Peek() == 0 and Motion.Engine.HasActive(),
			"nil-initialized pending spring preserves reducedMotion = false"
		)
		advance(0.05)
		expect(pendingOptOut:Peek() > 0 and pendingOptOut:Peek() < 100, "materialized opted-out spring animates")
		pendingOptOut:Destroy()
		nilOptOutTarget:Destroy()

		-- Force reducedMotion = true on individual springs even when global reducedMotion is off
		Responsive.ReducedMotion:Set(false)
		Interfacer.Flags.ReducedMotion = false
		flush()

		const forced = Interfacer.Spring(0, 4, 1, 50, true)
		expect(
			not Motion.Engine.HasActive() and forced:Peek() == 0,
			"spring reducedMotion = true skips initialVelocity"
		)
		forced:Set(100)
		expect(
			forced:Peek() == 100 and not Motion.Engine.HasActive(),
			"spring reducedMotion = true snaps retargets immediately"
		)
		forced:SetCurrent(0)
		expect(forced:Peek() == 100 and not Motion.Engine.HasActive(), "spring reducedMotion = true guards setCurrent")
		forced:Impulse(50)
		expect(not Motion.Engine.HasActive(), "spring reducedMotion = true ignores impulse")
		forced:Destroy()

		const nilForcedTarget = Interfacer.Signal(nil :: number?)
		local pendingForced: any = nil
		env.warnings(function()
			pendingForced = Interfacer.Spring(nilForcedTarget, 4, 1, nil, true)
		end)
		nilForcedTarget:Set(0)
		flush()
		nilForcedTarget:Set(100)
		flush()
		expect(
			pendingForced:Peek() == 100 and not Motion.Engine.HasActive(),
			"nil-initialized pending spring preserves reducedMotion = true"
		)
		pendingForced:Destroy()
		nilForcedTarget:Destroy()

		Responsive.ReducedMotion:Set(prevRm)
		Interfacer.Flags.ReducedMotion = prevFlag
		flush()
	end
)

test("motion · analytical easing curves (Bounce, Quart, Quint, Expo, Back, Elastic) and itemKey resolution", function()
	const pi = math.pi
	const cos = math.cos

	-- 1. Bounce: all 4 piecewise segments of bounceOut plus In and InOut
	const bounceOut = Easing.Curve("Bounce", "Out")
	const bounceIn = Easing.Curve("Bounce", "In")
	const bounceInOut = Easing.Curve("Bounce", "InOut")
	near(bounceOut(0.2), 0.3025, 1e-6, "Bounce Out segment 1")
	near(bounceOut(0.5), 0.765625, 1e-6, "Bounce Out segment 2")
	near(bounceOut(0.8), 0.94, 1e-6, "Bounce Out segment 3")
	near(bounceOut(0.95), 0.98453125, 1e-6, "Bounce Out segment 4")
	near(bounceIn(0.5), 1 - 0.765625, 1e-6, "Bounce In mirrors Bounce Out")
	near(bounceInOut(0.25), (1 - 0.765625) / 2, 1e-6, "Bounce InOut first half")
	near(bounceInOut(0.75), (1 + 0.765625) / 2, 1e-6, "Bounce InOut second half")

	-- 2. Quart, Quint, Exponential, Back analytical interior values
	near(Easing.Get(0.5, "Quart", "In"), 0.0625, 1e-6, "Quart In(0.5) = 0.5^4")
	near(Easing.Get(0.5, "Quart", "Out"), 0.9375, 1e-6, "Quart Out(0.5) = 1 - 0.5^4")
	near(Easing.Get(0.25, "Quart", "InOut"), 0.03125, 1e-6, "Quart InOut(0.25)")
	near(Easing.Get(0.75, "Quart", "InOut"), 0.96875, 1e-6, "Quart InOut(0.75)")

	near(Easing.Get(0.5, "Quint", "In"), 0.03125, 1e-6, "Quint In(0.5) = 0.5^5")
	near(Easing.Get(0.5, "Quint", "Out"), 0.96875, 1e-6, "Quint Out(0.5) = 1 - 0.5^5")

	expect(Easing.Get(0, "Exponential", "In") == 0, "Exponential In(0) == 0")
	expect(Easing.Get(1, "Exponential", "In") == 1, "Exponential In(1) == 1")
	near(Easing.Get(0.5, "Exponential", "In"), 2 ^ -5, 1e-6, "Exponential In(0.5) = 2^-5")
	expect(Easing.Get(0, "Exponential", "Out") == 0, "Exponential Out(0) == 0")
	expect(Easing.Get(1, "Exponential", "Out") == 1, "Exponential Out(1) == 1")
	near(Easing.Get(0.5, "Exponential", "Out"), 1 - 2 ^ -5, 1e-6, "Exponential Out(0.5) = 1 - 2^-5")

	const backC = 1.70158
	near(Easing.Get(0.5, "Back", "In"), 0.25 * ((backC + 1) * 0.5 - backC), 1e-6, "Back In(0.5)")
	near(Easing.Get(0.5, "Back", "Out"), 1 + 0.25 * ((backC + 1) * -0.5 + backC), 1e-6, "Back Out(0.5)")
	near(Easing.Get(0.25, "Back", "InOut"), Easing.Get(0.5, "Back", "In") / 2, 1e-6, "Back InOut(0.25)")

	-- 3. Elastic: exact 0/1 endpoints plus asymmetric interior samples (t = 0.25, 0.75)
	const elasticIn = Easing.Curve("Elastic", "In")
	const elasticOut = Easing.Curve("Elastic", "Out")
	const elasticInOut = Easing.Curve("Elastic", "InOut")
	expect(elasticIn(0) == 0, "Elastic In(0) is exact 0")
	expect(elasticIn(1) == 1, "Elastic In(1) is exact 1")
	expect(elasticOut(0) == 0, "Elastic Out(0) is exact 0")
	expect(elasticOut(1) == 1, "Elastic Out(1) is exact 1")
	near(elasticIn(0.25), (2 ^ -7.5) * cos(6.5 * pi * 0.75), 1e-6, "Elastic In(0.25)")
	near(elasticIn(0.75), (2 ^ -2.5) * cos(6.5 * pi * 0.25), 1e-6, "Elastic In(0.75)")
	near(elasticOut(0.25), 1 - (2 ^ -2.5) * cos(6.5 * pi * 0.25), 1e-6, "Elastic Out(0.25)")
	near(elasticOut(0.75), 1 - (2 ^ -7.5) * cos(6.5 * pi * 0.75), 1e-6, "Elastic Out(0.75)")
	near(elasticInOut(0.25), elasticIn(0.5) / 2, 1e-6, "Elastic InOut(0.25)")
	near(elasticInOut(0.75), (1 + elasticOut(0.5)) / 2, 1e-6, "Elastic InOut(0.75)")

	-- 4. itemKey resolution across tables, Compat EnumItems, and userdata proxies
	near(
		Easing.Curve({ Name = "Quad" }, { Name = "Out" })(0.5),
		0.75,
		1e-6,
		"table style & direction resolve via itemKey"
	)
	near(
		Easing.Curve(Compat.Enum.EasingStyle.Quad, Compat.Enum.EasingDirection.Out)(0.5),
		0.75,
		1e-6,
		"EnumItem style & direction resolve cleanly"
	)
	const styleProxy = newproxy(true)
	getmetatable(styleProxy).__index = { Name = "Cubic" }
	const dirProxy = newproxy(true)
	getmetatable(dirProxy).__index = { Name = "In" }
	near(Easing.Curve(styleProxy, dirProxy)(0.5), 0.125, 1e-6, "userdata style & direction resolve via itemKey")

	expectError(function()
		return Easing.Curve(123 :: any, "In")
	end, "Unknown EasingStyle 123")
	expectError(function()
		return Easing.Curve("Quad", 123 :: any)
	end, "Unknown EasingDirection 123")
end)

test(
	"motion · CFrame 3D angular velocity, quaternion normalization, shortest-path unwrap, and 4-keypoint sequences",
	function()
		const CFrame = Compat.CFrame
		const Color3 = Compat.Color3
		const ColorSequence = Compat.ColorSequence
		const ColorSequenceKeypoint = Compat.ColorSequenceKeypoint
		const NumberSequence = Compat.NumberSequence
		const NumberSequenceKeypoint = Compat.NumberSequenceKeypoint

		const function axisAngleCFrame(ax: number, ay: number, az: number, angle: number): any
			const inv = 1 / math.sqrt(ax * ax + ay * ay + az * az)
			const s = math.sin(angle * 0.5)
			return CFrame.new(0, 0, 0, ax * inv * s, ay * inv * s, az * inv * s, math.cos(angle * 0.5))
		end

		const function expectBasisNear(got: any, want: any, tol: number, label: string)
			near(got.RightVector.X, want.RightVector.X, tol, `{label} Right.X`)
			near(got.RightVector.Y, want.RightVector.Y, tol, `{label} Right.Y`)
			near(got.RightVector.Z, want.RightVector.Z, tol, `{label} Right.Z`)
			near(got.UpVector.X, want.UpVector.X, tol, `{label} Up.X`)
			near(got.UpVector.Y, want.UpVector.Y, tol, `{label} Up.Y`)
			near(got.UpVector.Z, want.UpVector.Z, tol, `{label} Up.Z`)
			near(got.LookVector.X, want.LookVector.X, tol, `{label} Look.X`)
			near(got.LookVector.Y, want.LookVector.Y, tol, `{label} Look.Y`)
			near(got.LookVector.Z, want.LookVector.Z, tol, `{label} Look.Z`)
		end

		-- 1. Zero-angle translation impulse preserves initial oblique rotation
		const initCf = axisAngleCFrame(1, 2, 3, 1.2)
		const transSpring = Interfacer.Spring(initCf, 4, 1)
		transSpring:Impulse(CFrame.new(10, 0, 0))
		advance(1 / 60)
		expect(transSpring:Peek().X > 0, "pure translation impulse moves CFrame position")
		expectBasisNear(transSpring:Peek(), initCf, 1e-4, "pure translation impulse keeps oblique orientation")
		transSpring:Destroy()

		-- 2. Oblique 3D angular velocity matches q_dot = 0.5 * omega * q on soft spring
		const angSpring = Interfacer.Spring(initCf, 0.001, 1)
		const velAngle = 2.0
		const dt = 0.02
		angSpring:SetVelocity(axisAngleCFrame(2, -1, 3, velAngle))
		advance(dt)
		const expectedCf = axisAngleCFrame(2, -1, 3, velAngle * dt) * initCf
		expectBasisNear(angSpring:Peek(), expectedCf, 1e-3, "oblique 3D CFrame angular velocity")
		angSpring:Destroy()

		-- 3. Midpoint quaternion normalization on large oblique rotation & 140-deg Z rotation
		const cfA = axisAngleCFrame(1, 0.5, 0.2, math.rad(20))
		const cfB = axisAngleCFrame(-0.3, 1, 0.8, math.rad(160))
		const normTween = Interfacer.Tween(cfA, info(0.2, "Linear"))
		normTween:Set(cfB)
		advance(0.1)
		const function toQuat(cf: any): (number, number, number, number)
			const axis, angle = cf:ToAxisAngle()
			const s = math.sin(angle * 0.5)
			return axis.X * s, axis.Y * s, axis.Z * s, math.cos(angle * 0.5)
		end
		const ax, ay, az, aw = toQuat(cfA)
		local bx, by, bz, bw = toQuat(cfB)
		if ax * bx + ay * by + az * bz + aw * bw < 0 then
			bx, by, bz, bw = -bx, -by, -bz, -bw
		end
		const mx, my, mz, mw = 0.5 * (ax + bx), 0.5 * (ay + by), 0.5 * (az + bz), 0.5 * (aw + bw)
		const mLen = math.sqrt(mx * mx + my * my + mz * mz + mw * mw)
		const wantMid = CFrame.new(0, 0, 0, mx / mLen, my / mLen, mz / mLen, mw / mLen)
		expectBasisNear(normTween:Peek(), wantMid, 1e-3, "oblique midpoint quaternion normalizes all 4 components")
		normTween:Destroy()

		const zRotStart = CFrame.Angles(0, 0, math.rad(130))
		const zRotEnd = CFrame.Angles(0, 0, math.rad(150))
		const zRotTween = Interfacer.Tween(zRotStart, info(0.2, "Linear"))
		zRotTween:Set(zRotEnd)
		advance(0.1)
		const zMid = zRotTween:Peek()
		expect(zMid.RightVector.X == zMid.RightVector.X, "Z-dominant quaternion norm never yields NaN")
		near(zMid.RightVector.X, math.cos(math.rad(140)), 1e-2, "130->150 deg Z tween passes through 140 deg")
		zRotTween:Destroy()

		-- 4. Shortest-path hemisphere dot product (small opposite Y and Z-dominant arcs) for tween & setCurrent
		const yPos = CFrame.Angles(0, math.rad(12), 0)
		const yNeg = CFrame.Angles(0, math.rad(-4), 0)
		const yTw = Interfacer.Tween(yPos, info(0.2, "Linear"))
		yTw:Set(yNeg)
		advance(0.1)
		expect(yTw:Peek().LookVector.Z < -0.95, "small 12 -> -4 deg Y tween takes short 16 deg arc")
		yTw:Destroy()

		const ySpr = Interfacer.Spring(yPos, 8, 1)
		ySpr:SetCurrent(yNeg)
		advance(0.05)
		expect(ySpr:Peek().LookVector.Z < -0.95, "small 12 -> -4 deg Y setCurrent avoids spurious hemisphere flip")
		ySpr:Destroy()

		const z150 = CFrame.Angles(0, 0, math.rad(150))
		const z170 = CFrame.Angles(0, 0, math.rad(170))
		const zTw = Interfacer.Tween(z150, info(0.2, "Linear"))
		zTw:Set(z170)
		advance(0.1)
		expect(zTw:Peek().RightVector.X < -0.9, "150 -> 170 deg Z tween takes short 20 deg arc")
		zTw:Destroy()

		const zSpr = Interfacer.Spring(z150, 8, 1)
		zSpr:SetCurrent(z170)
		advance(0.05)
		expect(zSpr:Peek().RightVector.X < -0.9, "150 -> 170 deg Z setCurrent avoids spurious hemisphere flip")
		zSpr:Destroy()

		-- 5. 4-keypoint NumberSequence & ColorSequence preserve monotonic prevTime during overshoot
		const nsStart = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0, 0),
			NumberSequenceKeypoint.new(0.1, 0, 0),
			NumberSequenceKeypoint.new(0.5, 0, 0),
			NumberSequenceKeypoint.new(1, 0, 0),
		})
		const nsGoal = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1, 0),
			NumberSequenceKeypoint.new(0.49, 1, 0),
			NumberSequenceKeypoint.new(0.5, 1, 0),
			NumberSequenceKeypoint.new(1, 1, 0),
		})
		const nsSpring = Interfacer.Spring(nsStart, 5, 0.1)
		nsSpring:Set(nsGoal)
		advance(0.1)
		const nsKps = nsSpring:Peek().Keypoints
		expect(
			nsKps[2].Time > 0.5 and nsKps[3].Time >= nsKps[2].Time,
			"4-keypoint NumberSequence clamps interior keypoint times monotonically"
		)
		nsSpring:Destroy()

		const csStart = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)),
			ColorSequenceKeypoint.new(0.1, Color3.new(1, 0, 0)),
			ColorSequenceKeypoint.new(0.5, Color3.new(0, 1, 0)),
			ColorSequenceKeypoint.new(1, Color3.new(0, 0, 1)),
		})
		const csGoal = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)),
			ColorSequenceKeypoint.new(0.49, Color3.new(1, 0, 0)),
			ColorSequenceKeypoint.new(0.5, Color3.new(0, 1, 0)),
			ColorSequenceKeypoint.new(1, Color3.new(0, 0, 1)),
		})
		const csSpring = Interfacer.Spring(csStart, 5, 0.1)
		csSpring:Set(csGoal)
		advance(0.1)
		const csKps = csSpring:Peek().Keypoints
		expect(
			csKps[2].Time > 0.5 and csKps[3].Time >= csKps[2].Time,
			"4-keypoint ColorSequence clamps interior keypoint times monotonically"
		)
		csSpring:Destroy()
	end
)

test("motion · spring settle epsilons, exact target snap, deactivation, and SDR/HDR Color3 lifecycle", function()
	const Color3 = Compat.Color3

	-- 1. Underdamped & overdamped springs respond to velocity from rest and deactivate on settle
	const under = Interfacer.Spring(0, 4, 0.5)
	under:Impulse(50)
	advance(0.02)
	expect(under:Peek() > 0, "underdamped spring wakes on velocity when displacement is 0")
	for _ = 1, 300 do
		if not Motion.Engine.HasActive() then
			break
		end
		advance(1 / 30)
	end
	expect(under:Peek() == 0 and not Motion.Engine.HasActive(), "underdamped spring snaps to exact 0 and sleeps")
	under:Destroy()

	const over = Interfacer.Spring(0, 4, 2)
	over:Impulse(50)
	advance(0.02)
	expect(over:Peek() > 0, "overdamped spring wakes on velocity when displacement is 0")
	for _ = 1, 300 do
		if not Motion.Engine.HasActive() then
			break
		end
		advance(1 / 30)
	end
	expect(over:Peek() == 0 and not Motion.Engine.HasActive(), "overdamped spring snaps to exact 0 and sleeps")
	over:Destroy()

	-- 2. Critically damped spring stepped frame-by-frame snaps to exact target on sleep
	const crit = Interfacer.Spring(0, 4, 1)
	crit:Set(100)
	for _ = 1, 300 do
		if not Motion.Engine.HasActive() then
			break
		end
		advance(1 / 60)
	end
	expect(crit:Peek() == 100 and not Motion.Engine.HasActive(), "settled spring copies exact target and deactivates")
	crit:Destroy()

	-- 3. SDR -> SDR retarget keeps hdr = false so Back overshoot stays clamped in [0, 1]
	const sdrTw = Interfacer.Tween(Color3.new(0, 0, 0), { Time = 0.4, EasingStyle = "Back", EasingDirection = "In" })
	sdrTw:Set(Color3.new(1, 1, 1))
	expect(Motion.NodeToMotion[sdrTw].Hdr == false, "SDR -> SDR retarget keeps hdr = false")
	advance(0.15)
	const backMid = sdrTw:Peek()
	expect(
		backMid.R >= 0 and backMid.G >= 0 and backMid.B >= 0,
		"SDR Back overshoot remains clamped >= 0 when hdr is false"
	)
	sdrTw:Destroy()

	-- 4. HDR -> SDR spring clears hdr when settling normally
	const settleHdr = Interfacer.Spring(Color3.new(2, 0, 0), 8, 1)
	settleHdr:Set(Color3.new(0, 0.5, 0))
	for _ = 1, 200 do
		if not Motion.Engine.HasActive() then
			break
		end
		advance(1 / 30)
	end
	expect(
		not Motion.Engine.HasActive() and Motion.NodeToMotion[settleHdr].Hdr == false,
		"HDR -> SDR spring clears hdr on natural sleep"
	)
	settleHdr:Destroy()

	-- 5. Reactive SDR -> HDR Color3 spring activates hdr and preserves >1 peak
	const cGoal = Interfacer.Signal(Color3.new(0, 0, 0))
	const reactiveHdr = Interfacer.Spring(cGoal, 10, 1)
	flush()
	cGoal:Set(Color3.new(2, 0, 0))
	flush()
	advance(1.5)
	expect(reactiveHdr:Peek().R > 1.5, "reactive SDR -> HDR spring enables hdr and preserves >1 peak")
	reactiveHdr:Destroy()
	cGoal:Destroy()

	-- 6. 0-arg :snap() clears temporary HDR from setCurrent; 1-arg :snap(goal) syncs HDR both ways
	const snapSpr = Interfacer.Spring(Color3.new(0, 0, 0), 4, 1)
	snapSpr:SetCurrent(Color3.new(2, 0, 0))
	expect(Motion.NodeToMotion[snapSpr].Hdr == true, "setCurrent(HDR) enables hdr")
	snapSpr:Snap()
	expect(Motion.NodeToMotion[snapSpr].Hdr == false, "0-arg snap() restores SDR target hdr = false")

	snapSpr:Snap(Color3.new(2, 0, 0))
	expect(
		snapSpr:Peek().R > 1.5 and Motion.NodeToMotion[snapSpr].Hdr == true,
		"1-arg snap(HDR) enables hdr and unpacks unclamped"
	)
	snapSpr:Snap(Color3.new(0, 0.5, 0))
	expect(
		Motion.NodeToMotion[snapSpr].Hdr == false and Motion.NodeToMotion[snapSpr].TargetHdr == false,
		"1-arg snap(SDR) clears hdr and targetHdr"
	)
	snapSpr:Destroy()
end)

test(
	"motion · tween reversing reset, completion HDR/retrigger, delay/zero-duration/repeat cycles, and Clock stepping",
	function()
		const Color3 = Compat.Color3
		const Clock = Interfacer.Clock

		-- 1. Zero-duration infinite reversing tween with non-zero start: order, interpolation, and reversing reset
		const zRev = Interfacer.Tween(5, { Time = 0, RepeatCount = -1, Reverses = true, DelayTime = 0 })
		zRev:Set(15)
		advance(0.01)
		expect(zRev:Peek() == 15, "first zero-duration reversing step lands on target 15 (not start or start+target)")
		advance(0.01)
		expect(zRev:Peek() == 5, "second zero-duration reversing step returns to start 5")
		advance(0.01) -- back at 15, reversing is now true
		expect(zRev:Peek() == 15, "third step lands on 15 with reversing = true")
		zRev:Set(50) -- must reset reversing = false
		advance(0.01)
		expect(zRev:Peek() == 50, "retargeting mid-reverse resets reversing flag so next step lands on new target")
		zRev:Destroy()

		-- 2. Completed reversing tween resets tween.target to start so re-setting the same goal re-triggers
		const revSame = Interfacer.Tween(0, info(0.2, "Linear", "Out", 0, true))
		revSame:Set(10)
		advance(0.5)
		expect(revSame:Peek() == 0 and not Motion.Engine.HasActive(), "reversing tween finishes at 0")
		revSame:Set(10)
		expect(Motion.Engine.HasActive(), "re-setting same goal after reversing completion re-triggers tween")
		advance(0.1)
		near(revSame:Peek(), 5, 1e-2, "re-triggered reversing tween animates forward toward 10")
		revSame:Destroy()

		-- 3. Color3 tween completion updates hdr & targetHdr for non-reversing and reversing transitions
		const hdrToSdr = Interfacer.Tween(Color3.new(2, 0, 0), { Time = 0.2, EasingStyle = "Linear" })
		hdrToSdr:Set(Color3.new(0, 1, 0))
		advance(0.25)
		expect(
			Motion.NodeToMotion[hdrToSdr].Hdr == false and Motion.NodeToMotion[hdrToSdr].TargetHdr == false,
			"non-reversing HDR->SDR tween completion clears hdr and targetHdr"
		)
		hdrToSdr:Destroy()

		const revSdrHdr = Interfacer.Tween(Color3.new(0.5, 0.5, 0.5), {
			Time = 0.1,
			EasingStyle = "Linear",
			Reverses = true,
		})
		revSdrHdr:Set(Color3.new(2, 0, 0))
		advance(0.25)
		expect(
			Motion.NodeToMotion[revSdrHdr].Hdr == false and Motion.NodeToMotion[revSdrHdr].TargetHdr == false,
			"reversing SDR->HDR->SDR tween completion clears hdr and targetHdr"
		)
		revSdrHdr:Destroy()

		const revHdrSdr = Interfacer.Tween(Color3.new(2, 0, 0), {
			Time = 0.1,
			EasingStyle = "Linear",
			Reverses = true,
		})
		revHdrSdr:Set(Color3.new(0, 1, 0))
		advance(0.25)
		expect(
			revHdrSdr:Peek().R > 1.5
				and Motion.NodeToMotion[revHdrSdr].Hdr == true
				and Motion.NodeToMotion[revHdrSdr].TargetHdr == true,
			"reversing HDR->SDR->HDR tween completion preserves start HDR state"
		)
		revHdrSdr:Destroy()

		-- 4. DelayTime returns false from stepTween without calling unpack/writing node
		const delayTw = Interfacer.Tween(0, { Time = 0.2, EasingStyle = "Linear", DelayTime = 0.5 })
		const delayMotion = Motion.NodeToMotion[delayTw]
		local unpackCalls = 0
		const origUnpack = delayMotion.Unpack
		delayMotion.Unpack = function(arr: { number }, m: any)
			unpackCalls += 1
			return origUnpack(arr, m)
		end
		delayTw:Set(100)
		advance(0.2)
		expect(unpackCalls == 0 and delayTw:Peek() == 0, "tween inside DelayTime skips unpack and node writes")
		delayTw:Destroy()

		-- 5. math.huge step: finite RepeatCount=0 completes & deactivates; infinite forward/reversing jump & stay active
		const finHuge = Interfacer.Tween(0, { Time = 1, EasingStyle = "Linear", RepeatCount = 0 })
		finHuge:Set(50)
		advance(math.huge)
		expect(finHuge:Peek() == 50 and not Motion.Engine.HasActive(), "math.huge completes RepeatCount=0 tween")
		finHuge:Destroy()

		const infFwd = Interfacer.Tween(0, { Time = 1, EasingStyle = "Linear", RepeatCount = -1, Reverses = false })
		const infRev = Interfacer.Tween(2, { Time = 1, EasingStyle = "Linear", RepeatCount = -1, Reverses = true })
		infFwd:Set(50)
		infRev:Set(12)
		advance(0.5)
		near(infFwd:Peek(), 25, 1e-2, "infinite forward tween is mid-flight at 25")
		near(infRev:Peek(), 7, 1e-2, "infinite reversing tween is mid-flight at 7")
		advance(math.huge)
		expect(
			infFwd:Peek() == 50 and infRev:Peek() == 2 and Motion.Engine.HasActive(),
			"math.huge moves infinite tweens to final endpoint while keeping them active"
		)
		infFwd:Destroy()
		infRev:Destroy()

		-- 6. Zero-duration finite/infinite delay timing and repeat exhaustion
		const zZero = Interfacer.Tween(0, { Time = 0, RepeatCount = 0, DelayTime = 0 })
		zZero:Set(10)
		advance(0)
		expect(zZero:Peek() == 10 and not Motion.Engine.HasActive(), "zero-duration RepeatCount=0 deactivates")
		zZero:Destroy()

		const zHalf = Interfacer.Tween(0, { Time = 0, RepeatCount = 2, DelayTime = 0.5 })
		zHalf:Set(10)
		advance(0.5) -- initial delay done, 2 repeats * 0.5 = 1.0 remaining
		expect(Motion.Engine.HasActive(), "zero-duration RepeatCount=2 stays active after initial delay")
		advance(1.0) -- exact 2 * 0.5 completes (vs 2 / 0.5 = 4.0)
		expect(
			zHalf:Peek() == 10 and not Motion.Engine.HasActive(),
			"zero-duration RepeatCount=2 finishes at repeats*delay"
		)
		zHalf:Destroy()

		const zAccum = Interfacer.Tween(0, { Time = 0, RepeatCount = 2, DelayTime = 0.9 })
		const zAccumMotion = Motion.NodeToMotion[zAccum]
		zAccum:Set(10)
		advance(0.9) -- elapsed = 0
		expect(
			zAccumMotion.RepeatsLeft == 2 and Motion.Engine.HasActive(),
			"zero-duration repeatsLeft stays 2 at elapsed = 0"
		)
		advance(0.3)
		advance(0.3)
		advance(0.3) -- 0.8999999999999999: within TIME_EPSILON of 0.9 -> consumes 1 cycle
		expect(
			zAccumMotion.RepeatsLeft == 1 and Motion.Engine.HasActive(),
			"zero-duration consumes 1 repeat across 3x0.3 float accumulation"
		)
		advance(0.3)
		advance(0.3)
		advance(0.3) -- completes final repeat within TIME_EPSILON
		expect(not Motion.Engine.HasActive(), "zero-duration completes on final float-accumulated delay")
		zAccum:Destroy()

		const zInfDel = Interfacer.Tween(0, { Time = 0, RepeatCount = -1, DelayTime = 0.9 })
		const zInfMotion = Motion.NodeToMotion[zInfDel]
		zInfDel:Set(10)
		advance(0.9)
		const t0 = zInfMotion.StartTime
		advance(0.4)
		expect(zInfMotion.StartTime == t0, "infinite zero-duration does not advance startTime before delay")
		advance(0.5)
		expect(zInfMotion.StartTime > t0, "infinite zero-duration advances startTime once delay elapses")
		const t1 = zInfMotion.StartTime
		advance(0.3)
		advance(0.3)
		advance(0.3)
		expect(zInfMotion.StartTime > t1, "infinite zero-duration honors TIME_EPSILON on float-accumulated delay")
		zInfDel:Destroy()

		-- 7. Multi-cycle fullCycles skip for finite and infinite repeating tweens
		const finSkip = Interfacer.Tween(0, { Time = 0.2, EasingStyle = "Linear", RepeatCount = 3, DelayTime = 0.2 })
		finSkip:Set(100)
		advance(0.2) -- initial delay done
		advance(0.9) -- skips 2 full cycles (2 * 0.4 = 0.8), lands at 0.1 -> value 50, repeatsLeft = 1
		near(finSkip:Peek(), 50, 1e-2, "finite multi-cycle skip lands at mid-cycle value 50")
		advance(0.55) -- finishes remaining 0.1 + 0.2 delay + 0.2 final leg = 0.5
		expect(
			finSkip:Peek() == 100 and not Motion.Engine.HasActive(),
			"finite multi-cycle skip decrements repeatsLeft"
		)
		finSkip:Destroy()

		const infSkip = Interfacer.Tween(0, { Time = 0.2, EasingStyle = "Linear", RepeatCount = -1, DelayTime = 0.2 })
		infSkip:Set(100)
		advance(0.2)
		advance(0.9)
		near(infSkip:Peek(), 50, 1e-2, "infinite multi-cycle skip lands cleanly at mid-cycle value 50")
		infSkip:Destroy()

		-- 8. Engine.step() with Clock.now() delta, lastClock update, and NaN/negative dt guards
		const wasManual = Clock.IsManual()
		Clock.Manual(true)
		Motion.Motion.Step(0) -- syncs lastClock = Clock.now()
		const clkTw = Interfacer.Tween(0, info(1, "Linear"))
		clkTw:Set(100)
		local preRenderRan = false
		local disconnectPre: (() -> ())? = nil
		disconnectPre = Clock.Connect("PreRender", function()
			if disconnectPre ~= nil then
				disconnectPre()
				disconnectPre = nil
			end
			preRenderRan = true
			Motion.Motion.Step()
			near(clkTw:Peek(), 25, 1e-3, "step() without dt advances by Clock.now() delta")
			Motion.Motion.Step()
			near(clkTw:Peek(), 25, 1e-3, "step() updates lastClock so 0-delta repeat does not double-advance")

			advance(0 / 0)
			near(clkTw:Peek(), 25, 1e-3, "NaN dt does not advance or snap active tween")
			expect(Motion.Engine.HasActive(), "active tween stays active after NaN dt")

			advance(-0.2)
			near(clkTw:Peek(), 25, 1e-3, "negative dt does not rewind active tween")

			clkTw:Destroy()
		end)
		Clock.Step(0.25, 0.25)
		expect(preRenderRan, "PreRender step exercised Engine.step() with manual Clock")
		Clock.Reset()
		Clock.Manual(wasManual)
	end
)

test("motion · pending motion setCurrent/snap/tween dedup, destroyed set/setCurrent, and snap lastGoal", function()
	const Color3 = Compat.Color3
	const ColorSequenceKeypoint = Compat.ColorSequenceKeypoint

	-- 1. Destroyed motion :set() returns goal and :setCurrent() warns without crashing
	const deadSpr = Interfacer.Spring(0, 4, 1)
	deadSpr:Destroy()
	const deadWarnings = env.warnings(function()
		expect(deadSpr:Set(100) == 100, "destroyed motion :set() still returns goal")
		deadSpr:SetCurrent(5)
	end)
	expect(#deadWarnings == 2, "destroyed motion :set() and :setCurrent() each warn cleanly")

	-- 2. Pending spring/tween :setCurrent() handling
	local pendSpr: any = nil
	local pendTw: any = nil
	env.warnings(function()
		pendSpr = Interfacer.Spring(nil :: number?, 4, 1)
		pendTw = Interfacer.Tween(nil :: number?, info(0.2, "Linear"))
	end)
	pendSpr:SetCurrent(42)
	expect(pendSpr:Peek() == 42, "pending spring :setCurrent() updates node value")
	const pendTwWarns = env.warnings(function()
		pendTw:SetCurrent(42)
	end)
	expect(
		#pendTwWarns == 1 and pendTw:Peek() == nil,
		"pending tween :setCurrent() warns and leaves node value unchanged"
	)
	pendSpr:Destroy()
	pendTw:Destroy()

	-- 3. Pending spring :snap(animatable) materializes and animates subsequent retargets
	local snapPend: any = nil
	env.warnings(function()
		snapPend = Interfacer.Spring(nil :: number?, 8, 1)
	end)
	snapPend:Snap(42)
	expect(snapPend:Peek() == 42, "pending spring :snap(42) sets value immediately")
	snapPend:Set(100)
	expect(Motion.Engine.HasActive(), "materialized pending spring animates after :snap(42)")
	advance(0.05)
	expect(snapPend:Peek() > 42 and snapPend:Peek() < 100, "materialized pending spring moves smoothly")
	snapPend:Destroy()
	expect(Motion.NodeToMotion[snapPend] == nil, "destroying materialized pending spring clears NodeToMotion")
	const postDestroyWarns = env.warnings(function()
		snapPend:Set(200)
	end)
	expect(#postDestroyWarns == 1, "writing to destroyed materialized spring warns")

	-- 4. Pending reactive spring rejects non-animatable values and recovers when animatable value arrives
	const dynNil = Interfacer.Signal(nil :: any)
	local nonAnimPend: any = nil
	env.warnings(function()
		nonAnimPend = Interfacer.Spring(dynNil, 8, 1)
	end)
	const badDynWarns = env.warnings(function()
		dynNil:Set("loading")
		flush()
	end)
	expect(
		#badDynWarns >= 1 and string.find(badDynWarns[1], "Cannot animate a string value", 1, true) ~= nil,
		"pending reactive spring rejects non-animatable goal"
	)
	expect(nonAnimPend:Peek() == nil, "pending spring does not store non-animatable value")
	dynNil:Set(10)
	flush()
	expect(nonAnimPend:Peek() == 10, "pending spring materializes once animatable value arrives")
	nonAnimPend:Destroy()
	dynNil:Destroy()

	-- 4b. Pending spring :setCurrent() is preserved on first goal arrival (animating current -> goal), while :snap() overrides it
	local curPend: any = nil
	env.warnings(function()
		curPend = Interfacer.Spring(nil :: number?, 8, 1)
	end)
	const okBadCur, errBadCur = pcall(function()
		curPend:SetCurrent("bad" :: any)
	end)
	expect(
		not okBadCur and string.find(tostring(errBadCur), "Cannot animate a string value", 1, true) ~= nil,
		"pending spring :setCurrent rejects non-animatable value"
	)
	const okBadSet, errBadSet = pcall(function()
		curPend:Set("bad" :: any)
	end)
	expect(
		not okBadSet and string.find(tostring(errBadSet), "Cannot animate a string value", 1, true) ~= nil,
		"pending spring :set rejects non-animatable value"
	)
	curPend:SetCurrent(10)
	expect(curPend:Peek() == 10, "pending spring :setCurrent stores initial value")
	curPend:Set(100)
	expect(
		curPend:Peek() == 10 and Motion.Engine.HasActive(),
		"first goal animates from prior :setCurrent instead of snapping"
	)
	advance(0.05)
	expect(curPend:Peek() > 10 and curPend:Peek() < 100, `pending spring animated mid-flight ({curPend:Peek()})`)
	advance(1.5)
	near(curPend:Peek(), 100, 1e-2, "pending spring settles at goal")
	curPend:Destroy()

	local snapOverridePend: any = nil
	env.warnings(function()
		snapOverridePend = Interfacer.Spring(nil :: number?, 8, 1)
	end)
	snapOverridePend:SetCurrent(10)
	snapOverridePend:Snap(80)
	expect(
		snapOverridePend:Peek() == 80 and not Motion.Engine.HasActive(),
		":snap clears prior pending :setCurrent and snaps directly"
	)
	snapOverridePend:Destroy()

	-- 5. Pending reactive reversing tween animates and deduplicates matching lastGoal
	const tick = Interfacer.Signal(0)
	const pTwGoal = Interfacer.Signal(nil :: number?)
	local pTw: any = nil
	env.warnings(function()
		pTw = Interfacer.Tween(function()
			tick()
			return pTwGoal()
		end, info(0.2, "Linear", "Out", 0, true))
	end)
	pTwGoal:Set(0)
	flush()
	pTwGoal:Set(100)
	flush()
	advance(0.1)
	near(pTw:Peek(), 50, 1e-2, "materialized pending tween animates toward new goal")
	advance(0.4)
	expect(pTw:Peek() == 0 and not Motion.Engine.HasActive(), "materialized reversing tween finishes at 0")
	tick:Set(1)
	flush()
	expect(not Motion.Engine.HasActive(), "materialized pending tween deduplicates unchanged goal against lastGoal")
	pTw:Destroy()
	pTwGoal:Destroy()
	tick:Destroy()

	-- 6. Imperative :set() updates lastGoal so matching reactive goal does not re-trigger completed reversing tween
	const impGoal = Interfacer.Signal(0)
	const impTw = Interfacer.Tween(impGoal, info(0.2, "Linear", "Out", 0, true))
	flush()
	impTw:Set(100)
	advance(0.5)
	expect(impTw:Peek() == 0 and not Motion.Engine.HasActive(), "imperative reversing tween completes at 0")
	impGoal:Set(100)
	flush()
	expect(not Motion.Engine.HasActive(), "reactive goal matching imperative lastGoal does not spuriously re-trigger")
	impTw:Destroy()
	impGoal:Destroy()

	-- 7. :snap(goal) preserves exact goal in lastGoal vs 0-arg :snap() storing unpacked target
	const kpTw = Interfacer.Tween(ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)), info(0.2, "Linear"))
	const hdrKp = ColorSequenceKeypoint.new(0, Color3.new(2, 0, 0))
	kpTw:Snap(hdrKp)
	expect(kpTw:Peek().Value.R <= 1, "ColorSequenceKeypoint unpack clips HDR value to sRGB")
	expect(Motion.NodeToMotion[kpTw].LastGoal == hdrKp, "1-arg snap stores exact snappedGoal in lastGoal")
	const sdrKp = ColorSequenceKeypoint.new(0.5, Color3.new(0, 0.5, 0))
	kpTw:Set(sdrKp)
	kpTw:Snap()
	const snappedUnpacked = kpTw:Peek()
	expect(Motion.NodeToMotion[kpTw].LastGoal == snappedUnpacked, "0-arg snap stores unpacked target in lastGoal")
	kpTw:Destroy()
end)

test(
	"motion · Reverses=true tween under reducedMotion settles at start and pending HDR Color3 spring preserves HDR",
	function()
		const Responsive = Interfacer.Responsive
		const Color3 = Compat.Color3
		const prevFlag = Interfacer.Flags.ReducedMotion
		const prevRm = Responsive.ReducedMotion:Peek()

		-- 1. Reverses=true retarget under active reducedMotion settles at resting start (number + SDR/HDR Color3)
		Interfacer.Flags.ReducedMotion = true
		Responsive.ReducedMotion:Set(true)
		flush()

		const numRev = Interfacer.Tween(10, info(0.4, "Linear", "Out", 0, true))
		numRev:Set(100)
		expect(
			numRev:Peek() == 10 and not Motion.Engine.HasActive(),
			"Reverses=true number tween retarget under reducedMotion settles at start 10"
		)
		numRev:Destroy()

		const sdrRev = Interfacer.Tween(Color3.new(0, 1, 0), info(0.4, "Linear", "Out", 0, true))
		sdrRev:Set(Color3.new(2, 0, 0))
		const sdrVal = sdrRev:Peek()
		expect(
			sdrVal.G > 0.99
				and sdrVal.R < 0.01
				and Motion.NodeToMotion[sdrRev].Hdr == false
				and Motion.NodeToMotion[sdrRev].TargetHdr == false
				and (Motion.NodeToMotion[sdrRev] :: any).StartHdr == false,
			"Reverses=true SDR->HDR tween under reducedMotion settles at SDR start with hdr=false"
		)
		sdrRev:Destroy()

		const hdrRev = Interfacer.Tween(Color3.new(2, 0, 0), info(0.4, "Linear", "Out", 0, true))
		hdrRev:Set(Color3.new(0, 1, 0))
		const hdrVal = hdrRev:Peek()
		expect(
			hdrVal.R > 1.5
				and hdrVal.G < 0.01
				and Motion.NodeToMotion[hdrRev].Hdr == true
				and Motion.NodeToMotion[hdrRev].TargetHdr == true
				and (Motion.NodeToMotion[hdrRev] :: any).StartHdr == true,
			"Reverses=true HDR->SDR tween under reducedMotion settles at HDR start with hdr=true"
		)
		hdrRev:Destroy()

		-- Component-count mismatch under reducedMotion still snaps to new count cleanly
		const nsRev = Interfacer.Tween(
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
			info(0.4, "Linear", "Out", 0, true)
		)
		const ns3 = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.5, 0.5),
			NumberSequenceKeypoint.new(1, 1),
		})
		nsRev:Set(ns3)
		expect(
			#nsRev:Peek().Keypoints == 3 and not Motion.Engine.HasActive(),
			"Reverses=true tween with component count change snaps to new target count"
		)
		nsRev:Destroy()

		-- 2. Mid-flight reducedMotion toggle snaps active Reverses=true tweens back to start (number + Color3 HDR/SDR)
		Responsive.ReducedMotion:Set(false)
		flush()

		const midNum = Interfacer.Tween(10, info(0.4, "Linear", "Out", 0, true))
		midNum:Set(100)
		advance(0.2)
		near(
			midNum:Peek(),
			55,
			1e-2,
			"mid-flight reversing number tween moves toward target before reducedMotion toggle"
		)

		const midHdr = Interfacer.Tween(Color3.new(2, 0, 0), info(0.4, "Linear", "Out", 0, true))
		midHdr:Set(Color3.new(0, 1, 0))
		advance(0.2)

		const midSdr = Interfacer.Tween(Color3.new(0, 1, 0), info(0.4, "Linear", "Out", 0, true))
		midSdr:Set(Color3.new(2, 0, 0))
		advance(0.2)

		Responsive.ReducedMotion:Set(true)
		flush()

		expect(
			midNum:Peek() == 10 and not Motion.Engine.HasActive(),
			"mid-flight reducedMotion toggle snaps Reverses=true number tween back to start 10"
		)
		expect(
			midHdr:Peek().R > 1.5
				and midHdr:Peek().G < 0.01
				and Motion.NodeToMotion[midHdr].Hdr == true
				and Motion.NodeToMotion[midHdr].TargetHdr == true,
			"mid-flight reducedMotion toggle snaps Reverses=true HDR->SDR tween back to HDR start"
		)
		expect(
			midSdr:Peek().G > 0.99
				and midSdr:Peek().R < 0.01
				and Motion.NodeToMotion[midSdr].Hdr == false
				and Motion.NodeToMotion[midSdr].TargetHdr == false,
			"mid-flight reducedMotion toggle snaps Reverses=true SDR->HDR tween back to SDR start"
		)
		midNum:Destroy()
		midHdr:Destroy()
		midSdr:Destroy()

		-- 3. Nil-initialized Color3 spring with prior :setCurrent(hdrColor) transitioning to SDR goal preserves hdr=true
		Responsive.ReducedMotion:Set(false)
		Interfacer.Flags.ReducedMotion = false
		flush()

		local pendingHdr: any = nil
		env.warnings(function()
			pendingHdr = Interfacer.Spring(nil :: Color3?, 4, 1)
		end)
		pendingHdr:SetCurrent(Color3.new(2, 0, 0))
		pendingHdr:Set(Color3.new(0, 1, 0))
		expect(
			Motion.NodeToMotion[pendingHdr].Hdr == true
				and Motion.NodeToMotion[pendingHdr].TargetHdr == false
				and Motion.Engine.HasActive(),
			"nil-initialized Color3 spring with setCurrent(HDR) -> SDR goal keeps hdr=true and targetHdr=false"
		)
		advance(0.01)
		expect(
			pendingHdr:Peek().R > 1,
			`early transition preserves unclamped HDR red channel (got {pendingHdr:Peek().R})`
		)
		for _ = 1, 40 do
			advance(0.1)
		end
		expect(
			not Motion.Engine.HasActive()
				and Motion.NodeToMotion[pendingHdr].Hdr == false
				and pendingHdr:Peek().G > 0.99,
			"pending HDR->SDR Color3 spring clears hdr once settled on SDR goal"
		)
		pendingHdr:Destroy()

		Responsive.ReducedMotion:Set(prevRm)
		Interfacer.Flags.ReducedMotion = prevFlag
		flush()
	end
)

test("motion · abandoned resting springs and tweens collect without ephemeron leaks", function()
	const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
	if type(collect) ~= "function" then
		return
	end
	const weak: { [number]: any } = setmetatable({}, { __mode = "v" }) :: any
	do
		for i = 1, 20 do
			const sp = Interfacer.Spring(i, 10, 1)
			const tw = Interfacer.Tween(i, { Time = 0.05 })
			sp:Set(i + 1)
			tw:Set(i + 1)
			weak[#weak + 1] = sp
			weak[#weak + 1] = tw
		end
		-- Let all springs and tweens settle back to rest without calling :Destroy()
		for _ = 1, 30 do
			advance(0.1)
		end
	end
	collect("collect")
	collect("collect")
	local retained = 0
	for _ in weak do
		retained += 1
	end
	expect.eq(retained, 0, "abandoned resting springs and tweens must be garbage collected")
end)

test("motion · reactive config getter touching another motion does not clobber tempArray", function()
	const otherVec = Interfacer.Spring(vector.create(1, 2, 3), 4)
	const s = Interfacer.Spring(100, function()
		otherVec:Set(vector.create(9, 8, 7))
		return 4
	end)
	expect.eq(s:Peek(), 100, "initial value stays 100")
	s:Impulse(5)
	advance(0.05)
	expect(s:Peek() > 99 and s:Peek() < 105, `spring stays near 100 instead of clobbered value, got {s:Peek()}`)
	s:Destroy()
	otherVec:Destroy()
end)
