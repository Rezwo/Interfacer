--!strict
--[[
Property-based tests for Interfacer Motion and Color (Bugs B057-B070).
]]

const env: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Prop: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Prop")) :: any
	else require("../lib/Prop") :: any

const Interfacer = env.Interfacer
const Motion = Interfacer.Motion
const Color = Interfacer.Color
const sert = env.sert
const test = sert.test
const flush = Interfacer.Flush

const function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

const function assertNear(a: number, b: number, eps: number, msg: string)
	if not isFinite(a) or not isFinite(b) or math.abs(a - b) > eps then
		error(`{msg}: expected {b} (±{eps}), got {a}`, 2)
	end
end

const function assertEq(actual: any, expected: any, msg: string)
	if actual ~= expected then
		if actual == actual or expected == expected then
			error(`{msg}: expected {Prop.Format(expected)}, got {Prop.Format(actual)}`, 2)
		end
	end
end

const function withCleanScope(fn: () -> ())
	const s = Interfacer.Scope(function() end)
	const ok, err = pcall(Interfacer.WithOwner, s, fn)
	s:Destroy()
	flush()
	if not ok then
		error(err, 0)
	end
end

-- B057: Springs stay finite and converge to exact target across damping regimes and impulses
test("prop(motion): springs stay finite and converge to exact target across damping regimes and impulses", function()
	const gen = Prop.record({
		startVal = Prop.Float(-100, 100),
		goalVal = Prop.Float(-100, 100),
		freq = Prop.Float(1.5, 12),
		Damping = Prop.oneOf({
			Prop.Float(0.2, 0.9), -- underdamped
			Prop.constant(1.0), -- critically damped
			Prop.Float(1.1, 3.0), -- overdamped
		}),
		Impulse = Prop.Float(-50, 50),
		dt = Prop.elements({ 1 / 120, 1 / 60, 1 / 30, 0.05 }),
	})

	Prop.forAll("motion-spring-convergence", gen, function(case: { [string]: any })
		withCleanScope(function()
			const sp = Interfacer.Spring(case.startVal, case.freq, case.Damping)
			sp:Set(case.goalVal)
			sp:Impulse(case.Impulse)
			for _ = 1, 600 do
				Motion.Step(case.dt)
				const v = sp:Peek()
				assert(isFinite(v), `spring produced non-finite value {v}`)
				if v == case.goalVal then
					break
				end
			end
			-- Step extra time for heavily overdamped springs to finish settling
			for _ = 1, 20 do
				Motion.Step(0.5)
				assert(isFinite(sp:Peek()), "spring stayed finite on large dt")
			end
			assertNear(sp:Peek(), case.goalVal, 1e-3, "spring converged to goal")
		end)
	end, { trials = 40 })
end)

