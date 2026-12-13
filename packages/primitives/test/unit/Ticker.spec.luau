--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end
const Testing = Helpers.Testing

const Interfacer = Helpers.Interfacer
const Ticker = Helpers.InterfacerPrimitives.Ticker
const expect = Helpers.expect
const ctest = Helpers.ctest
const test = Helpers.test

const function tick(seconds: number)
	Helpers.advance(seconds, seconds)
end

test("ticker · frame and interval subscriptions tick, and stop with their scope", function()
	local frames, seconds = 0, 0
	const scope = Interfacer.Scope(function()
		Ticker.Frame(nil, function(step)
			frames += step
		end)
		Ticker.Every(nil, 1, function()
			seconds += 1
		end)
	end)
	expect(Testing.Seam("Ticker").Count() == 2, "both are registered")
	tick(0.5)
	tick(0.5)
	expect(math.abs(frames - 1) < 1e-6, "a frame subscriber sees every step")
	expect(seconds == 1, "an interval subscriber fires once its period has passed")
	tick(0.4)
	expect(seconds == 1, "and not before the next one")
	tick(0.6)
	expect(seconds == 2, "then again")
	scope:Destroy()
	expect(Testing.Seam("Ticker").Count() == 0, "the scope takes both with it")
	tick(1)
	expect(seconds == 2, "and nothing ticks afterwards")
end)

test("ticker · stop ends a subscription, once", function()
	local calls = 0
	const stop = Ticker.Frame(nil, function()
		calls += 1
	end)
	tick(1 / 60)
	stop()
	stop()
	tick(1 / 60)
	expect(calls == 1, "stopped after one tick")
	expect(Testing.Seam("Ticker").Count() == 0, "and forgotten")
end)

test("ticker · the active context pauses what is made under it", function()
	const active = Interfacer.Signal(false)
	local calls = 0
	const stop = Ticker.Active:Provide(active, function()
		return Ticker.Frame(nil, function()
			calls += 1
		end)
	end)
	tick(1 / 60)
	expect(calls == 0, "paused while the context says false")
	active:Set(true)
	tick(1 / 60)
	expect(calls == 1, "and running once it says true")
	local outside = 0
	const stopOutside = Ticker.Frame(nil, function()
		outside += 1
	end)
	active:Set(false)
	tick(1 / 60)
	expect(calls == 1 and outside == 1, "a subscriber made outside the context is not paused by it")
	stop()
	stopOutside()
end)

test("ticker · a subscriber may stop another mid-tick", function()
	local stopSecond
	const first = Ticker.Frame(nil, function()
		if stopSecond then
			stopSecond()
		end
	end)
	local secondCalls = 0
	stopSecond = Ticker.Frame(nil, function()
		secondCalls += 1
	end)
	tick(1 / 60)
	tick(1 / 60)
	expect(secondCalls <= 1, "the stopped one is not called again")
	first()
	expect(Testing.Seam("Ticker").Count() == 0, "nothing is left")
end)

test("ticker · the clock is listened to only while there are subscribers", function()
	const stop = Ticker.Frame(nil, function() end)
	expect(Testing.Seam("Ticker").Connected(), "a frame connection while there are subscribers")
	stop()
	expect(Testing.Seam("Ticker").Connected() == false, "and none once the last subscriber stops")
end)

test("ticker · a reset forgets every subscriber, and the next one ticks again", function()
	local calls = 0
	const stop = Ticker.Frame(nil, function()
		calls += 1
	end)
	Testing.Seam("Ticker").Reset()
	Helpers.Clock.Reset()
	expect(Testing.Seam("Ticker").Count() == 0 and not Testing.Seam("Ticker").Connected(), "nothing is left")
	stop()
	expect(Testing.Seam("Ticker").Count() == 0, "a forgotten subscriber's stop does nothing")
	local again = 0
	const stopAgain = Ticker.Frame(nil, function()
		again += 1
	end)
	tick(1 / 60)
	expect(calls == 0 and again == 1, "only the new subscriber ticks")
	stopAgain()
end)

test("ticker · render subscriptions, anchored checks, and error isolation work cleanly", function()
	local rendered = 0
	const stopRender = Ticker.Render(nil, function(step)
		rendered += step
	end)
	tick(1 / 60)
	expect(rendered > 0, "render ticks on RenderStepped")
	stopRender()

	const anchor = Helpers.fakeElement(0, 0, 10, 10, { "AncestryChanged" })
	local anchoredCalls = 0
	const stopAnchor = Ticker.Frame(anchor :: any, function()
		anchoredCalls += 1
	end)
	tick(0.3)
	anchor.AncestryChanged:Fire()
	tick(0.05)
	expect.eq(anchoredCalls, 2, "anchored ticks past SHOWN_INTERVAL and refreshes on AncestryChanged")
	stopAnchor()

	-- Failing callbacks warn without stopping sibling subscribers or throwing to caller.
	local survived = 0
	const stopErr1 = Ticker.Frame(nil, function()
		error("boom-frame", 0)
	end)
	const stopErr2 = Ticker.Every(nil, 0.01, function()
		error("boom-every", 0)
	end)
	const stopOk = Ticker.Frame(nil, function()
		survived += 1
	end)
	tick(0.02)
	expect.eq(survived, 1)
	stopErr1()
	stopErr2()
	stopOk()
end)

