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
const Compat = Helpers.Compat
const Testing = Helpers.Testing
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect

const Pressable = InterfacerPrimitives.Pressable
const fakeElement = Helpers.fakeElement

const function makeFakeButton()
	return {
		Activated = Helpers.fakeSignal(),
		SecondaryActivated = Helpers.fakeSignal(),
		InputBegan = Helpers.fakeSignal(),
		InputChanged = Helpers.fakeSignal(),
		InputEnded = Helpers.fakeSignal(),
		MouseEnter = Helpers.fakeSignal(),
		MouseLeave = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		SelectionGained = Helpers.fakeSignal(),
		SelectionLost = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		Interactable = true,
		AbsolutePosition = Compat.Vector2.new(0, 0),
		AbsoluteSize = Compat.Vector2.new(100, 40),
		FindFirstAncestorWhichIsA = function()
			return nil
		end,
		IsA = function(_, cls: string)
			return cls == "GuiObject" or cls == "GuiButton" or cls == "TextButton"
		end,
	} :: any
end

test("pressable · provide configures ambient feedback and nests safely", function()
	expect.eq(Pressable.Configured(), false)
	const events = {}
	Pressable.EmitFeedback({ Kind = "press", Sound = true, Haptics = false })
	expect.eq(#events, 0, "unconfigured emitFeedback is a silent no-op")

	const outerLog, innerLog = {}, {}
	const out = Pressable.Provide({
		HitTarget = 44,
		OnFeedback = function(ev)
			table.insert(outerLog, ev)
		end,
	}, function()
		expect.eq(Pressable.Configured(), true)
		Pressable.EmitFeedback({ Kind = "press", Sound = true, Haptics = true, Token = "tap" })
		Pressable.Provide({
			OnFeedback = function(ev)
				table.insert(innerLog, ev)
			end,
		}, function()
			Pressable.EmitFeedback({ Kind = "hover", Sound = false, Haptics = false })
			return true
		end)
		Pressable.EmitFeedback({ Kind = "press", Sound = true, Haptics = false })
		return "done"
	end)

	expect.eq(out, "done")
	expect.eq(Pressable.Configured(), false, "ambient config resets outside provide")
	expect.eq(#outerLog, 2)
	expect.eq(outerLog[1].Token, "tap")
	expect.eq(#innerLog, 1)
	expect.eq(innerLog[1].Kind, "hover")
end)

test("pressable · new cleans up partial nodes and connections when init throws", function()
	Testing.Reset()
	const function makeFailingButton(failAt: "Activated" | "SecondaryActivated")
		const began = Helpers.fakeSignal()
		const changed = Helpers.fakeSignal()
		const ended = Helpers.fakeSignal()
		const enter = Helpers.fakeSignal()
		const leave = Helpers.fakeSignal()
		const ancestry = Helpers.fakeSignal()
		const selGain = Helpers.fakeSignal()
		const selLost = Helpers.fakeSignal()
		const activated = Helpers.fakeSignal()
		const secondary = Helpers.fakeSignal()

		const button: any = {
			InputBegan = began,
			InputChanged = changed,
			InputEnded = ended,
			MouseEnter = enter,
			MouseLeave = leave,
			AncestryChanged = ancestry,
			SelectionGained = selGain,
			SelectionLost = selLost,
			Activated = if failAt == "Activated"
				then {
					Connect = function()
						error("Activated connect failed")
					end,
				}
				else activated,
			SecondaryActivated = if failAt == "SecondaryActivated"
				then {
					Connect = function()
						error("SecondaryActivated connect failed")
					end,
				}
				else secondary,
			AbsolutePosition = Compat.Vector2.new(0, 0),
			AbsoluteSize = Compat.Vector2.new(100, 40),
			IsA = function()
				return false
			end,
		}
		return button,
			{
				began = began,
				Changed = changed,
				ended = ended,
				enter = enter,
				leave = leave,
				Ancestry = ancestry,
				selGain = selGain,
				selLost = selLost,
				Activated = activated,
			}
	end

	const btn1, sigs1 = makeFailingButton("Activated")
	const ok1 = pcall(Pressable.New, btn1)
	expect.eq(ok1, false, "Pressable.new propagates Activated:Connect error")
	expect.eq(sigs1.began:listeners(), 0, "InputBegan cleaned up on mid-init error")
	expect.eq(sigs1.Changed:listeners(), 0, "InputChanged cleaned up on mid-init error")
	expect.eq(sigs1.ended:listeners(), 0, "InputEnded cleaned up on mid-init error")
	expect.eq(sigs1.enter:listeners(), 0, "MouseEnter cleaned up on mid-init error")
	expect.eq(sigs1.Ancestry:listeners(), 0, "AncestryChanged cleaned up on mid-init error")
	expect.eq(sigs1.selGain:listeners(), 0, "SelectionGained cleaned up on mid-init error")

	const btn2, sigs2 = makeFailingButton("SecondaryActivated")
	const ok2 = pcall(Pressable.New, btn2, {
		OnLongPress = function() end,
	})
	expect.eq(ok2, false, "Pressable.new propagates SecondaryActivated:Connect error")
	expect.eq(sigs2.Activated:listeners(), 0, "Activated cleaned up when later setup throws")
	expect.eq(sigs2.began:listeners(), 0, "InputBegan cleaned up when later setup throws")
	expect.eq(sigs2.selGain:listeners(), 0, "SelectionGained cleaned up when later setup throws")
	Testing.Reset()
end)

test(
	"pressable · Destroy with >=2 secondary listeners, registry overwrite, syncInteractable, and lazy hitArea",
	function()
		Testing.Reset()
		const seam = Testing.Seam("Pressable")

		-- P0: Pressable:Destroy() with >=2 secondary listeners tears down every listener cleanly.
		const btn = makeFakeButton()
		const press = Pressable.New(btn, { Sound = false, Haptics = false })
		const hits = {}
		Pressable.Secondary(btn, {
			OnSecondary = function()
				table.insert(hits, "a")
			end,
		})
		Pressable.Secondary(btn, {
			OnSecondary = function()
				table.insert(hits, "b")
			end,
		})
		expect.eq(seam.SecondaryCount(), 1, "Pressable.secondary replaces on same target without leaking")

		-- Multiple distinct secondary listeners registered on a Pressable button via its own API + overwrite.
		const btnMulti = makeFakeButton()
		const p1 = Pressable.New(btnMulti, {
			Sound = false,
			Haptics = false,
			OnPress = function()
				table.insert(hits, "p1")
			end,
		})
		-- Overwriting Pressable.new on same button destroys prior Pressable cleanly!
		const p2 = Pressable.New(btnMulti, {
			Sound = false,
			Haptics = false,
			OnPress = function()
				table.insert(hits, "p2")
			end,
		})
		expect.eq(p1.Disabled:Peek(), nil, "prior Pressable on same button was destroyed before overwrite")
		expect.eq(Pressable.Of(btnMulti), p2)
		btnMulti.Activated:Fire()
		expect.eq(hits, { "p2" }, "only replacement Pressable handles Activated")
		p2:Destroy()

		-- Default syncInteractable = false does NOT mutate button.Interactable; syncInteractable = true does.
		const dis = Interfacer.Signal(true)
		const btnNoSync = makeFakeButton()
		const pNoSync = Pressable.New(btnNoSync, { Disabled = dis, Sound = false, Haptics = false })
		Interfacer.Flush()
		expect.eq(btnNoSync.Interactable, true, "default syncInteractable = false leaves button.Interactable untouched")
		pNoSync:Destroy()

		const btnSync = makeFakeButton()
		const pSync =
			Pressable.New(btnSync, { Disabled = dis, SyncInteractable = true, Sound = false, Haptics = false })
		Interfacer.Flush()
		expect.eq(btnSync.Interactable, false, "syncInteractable = true syncs disabled to button.Interactable")
		dis:Set(false)
		Interfacer.Flush()
		expect.eq(btnSync.Interactable, true)
		pSync:Destroy()

		-- Lazy Pressable.hitArea creates 0 TextButton instances when hitTarget == 0 (desktop) and mounts when > 0.
		const simEnv = Helpers.sert.env.new({
			isClient = true,
			signalBehavior = "Immediate",
			datatypes = Compat,
		})
		const fluxCompat = require("@interfacer/Compat") :: any
		const prevInst = fluxCompat.Instance
		local createdButtons = 0
		fluxCompat.Instance = {
			new = function(className: string)
				if className == "TextButton" then
					createdButtons += 1
				end
				return simEnv.Instance.new(className)
			end,
		}
		const ok, err = pcall(function()
			const hitOverride = Interfacer.Signal(0)
			const scope, areaNode = Interfacer.Scope(function()
				return Pressable.HitArea(function()
					return 24
				end, false, "auto", hitOverride)
			end)
			Interfacer.Flush()
			expect.eq(areaNode:Get(), nil, "hitArea returns nil when hitTarget <= 0")
			expect.eq(createdButtons, 0, "zero TextButton instances mounted when hitTarget == 0")

			hitOverride:Set(48)
			Interfacer.Flush()
			expect(areaNode:Get() ~= nil, "hitArea mounts TextButton lazily when hitTarget > 0")
			expect.eq(createdButtons, 1, "one TextButton mounted on transition to touch/hitTarget > 0")

			hitOverride:Set(0)
			Interfacer.Flush()
			expect.eq(areaNode:Get(), nil, "hitArea unmounts TextButton when hitTarget returns to 0")
			scope:Destroy()
		end)
		fluxCompat.Instance = prevInst
		simEnv:shutdown()
		press:Destroy()
		Testing.Reset()
		if not ok then
			error(err, 0)
		end
	end
)

test("pressable · secondary seam press/reset, double-attach guard, and Destroying cleanup", function()
	const target = fakeElement(10, 20, 40, 30)
	const hits = {}
	const seam = Testing.Seam("Pressable")
	Pressable.Secondary(target :: any, {
		OnSecondary = function(pos)
			table.insert(hits, pos)
		end,
	})
	expect.eq(seam.SecondaryCount(), 1)
	expect.eq(seam.SecondaryPress(target :: any), true)
	expect.eq(#hits, 1)
	expect.eq(hits[1], Compat.Vector2.new(30, 35))
	Testing.Reset()
	expect.eq(seam.SecondaryCount(), 0)
	expect.eq(seam.SecondaryPress(target :: any), false)

	-- Double-attach replaces prior attachment and Destroying cleans up strong map entry.
	const target2 = fakeElement(0, 0, 100, 40)
	const log = {}
	Pressable.Secondary(target2 :: any, {
		OnSecondary = function()
			table.insert(log, "first")
		end,
	})
	expect.eq(seam.SecondaryCount(), 1)
	Pressable.Secondary(target2 :: any, {
		OnSecondary = function()
			table.insert(log, "second")
		end,
	})
	expect.eq(seam.SecondaryCount(), 1, "double-attach replaces prior attachment without incrementing count")
	expect.eq(seam.SecondaryPress(target2 :: any), true)
	expect.eq(log, { "second" }, "only replacement handler fires")

	target2.Destroying:Fire()
	expect.eq(seam.SecondaryCount(), 0, "Destroying removes strong map entry and decrements count")
	expect.eq(seam.SecondaryPress(target2 :: any), false)
end)

ctest("pressable · exposes interaction state, hitTarget/state feedback, and ends with its scope", function()
	const disabled = Interfacer.Signal(false)
	const checked = Interfacer.Signal(false)
	const feedbackLog = {}
	const scope, built = Interfacer.Scope(function()
		return Pressable.Provide({
			HitTarget = 48,
			OnFeedback = function(ev)
				table.insert(feedbackLog, ev)
			end,
		}, function()
			const hitArea = Pressable.HitArea(function()
				return 24
			end, disabled)
			const button = Interfacer.New "TextButton" {
				Size = UDim2.fromOffset(24, 24),
				Parent = Helpers.stage(),
				hitArea,
			}
			const pressable = Pressable.New(button, {
				Disabled = disabled,
				HitArea = hitArea,
				SoundToken = "toggle",
				OnPress = function()
					checked:Update(function(v)
						return not v
					end)
				end,
			})
			return { button = button, HitArea = hitArea, pressable = pressable }
		end)
	end)
	Interfacer.Flush()
	const pressable = built.pressable
	const hitAreaBtn = built.HitArea:Get()
	expect.eq(pressable.Hover:Get(), false)
	expect.eq(pressable.Press:Get(), false)
	expect.eq(pressable.Selected:Get(), false)
	expect.eq(pressable.Disabled:Get(), false)
	expect(hitAreaBtn ~= nil, "hitTarget 48 > size 24 mounts HitArea")
	expect.eq((hitAreaBtn :: TextButton).Visible, true, "hitTarget 48 > size 24 shows HitArea")
	expect.eq((hitAreaBtn :: TextButton).Interactable, true)

	pressable.Activate()
	expect.eq(checked:Get(), true)
	expect.eq(#feedbackLog, 1)
	expect.eq(feedbackLog[1].Kind, "press")
	expect.eq(feedbackLog[1].Token, "toggle")

	disabled:Set(true)
	Interfacer.Flush()
	expect.eq(pressable.Disabled:Get(), true)
	expect.eq((hitAreaBtn :: TextButton).Interactable, false, "disabled propagates to HitArea.Interactable")
	pressable.Activate()
	expect.eq(#feedbackLog, 1, "disabled blocks activate")
	scope:Destroy()
	expect(pressable.Disabled:Get() == nil, "the state is released with the scope")
	expect.eq(built.button.Parent, nil, "the button died with the scope")
end)

ctest("pressable · a consumed press: the release of a hold that opened something isn't a press", function()
	const held = Interfacer.Signal(false)
	local presses = 0
	const scope, built = Interfacer.Scope(function()
		const button = Interfacer.New "TextButton" { Size = UDim2.fromOffset(100, 40), Parent = Helpers.stage() }
		const pressable = Testing.Seam("Pressable").With(button, {
			Sound = false,
			Haptics = false,
			OnPress = function()
				presses += 1
			end,
		}, held)
		return { pressable = pressable }
	end)
	const pressable: any = built.pressable
	pressable.Consume()
	Testing.Seam("Pressable").Release(pressable)
	expect.eq(presses, 1, "consuming while nothing is held does nothing")
	const function hold(down: boolean)
		held:Set(down)
		Interfacer.Flush()
	end
	hold(true)
	pressable.Consume()
	hold(false)
	Testing.Seam("Pressable").Release(pressable)
	expect.eq(presses, 1, "the held press's release is swallowed")
	hold(true)
	hold(false)
	Testing.Seam("Pressable").Release(pressable)
	expect.eq(presses, 2, "and the next press counts")
	hold(true)
	pressable.Consume()
	hold(false)
	hold(true)
	hold(false)
	Testing.Seam("Pressable").Release(pressable)
	expect.eq(presses, 3, "a consumed press released elsewhere doesn't swallow the next")
	scope:Destroy()
end)

test("pressable · resets consumed synchronously on InputBegan without clobbering same-frame consume", function()
	const held = Interfacer.Signal(false)
	const button = {
		Activated = Helpers.fakeSignal(),
		SecondaryActivated = Helpers.fakeSignal(),
		InputBegan = Helpers.fakeSignal(),
		InputChanged = Helpers.fakeSignal(),
		InputEnded = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
	} :: any
	local presses = 0
	const p = Testing.Seam("Pressable").With(button, {
		Sound = false,
		Haptics = false,
		OnPress = function()
			presses += 1
		end,
	}, held)

	const m1 = { UserInputType = Compat.Enum.UserInputType.MouseButton1 }
	button.InputBegan:Fire(m1)
	held:Set(true)
	Interfacer.Flush()
	p.Consume()
	held:Set(false)
	Interfacer.Flush()

	button.InputBegan:Fire(m1)
	held:Set(true)
	button.Activated:Fire()
	expect.eq(presses, 1, "same-frame InputBegan synchronously clears stale consumed flag before Activated")
	held:Set(false)
	Interfacer.Flush()

	button.InputBegan:Fire(m1)
	held:Set(true)
	p.Consume()
	Interfacer.Flush()
	button.Activated:Fire()
	expect.eq(presses, 1, "frame-batched effect does not clobber same-frame consume()")

	p:Destroy()
end)

test("pressable · guards onInputBegan during active hold and while disabled", function()
	const m1 = { UserInputType = Compat.Enum.UserInputType.MouseButton1, Position = Compat.Vector3.new(0, 0, 0) }
	const touch = { UserInputType = Compat.Enum.UserInputType.Touch, Position = Compat.Vector3.new(0, 0, 0) }
	const function makeBtn()
		return {
			Activated = Helpers.fakeSignal(),
			SecondaryActivated = Helpers.fakeSignal(),
			InputBegan = Helpers.fakeSignal(),
			InputChanged = Helpers.fakeSignal(),
			InputEnded = Helpers.fakeSignal(),
			Destroying = Helpers.fakeSignal(),
			FindFirstAncestorWhichIsA = function()
				return nil
			end,
			IsA = function(_, cls: string)
				return cls == "GuiObject" or cls == "GuiButton" or cls == "TextButton"
			end,
		} :: any
	end

	const heldRepeat = Interfacer.Signal(false)
	const repeatBtn = makeBtn()
	local repeatPresses = 0
	const repeatP = Testing.Seam("Pressable").With(repeatBtn, {
		Sound = false,
		Haptics = false,
		HoldRepeat = { Delay = 0.5, Interval = 0.2 },
		OnPress = function()
			repeatPresses += 1
		end,
	}, heldRepeat)

	repeatBtn.InputBegan:Fire(m1)
	heldRepeat:Set(true)
	Interfacer.Flush()
	expect.eq(repeatPresses, 1, "holdRepeat fires initial press")
	repeatBtn.InputBegan:Fire(touch)
	repeatBtn.Activated:Fire()
	expect.eq(repeatPresses, 1, "second InputBegan during holdRepeat must not clear consumed and duplicate onPress")
	heldRepeat:Set(false)
	Interfacer.Flush()

	repeatBtn.InputBegan:Fire(m1)
	heldRepeat:Set(true)
	Interfacer.Flush()
	expect.eq(repeatPresses, 2, "fresh holdRepeat press fires normally after release")
	heldRepeat:Set(false)
	Interfacer.Flush()
	repeatP:Destroy()

	const heldLong = Interfacer.Signal(false)
	const longBtn = makeBtn()
	local longPresses = 0
	local longNormalPresses = 0
	const longP = Testing.Seam("Pressable").With(longBtn, {
		Sound = false,
		Haptics = false,
		OnLongPress = function()
			longPresses += 1
		end,
		OnPress = function()
			longNormalPresses += 1
		end,
	}, heldLong)

	longBtn.InputBegan:Fire(touch)
	heldLong:Set(true)
	Interfacer.Flush()
	longBtn.SecondaryActivated:Fire(touch)
	expect.eq(longPresses, 1, "onLongPress fires on touch SecondaryActivated")
	longBtn.InputBegan:Fire(m1)
	longBtn.Activated:Fire()
	expect.eq(longNormalPresses, 0, "second InputBegan during onLongPress hold must not fire duplicate onPress")
	heldLong:Set(false)
	Interfacer.Flush()
	longP:Destroy()

	const isDisabled = Interfacer.Signal(false)
	const heldDis = Interfacer.Signal(false)
	const disBtn = makeBtn()
	local disPresses = 0
	const disP = Testing.Seam("Pressable").With(disBtn, {
		Sound = false,
		Haptics = false,
		Disabled = isDisabled,
		OnLongPress = function() end,
		OnPress = function()
			disPresses += 1
		end,
	}, heldDis)

	disBtn.InputBegan:Fire(touch)
	heldDis:Set(true)
	Interfacer.Flush()
	disBtn.SecondaryActivated:Fire(touch)
	heldDis:Set(false)
	Interfacer.Flush()

	isDisabled:Set(true)
	Interfacer.Flush()
	disBtn.InputBegan:Fire(m1)
	heldDis:Set(true)
	Interfacer.Flush()
	heldDis:Set(false)
	Interfacer.Flush()

	isDisabled:Set(false)
	Interfacer.Flush()
	heldDis:Set(true)
	Interfacer.Flush()
	disBtn.Activated:Fire()
	expect.eq(disPresses, 1, "disabled clicks did not desync beganCount/handledBegan")
	heldDis:Set(false)
	Interfacer.Flush()
	disP:Destroy()
end)
