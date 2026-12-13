--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives
const Testing = Helpers.Testing
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect
const settle = Helpers.settle

const LayoutReady = InterfacerPrimitives.LayoutReady

test("layout ready · reveal is ready once open and laid out, and closed again with it", function()
	const scope, built = Interfacer.Scope(function()
		const open = Interfacer.Signal(false)
		return { Open = open, Ready = LayoutReady.Reveal(nil :: any, open) }
	end)
	expect.eq(built.Ready:Get(), false, "closed")
	built.Open:Set(true)
	Interfacer.Flush()
	expect.eq(built.Ready:Get(), true, "headless, the layout is settled at once")
	built.Open:Set(false)
	Interfacer.Flush()
	expect.eq(built.Ready:Get(), false)
	scope:Destroy()
end)

test("layout ready · registerGate and waitFor hold reveal until clear or timeout", function()
	local gatePending = true
	const unregister = LayoutReady.RegisterGate(function(): boolean
		return gatePending
	end)
	const waitPending = true
	const scope, built = Interfacer.Scope(function()
		const open = Interfacer.Signal(true)
		return {
			Open = open,
			byGate = LayoutReady.Reveal(nil :: any, open, { Timeout = 0.5 }),
			byWait = LayoutReady.Reveal(nil :: any, open, {
				Timeout = 0.2,
				WaitFor = function(): boolean
					return waitPending
				end,
			}),
		}
	end)
	expect.eq(built.byGate:Get(), false, "blocked by global gate")
	expect.eq(built.byWait:Get(), false, "blocked by waitFor")

	gatePending = false
	Helpers.advance(1 / 60)
	expect.eq(built.byGate:Get(), true, "releases on next Heartbeat once gate clears")
	expect.eq(built.byWait:Get(), false, "waitFor still pending")

	Helpers.advance(0.25)
	expect.eq(built.byWait:Get(), true, "waitFor falls open after timeout")
	unregister()
	unregister()
	scope:Destroy()
end)

test("layout ready · Testing reset clears registered gates and stops active waits", function()
	const pending = true
	LayoutReady.RegisterGate(function(): boolean
		return pending
	end)
	local fired = 0
	LayoutReady.New(nil :: any, function()
		fired += 1
	end, { Timeout = 0.2 })
	expect.eq(fired, 0)

	Testing.Seam("LayoutReady").Reset()
	Helpers.advance(0.5)
	expect.eq(fired, 0, "reset stopped active wait before timeout elapsed")

	local immediate = 0
	LayoutReady.New(nil :: any, function()
		immediate += 1
	end)
	expect.eq(immediate, 1, "reset cleared previously registered global gates")
end)

ctest("layout ready · reveal closed in the frame it would show stays hidden, and shows once opened again", function()
	const gui = Helpers.screen("InterfacerPrimitives.RevealSpec")
	const frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(40, 40)
	frame.Parent = gui
	const open = Interfacer.Signal(false)
	local closing = false
	const scope, ready = Interfacer.Scope(function()
		return LayoutReady.Reveal(frame, open, {
			Stable = 0,
			Measure = function()
				if closing then
					closing = false
					open:Set(false)
				end
			end,
		})
	end)
	closing = true
	open:Set(true)
	Interfacer.Flush()
	settle()
	settle()
	expect.eq(ready:Peek(), false, "closed in the frame it would have shown, it stays hidden")
	open:Set(true)
	expect(
		Helpers.advanceUntil(function(): boolean
			return ready:Peek()
		end),
		"opened again, it shows"
	)
	scope:Destroy()
	gui:Destroy()
end)

ctest("layout ready · a surface that never lays out still shows after the timeout", function()
	local ready = false
	const frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(0, 0)
	frame.Parent = Helpers.stage()
	LayoutReady.New(frame, function()
		ready = true
	end, { Timeout = 0.1 })
	Helpers.advance(0.05)
	expect.eq(ready, false, "a zero-size frame never settles")
	Helpers.advanceUntil(function(): boolean
		return ready
	end, 0.5)
	expect.eq(ready, true, "the timeout shows it anyway")
	frame:Destroy()
end)