ctest("ticker · pauses when clipped off-screen in a ScrollingFrame and ticks when window is zero", function()
	const mounted = Helpers.Mount(function(gui)
		const scroller = Interfacer.New "ScrollingFrame" {
			Size = UDim2.fromOffset(0, 0),
			CanvasSize = UDim2.fromOffset(0, 500),
			ScrollBarThickness = 0,
			BorderSizePixel = 0,
			BackgroundTransparency = 1,
			Parent = gui,
		} :: ScrollingFrame
		const offCanvasAnchor = Interfacer.New "Frame" {
			Position = UDim2.fromOffset(0, 200),
			Size = UDim2.fromOffset(40, 20),
			BackgroundTransparency = 1,
			Parent = scroller,
		} :: Frame
		return { scroller = scroller, offCanvasAnchor = offCanvasAnchor }
	end, { Name = "InterfacerPrimitives.TickerScrollSpec" })
	const scroller = mounted.built.scroller
	const offCanvasAnchor = mounted.built.offCanvasAnchor

	local zeroCalls = 0
	const stopZero = Ticker.Frame(offCanvasAnchor, function()
		zeroCalls += 1
	end)
	expect.eq(scroller.AbsoluteWindowSize, Vector2.zero, "starts with zero AbsoluteWindowSize")
	tick(1 / 60)
	expect(zeroCalls == 1, "does not suppress initial ticks while AbsoluteWindowSize is Vector2.zero")
	tick(0.3)
	expect(zeroCalls == 2, "still ticks past SHOWN_INTERVAL while AbsoluteWindowSize is Vector2.zero")
	stopZero()

	scroller.Size = UDim2.fromOffset(200, 100)
	const anchor = Instance.new("Frame")
	anchor.Position = UDim2.fromOffset(0, 10)
	anchor.Size = UDim2.fromOffset(100, 20)
	anchor.Parent = scroller
	Helpers.frames(1)

	local calls = 0
	const stop = Ticker.Frame(anchor, function()
		calls += 1
	end)
	tick(1 / 60)
	expect(calls == 1, "ticks while visible inside ScrollingFrame")

	scroller.CanvasPosition = Vector2.new(0, 250)
	Helpers.frames(1)
	tick(0.3)
	const pausedAt = calls
	tick(0.3)
	tick(1 / 60)
	expect.eq(calls, pausedAt, "pauses once clipped off-screen past SHOWN_INTERVAL")

	scroller.CanvasPosition = Vector2.zero
	Helpers.frames(1)
	tick(0.3)
	expect(calls > pausedAt, "resumes ticking once scrolled back into view")

	stop()
end)

test("ticker · auto-disconnects while all subscribers are paused and resets clock", function()
	Testing.Seam("Ticker").Reset()
	const active = Interfacer.Signal(true)
	local frames = 0
	local everyCalls = 0
	const scope = Interfacer.Scope(function()
		Ticker.Active:Provide(active, function()
			Ticker.Frame(nil, function()
				frames += 1
			end)
			Ticker.Every(nil, 0 / 0, function()
				everyCalls += 1
			end)
			Ticker.Every(nil, -1, function()
				everyCalls += 1
			end)
		end)
	end)
	expect.eq(Testing.Seam("Ticker").Connected(), true)
	tick(0.05)
	expect.eq(frames, 1)
	expect.eq(everyCalls, 2)

	active:Set(false)
	Interfacer.Flush()
	expect.eq(Testing.Seam("Ticker").Connected(), false, "clock disconnects when all subscribers pause")

	tick(0.1)
	expect.eq(frames, 1, "paused subscriber receives no ticks while disconnected")

	active:Set(true)
	Interfacer.Flush()
	expect.eq(Testing.Seam("Ticker").Connected(), true, "clock reconnects when subscriber resumes")
	tick(0.05)
	expect.eq(frames, 2)

	scope:Destroy()
	expect.eq(Testing.Seam("Ticker").Connected(), false)

	-- Advance clock then reset, ensuring future every() starts at clock = 0.
	const stopClock = Ticker.Frame(nil, function() end)
	tick(5)
	stopClock()
	Testing.Seam("Ticker").Reset()
	local firstAt: number? = nil
	const stopEvery = Ticker.Every(nil, 1, function(now)
		firstAt = now
	end)
	tick(0.4)
	expect.eq(firstAt, nil, "reset clock prevents stale due times from firing early")
	tick(0.6)
	expect.eq(math.abs((firstAt or 0) - 1) < 1e-6, true)
	stopEvery()
end)

