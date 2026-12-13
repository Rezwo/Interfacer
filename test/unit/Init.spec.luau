--!nonstrict
const env = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Interfacer, sert = env.Interfacer, env.sert

const test = sert.test
const rtest = sert.test.roblox
const expect = sert

test("frame · effects auto-flush on the frame hookup", function()
	const a = Interfacer(1)
	const seen = {}
	const e = Interfacer.Effect(function()
		table.insert(seen, a:Get())
	end)
	-- No manual flush: run frames (engine frames in Roblox, Clock.step headless) until the hookup has run the effect.
	expect(
		env.frames(function()
			return seen[1] == 1
		end),
		"creation run flushed by the frame hookup"
	)
	a:Set(2)
	expect(
		env.frames(function()
			return seen[#seen] == 2
		end),
		"set flushed by the frame hookup"
	)
	e:Destroy()
end)

rtest("frame · the hookup flushes at PreRender on a client and at Heartbeat elsewhere", function()
	const RunService = game:GetService("RunService")
	const client = RunService:IsClient()
	const frame = if client then RunService.PreRender else RunService.Heartbeat
	const a = Interfacer(1)
	local seen
	const e = Interfacer.Effect(function()
		seen = a:Get()
	end)
	Interfacer.Flush()
	RunService.Heartbeat:Wait() -- start right after a frame's Heartbeat
	a:Set(2)
	-- The engine may call this handler before Interfacer's own; a thread it defers runs after both, in the same frame step.
	local atStep
	local connection
	connection = frame:Connect(function()
		connection:Disconnect()
		task.defer(function()
			atStep = seen
		end)
	end)
	expect(
		env.frames(function()
			return atStep ~= nil
		end),
		"the step ran"
	)
	expect.eq(atStep, 2, `the {if client then "PreRender" else "Heartbeat"} step itself flushed the effect`)
	e:Destroy()
end)

test("init · Interfacer(plainTable) holds table; Interfacer(customSignal) bridges :Connect()", function()
	const plain = { Value = 1 }
	const tableNode = Interfacer(plain)
	expect(tableNode:Peek() == plain, "Interfacer(plainTable) creates a signal holding the table")
	tableNode:Destroy()
	const ok, err = pcall(function()
		Interfacer(plain, "start")
	end)
	expect(
		not ok and string.find(tostring(err), "only an Instance takes a property name", 1, true) ~= nil,
		"Interfacer(plainTable, second) errors when not an Instance or signal"
	)

	local listener: ((string) -> ())? = nil
	const customSignal = {
		Connect = function(_self, fn: (string) -> ())
			listener = fn
			return {
				Disconnect = function()
					listener = nil
				end,
			}
		end,
	}
	const sigNode = Interfacer(customSignal, "start")
	expect.eq(sigNode:Peek(), "start", "Interfacer(customSignal, initial) seeds initial value")
	if listener then
		listener("fired")
	end
	expect.eq(sigNode:Peek(), "fired", "Interfacer(customSignal, initial) updates on emit")
	sigNode:Destroy()
	expect(listener == nil, "destroying Interfacer(customSignal) disconnects listener")
end)

rtest("init · Interfacer(rbxSignal, initial?) bridges RBXScriptSignal", function()
	const event = Instance.new("BindableEvent")
	const node = Interfacer(event.Event, "start")
	expect.eq(node:Peek(), "start", "Interfacer(rbxSignal, initial) seeds initial value")
	event:Fire("fired")
	expect(
		env.frames(function()
			return node:Peek() == "fired"
		end),
		"Interfacer(rbxSignal, initial) receives emitted payloads"
	)
	node:Destroy()
	event:Destroy()
end)

test("init · exports mount, portal, merge, scale, and fromSignal", function()
	expect(type(Interfacer.Mount) == "function", "Interfacer.Mount is exported")
	expect(type(Interfacer.Portal) == "function", "Interfacer.Portal is exported")
	expect(type(Interfacer.Merge) == "function", "Interfacer.Merge is exported")
	expect(type(Interfacer.Scale) == "function", "Interfacer.Scale is exported")
	expect(type(Interfacer.FromSignal) == "function", "Interfacer.FromSignal is exported")
end)

test("init · exports every public API and namespace member", function()
	const topLevelFns = {
		"Signal",
		"Computed",
		"Effect",
		"Getter",
		"Setter",
		"CreateSignal",
		"CreateMemo",
		"CreateEffect",
		"Scope",
		"Here",
		"Flush",
		"Cleanup",
		"Dispose",
		"GetOwner",
		"WithOwner",
		"Read",
		"Raw",
		"Untrack",
		"IsNode",
		"IsReactive",
		"IsTracking",
		"On",
		"Listen",
		"Context",
		"BindContext",
		"Async",
		"Selector",
		"CreateStore",
		"Split",
		"SplitOwn",
		"TakeChildren",
		"Prop",
		"Own",
		"Merge",
		"Safe",
		"Property",
		"Collection",
		"FromSignal",
		"Model",
		"IsModel",
		"ModelNode",
		"Portal",
		"Show",
		"ShowKeyed",
		"Switch",
		"Presence",
		"Pick",
		"Fallback",
		"ForValue",
		"ForIndex",
		"ForKey",
		"Spring",
		"Tween",
		"Padding",
		"Corner",
		"Stroke",
		"AspectRatio",
		"List",
		"Grid",
		"Flex",
		"Scale",
		"Gradient",
		"SizeConstraint",
		"TextSizeConstraint",
		"Shadow",
		"Mount",
		"Edit",
		"New",
	}
	for _, key in topLevelFns do
		expect(type((Interfacer :: any)[key]) == "function", `Interfacer.{key} is exported`)
	end
	expect(type(Interfacer.Otherwise) == "table", "Interfacer.Otherwise sentinel is exported")

	const namespaces: { [string]: { string } } = {
		Clock = {
			"Now",
			"Wall",
			"Delay",
			"Wait",
			"Defer",
			"Cancel",
			"Connect",
			"Slot",
			"Manual",
			"IsManual",
			"Step",
			"Drain",
			"Reset",
		},
		Color = {
			"Lighten",
			"Saturate",
			"RotateHue",
			"Grayscale",
			"Mix",
			"Luminance",
			"Contrast",
			"Readable",
		},
		Motion = { "Step" },
		Store = { "Insert", "Remove", "Move", "Reconcile", "Unwrap", "Destroy" },
		Find = {
			"Ancestor",
			"AncestorClass",
			"AncestorIsA",
			"Child",
			"ChildClass",
			"ChildIsA",
			"Descendant",
			"Parent",
			"Path",
			"Query",
			"QueryFirst",
		},
	}
	for ns, members in namespaces do
		const tbl = (Interfacer :: any)[ns]
		expect(type(tbl) == "table", `Interfacer.{ns} is a table`)
		for _, member in members do
			expect(type(tbl[member]) == "function", `Interfacer.{ns}.{member} is a function`)
		end
	end
	expect(type(Interfacer.Color.Oklab) == "table" and type(Interfacer.Color.SRGB) == "table", "Interfacer.Color sub-tables exported")

	expect(type(Interfacer.Responsive) == "table", "Interfacer.Responsive is a table")
	expect(type(Interfacer.Responsive.Configuration) == "table", "Interfacer.Responsive.config is a table")
	expect(
		type(Interfacer.Responsive.ScaleOf) == "function" and type(Interfacer.Responsive.BreakpointOf) == "function",
		"Interfacer.Responsive factories are functions"
	)
	const responsiveNodes = {
		"Platform",
		"Viewport",
		"Scale",
		"Breakpoint",
		"DisplaySize",
		"Input",
		"TextSize",
		"ReducedMotion",
		"PreferredTransparency",
	}
	for _, member in responsiveNodes do
		expect(Interfacer.IsNode((Interfacer.Responsive :: any)[member]), `Interfacer.Responsive.{member} is a Node`)
	end

	expect(type(Interfacer.Flags) == "table" and type(Interfacer.Flags.Defaults) == "boolean", "Interfacer.Flags.defaults is a boolean")
	expect(type(Interfacer.Sync) == "table", "Interfacer.Sync is exported as a table")

	for _, ns in { "Clock", "Motion", "Color", "Compat", "Store", "Responsive", "Find", "Defaults", "Flags" } do
		const tbl = (Interfacer :: any)[ns]
		expect(tbl ~= nil and tbl._internal == nil, `Interfacer.{ns}._internal is not exposed publicly`)
	end
	expect(rawget(Interfacer.Sync :: any, "_internal") == nil, "Interfacer.Sync._internal is not exposed publicly")

	const defaultClasses = {
		"Part",
		"BillboardGui",
		"ScreenGui",
		"SurfaceGui",
		"Frame",
		"ImageButton",
		"ImageLabel",
		"VideoFrame",
		"ViewportFrame",
		"ScrollingFrame",
		"TextBox",
		"TextButton",
		"TextLabel",
		"UIListLayout",
		"UIGridLayout",
		"UITableLayout",
		"UIPageLayout",
	}
	expect(type(Interfacer.Defaults) == "table", "Interfacer.Defaults is a table")
	expect(env.Compat.Color3 ~= nil, "Compat.Color3 is loaded in unit tests")
	expect(type(Interfacer.Compat) == "table" and table.isfrozen(Interfacer.Compat), "Interfacer.Compat is a frozen table")
	expect(Interfacer.Compat.IsRoblox == (game ~= nil), "Interfacer.Compat.isRoblox matches runtime")
	expect(type(Interfacer.Compat.TypeOf) == "function", "Interfacer.Compat.typeof is exported")
	for _, dtype in
		{
			"Color3",
			"UDim",
			"UDim2",
			"Vector2",
			"Vector3",
			"CFrame",
			"Rect",
			"NumberRange",
			"Font",
			"TweenInfo",
			"Enum",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"NumberSequence",
			"NumberSequenceKeypoint",
			"Content",
		}
	do
		expect((Interfacer.Compat :: any)[dtype] ~= nil, `Interfacer.Compat.{dtype} is exported`)
	end
	for _, priv in
		{ "setWarnHook", "robloxStubs", "services", "requireRoblox", "task", "warn", "traceback", "getService" }
	do
		expect((Interfacer.Compat :: any)[priv] == nil, `Interfacer.Compat.{priv} remains internal`)
	end
	for _, className in defaultClasses do
		expect(type((Interfacer.Defaults :: any)[className]) == "table", `Interfacer.Defaults.{className} is a table`)
	end

	-- Live read-through Compat proxy reflects post-require Compat updates without exposing internals
	if not env.IS_ROBLOX then
		const savedColor3 = env.Compat.Color3
		const sentinel: any = { Live = true }
		env.Compat.Color3 = sentinel
		expect(Interfacer.Compat.Color3 == sentinel, "Interfacer.Compat reflects live Compat updates post-require")
		env.Compat.Color3 = savedColor3
	end
	local compatCount = 0
	for k in Interfacer.Compat do
		compatCount += 1
		expect((Interfacer.Compat :: any)[k] == (env.Compat :: any)[k], `Interfacer.Compat.__iter yields {k}`)
	end
	expect(compatCount == 18, `Interfacer.Compat.__iter yields 18 whitelisted entries, got {compatCount}`)
	expect(not pcall(function()
		(Interfacer.Compat :: any).Color3 = nil
	end), "Interfacer.Compat is read-only")
end)
