--!strict
--[[
Property-based tests for Interfacer Clock, Async, Layout, and Responsive (Bugs B108-B121).
]]

const env: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Prop: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Prop")) :: any
	else require("../lib/Prop") :: any

const Interfacer = env.Interfacer
const Clock = Interfacer.Clock
const Responsive = Interfacer.Responsive
const sert = env.sert
const test = sert.test
const flush = Interfacer.Flush

const function assertEq(actual: any, expected: any, msg: string)
	if actual ~= expected then
		if actual == actual or expected == expected then
			error(`{msg}: expected {Prop.Format(expected)}, got {Prop.Format(actual)}`, 2)
		end
	end
end

const function assertNear(a: number, b: number, eps: number, msg: string)
	if a ~= a or b ~= b or math.abs(a - b) > eps then
		error(`{msg}: expected {b} (±{eps}), got {a}`, 2)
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

const function withManualClock(fn: () -> ())
	env.Reset()
	if not Clock.IsManual() then
		Clock.Manual(true)
		Clock.Reset()
	end
	const ok, err = pcall(fn)
	env.Reset()
	if not ok then
		error(err, 0)
	end
end

-- B108, B110: Clock min-heap timer ordering, FIFO tie-breaking, cancellation, and thread rescheduling
test("prop(clock): min-heap timer ordering, FIFO tie-breaking, cancellation, and thread rescheduling", function()
	const timerGen = Prop.record({
		Delay = Prop.oneOf({
			Prop.constant(0),
			Prop.constant(-1),
			Prop.constant(0 / 0),
			Prop.Float(0.01, 0.5),
		}),
		Cancel = Prop.bool(0.25),
	})
	const gen = Prop.record({
		timers = Prop.array(timerGen, 2, 14),
		stepSize = Prop.elements({ 0.02, 0.05, 0.1 }),
		rescheduleDelay = Prop.Float(0.05, 0.3),
	})

	Prop.forAll("clock-heap-ordering-and-reschedule", gen, function(case: { [string]: any })
		withManualClock(function()
			const baseNow = Clock.Now()
			const fired: { { Id: number, Due: number, firedAt: number } } = {}
			const expectedCount = { n = 0 }

			for id, spec in case.timers do
				const normDelay = if spec.Delay == spec.Delay and spec.Delay > 0 then spec.Delay else 0
				const due = baseNow + normDelay
				const th = Clock.Delay(spec.Delay, function()
					table.insert(fired, { Id = id, Due = due, firedAt = Clock.Now() })
				end)
				if spec.Cancel then
					Clock.Cancel(th)
				else
					expectedCount.n += 1
				end
			end

			-- Rescheduling the SAME thread supersedes its prior timer (B108)
			local reschedRuns = 0
			const sharedThread = coroutine.create(function(tag: string)
				reschedRuns += 1
				assertEq(tag, "second", "rescheduled thread must receive latest args")
			end)
			Clock.Delay(0.01, sharedThread, "first")
			Clock.Delay(case.rescheduleDelay, sharedThread, "second")

			-- Step monotonically
			local prevNow = Clock.Now()
			for _ = 1, 40 do
				Clock.Step(case.stepSize)
				const curNow = Clock.Now()
				assert(curNow >= prevNow, "Clock.now() must be monotonically non-decreasing")
				prevNow = curNow
			end

			assertEq(#fired, expectedCount.n, "exact non-cancelled timer count fired")
			assertEq(reschedRuns, 1, "rescheduled thread ran exactly once")

			-- Verify non-decreasing (due, id) firing order (min-heap + FIFO tie-breaking)
			for i = 2, #fired do
				const a, b = fired[i - 1], fired[i]
				assert(
					a.Due < b.Due + 1e-9 or (math.abs(a.Due - b.Due) <= 1e-9 and a.Id < b.Id),
					`out-of-order timer firing: ({a.Due},#{a.Id}) before ({b.Due},#{b.Id})`
				)
			end
		end)
	end, { trials = 35 })
end)

-- B109: Frame listeners survive mid-frame disconnect and reset aborts cleanly
test("prop(clock): frame listeners survive mid-frame disconnect and reset aborts cleanly", function()
	const gen = Prop.record({
		ListenerCount = Prop.int(3, 8),
		selfKillIdx = Prop.int(1, 8),
		siblingKillIdx = Prop.int(1, 8),
	})

	Prop.forAll("clock-frame-listener-disconnect", gen, function(case: { [string]: any })
		withManualClock(function()
			const n = case.ListenerCount
			const selfIdx = ((case.selfKillIdx - 1) % n) + 1
			const sibIdx = ((case.siblingKillIdx - 1) % n) + 1
			const stops: { () -> () } = {}
			const hits: { number } = table.create(n, 0)

			for i = 1, n do
				stops[i] = Clock.Connect("Heartbeat", function()
					hits[i] += 1
					if i == selfIdx then
						stops[i]()
					elseif i == sibIdx and sibIdx < n then
						stops[sibIdx + 1]()
					end
				end)
			end

			Clock.Step(1 / 60)
			Clock.Step(1 / 60)

			-- Surviving listeners (neither selfIdx nor killed sibling) must have run on BOTH frames!
			for i = 1, n do
				const killedAsSibling = (sibIdx < n and i == sibIdx + 1 and sibIdx ~= selfIdx)
				if not killedAsSibling and i == selfIdx then
					assertEq(hits[i], 1, "self-disconnecting listener ran once")
				elseif not killedAsSibling then
					assertEq(hits[i], 2, `surviving listener {i} never skipped by mid-frame disconnect`)
				end
			end

			-- Reset drops all pending timers & listeners cleanly
			local afterReset = false
			Clock.Delay(0.01, function()
				afterReset = true
			end)
			Clock.Reset()
			Clock.Step(1)
			assertEq(afterReset, false, "Clock.reset cancels all pending timers")
		end)
	end, { trials = 35 })
end)

-- B111: Clock.slot supersedes active timers, preserves variadics, and cleans up on dispose/reset
test("prop(clock): slot supersedes active timers, preserves variadics, and cleans up on dispose/reset", function()
	const gen = Prop.record({
		ops = Prop.Actions(
			Prop.record({
				Kind = Prop.elements({ "delay", "defer", "cancel", "step" }),
				Val = Prop.int(1, 100),
				dt = Prop.Float(0.05, 0.2),
			}),
			3,
			14
		),
	})

	Prop.forAll("clock-slot-lifecycle", gen, function(case: { [string]: any })
		withManualClock(function()
			withCleanScope(function()
				const slot = Clock.Slot()
				local lastA: number? = nil
				local lastB: string? = nil
				local pendingVal: number? = nil
				local fires = 0

				for _, op in case.ops do
					if op.Kind == "delay" then
						pendingVal = op.Val
						slot.Delay(0.1, function(a: number, b: string)
							fires += 1
							lastA, lastB = a, b
							pendingVal = nil
						end, op.Val, `v{op.Val}`)
						assertEq(slot.Active(), true, "slot.active() true after delay")
					elseif op.Kind == "defer" then
						pendingVal = op.Val
						slot.Defer(function(a: number, b: string)
							fires += 1
							lastA, lastB = a, b
							pendingVal = nil
						end, op.Val, `v{op.Val}`)
						assertEq(slot.Active(), true, "slot.active() true after defer")
					elseif op.Kind == "cancel" then
						slot.Cancel()
						pendingVal = nil
						assertEq(slot.Active(), false, "slot.active() false after cancel")
					elseif op.Kind == "step" then
						const expected = pendingVal
						Clock.Step(0.15)
						if expected ~= nil then
							assertEq(lastA, expected, "slot delivered latest variadic arg 1")
							assertEq(lastB, `v{expected}`, "slot delivered latest variadic arg 2")
						end
						assertEq(slot.Active(), false, "slot inactive after firing")
					end
				end

				slot:Destroy()
				assertEq(slot.Active(), false, "slot inactive after Destroy")
				assert(fires >= 0, "fires valid")
			end)
		end)
	end, { trials = 35 })
end)

-- B112, B113, B114: Async lifecycle state machine resists races, gates, mutate, pre-flush dedup, and destroy
test("prop(async): lifecycle state machine resists races, gates, mutate, pre-flush dedup, and destroy", function()
	const gen = Prop.record({
		preFlushOp = Prop.elements({ "none", "refetch", "mutate" }),
		initInput = Prop.oneOf({ Prop.int(1, 10) :: any, Prop.constant(0 / 0) :: any }),
		Actions = Prop.Actions(
			Prop.record({
				Kind = Prop.elements({
					"setSrc",
					"gateOff",
					"mutate",
					"mutateNil",
					"refetch",
					"resolveOldest",
					"resolveNewest",
					"failNewest",
				}),
				Val = Prop.int(1, 50),
			}),
			3,
			15
		),
	})

	Prop.forAll("async-lifecycle-fsm", gen, function(case: { [string]: any })
		env.Reset()
		withCleanScope(function()
			const src = Interfacer.Signal(case.initInput)
			const secret = Interfacer.Signal(0) -- read inside fetcher must NOT be tracked!
			const pending: { { Id: number, resume: (boolean, any) -> () } } = {}
			local fetchCount = 0

			const res = Interfacer.Async(src, function(input: any): any
				fetchCount += 1
				const myId = fetchCount
				const _ = secret() -- must be untracked (B113)
				assertEq(Interfacer.IsTracking(), false, "fetcher runs untracked")
				assertEq(Interfacer.GetOwner(), nil, "fetcher runs ownerless (isolated)")
				const thread = coroutine.running()
				table.insert(pending, {
					Id = myId,
					resume = function(ok: boolean, val: any)
						if coroutine.status(thread) == "suspended" then
							coroutine.resume(thread, ok, val)
						end
					end,
				})
				const okRes, payload = coroutine.yield()
				if not okRes then
					error(payload)
				end
				return payload
			end)

			-- Pre-flush refetch/mutate must deduplicate against initial flush run (B113)
			if case.preFlushOp == "refetch" then
				res:Refetch()
				assertEq(fetchCount, 1, "pre-flush refetch started 1 fetch")
				flush()
				assertEq(fetchCount, 1, "initial flush deduplicated pre-flush refetch (including NaN)")
			elseif case.preFlushOp == "mutate" then
				res:Mutate(999)
				flush()
				assertEq(fetchCount, 0, "initial flush deduplicated pre-flush mutate")
				assertEq(res.Data:Peek(), 999, "pre-flush mutate data kept")
			else
				flush()
			end

			-- Mutating untracked signal read in fetcher must NOT re-trigger fetch
			const beforeSecret = fetchCount
			secret:Set(42)
			flush()
			assertEq(fetchCount, beforeSecret, "fetcher reads are never tracked")

			for _, act in case.Actions do
				if act.Kind == "setSrc" then
					src:Set(act.Val)
					flush()
				elseif act.Kind == "gateOff" then
					src:Set(false :: any)
					flush()
					assertEq(res.Loading:Peek(), false, "gating off clears loading")
					assertEq(res.Error:Peek(), nil, "gating off clears error")
				elseif act.Kind == "mutate" then
					res:Mutate(act.Val)
					assertEq(res.Data:Peek(), act.Val, "mutate sets data")
					assertEq(res.Loading:Peek(), false, "mutate clears loading")
					assertEq(res.State:Peek(), "ready", "mutate sets state=ready")
				elseif act.Kind == "mutateNil" then
					res:Mutate(nil)
					assertEq(res.Data:Peek(), nil, "mutate(nil) clears data")
					assertEq(res.Loading:Peek(), false, "mutate(nil) clears loading")
					assertEq(res.Error:Peek(), nil, "mutate(nil) clears error")
				elseif act.Kind == "refetch" then
					res:Refetch()
				elseif act.Kind == "resolveOldest" and #pending > 0 then
					const item = table.remove(pending, 1)
					if item ~= nil then
						const snapData = res.Data:Peek()
						const isStale = item.Id < fetchCount
						item.resume(true, act.Val)
						if isStale then
							assertEq(res.Data:Peek(), snapData, "stale resolution must never overwrite data")
						end
					end
				elseif act.Kind == "resolveNewest" and #pending > 0 then
					const item = table.remove(pending)
					if item ~= nil then
						item.resume(true, act.Val)
					end
				elseif act.Kind == "failNewest" and #pending > 0 then
					const item = table.remove(pending)
					if item ~= nil then
						item.resume(false, "fetch_err")
					end
				end
			end

			-- Destroy turns refetch, mutate, and in-flight resolutions into safe no-ops (B112, B114)
			const countAtDestroy = fetchCount
			res:Destroy()
			res:Destroy() -- idempotent
			res:Refetch()
			res:Mutate(12345)
			for _, item in pending do
				item.resume(true, 99999)
			end
			src:Set(777)
			flush()
			assertEq(fetchCount, countAtDestroy, "no fetches after Destroy")
			assertEq(res.Data:Peek(), nil, "post-Destroy node reads return nil")
		end)
	end, { trials = 35 })
end)

-- B115, B117: Layout list/grid axis alignment and flex config resolution hold under reactive updates
test("prop(layout): list/grid axis alignment and flex config resolution hold under reactive updates", function()
	const gen = Prop.record({
		dirs = Prop.array(Prop.elements({ "x", "y" }), 2, 5),
		Align = Prop.elements({ "start", "center", "end" }),
		Justify = Prop.elements({ "start", "center", "end" }),
		Grow = Prop.Float(0, 4),
		Shrink = Prop.Float(0, 4),
		pinH = Prop.Optional(Prop.elements({ "start", "center", "end" }), 0.5),
	})

	const H_MAP: { [string]: any } = {
		start = env.Enum.HorizontalAlignment.Left,
		center = env.Enum.HorizontalAlignment.Center,
		["end"] = env.Enum.HorizontalAlignment.Right,
	}
	const V_MAP: { [string]: any } = {
		start = env.Enum.VerticalAlignment.Top,
		center = env.Enum.VerticalAlignment.Center,
		["end"] = env.Enum.VerticalAlignment.Bottom,
	}

	Prop.forAll("layout-list-grid-flex", gen, function(case: { [string]: any })
		withCleanScope(function()
			const dirSig = Interfacer.Signal(case.dirs[1])
			const list = Interfacer.List({
				Direction = dirSig,
				Align = case.Align,
				Justify = case.Justify,
				HorizontalAlign = case.pinH,
			})
			const grid = Interfacer.Grid({
				Fill = dirSig,
				Align = case.Align,
				Justify = case.Justify,
			})
			const flexCfg = Interfacer.Signal({ Grow = case.Grow, Shrink = case.Shrink })
			const flex = Interfacer.Flex(flexCfg)
			flush()

			for _, d in case.dirs do
				dirSig:Set(d)
				flush()
				-- For list & grid: main axis uses justify, cross axis uses align (unless pinned!)
				const expectListH = if case.pinH ~= nil
					then H_MAP[case.pinH]
					elseif d == "x" then H_MAP[case.Justify]
					else H_MAP[case.Align]
				const expectListV = if d == "y" then V_MAP[case.Justify] else V_MAP[case.Align]
				const expectGridH = if d == "x" then H_MAP[case.Justify] else H_MAP[case.Align]
				const expectGridV = if d == "y" then V_MAP[case.Justify] else V_MAP[case.Align]

				assertEq(list.HorizontalAlignment, expectListH, `list H align for dir={d}`)
				assertEq(list.VerticalAlignment, expectListV, `list V align for dir={d}`)
				assertEq(grid.HorizontalAlignment, expectGridH, `grid H align for dir={d}`)
				assertEq(grid.VerticalAlignment, expectGridV, `grid V align for dir={d}`)
			end

			assertEq(flex.FlexMode, env.Enum.UIFlexMode.Custom, "grow/shrink infers Custom FlexMode")
			assertNear(flex.GrowRatio, case.Grow, 1e-5, "flex GrowRatio")
			assertNear(flex.ShrinkRatio, case.Shrink, 1e-5, "flex ShrinkRatio")

			flexCfg:Set({ Grow = case.Grow + 1, Shrink = case.Shrink + 0.5 })
			flush()
			assertNear(flex.GrowRatio, case.Grow + 1, 1e-5, "reactive FlexConfig updated GrowRatio")

			list:Destroy()
			grid:Destroy()
			flex:Destroy()
		end)
	end, { trials = 35 })
end)

-- B116: Layout padding/corner/gradient fallback precedence holds across nil and reactive values
test("prop(layout): padding/corner/gradient fallback precedence holds across nil and reactive values", function()
	const gen = Prop.record({
		Top = Prop.Optional(Prop.int(0, 32), 0.4),
		y = Prop.Optional(Prop.int(0, 32), 0.4),
		Left = Prop.Optional(Prop.int(0, 32), 0.4),
		x = Prop.Optional(Prop.int(0, 32), 0.4),
		Radius = Prop.Optional(Prop.int(0, 24), 0.4),
		kpCount = Prop.int(2, 4),
	})

	Prop.forAll("layout-padding-corner-gradient", gen, function(case: { [string]: any })
		withCleanScope(function()
			const topSig = Interfacer.Signal(case.Top)
			const ySig = Interfacer.Signal(case.y)
			const leftSig = Interfacer.Signal(case.Left)
			const xSig = Interfacer.Signal(case.x)

			const pad = Interfacer.Padding({ Top = topSig, y = ySig, Left = leftSig, x = xSig })
			const expectedTop = if case.Top ~= nil then case.Top elseif case.y ~= nil then case.y else 0
			const expectedLeft = if case.Left ~= nil then case.Left elseif case.x ~= nil then case.x else 0
			assertEq(pad.PaddingTop.Offset, expectedTop, "padding top > y > 0")
			assertEq(pad.PaddingLeft.Offset, expectedLeft, "padding left > x > 0")

			-- Switching top to nil falls back cleanly to y (or 0)
			topSig:Set(nil)
			flush()
			assertEq(pad.PaddingTop.Offset, case.y or 0, "reactive nil top falls back to y or 0")

			-- Corner nil fallback defaults to 8
			const radSig = Interfacer.Signal(case.Radius)
			const cor = Interfacer.Corner(radSig)
			assertEq(cor.CornerRadius.Offset, case.Radius or 8, "corner fallback radius > 8")
			radSig:Set(nil)
			flush()
			assertEq(cor.CornerRadius.Offset, 8, "corner reactive nil falls back to 8")

			-- Gradient keypoint passthrough preserves exact keypoint array
			const kps: { any } = {}
			for i = 1, case.kpCount do
				const t = (i - 1) / (case.kpCount - 1)
				kps[i] = env.Compat.NumberSequenceKeypoint.new(t, t * 0.5)
			end
			const grad = Interfacer.Gradient({ Transparency = kps })
			assertEq(#grad.Transparency.Keypoints, case.kpCount, "NumberSequenceKeypoint passthrough")

			pad:Destroy()
			cor:Destroy()
			grad:Destroy()
		end)
	end, { trials = 35 })
end)

-- B118, B119, B121: Responsive scaleOf/breakpointOf match pure math across random viewports, modes, and partial configs
test(
	"prop(responsive): scaleOf/breakpointOf match pure math across random viewports, modes, and partial configs",
	function()
		const gen = Prop.record({
			w = Prop.int(200, 3840),
			H = Prop.int(200, 2160),
			refW = Prop.int(640, 1920),
			refH = Prop.int(480, 1080),
			minS = Prop.Float(0.25, 0.9),
			maxS = Prop.Float(1.1, 3.0),
			Mode = Prop.elements({ "min", "max", "width", "height" }),
			phoneBp = Prop.int(400, 700),
			tabletBp = Prop.int(800, 1400),
			nilViewport = Prop.bool(0.2),
		})

		Prop.forAll("responsive-scale-breakpoint-math", gen, function(case: { [string]: any })
			withCleanScope(function()
				const vpSig = Interfacer.Signal(if case.nilViewport then nil else env.Vector2.new(case.w, case.H))
				const scaleNode = Responsive.ScaleOf({
					Viewport = vpSig,
					Reference = env.Vector2.new(case.refW, case.refH),
					Mode = case.Mode,
					Min = case.minS,
					Max = case.maxS,
				})
				const bpNode = Responsive.BreakpointOf({
					Viewport = vpSig,
					Breakpoints = { Phone = case.phoneBp, Tablet = case.tabletBp },
				})

				const effVp = if case.nilViewport then Responsive.Viewport:Peek() else env.Vector2.new(case.w, case.H)
				const rx = effVp.X / case.refW
				const ry = effVp.Y / case.refH
				const rawFactor = if case.Mode == "width"
					then rx
					elseif case.Mode == "height" then ry
					elseif case.Mode == "max" then math.max(rx, ry)
					else math.min(rx, ry)
				const expectedScale = math.clamp(rawFactor, case.minS, case.maxS)
				assertNear(scaleNode(), expectedScale, 1e-5, `scaleOf({case.Mode}) matches pure math`)

				const expectedBp = if effVp.X < case.phoneBp
					then "phone"
					elseif effVp.X < case.tabletBp then "tablet"
					else "desktop"
				assertEq(bpNode(), expectedBp, "breakpointOf matches monotonic thresholds")

				-- Unknown scale mode warns AT MOST ONCE per distinct mode name and falls back to "min" (B118)
				const unknownMode = `weird_mode_{case.refW}`
				const badScale = Responsive.ScaleOf({
					Viewport = vpSig,
					Reference = env.Vector2.new(case.refW, case.refH),
					Mode = unknownMode :: any,
					Min = case.minS,
					Max = case.maxS,
				})
				const w1 = env.warnings(function()
					assertNear(
						badScale(),
						math.clamp(math.min(rx, ry), case.minS, case.maxS),
						1e-5,
						"unknown mode falls back to min"
					)
				end)
				vpSig:Set(env.Vector2.new(case.w + 10, case.H + 10))
				const w2 = env.warnings(function()
					const _ = badScale()
				end)
				assert(#w1 <= 1 and #w2 == 0, "unknown scale mode warns at most once per value")
			end)
		end, { trials = 35 })
	end
)

-- B120: Partial config overrides inherit live Responsive.config mutations
test("prop(responsive): partial config overrides inherit live Responsive.config mutations", function()
	const gen = Prop.record({
		pinnedPhone = Prop.int(300, 600),
		liveTablet1 = Prop.int(700, 1000),
		liveTablet2 = Prop.int(1100, 1500),
		probeWidth = Prop.int(650, 1600),
	})

	Prop.forAll("responsive-partial-config-live", gen, function(case: { [string]: any })
		const savedTablet = Responsive.Configuration.Breakpoints.Tablet
		const ok, err = pcall(withCleanScope, function()
			const vp = Interfacer.Signal(env.Vector2.new(case.probeWidth, 900))
			Responsive.Configuration.Breakpoints.Tablet = case.liveTablet1

			-- Override ONLY `phone`; `tablet` must inherit live Responsive.config.breakpoints.tablet updates!
			const bp = Responsive.BreakpointOf({
				Viewport = vp,
				Breakpoints = { Phone = case.pinnedPhone },
			})

			const expected1 = if case.probeWidth < case.pinnedPhone
				then "phone"
				elseif case.probeWidth < case.liveTablet1 then "tablet"
				else "desktop"
			assertEq(bp(), expected1, "initial partial breakpoint matches")

			-- Mutating Responsive.config.breakpoints.tablet reactively updates bp while keeping pinnedPhone fixed
			Responsive.Configuration.Breakpoints.Tablet = case.liveTablet2
			const expected2 = if case.probeWidth < case.pinnedPhone
				then "phone"
				elseif case.probeWidth < case.liveTablet2 then "tablet"
				else "desktop"
			assertEq(bp(), expected2, "live Responsive.config.breakpoints.tablet mutation inherited")
		end)
		Responsive.Configuration.Breakpoints.Tablet = savedTablet
		if not ok then
			error(err, 0)
		end
	end, { trials = 35 })
end)