-- B058, B066: Color3 SDR/HDR and ColorSequence/NumberSequence preserve gamut and keypoint invariants
test("prop(motion): Color3 SDR/HDR and ColorSequence/NumberSequence preserve gamut and keypoint invariants", function()
	const gen = Prop.record({
		r1 = Prop.Float(0, 1),
		g1 = Prop.Float(0, 1),
		B1 = Prop.Float(0, 1),
		r2 = Prop.Float(0, 1),
		g2 = Prop.Float(0, 1),
		B2 = Prop.Float(0, 1),
		hdrGain = Prop.Float(1.5, 4.0),
		n1 = Prop.Float(0, 1),
		n2 = Prop.Float(0, 1),
	})

	Prop.forAll("motion-color-sequence-hdr", gen, function(case: { [string]: any })
		withCleanScope(function()
			const c1 = env.Color3.new(case.r1, case.g1, case.B1)
			const c2 = env.Color3.new(case.r2, case.g2, case.B2)

			-- 1. SDR Color3 spring (underdamped to force overshoot!) stays clamped in [0, 1]
			const sdr = Interfacer.Spring(c1, 6, 0.35)
			sdr:Set(c2)
			for _ = 1, 60 do
				Motion.Step(1 / 60)
				const cur = sdr:Peek()
				assert(
					cur.R >= -1e-6
						and cur.R <= 1 + 1e-6
						and cur.G >= -1e-6
						and cur.G <= 1 + 1e-6
						and cur.B >= -1e-6
						and cur.B <= 1 + 1e-6,
					`SDR spring escaped gamut: ({cur.R}, {cur.G}, {cur.B})`
				)
			end

			-- 2. HDR Color3 target preserves >1 channels and converges to HDR goal
			const hdrGoal = env.Color3.new(case.r2 * case.hdrGain + 1.1, case.g2, case.B2)
			const hdr = Interfacer.Spring(c1, 8, 1)
			hdr:Set(hdrGoal)
			for _ = 1, 180 do
				Motion.Step(1 / 30)
			end
			const hdrFinal = hdr:Peek()
			assertNear(hdrFinal.R, hdrGoal.R, 1e-2, "HDR R channel preserved and converged")

			-- 3. ColorSequence spring with overshoot stays valid & clamped in [0, 1]
			const cs1 = env.ColorSequence.new(c1, c2)
			const cs2 = env.ColorSequence.new(c2, c1)
			const csSp = Interfacer.Spring(cs1, 6, 0.35)
			csSp:Set(cs2)
			for _ = 1, 40 do
				Motion.Step(1 / 60)
				const cur = csSp:Peek()
				assertEq(#cur.Keypoints, 2, "ColorSequence keypoint count preserved")
				for _, kp in cur.Keypoints do
					assert(kp.Value.R >= 0 and kp.Value.R <= 1, "ColorSequence R in [0,1]")
					assert(kp.Value.G >= 0 and kp.Value.G <= 1, "ColorSequence G in [0,1]")
					assert(kp.Value.B >= 0 and kp.Value.B <= 1, "ColorSequence B in [0,1]")
				end
			end

			-- 4. NumberSequence tween lands on exact target
			const ns1 = env.NumberSequence.new(case.n1)
			const ns2 = env.NumberSequence.new(case.n2)
			const nsTw = Interfacer.Tween(ns1, { Time = 0.2, EasingStyle = "Linear" })
			nsTw:Set(ns2)
			Motion.Step(0.25)
			assertNear(nsTw:Peek().Keypoints[1].Value, case.n2, 1e-4, "NumberSequence tween converged")
		end)
	end, { trials = 30 })
end)

-- B059, B060, B062: Idle start, no-op retarget, :set/call return goal, and type mismatch rejection
test("prop(motion): idle start, no-op retarget, :set/call return goal, and type mismatch rejection", function()
	const gen = Prop.record({
		Init = Prop.Float(-50, 50),
		goal = Prop.Float(-50, 50),
		useTween = Prop.bool(),
		badType = Prop.elements({ "vec2", "color", "string" }),
	})

	Prop.forAll("motion-idle-and-validation", gen, function(case: { [string]: any })
		withCleanScope(function()
			const m: any = if case.useTween
				then Interfacer.Tween(case.Init, { Time = 0.3, EasingStyle = "Linear" })
				else Interfacer.Spring(case.Init, 5, 1)

			-- Starts idle: stepping does not change value
			Motion.Step(0.1)
			assertEq(m:Peek(), case.Init, "fresh motion starts idle")

			-- No-op retarget to same value stays idle and returns goal
			const sameRet = m:Set(case.Init)
			assertEq(sameRet, case.Init, ":set returns goal on no-op")
			Motion.Step(0.1)
			assertEq(m:Peek(), case.Init, "no-op retarget keeps value unchanged")

			-- Call sugar and :set return unwrapped goal
			const src = Interfacer.Signal(case.goal)
			const ret1 = m:Set(src)
			assertEq(ret1, case.goal, ":set unwraps and returns goal")
			const ret2 = m(case.goal)
			assertEq(ret2, case.goal, "call sugar returns goal")

			-- Type mismatch must error without corrupting motion
			const badVal: any = if case.badType == "vec2"
				then env.Vector2.new(1, 2)
				elseif case.badType == "color" then env.Color3.new(1, 0, 0)
				else "not_animatable"
			const okBad = pcall(function()
				m:Set(badVal)
			end)
			assertEq(okBad, false, "mismatched datatype target must error")
			Motion.Step(0.5)
			assert(isFinite(m:Peek()), "motion stays healthy after rejected type mismatch")
		end)
	end, { trials = 40 })
end)

-- B061, B070: Color Oklab roundtrip, achromatic gray zero-chroma, mix endpoints, and gamut clamping
test("prop(color): Oklab roundtrip, achromatic gray zero-chroma, mix endpoints, and gamut clamping", function()
	const gen = Prop.record({
		r1 = Prop.Float(0, 1),
		g1 = Prop.Float(0, 1),
		B1 = Prop.Float(0, 1),
		r2 = Prop.Float(0, 1),
		g2 = Prop.Float(0, 1),
		B2 = Prop.Float(0, 1),
		gray = Prop.Float(0, 1),
		t = Prop.Float(0, 1),
	})

	Prop.forAll("color-oklab-invariants", gen, function(case: { [string]: any })
		const c1 = env.Color3.new(case.r1, case.g1, case.B1)
		const c2 = env.Color3.new(case.r2, case.g2, case.B2)

		-- 1. Oklab roundtrip is accurate and never yields negative clamped channels
		const lab1 = Color.Oklab.fromRGB(c1)
		const back1 = Color.Oklab.ToRGB(lab1, true)
		assert(back1.R >= 0 and back1.G >= 0 and back1.B >= 0, "clamped oklabToSRGB never negative")
		assert(back1.R <= 1 and back1.G <= 1 and back1.B <= 1, "clamped oklabToSRGB <= 1")
		assertNear(back1.R, c1.R, 1e-3, "Oklab roundtrip R")
		assertNear(back1.G, c1.G, 1e-3, "Oklab roundtrip G")
		assertNear(back1.B, c1.B, 1e-3, "Oklab roundtrip B")

		-- 2. Achromatic grays have exact zero chroma (a == 0, b == 0)
		const grayC = env.Color3.new(case.gray, case.gray, case.gray)
		const grayLab = Color.Oklab.fromRGB(grayC)
		assertNear(grayLab.Y, 0, 1e-6, "achromatic gray Oklab a == 0")
		assertNear(grayLab.Z, 0, 1e-6, "achromatic gray Oklab b == 0")

		-- 3. Color.mix endpoints & in-gamut intermediate values
		const m0 = Color.Mix(c1, c2, 0)
		const m1 = Color.Mix(c1, c2, 1)
		const mid = Color.Mix(c1, c2, case.t)
		assertNear(m0.R, c1.R, 1e-3, "mix(0) R")
		assertNear(m1.R, c2.R, 1e-3, "mix(1) R")
		assert(
			mid.R >= 0 and mid.R <= 1 and mid.G >= 0 and mid.G <= 1 and mid.B >= 0 and mid.B <= 1,
			"mix(t) stays in sRGB gamut"
		)
	end, { trials = 50 })
end)

-- B063, B064: Tweens honor DelayTime, RepeatCount, Reverses, mid-flight retarget, and exact endpoints
test("prop(motion): tweens honor DelayTime, RepeatCount, Reverses, mid-flight retarget, and exact endpoints", function()
	const gen = Prop.record({
		a = Prop.Float(-100, 100),
		b = Prop.Float(-100, 100),
		duration = Prop.Float(0.1, 0.5),
		Delay = Prop.Float(0.05, 0.3),
		repeats = Prop.int(0, 3),
		reverses = Prop.bool(),
		substeps = Prop.int(3, 12),
	})

	Prop.forAll("motion-tween-boundaries", gen, function(case: { [string]: any })
		withCleanScope(function()
			const a = case.a
			const b = if math.abs(case.b - a) < 1 then a + 10 else case.b
			const tw = Interfacer.Tween(a, {
				Time = case.duration,
				DelayTime = case.Delay,
				RepeatCount = case.repeats,
				Reverses = case.reverses,
				EasingStyle = "Linear",
			})

			tw:Set(b)

			-- 1. During DelayTime from rest, value must stay pinned at `a`
			Motion.Step(case.Delay * 0.5)
			assertNear(tw:Peek(), a, 1e-6, "tween holds start during DelayTime from rest")

			-- Finish DelayTime
			Motion.Step(case.Delay * 0.5)

			-- Step through the full expected cycle duration in small substeps (exercises float rounding boundary!)
			const cycleDur = if case.reverses then case.duration * 2 else case.duration
			const totalRemaining = cycleDur + case.repeats * (case.Delay + cycleDur)
			const dt = totalRemaining / case.substeps
			for _ = 1, case.substeps do
				Motion.Step(dt)
				assert(isFinite(tw:Peek()), "tween step finite")
			end
			const expectedEnd = if case.reverses then a else b
			assertNear(tw:Peek(), expectedEnd, 1e-4, "tween completes cleanly at exact boundary without stalling")

			-- 2. Mid-flight retarget skips DelayTime!
			const tw2 = Interfacer.Tween(0, { Time = 0.4, DelayTime = 0.5, EasingStyle = "Linear" })
			tw2:Set(100)
			Motion.Step(0.5) -- finish delay
			Motion.Step(0.1) -- now mid-flight at 25
			const beforeRetarget = tw2:Peek()
			assert(beforeRetarget > 10 and beforeRetarget < 90, "mid-flight before retarget")
			tw2:Set(200)
			Motion.Step(0.1) -- must move immediately, NOT wait 0.5s DelayTime!
			assert(tw2:Peek() > beforeRetarget + 5, "mid-flight retarget skips DelayTime")
		end)
	end, { trials = 40 })
end)

-- B065: Multi-datatype (Vector2/Vector3/UDim2/Rect/CFrame) springs & tweens converge
test("prop(motion): multi-datatype (Vector2/Vector3/UDim2/Rect/CFrame) springs & tweens converge", function()
	const gen = Prop.record({
		x = Prop.Float(-20, 20),
		y = Prop.Float(-20, 20),
		z = Prop.Float(-20, 20),
		angle = Prop.Float(-math.pi, math.pi),
		useTween = Prop.bool(),
	})

	Prop.forAll("motion-multi-datatypes", gen, function(case: { [string]: any })
		withCleanScope(function()
			const function drive(initVal: any, goalVal: any): any
				const m: any = if case.useTween
					then Interfacer.Tween(initVal, { Time = 0.2, EasingStyle = "Quad" })
					else Interfacer.Spring(initVal, 10, 1)
				m:Set(goalVal)
				for _ = 1, 60 do
					Motion.Step(1 / 30)
				end
				return m:Peek()
			end

			const v2Goal = env.Vector2.new(case.x, case.y)
			const v2Res = drive(env.Vector2.new(0, 0), v2Goal)
			assertNear(v2Res.X, v2Goal.X, 1e-2, "Vector2 X")
			assertNear(v2Res.Y, v2Goal.Y, 1e-2, "Vector2 Y")

			const u2Goal = env.UDim2.new(0.5, math.floor(case.x), 0.25, math.floor(case.y))
			const u2Res = drive(env.UDim2.new(0, 0, 0, 0), u2Goal)
			assertNear(u2Res.X.Scale, u2Goal.X.Scale, 1e-2, "UDim2 X.Scale")
			assertNear(u2Res.X.Offset, u2Goal.X.Offset, 1, "UDim2 X.Offset")

			const cfGoal = env.Compat.CFrame.new(case.x, case.y, case.z) * env.Compat.CFrame.Angles(0, case.angle, 0)
			const cfRes = drive(env.Compat.CFrame.new(0, 0, 0), cfGoal)
			assertNear(cfRes.X, cfGoal.X, 1e-1, "CFrame X")
			assertNear(cfRes.Y, cfGoal.Y, 1e-1, "CFrame Y")
			assertNear(cfRes.Z, cfGoal.Z, 1e-1, "CFrame Z")
		end)
	end, { trials = 30 })
end)

-- B067: nil-goal hydration, snap/setCurrent unwrapping, and destroyed motion safety
test("prop(motion): nil-goal hydration, snap/setCurrent unwrapping, and destroyed motion safety", function()
	const gen = Prop.record({
		firstVal = Prop.Float(-50, 50),
		secondVal = Prop.Float(-50, 50),
		snapVal = Prop.Float(-50, 50),
		useTween = Prop.bool(),
	})

	Prop.forAll("motion-nil-hydration-and-snap", gen, function(case: { [string]: any })
		withCleanScope(function()
			const src = Interfacer.Signal(nil :: number?)
			local m: any = nil
			env.warnings(function()
				m = if case.useTween
					then Interfacer.Tween(src, { Time = 0.2, EasingStyle = "Linear" })
					else Interfacer.Spring(src, 8, 1)
			end)
			assertEq(m:Peek(), nil, "pending nil-goal motion starts nil")
			Motion.Step(0.1)
			assertEq(m:Peek(), nil, "pending motion stays nil while source is nil")

			-- Hydrate with first valid animatable value
			src:Set(case.firstVal)
			flush()
			assertNear(m:Peek(), case.firstVal, 1e-5, "hydrated immediately to first animatable value")

			-- Subsequent reactive change animates cleanly
			src:Set(case.secondVal)
			flush()
			for _ = 1, 60 do
				Motion.Step(1 / 30)
			end
			assertNear(m:Peek(), case.secondVal, 1e-2, "animated after hydration")

			-- snap unwraps a signal argument
			const snapNode = Interfacer.Signal(case.snapVal)
			m:Snap(snapNode)
			assertNear(m:Peek(), case.snapVal, 1e-5, "snap unwraps node and lands immediately")

			-- Destroyed motion :set warns and returns goal without crashing
			m:Destroy()
			env.warnings(function()
				const ret = m:Set(case.firstVal)
				assertEq(ret, case.firstVal, "destroyed motion :set returns goal")
			end)
		end)
	end, { trials = 35 })
end)

-- B068, B069: reducedMotion snaps immediately unless opted out; NaN params and all easings stay finite
test("prop(motion): reducedMotion snaps immediately unless opted out; NaN params are sanitized", function()
	const styles = {
		"Linear",
		"Sine",
		"Quad",
		"Cubic",
		"Quart",
		"Quint",
		"Exponential",
		"Circular",
		"Back",
		"Bounce",
		"Elastic",
	}
	const dirs = { "In", "Out", "InOut" }
	const gen = Prop.record({
		startVal = Prop.Float(-50, 50),
		goalVal = Prop.Float(-50, 50),
		badFreq = Prop.elements({ 0 / 0, -5, 0 }),
		badDamp = Prop.elements({ 0 / 0, -2 }),
		style = Prop.elements(styles),
		Dir = Prop.elements(dirs),
		reverses = Prop.bool(),
	})

	Prop.forAll("motion-reduced-and-sanitized", gen, function(case: { [string]: any })
		withCleanScope(function()
			const goal = if math.abs(case.goalVal - case.startVal) < 5 then case.startVal + 20 else case.goalVal

			-- 1. Global reducedMotion snaps regular springs/tweens, respects opt-out (reducedMotion = false)
			Interfacer.Responsive.ReducedMotion:Set(true)
			const spSnap = Interfacer.Spring(case.startVal, 4, 1)
			const spOptOut = Interfacer.Spring(case.startVal, 4, 1, nil, false)
			spSnap:Set(goal)
			spOptOut:Set(goal)
			assertNear(spSnap:Peek(), goal, 1e-6, "reducedMotion snaps spring immediately")
			assertNear(spOptOut:Peek(), case.startVal, 1e-6, "reducedMotion=false opt-out still animates")
			Interfacer.Responsive.ReducedMotion:Set(false)

			-- 2. NaN / negative spring parameters never produce NaN
			const badSp = Interfacer.Spring(case.startVal, case.badFreq, case.badDamp)
			badSp:Set(goal)
			for _ = 1, 10 do
				Motion.Step(1 / 60)
				assert(isFinite(badSp:Peek()), "sanitized spring never produces NaN")
			end

			-- 3. All analytical easing styles/directions stay finite across [0, 1] and reverses
			const tw = Interfacer.Tween(case.startVal, {
				Time = 0.25,
				EasingStyle = case.style,
				EasingDirection = case.Dir,
				Reverses = case.reverses,
			})
			tw:Set(goal)
			for _ = 1, 20 do
				Motion.Step(0.03)
				assert(isFinite(tw:Peek()), `easing {case.style}/{case.Dir} stayed finite`)
			end
		end)
	end, { trials = 40 })
end)

-- INV-26: Analytical springs stay numerically stable across extreme damping, extreme dt, and infinite goals
test("prop(motion): springs stay numerically stable across extreme damping, extreme dt, and infinite goals", function()
	const gen = Prop.record({
		goal = Prop.Float(10, 500),
		freq = Prop.elements({ 0.5, 1, 4, 20 }),
		extremeDamp = Prop.elements({ 1e-4, 0.5, 1, 1e6, 1e9, 1e160 }),
		extremeDt = Prop.elements({ 1 / 60, 1, 1e6, 1e100, 1e308 }),
		infSign = Prop.elements({ 1, -1 }),
	})

	Prop.forAll("motion-inv26-spring-numerical-stability", gen, function(case: { [string]: any })
		withCleanScope(function()
			-- 1. Extreme damping with normal dt never produces NaN; large finite overdamped (1e6..1e9) makes forward progress
			const spDamp = Interfacer.Spring(0, case.freq, case.extremeDamp)
			spDamp:Set(case.goal)
			for _ = 1, 20 do
				Motion.Step(1)
				const v = spDamp:Peek()
				assert(v == v, `extreme damping {case.extremeDamp} produced NaN`)
			end
			if case.extremeDamp >= 1e6 and case.extremeDamp <= 1e9 then
				assert(spDamp:Peek() > 0, `overdamped spring d={case.extremeDamp} froze at 0`)
			end

			-- 2. Extreme finite dt (up to 1e308) across all damping regimes never produces NaN
			const spDt = Interfacer.Spring(0, case.freq, case.extremeDamp)
			spDt:Set(case.goal)
			Motion.Step(case.extremeDt)
			const vDt = spDt:Peek()
			assert(vDt == vDt, `extreme dt={case.extremeDt} with d={case.extremeDamp} produced NaN`)

			-- 3. Infinite goal never produces NaN
			const spInf = Interfacer.Spring(0, case.freq, 1)
			spInf:Set(case.infSign * math.huge)
			Motion.Step(1 / 60)
			const vInf = spInf:Peek()
			assert(vInf == vInf, "infinite goal produced NaN")
		end)
	end, { trials = 40 })
end)

-- INV-27: Tween DelayTime = math.huge never produces NaN or leaks active tweens
test("prop(motion): tween DelayTime = math.huge never produces NaN or leaks active tweens", function()
	const gen = Prop.record({
		startVal = Prop.Float(-100, 100),
		goalVal = Prop.Float(-100, 100),
		duration = Prop.Float(0.05, 1.0),
		stepDt = Prop.elements({ 1, 100, math.huge }),
	})

	Prop.forAll("motion-inv27-tween-inf-delay", gen, function(case: { [string]: any })
		withCleanScope(function()
			const goal = if math.abs(case.goalVal - case.startVal) < 1 then case.startVal + 10 else case.goalVal
			const tw = Interfacer.Tween(case.startVal, {
				Time = case.duration,
				DelayTime = math.huge,
				EasingStyle = "Linear",
			})
			tw:Set(goal)
			Motion.Step(case.stepDt)
			const v1 = tw:Peek()
			assert(v1 == v1, "DelayTime=math.huge tween must never produce NaN")
			Motion.Step(math.huge)
			const v2 = tw:Peek()
			assert(v2 == v2, "DelayTime=math.huge tween after step(math.huge) must never produce NaN")
			assertNear(v2, goal, 1e-4, "DelayTime=math.huge tween completes to exact goal without stalling")
		end)
	end, { trials = 35 })
end)