test("ticker · every uses Clock.slot timers (no Heartbeat loop) and pauses/resumes remaining time", function()
	Testing.Seam("Ticker").Reset()
	const active = Interfacer.Signal(true)
	local calls = 0
	local lastNow = 0
	const stop = Ticker.Active:Provide(active, function()
		return Ticker.Every(nil, 2, function(now)
			calls += 1
			lastNow = now
		end)
	end)
	expect.eq(Testing.Seam("Ticker").Count(), 1, "timer subscriber is counted")
	expect.eq(
		Testing.Seam("Ticker").Connected(),
		false,
		"positive finite Ticker.every does not attach a 60 Hz Heartbeat"
	)

	tick(0.75)
	expect.eq(calls, 0, "does not fire before 2s period")
	active:Set(false)
	Interfacer.Flush()
	tick(5)
	expect.eq(calls, 0, "paused while active is false")

	active:Set(true)
	Interfacer.Flush()
	tick(1.0)
	expect.eq(calls, 0, "1.25s remaining after 0.75s prior elapsed")
	tick(0.25)
	expect.eq(calls, 1, "fires right when remaining 1.25s elapses")
	expect(math.abs(lastNow - 2) < 1e-5, `accumulated active elapsed should be ~2, got {lastNow}`)

	const stopInf = Ticker.Every(nil, math.huge, function()
		calls += 100
	end)
	expect.eq(Testing.Seam("Ticker").Connected(), false, "infinite period never connects Heartbeat")
	tick(10)
	expect(calls < 100, "infinite period never fires")

	stopInf()
	stop()
	expect.eq(Testing.Seam("Ticker").Count(), 0)
end)

test("ticker · math.huge early returns noop and render ticks on PreRender", function()
	Testing.Seam("Ticker").Reset()
	const noopStop = Ticker.Every(nil, math.huge, function() end)
	expect.eq(Testing.Seam("Ticker").Count(), 0, "math.huge returns noop without registering subscriber")
	noopStop()

	local renderCalls = 0
	const stopRender = Ticker.Render(nil, function()
		renderCalls += 1
	end)
	tick(1 / 60)
	expect(renderCalls >= 1, "Ticker.render runs on frame step")
	stopRender()
	Testing.Seam("Ticker").Reset()
end)

ctest("ticker · ClipsDescendants toggle on ancestor pauses and resumes anchored Ticker", function()
	Testing.Seam("Ticker").Reset()
	const gui = Helpers.screen("InterfacerPrimitives.TickerClipSpec")
	const parent = Instance.new("Frame")
	parent.Size = UDim2.fromOffset(50, 50)
	parent.ClipsDescendants = false
	parent.Parent = gui
	const anchor = Instance.new("Frame")
	anchor.Position = UDim2.fromOffset(100, 100)
	anchor.Size = UDim2.fromOffset(40, 40)
	anchor.Parent = parent
	Helpers.frames(1)

	local hits = 0
	const stopAnchor = Ticker.Frame(anchor, function()
		hits += 1
	end)
	tick(1 / 60)
	expect.eq(hits, 1, "ticks while parent ClipsDescendants is false")

	parent.ClipsDescendants = true
	Helpers.frames(1)
	expect.eq(Testing.Seam("Ticker").Connected(), false, "enabling ClipsDescendants disconnects clipped anchor")
	const pausedHits = hits
	tick(1 / 60)
	expect.eq(hits, pausedHits, "enabling ClipsDescendants on ancestor pauses clipped anchor")

	parent.ClipsDescendants = false
	Helpers.frames(1)
	expect.eq(Testing.Seam("Ticker").Connected(), true, "disabling ClipsDescendants reconnects anchor")
	const beforeResume = hits
	tick(1 / 60)
	expect.eq(hits, beforeResume + 1, "disabling ClipsDescendants resumes anchor")

	stopAnchor()
	gui:Destroy()
	Testing.Seam("Ticker").Reset()
end)

test("ticker · isolates throwing frame and every callbacks", function()
	Testing.Seam("Ticker").Reset()
	local goodCalls = 0
	const s1 = Ticker.Frame(nil, function()
		error("frame boom", 0)
	end)
	const s2 = Ticker.Frame(nil, function()
		goodCalls += 1
	end)
	const s3 = Ticker.Every(nil, 0, function()
		error("every boom", 0)
	end)
	tick(1 / 60)
	expect.eq(goodCalls, 1, "throwing subscriber does not prevent sibling subscriber from ticking")
	s1()
	s2()
	s3()
	Testing.Seam("Ticker").Reset()
end)
