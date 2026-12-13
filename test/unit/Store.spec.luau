--!nonstrict
const env = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Model = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Model")) :: any
	else require("../lib/Model") :: any
const Graph = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer"):WaitForChild("Graph")) :: any
	else require("../../src/Graph") :: any

const Interfacer = env.Interfacer
const sert = env.sert
const IS_ROBLOX = env.IS_ROBLOX
const test = sert.test
const expect = sert
const new = Interfacer
const flush = Interfacer.Flush
const Store = Interfacer.Store

const function fullCollect(): boolean
	const collect = if IS_ROBLOX then nil else (_G :: any).collectgarbage
	return collect ~= nil and (pcall(collect, "collect"))
end

test("store · metatable'd values stay unwrapped; plain tables proxy", function()
	const innerNode = new(7)
	const Class = {}
	Class.__index = Class
	function Class.getValue(self)
		return self.v
	end
	const instObj = setmetatable({ v = 3 }, Class)
	const s = Interfacer.CreateStore({ node = innerNode, obj = instObj, plain = { count = 1 } })
	local sawNode, sawObj, plainProxy = false, false, nil
	const total = new(function()
		local sum = 0
		for key, value in s do
			if key == "node" then
				sawNode = Interfacer.IsNode(value)
				sum += value:Get()
			elseif key == "obj" then
				sawObj = getmetatable(value) == Class
				sum += value:getValue()
			else
				plainProxy = value
				sum += value.count
			end
		end
		return sum
	end)
	expect(total:Get() == 11 and sawNode and sawObj, "iteration yields callable values")
	expect(s.node == innerNode and s.obj == instObj, "__index leaves metatable'd values raw")
	plainProxy.count = 5
	expect(total:Get() == 15, "plain tables stay tracked")
	innerNode:Set(9)
	expect(total:Get() == 17, "node reads stay tracked")
end)

test("store · node-valued keys never alias user nodes", function()
	const userNode = new(7)
	const s = Interfacer.CreateStore({ Slot = userNode })
	const reader = new(function()
		const n = s.Slot
		return if Interfacer.IsNode(n) then n:Get() else n
	end)
	expect(reader:Get() == 7, "baseline read")
	s.Slot = 99
	expect(userNode:Get() == 7 and Interfacer.IsNode(userNode), "replaced key leaves user node untouched")
	expect(reader:Get() == 99, "reader sees the replacement")
	Store.Destroy(s)
	expect(getmetatable(userNode) ~= nil and userNode:Get() == 7, "store teardown spares the user node")

	const nodeA, nodeB = new(1), new(2)
	const s2 = Interfacer.CreateStore({ nodeA, nodeB })
	const first = new(function()
		const n = s2[1]
		return if Interfacer.IsNode(n) then n:Get() else n
	end)
	const second = new(function()
		const n = s2[2]
		return if Interfacer.IsNode(n) then n:Get() else n
	end)
	expect(first:Get() == 1 and second:Get() == 2, "node array baseline")
	expect(Store.Remove(s2, 1) == nodeA, "remove returns the user node")
	expect(nodeA:Get() == 1 and nodeB:Get() == 2 and getmetatable(nodeA) ~= nil, "user nodes uncorrupted")
	expect(first:Get() == 2 and second:Get() == nil, "readers shift")
end)

test("store · function values stay opaque leaves through every set path", function()
	local calls = 0
	const fnA = function()
		calls += 1
		return "A"
	end
	const fnB = function()
		calls += 1
		return "B"
	end

	const s = Interfacer.CreateStore({ cb = fnA })
	const reader = new(function()
		return s.cb
	end)
	expect(reader:Get() == fnA, "baseline read")
	s.cb = fnB
	expect(reader:Get() == fnB, "newindex returns the new fn")

	const arr = Interfacer.CreateStore({ fnA, fnB })
	const first = new(function()
		return arr[1]
	end)
	expect(first:Get() == fnA, "array baseline")
	Store.Remove(arr, 1)
	expect(first:Get() == fnB, "remove shift returns the fn raw")
	Store.Insert(arr, 1, fnA)
	expect(first:Get() == fnA, "insert shift returns the fn raw")
	Store.Reconcile(s, { cb = fnA })
	expect(reader:Get() == fnA, "reconcile swaps the fn leaf")
	expect(calls == 0, "stored fns never executed")
end)

test("store.reconcile · rejects non-store and non-table args", function()
	const s = Interfacer.CreateStore({ a = 1 })
	expect((pcall(Store.Reconcile, {}, { a = 1 })) == false, "non-proxy target rejected")
	expect((pcall(Store.Reconcile, s, 5 :: any)) == false, "non-table newData rejected")
end)

test("store · a raw table can be re-wrapped after its store's scope is destroyed", function()
	const raw = { hp = 100 }
	local s
	Interfacer.Scope(function()
		s = Interfacer.CreateStore(raw)
	end):Destroy()
	const s2 = Interfacer.CreateStore(raw)
	expect(getmetatable(s2) ~= nil and s2 ~= s, "a fresh proxy over the same raw table")
	Store.Destroy(s2)
end)

test("store.reconcile · duplicate keys alias one element, with a warning", function()
	const s = Interfacer.CreateStore({ { Id = 1, Name = "a" } })
	const warnings = env.warnings(function()
		Store.Reconcile(s, { { Id = 1, Name = "b" }, { Id = 1, Name = "c" } }, "Id")
	end)
	expect(#warnings == 1 and string.find(warnings[1], "duplicate key", 1, true) ~= nil, "warned once")
	const raw = Store.Unwrap(s)
	expect(raw[1] == raw[2], "duplicate keys collapse onto one reused element")
end)

test("store · a dropped unowned store is garbage collected", function()
	if not fullCollect() then
		return
	end
	const weak = setmetatable({}, { __mode = "v" })
	do
		const s = Interfacer.CreateStore({ hp = 100, Nested = { mp = 50 }, list = { 1, 2 } })
		const c = new(function()
			return s.hp + s.Nested.mp + #s.list
		end)
		expect(c:Get() == 152, "the store is read through a computed")
		weak.CreateStore, weak.Nested = s, s.Nested
	end
	fullCollect()
	expect(weak.CreateStore == nil, "the root proxy was collected")
	expect(weak.Nested == nil, "the nested proxy went with it")
end)

test("store · a live store keeps its nested proxies and their nodes across a collection", function()
	const s = Interfacer.CreateStore({ player = { hp = 100 } })
	local runs, last = 0, 0
	const e = Interfacer.Effect(function()
		runs += 1
		last = s.player.hp
	end)
	flush()
	fullCollect()
	s.player.hp = 90
	flush()
	expect(runs == 2 and last == 90, "the write reaches the reader through the same nested node")
	e:Destroy()
	Store.Destroy(s)
end)

test("store · Store.Destroy tears down every proxy, and its readers stop depending on it", function()
	const s = Interfacer.CreateStore({ count = 1, Nested = { mp = 50 } })
	const nested = s.Nested
	local runs = 0
	const c = new(function()
		runs += 1
		return s.count + s.Nested.mp + #s
	end)
	expect(c:Get() == 51 and runs == 1, "the computed read three nodes")
	Store.Destroy(s)
	expect(getmetatable(s) == nil and getmetatable(nested) == nil, "the proxies are stripped")
	const before = runs
	expect(c:Get() == 51 and runs == before, "the computed no longer depends on the store")
end)

test("store · Interfacer.Dispose and Interfacer.Cleanup tear the store down, not its elements", function()
	const a, b = Interfacer.Signal(1), Interfacer.Signal(2)
	const s = Interfacer.CreateStore({ a, b })
	const c = new(function()
		return s[1]:Get() + #s
	end)
	expect(c:Get() == 3, "the array store is read")
	Interfacer.Dispose(s)
	expect(getmetatable(s) == nil, "dispose destroyed the store")
	expect(a:Get() == 1 and b:Get() == 2, "its node elements are untouched")
	Interfacer.Dispose(s)
	expect(a:Get() == 1, "a second dispose does not reach the elements either")

	local scoped
	const owner = Interfacer.Scope(function()
		scoped = Interfacer.CreateStore({ a, b })
	end)
	const outer = Interfacer.CreateStore({ a })
	owner:Destroy()
	Interfacer.Scope(function()
		Interfacer.Cleanup(outer)
	end):Destroy()
	expect(getmetatable(scoped) == nil and getmetatable(outer) == nil, "cleanup(store) runs the same teardown")
	expect(a:Get() == 1 and b:Get() == 2, "the elements survive")
	a:Destroy()
	b:Destroy()
end)

test("store.reconcile · regression: elements past an array border survive", function()
	const s = Interfacer.CreateStore({ "a", "b" })
	Store.Reconcile(s, { [2] = "c" })
	sert.eq(Store.Unwrap(s), { [2] = "c" }, "the sparse [2] past the new border is kept")

	const keyed = Interfacer.CreateStore({ [1] = "s", [2] = { n = 1 } })
	const row = keyed[2]
	Store.Reconcile(keyed, { [2] = { n = 1 }, [5] = 1 }, "Id")
	expect(keyed[2] == row and Store.Unwrap(keyed)[1] == nil, "keyed: [2] past the new border reconciles in place")

	const sparse = Interfacer.CreateStore({ [2] = { n = 1 } })
	const sparseRow = sparse[2]
	Store.Reconcile(sparse, { 1, { n = 2 } }, "Id")
	expect(sparse[2] == sparseRow and sparseRow.n == 2, "keyed: [2] past the old border reconciles in place")
end)

test("store.reconcile · regression: keyed rows without the key reconcile by position", function()
	const s = Interfacer.CreateStore({ { x = 1 } })
	const row = s[1]
	local runs = 0
	const reader = Interfacer.Effect(function()
		runs += 1
		const _ = s[1].x
	end)
	flush()
	Store.Reconcile(s, { { x = 1 } }, "Id")
	flush()
	expect(s[1] == row and runs == 1, "an unchanged keyless row keeps its proxy and fires nothing")
	Store.Reconcile(s, { { x = 2 } }, "Id")
	flush()
	expect(s[1] == row and runs == 2 and row.x == 2, "a changed keyless row is updated in place")
	reader:Destroy()
end)

test("store.reconcile · regression: an identical unread row fires nothing", function()
	const s = Interfacer.CreateStore({ list = { { Id = 1, v = 1 } } })
	const raw = Store.Unwrap(s).list[1]
	local runs = 0
	const length = Interfacer.Computed(function()
		runs += 1
		return #s.list
	end)
	expect(length:Get() == 1 and runs == 1, "baseline")
	for _, keyed in { false, true } do
		Store.Reconcile(s, { list = { { Id = 1, v = 1 } } }, if keyed then "Id" else nil)
		expect(length:Get() == 1 and runs == 1, `no length re-run (keyed: {keyed})`)
	end
	Store.Reconcile(s, { list = { { Id = 1, v = 2 } } })
	expect(Store.Unwrap(s).list[1] == raw and raw.v == 2, "the unread row is updated in place")
	length:Destroy()
end)

test("store · a cleared key keeps serving its readers, observed or not", function()
	const s = Interfacer.CreateStore({ a = 1, b = 1, c = 1 })
	const reader = Interfacer.Computed(function()
		return (s.a or 0) + (s.b or 0) + (s.c or 0)
	end)
	expect(reader:Get() == 3, "a read makes per-key nodes")
	reader:Destroy()
	s.a = nil

	local runs, last = 0, nil
	const watcher = Interfacer.Effect(function()
		runs += 1
		last = s.b
	end)
	flush()
	s.b = nil
	flush()
	expect(last == nil and runs == 2, "an observed key's reader sees the clear")

	const writer = Interfacer.Effect(function()
		if s.c ~= nil then
			s.c = nil
		end
	end)
	flush()
	s.c = 5
	flush()
	expect(s.c == nil, "the run still tracks the key it cleared, and clears it again")

	s.a = 2
	const again = Interfacer.Computed(function()
		return s.a
	end)
	expect(again:Get() == 2, "a dropped key is read through a fresh node")
	s.a = 3
	expect(again:Get() == 3, "which tracks writes")
	watcher:Destroy()
	writer:Destroy()
	again:Destroy()
end)

-- Store model property ------------------------------------------------------------------------------------------------

const ROOT_KEYS = { "a", "b", 1, 2, 5 }
const READ_SPECS = {
	{ Path = {} },
	{ Path = { "a" } },
	{ Path = { "b" } },
	{ Path = { 2 } },
	{ Path = { 5 } },
	{ Path = { "a", "x" } },
	{ Path = { "b", "y" } },
	{ Path = { "list" } },
	{ Path = { "list" }, len = true },
	{ Path = { "list", 1 } },
	{ Path = { "list", 2, "v" } },
	{ Path = { "list", 3 } },
	{ Path = { "list", 1, "v" } },
	{ Path = { "list", 3, "v" } },
}

const function plain(value: any): any
	if type(value) ~= "table" then
		return value
	end
	const out = {}
	for key, item in value do
		out[key] = plain(item)
	end
	return out
end

const function readSpec(root: any, spec: any): any
	local value = root
	for _, key in spec.Path do
		if type(value) ~= "table" then
			value = nil
			break
		end
		value = value[key]
	end
	if spec.len then
		return if type(value) == "table" then #value else nil
	end
	return plain(value)
end

const function readSet(root: any, spec: any): { [any]: { [any]: boolean } }
	const set = {}
	const function mark(t: any, key: any)
		const keys = set[t] or {}
		keys[key] = true
		set[t] = keys
	end
	local value = root
	for _, key in spec.Path do
		if type(value) ~= "table" then
			return set
		end
		mark(value, key)
		value = value[key]
	end
	const function deep(t: any)
		if type(t) == "table" then
			mark(t, "*")
			if not spec.len then
				for _, item in t do
					deep(item)
				end
			end
		end
	end
	deep(value)
	return set
end

const function reachable(root: any): ({ [any]: boolean }, boolean)
	local seen, aliased = {}, false
	const function visit(t: any)
		if seen[t] then
			aliased = true
			return
		end
		seen[t] = true
		for _, item in t do
			if type(item) == "table" then
				visit(item)
			end
		end
	end
	visit(root)
	return seen, aliased
end

const function hasAlias(root: any): boolean
	return (select(2, reachable(root)))
end

const function show(value: any): string
	if type(value) ~= "table" then
		return if type(value) == "string" then `"{value}"` else tostring(value)
	end
	const keys = {}
	for key in value do
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	const parts = {}
	for _, key in keys do
		table.insert(parts, `{key}={show(value[key])}`)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

const function genField(g): number?
	const n = g:int(0, 2)
	return if n == 0 then nil else n
end

const function genRootValue(g): any
	const kind = g:weighted({ { 2, "nil" }, { 3, "scalar" }, { 3, "record" } })
	if kind == "nil" then
		return nil
	elseif kind == "scalar" then
		return g:pick({ 1, 2, "s" })
	end
	return { x = genField(g), y = genField(g) }
end

const function genList(g, current: { any }?, nextId: () -> number): { any }
	const pool = if current then table.clone(current) else {}
	const out = {}
	for _ = 1, g:int(0, math.min(4, g.size + 1)) do
		if #pool > 0 and g:bool(0.7) then
			const row = table.remove(pool, g:int(1, #pool))
			table.insert(out, { Id = row.Id, v = if g:bool() then row.v else g:int(1, 3) })
		else
			table.insert(out, { Id = nextId(), v = g:int(1, 3) })
		end
	end
	return out
end

const function nextStateId(state: any): number
	state.idCounter += 1
	return state.idCounter
end

const function captureProxy(sut: any, value: any)
	if type(value) == "table" and getmetatable(value) ~= nil then
		const raw = Store.Unwrap(value)
		const known = sut.proxies[raw]
		sert(known == nil or known == value, "a reachable raw table kept its proxy")
		sut.proxies[raw] = value
	end
end

const function walkStore(sut: any, path: { any }): any
	local value = sut.CreateStore
	for _, key in path do
		if type(value) ~= "table" then
			return nil
		end
		value = value[key]
		captureProxy(sut, value)
	end
	return value
end

const function leafWrite(state: any, t: any, key: any, new: any)
	if t[key] ~= new then
		table.insert(state.Touched, { t, key })
	end
	t[key] = new
end

const function checkReaders(state: any, sut: any, where: string)
	for _, reader in sut.readers do
		const seen = if reader.Effect then reader.Value else reader.Node:Get()
		sert.eq(
			seen,
			readSpec(state.mirror, reader.Spec),
			`{where}: reader of {show(reader.Spec)} (effect: {reader.Effect})`
		)
		const set = reader.Set
		if set and not state.dirtyAll then
			local hit = false
			for _, write in state.Touched do
				const keys = set[write[1]]
				hit = hit or (keys ~= nil and (keys[write[2]] or keys["*"]) ~= nil)
			end
			if not hit then
				sert.eq(reader.runs, reader.checkedRuns, `{where}: no write reached {show(reader.Spec)}, no re-run`)
			end
		end
	end
	for _, reader in sut.readers do
		reader.Set, reader.checkedRuns = readSet(state.mirror, reader.Spec), reader.runs
	end
	table.clear(state.Touched)
	state.dirtyAll = false
end

const function settleReaders(sut: any): { number }
	Interfacer.Flush()
	const counts = {}
	for index, reader in sut.readers do
		if not reader.Effect then
			reader.Node:Get()
		end
		counts[index] = reader.runs
	end
	return counts
end

const function listOf(state: any, sut: any): ({ any }?, any)
	const list = state.mirror.list
	if type(list) == "table" then
		return list, walkStore(sut, { "list" })
	end
	return nil, nil
end

const function runReconcileStep(op: string, state: any, sut: any, arg: { keyed: boolean, Snapshot: any })
	const keyed = arg.keyed
	const list = listOf(state, sut)
	if hasAlias(state.mirror) or (op == "reconcileList" and not list) then
		return
	end
	const snapshot = if op == "reconcileSame" then plain(state.mirror) else plain(arg.Snapshot)
	local before, rows, counts = {}, {}, nil
	const function remember(path: { any })
		const value = walkStore(sut, path)
		if type(value) == "table" then
			before[show(path)] = value
		end
	end
	if op == "reconcileSame" then
		counts = settleReaders(sut)
	else
		if op == "reconcileRoot" then
			for _, key in ROOT_KEYS do
				remember({ key })
			end
			remember({ "list" })
		end
		for index, row in list or {} do
			rows[row.Id] = walkStore(sut, { "list", index })
			remember({ "list", index })
		end
	end

	const target = if op == "reconcileList" then walkStore(sut, { "list" }) else sut.CreateStore
	const result = Store.Reconcile(target, plain(snapshot), if keyed then "Id" else nil)
	sert(result == target, "returns proxy")
	if op == "reconcileList" then
		state.mirror.list = snapshot
	elseif op == "reconcileRoot" then
		state.mirror = snapshot
	end

	if op == "reconcileRoot" then
		for _, key in ROOT_KEYS do
			const old = before[show({ key })]
			if old and type(state.mirror[key]) == "table" then
				sert(walkStore(sut, { key }) == old, `store[{show(key)}] kept its proxy across the reconcile`)
			end
		end
	end
	const newList = state.mirror.list
	if type(newList) == "table" and (op == "reconcileList" or before[show({ "list" })]) then
		for index, row in newList do
			const old = if keyed then rows[row.Id] else before[show({ "list", index })]
			if old then
				sert(walkStore(sut, { "list", index }) == old, `list[{index}] kept its proxy (keyed: {keyed})`)
			end
		end
	end
	if counts then
		sert.eq(settleReaders(sut), counts, "a reconcile that changes nothing runs no reader")
	end
end

local pendingStoreInit: any = nil
const storeModelSpec = {
	init = function()
		const state: any = {
			idCounter = 0,
			mirror = nil,
			Touched = {},
			dirtyAll = false,
			teardownHow = "Store.Destroy",
		}
		const initial: { [any]: any } = {
			a = { x = 1 },
			[1] = "s",
			list = {
				{ Id = nextStateId(state), v = 1 },
				{ Id = nextStateId(state), v = 2 },
				{ Id = nextStateId(state), v = 1 },
			},
		}
		state.mirror = plain(initial)
		pendingStoreInit = { State = state, Initial = initial }
		return state
	end,
	setup = function()
		const info = pendingStoreInit
		pendingStoreInit = nil
		local store
		const storeScope = Interfacer.Scope(function()
			store = Interfacer.CreateStore(plain(info.Initial))
		end)
		const rawRoot = Store.Unwrap(store)
		const readerScope = Interfacer.Scope(function() end)
		return {
			State = info.State,
			CreateStore = store,
			storeScope = storeScope,
			rawRoot = rawRoot,
			readerScope = readerScope,
			proxies = {} :: { [any]: any },
			readers = {},
		}
	end,
	teardown = function(sut)
		const state = sut.State
		const checkOk, checkErr = pcall(function()
			Interfacer.Flush()
			checkReaders(state, sut, "at the end")
		end)
		const how = state.teardownHow
		if how == "scope" then
			sut.storeScope:Destroy()
		elseif how == "Interfacer.Dispose" then
			Interfacer.Dispose(sut.CreateStore)
		else
			Store.Destroy(sut.CreateStore)
		end
		sut.readerScope:Destroy()
		sut.storeScope:Destroy()
		Interfacer.Flush()
		if not checkOk then
			error(checkErr, 0)
		end
		sert(getmetatable(sut.CreateStore) == nil, "the root proxy is stripped")
		for raw, proxy in sut.proxies do
			sert(getmetatable(proxy) == nil, `every nested proxy is torn down ({show(raw)})`)
		end
		sert.eq(sut.rawRoot, state.mirror, "teardown leaves the raw table intact")
	end,
	commands = {
		setRoot = {
			weight = 3,
			gen = function(state, g)
				const key = g:pick({ "a", "b", 1, 2, 5, "list" })
				const value = if key == "list"
					then (if g:bool(0.8)
						then genList(g, nil, function()
							return nextStateId(state)
						end)
						else nil)
					else genRootValue(g)
				return { Key = key, value = value }
			end,
			run = function(sut, arg)
				sut.CreateStore[arg.Key] = plain(arg.value)
			end,
			next = function(state, arg)
				state.teardownHow = arg.teardownHow or state.teardownHow
				if type(arg.value) == "table" or type(state.mirror[arg.Key]) == "table" then
					state.dirtyAll = true
					state.mirror[arg.Key] = plain(arg.value)
				else
					leafWrite(state, state.mirror, arg.Key, arg.value)
				end
			end,
		},
		setField = {
			weight = 3,
			gen = function(_state, g)
				return {
					Key = g:pick(ROOT_KEYS),
					Field = g:pick({ "x", "y" }),
					value = genField(g),
					viaIteration = g:bool(),
				}
			end,
			run = function(sut, arg)
				const state = sut.State
				if type(state.mirror[arg.Key]) == "table" then
					local proxy
					if arg.viaIteration then
						for k, item in sut.CreateStore do
							if k == arg.Key then
								proxy = item
							end
						end
					else
						proxy = sut.CreateStore[arg.Key]
					end
					captureProxy(sut, proxy)
					proxy[arg.Field] = arg.value
				end
			end,
			next = function(state, arg)
				if type(state.mirror[arg.Key]) == "table" then
					leafWrite(state, state.mirror[arg.Key], arg.Field, arg.value)
				end
			end,
		},
		alias = {
			weight = 1,
			gen = function(_state, g)
				return { From = g:pick(ROOT_KEYS), To = g:pick(ROOT_KEYS) }
			end,
			run = function(sut, arg)
				const state = sut.State
				if arg.From ~= arg.To and type(state.mirror[arg.From]) == "table" then
					sut.CreateStore[arg.To] = walkStore(sut, { arg.From })
				end
			end,
			next = function(state, arg)
				state.dirtyAll = true
				if arg.From ~= arg.To and type(state.mirror[arg.From]) == "table" then
					state.mirror[arg.To] = state.mirror[arg.From]
				end
			end,
		},
		insert = {
			weight = 3,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const how = g:pick({ "append", "past the end", "at" })
				const pos = if list then g:int(1, #list + 1) else 1
				const row = { Id = nextStateId(state), v = g:int(1, 3) }
				return { how = how, pos = pos, row = row }
			end,
			run = function(sut, arg)
				const list, proxy = listOf(sut.State, sut)
				if list then
					const pos = math.clamp(arg.pos, 1, #list + 1)
					if arg.how == "append" then
						Store.Insert(proxy, plain(arg.row))
					elseif arg.how == "past the end" then
						proxy[#list + 1] = plain(arg.row)
					else
						Store.Insert(proxy, pos, plain(arg.row))
					end
				end
			end,
			next = function(state, arg)
				state.dirtyAll = true
				const list = state.mirror.list
				if type(list) == "table" then
					const pos = math.clamp(arg.pos, 1, #list + 1)
					const row = plain(arg.row)
					if arg.how == "append" or arg.how == "past the end" then
						table.insert(list, row)
					else
						table.insert(list, pos, row)
					end
				end
			end,
		},
		remove = {
			weight = 3,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const pos = if g:bool() and list and #list > 0 then g:int(1, #list) else nil
				return pos
			end,
			run = function(sut, pos)
				const list, proxy = listOf(sut.State, sut)
				if list then
					const validPos = if pos ~= nil and pos >= 1 and pos <= #list then pos else nil
					const expected = list[validPos or #list]
					return {
						removed = Store.Remove(proxy, validPos),
						expected = expected,
						validPos = validPos,
						hadList = true,
					}
				end
				return { hadList = false }
			end,
			post = function(_state, _sut, _pos, res)
				if res.hadList then
					sert.eq(res.removed, res.expected, "Store.remove returns the removed element")
				end
			end,
			next = function(state, _pos, res)
				state.dirtyAll = true
				if res.hadList then
					table.remove(state.mirror.list, res.validPos)
				end
			end,
		},
		move = {
			weight = 2,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const n = if list and #list > 0 then #list else 1
				return { From = g:int(1, n), To = g:int(1, n) }
			end,
			run = function(sut, arg)
				const list, proxy = listOf(sut.State, sut)
				if list and #list > 0 then
					const from, to = math.clamp(arg.From, 1, #list), math.clamp(arg.To, 1, #list)
					Store.Move(proxy, from, to)
				end
			end,
			next = function(state, arg)
				state.dirtyAll = true
				const list = state.mirror.list
				if type(list) == "table" and #list > 0 then
					const from, to = math.clamp(arg.From, 1, #list), math.clamp(arg.To, 1, #list)
					table.insert(list, to, table.remove(list, from))
				end
			end,
		},
		setRow = {
			weight = 2,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const n = if list and #list > 0 then #list else 1
				return { Index = g:int(1, n), value = g:int(1, 3) }
			end,
			run = function(sut, arg)
				const list = listOf(sut.State, sut)
				if list and #list > 0 then
					const index = math.clamp(arg.Index, 1, #list)
					walkStore(sut, { "list", index }).v = arg.value
				end
			end,
			next = function(state, arg)
				const list = state.mirror.list
				if type(list) == "table" and #list > 0 then
					const index = math.clamp(arg.Index, 1, #list)
					leafWrite(state, list[index], "v", arg.value)
				end
			end,
		},
		aliasRow = {
			weight = 1,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const n = if list and #list > 1 then #list else 2
				return { From = g:int(1, n), To = g:int(1, n) }
			end,
			run = function(sut, arg)
				const list, proxy = listOf(sut.State, sut)
				if list and #list > 1 then
					const from, to = math.clamp(arg.From, 1, #list), math.clamp(arg.To, 1, #list)
					if from ~= to then
						proxy[to] = walkStore(sut, { "list", from })
					end
				end
			end,
			next = function(state, arg)
				state.dirtyAll = true
				const list = state.mirror.list
				if type(list) == "table" and #list > 1 then
					const from, to = math.clamp(arg.From, 1, #list), math.clamp(arg.To, 1, #list)
					if from ~= to then
						list[to] = list[from]
					end
				end
			end,
		},
		badPos = {
			weight = 1,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const n = if list then #list else 0
				return {
					Kind = g:pick({ "insert", "remove", "move" }),
					bad = g:pick({ 0, n + 2, 1.5, "1" }),
				}
			end,
			run = function(sut, arg)
				const list, proxy = listOf(sut.State, sut)
				if list then
					const n = #list
					const bad = if type(arg.bad) == "number" and arg.bad > 1.5 then n + 2 else arg.bad
					const beyond = if bad == n + 2 then n + 1 else bad
					local ok
					if arg.Kind == "insert" then
						ok = pcall(Store.Insert, proxy, bad, { Id = 0, v = 0 })
					elseif arg.Kind == "remove" then
						ok = pcall(Store.Remove, proxy, beyond)
					else
						ok = pcall(Store.Move, proxy, if n > 0 then 1 else bad, beyond)
					end
					sert(not ok, `Store.{arg.Kind} rejects position {show(bad)}`)
				end
			end,
		},
		reconcileLeaf = {
			weight = 2,
			gen = function(state, g)
				const keyed = g:bool()
				const choices: { any } = {}
				for _, key in ROOT_KEYS do
					if type(state.mirror[key]) == "table" then
						table.insert(choices, { Kind = "nested", Key = key, Field = g:pick({ "x", "y" }) })
					else
						table.insert(choices, { Kind = "root", Key = key })
					end
				end
				if type(state.mirror.list) == "table" and #state.mirror.list > 0 then
					table.insert(choices, { Kind = "row", Index = g:int(1, #state.mirror.list) })
				end
				return { keyed = keyed, Target = g:pick(choices), value = g:int(1, 3) }
			end,
			run = function(sut, arg)
				const state = sut.State
				if not hasAlias(state.mirror) then
					const target = arg.Target
					if target.Kind == "nested" and type(state.mirror[target.Key]) == "table" then
						leafWrite(state, state.mirror[target.Key], target.Field, arg.value)
					elseif target.Kind == "row" and type(state.mirror.list) == "table" and #state.mirror.list > 0 then
						const idx = math.clamp(target.Index, 1, #state.mirror.list)
						leafWrite(state, state.mirror.list[idx], "v", arg.value)
					elseif target.Kind == "root" and type(state.mirror[target.Key]) ~= "table" then
						leafWrite(state, state.mirror, target.Key, arg.value)
					end
					Store.Reconcile(sut.CreateStore, plain(state.mirror), if arg.keyed then "Id" else nil)
				end
			end,
		},
		reconcileList = {
			weight = 2,
			gen = function(state, g)
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				return {
					keyed = g:bool(),
					Snapshot = genList(g, list, function()
						return nextStateId(state)
					end),
				}
			end,
			run = function(sut, arg)
				const state = sut.State
				state.dirtyAll = true
				runReconcileStep("reconcileList", state, sut, arg)
			end,
		},
		reconcileRoot = {
			weight = 2,
			gen = function(state, g)
				const keyed = g:bool()
				if g.size <= 3 then
					const snapshot = plain(state.mirror)
					snapshot.a = genRootValue(g)
					return { keyed = keyed, Snapshot = snapshot }
				end
				const list = if type(state.mirror.list) == "table" then state.mirror.list else nil
				const snapshot = {}
				for _, key in ROOT_KEYS do
					const current = state.mirror[key]
					if g:bool(0.6) then
						snapshot[key] = plain(current)
						if type(current) == "table" and g:bool() then
							snapshot[key][g:pick({ "x", "y" })] = genField(g)
						end
					else
						snapshot[key] = genRootValue(g)
					end
				end
				snapshot.list = if g:bool(0.9)
					then genList(g, list, function()
						return nextStateId(state)
					end)
					else g:pick({ 1, "s" })
				return { keyed = keyed, Snapshot = snapshot }
			end,
			run = function(sut, arg)
				const state = sut.State
				state.dirtyAll = true
				runReconcileStep("reconcileRoot", state, sut, arg)
			end,
		},
		reconcileSame = {
			weight = 1,
			gen = function(_state, g)
				return { keyed = g:bool(), Snapshot = nil }
			end,
			run = function(sut, arg)
				runReconcileStep("reconcileSame", sut.State, sut, arg)
			end,
		},
		reader = {
			weight = 3,
			gen = function(_state, g)
				return { Spec = g:pick(READ_SPECS), isEffect = g:bool() }
			end,
			run = function(sut, arg)
				const reader = Model.reader(sut.readerScope, arg.isEffect, function()
					return readSpec(sut.CreateStore, arg.Spec)
				end)
				reader.Spec = arg.Spec
				table.insert(sut.readers, reader)
			end,
		},
		dropReader = {
			weight = 1,
			gen = function(_state, g)
				return g:int(1, 8)
			end,
			run = function(sut, index)
				if #sut.readers > 0 then
					const i = math.clamp(index, 1, #sut.readers)
					table.remove(sut.readers, i).Node:Destroy()
				end
			end,
		},
		flush = {
			weight = 5,
			run = function(sut)
				Interfacer.Flush()
				checkReaders(sut.State, sut, "after flush")
			end,
		},
	},
	invariants = {
		rootProxyNeverStrippedEarly = function(_state, sut)
			sert(getmetatable(sut.CreateStore) ~= nil, "root proxy stays live until teardown")
		end,
		rawMatchesMirror = function(state, sut)
			sert.eq(Store.Unwrap(sut.CreateStore), state.mirror, "raw table matches the mirror")
		end,
		proxiesConsistent = function(_state, sut)
			const live = reachable(sut.rawRoot)
			for raw, proxy in sut.proxies do
				if live[raw] then
					sert(getmetatable(proxy) ~= nil, `a reachable table's proxy is live ({show(raw)})`)
				else
					sert(getmetatable(proxy) == nil, `a displaced table's proxy is torn down ({show(raw)})`)
					sut.proxies[raw] = nil
				end
			end
		end,
	},
}

sert.model("store · random writes, array ops and reconciles match a plain-table mirror", storeModelSpec, {
	runs = 200,
	length = 30,
	exhaustive = { size = 1 },
	regressions = { 894361127 },
})

test("store · model replay covers nested writes, array ops, reconciles and readers", function()
	const state, sut = sert.model.replay(storeModelSpec, {
		{ "reader", { Spec = { Path = { "a", "x" } }, isEffect = false } },
		{ "reader", { Spec = { Path = { "list" }, len = true }, isEffect = true } },
		{ "flush" },
		{ "setField", { Key = "a", Field = "x", value = 2, viaIteration = false } },
		{ "flush" },
		{ "insert", { how = "append", pos = 4, row = { Id = 10, v = 3 } } },
		{ "move", { From = 1, To = 3 } },
		{ "setRow", { Index = 2, value = 1 } },
		{ "reconcileSame", { keyed = true } },
		{ "reconcileLeaf", { keyed = true, Target = { Kind = "nested", Key = "a", Field = "x" }, value = 3 } },
		{ "reconcileList", { keyed = true, Snapshot = { { Id = 2, v = 2 }, { Id = 10, v = 3 } } } },
		{ "remove", 1 },
		{ "setRoot", { Key = "b", value = { x = 1, y = 2 }, teardownHow = "Interfacer.Dispose" } },
		{ "flush" },
		{ "dropReader", 1 },
	})
	expect(state.mirror.a.x == 3 and #state.mirror.list == 1 and getmetatable(sut.CreateStore) == nil)
end)

sert.laws.differential("store · nested proxy mutations, array ops and reconciles match pure functional oracle", {
	gen = sert.gen.list(
		sert.gen.record({
			op = sert.gen.pick({ "addScore", "pushItem", "popItem", "moveItem", "reconcileBonus" }),
			Val = sert.gen.int(1, 50),
			idx = sert.gen.int(1, 4),
		}),
		1,
		12
	),
	oracle = function(ops)
		local score = 10
		local bonus = 2
		const items: { number } = { 5, 15, 25 }
		for _, step in ops do
			if step.op == "addScore" then
				score += step.Val
			elseif step.op == "pushItem" then
				table.insert(items, step.Val)
			elseif step.op == "popItem" then
				if #items > 0 then
					const pos = math.clamp(step.idx, 1, #items)
					table.remove(items, pos)
				end
			elseif step.op == "moveItem" then
				if #items > 1 then
					const from = math.clamp(step.idx, 1, #items)
					const to = math.clamp((step.Val % #items) + 1, 1, #items)
					const v = table.remove(items, from) :: number
					table.insert(items, to, v)
				end
			elseif step.op == "reconcileBonus" then
				bonus = step.Val
			end
		end
		local sum = 0
		const parts: { string } = {}
		for _, v in items do
			sum += v
			table.insert(parts, tostring(v))
		end
		const total = (score + sum) * bonus
		return `{total}|{#items}:{table.concat(parts, ",")}`
	end,
	sut = function(ops)
		const st = Interfacer.CreateStore({
			stats = { score = 10, bonus = 2 },
			items = { 5, 15, 25 },
		})
		local latestEffect = ""
		local totalNode
		const scope = Interfacer.Scope(function()
			const sumNode = Interfacer.Computed(function()
				local s = 0
				for _, v in st.items do
					s += v
				end
				return s
			end)
			totalNode = Interfacer.Computed(function()
				return (st.stats.score + sumNode()) * st.stats.bonus
			end)
			Interfacer.Effect(function()
				const parts: { string } = {}
				for _, v in st.items do
					table.insert(parts, tostring(v))
				end
				latestEffect = `{totalNode()}|{#st.items}:{table.concat(parts, ",")}`
			end)
		end)
		Interfacer.Flush()

		for _, step in ops do
			if step.op == "addScore" then
				st.stats.score += step.Val
			elseif step.op == "pushItem" then
				Store.Insert(st.items, step.Val)
			elseif step.op == "popItem" then
				if #st.items > 0 then
					const pos = math.clamp(step.idx, 1, #st.items)
					Store.Remove(st.items, pos)
				end
			elseif step.op == "moveItem" then
				if #st.items > 1 then
					const from = math.clamp(step.idx, 1, #st.items)
					const to = math.clamp((step.Val % #st.items) + 1, 1, #st.items)
					Store.Move(st.items, from, to)
				end
			elseif step.op == "reconcileBonus" then
				Store.Reconcile(st.stats, { score = st.stats.score, bonus = step.Val })
			end
			Interfacer.Flush()
		end

		scope:Destroy()
		Interfacer.Dispose(st)
		Interfacer.Flush()
		return latestEffect
	end,
}, { runs = 80 })

test("store · validation bounds, observed move resync, mixed reconcile keys, and teardown idempotency", function()
	const okInit = pcall(Interfacer.CreateStore, 123 :: any)
	expect(not okInit, "Interfacer.CreateStore rejects non-table initial state")

	const arr = Interfacer.CreateStore({ "a", "b", "c" })
	for _, badPos in { 0, 1.5, 5 } do
		expect(not (pcall(Store.Insert, arr, badPos, "x")), `Store.insert rejects out-of-range pos {badPos}`)
	end
	for _, badPos in { 0, 1.5, 4 } do
		expect(not (pcall(Store.Remove, arr, badPos)), `Store.remove rejects out-of-range pos {badPos}`)
		expect(not (pcall(Store.Move, arr, badPos, 1)), `Store.move rejects out-of-range from {badPos}`)
		expect(not (pcall(Store.Move, arr, 1, badPos)), `Store.move rejects out-of-range to {badPos}`)
	end

	const scope, mid = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			return arr[2]
		end)
	end)
	expect(mid() == "b", "initial observed middle slot")
	Store.Move(arr, 1, 3)
	flush()
	expect(mid() == "c" and arr[1] == "b" and arr[3] == "a", "Store.move resyncs observed slot nodes")
	scope:Destroy()
	Store.Destroy(arr)

	const mixed = Interfacer.CreateStore({} :: { [any]: any })
	const iterScope, keysSeen = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			local n = 0
			for _ in mixed do
				n += 1
			end
			return n
		end)
	end)
	expect(keysSeen() == 0, "empty store initially")
	Store.Reconcile(mixed, { [1] = "first", [2] = "second", [1.5] = "fractional" })
	flush()
	expect(
		keysSeen() == 3 and mixed[1] == "first" and mixed[2] == "second" and mixed[1.5] == "fractional",
		"reconcile handles empty->array transition and fractional numeric keys"
	)

	const mapStore = Interfacer.CreateStore({ a = 1 } :: { [string]: any })
	const mapScope, mapCount = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			local n = 0
			for _ in mapStore do
				n += 1
			end
			return n
		end)
	end)
	expect(mapCount() == 1, "initial map count")
	Store.Reconcile(mapStore, { a = 1, b = 2 })
	flush()
	expect(mapCount() == 2 and mapStore.b == 2, "reconcile wakes structural iterators when adding map keys")

	local leafDestroyed = 0
	const aScope, aReader = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			return mapStore.a
		end)
	end)
	expect(aReader() == 1, "leaf reader subscribed")
	const aNode = (getmetatable(mapStore) :: any).Nodes.a
	aNode:OnDestroy(function()
		leafDestroyed += 1
	end)
	Store.Destroy(mapStore)
	expect(
		leafDestroyed == 1 and getmetatable(mapStore) == nil and Store.Unwrap(mapStore) == mapStore,
		"Store.Destroy destroys leaf nodes and unregisters proxy"
	)
	Interfacer.Dispose(mapStore) -- second dispose is a safe no-op
	aScope:Destroy()
	iterScope:Destroy()
	mapScope:Destroy()
	Store.Destroy(mixed)
end)

test("store · Destroy data key does not shadow store methods and diamond shared tables stay reactive", function()
	const sharedLeaf = { count = 1 }
	const st = Interfacer.CreateStore({
		Destroy = "label",
		Left = sharedLeaf,
		Right = sharedLeaf,
	})
	local seenDestroy = nil
	const sc, derived = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			seenDestroy = st.Destroy
			return st.Left.count + st.Right.count
		end)
	end)
	expect(derived() == 2 and seenDestroy == "label", "Destroy key reads data rather than method")
	st.Destroy = "updated"
	flush()
	expect(derived() == 2 and seenDestroy == "updated", "writing Destroy key notifies dependents")

	st.Left.count = 4
	flush()
	expect(st.Right.count == 4 and derived() == 8, "diamond shared table updates sibling references reactively")

	Interfacer.Dispose(st)
	sc:Destroy()
end)

test("store · shallow toRaw unwrapping, 2-node orphaned proxy cycles, root promotion, and cyclic reconcile", function()
	-- 1. Shallow toRaw on direct proxy assignment and frozen table preservation
	const inner = Interfacer.CreateStore({ count = 5 })
	const frozenPart = table.freeze({ Tag = "frozen" })
	const frozenRoot = table.freeze({ a = 1 })
	const cyclicPlain: { [string]: any } = { Name = "loop" }
	cyclicPlain.self = cyclicPlain
	const outer = Interfacer.CreateStore({
		plain = { Loop = cyclicPlain, ro = frozenPart },
		roRoot = frozenRoot,
	})
	expect(outer.plain.ro == frozenPart, "frozen subtable stays unproxied on store read")
	expect(outer.roRoot == frozenRoot, "frozen top-level table stays unproxied on store read")
	const sink = Interfacer.CreateStore({} :: any)
	sink.direct = inner
	sink.Nested = { Ref = cyclicPlain, ro = frozenPart }
	const unwrapped = Store.Unwrap(sink)
	expect(
		unwrapped.direct == Store.Unwrap(inner) and unwrapped.direct.count == 5,
		"direct proxy assignment stores raw backing table"
	)
	expect(unwrapped.Nested.Ref.self == cyclicPlain, "plain cyclic table keeps reference on shallow write")
	expect(unwrapped.Nested.ro == frozenPart, "unwrap preserves frozen subtable identity")
	expect(Store.Unwrap(outer.roRoot) == frozenRoot, "unwrap preserves frozen root table")
	Store.Destroy(sink)
	Store.Destroy(outer)
	Store.Destroy(inner)

	-- 2. Orphaned 2-node proxy cycle cleanup (isRootReachable cycle walk + destroyProxy seen guard)
	local destroyedLeaves = 0
	const a = Interfacer.CreateStore({ Tag = "A" } :: any)
	const b = Interfacer.CreateStore({ Tag = "B" } :: any)
	const root = Interfacer.CreateStore({ Entry = a } :: any)
	const watchScope, reader = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			return `{a.Tag}-{b.Tag}`
		end)
	end)
	expect(reader() == "A-B", "cycle nodes observed");
	(getmetatable(a) :: any).Nodes.Tag:OnDestroy(function()
		destroyedLeaves += 1
	end);
	(getmetatable(b) :: any).Nodes.Tag:OnDestroy(function()
		destroyedLeaves += 1
	end)
	a.other = b
	b.other = a
	-- Demote a and b from explicit roots by destroying only root ownership semantics? No: make sub-cycle created under root
	Store.Destroy(root)
	Store.Destroy(a) -- destroying explicit root a removes root meta; b is orphaned or destroyed if root demoted
	Store.Destroy(b)
	expect(destroyedLeaves == 2, "destroying cyclic proxies cleans up all leaf nodes")

	-- True non-root 2-node cycle orphaned from root
	const container = Interfacer.CreateStore({ node1 = { Val = 1 }, node2 = { Val = 2 } } :: any)
	const p1 = container.node1
	const p2 = container.node2
	const obsScope, obsSum = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			return p1.Val + p2.Val
		end)
	end)
	expect(obsSum() == 3, "observe p1.val and p2.val before orphan test")
	obsScope:Destroy()
	local cycleClean = 0
	(getmetatable(p1) :: any).Nodes.Val:OnDestroy(function()
		cycleClean += 1
	end);
	(getmetatable(p2) :: any).Nodes.Val:OnDestroy(function()
		cycleClean += 1
	end)
	p1.peer = p2
	p2.peer = p1
	container.node2 = nil
	expect(cycleClean == 0, "p2 still reachable from root via container -> node1 -> peer")
	container.node1 = nil
	expect(cycleClean == 2, "orphaning cyclic sub-proxies destroys both without infinite recursion")
	Store.Destroy(container)
	watchScope:Destroy()

	-- 3. Root promotion inside Interfacer.Scope links cleanup
	const host = Interfacer.CreateStore({ Child = { score = 10 } })
	const sub = host.Child
	const obsScore = Interfacer.Computed(function()
		return sub.score
	end)
	expect(obsScore() == 10, "observe sub.score before promotion check")
	obsScore:Destroy()
	local promoDestroyed = 0
	(getmetatable(sub) :: any).Nodes.score:OnDestroy(function()
		promoDestroyed += 1
	end)
	const promoScope = Interfacer.Scope(function()
		const promoted = Interfacer.CreateStore(Store.Unwrap(sub))
		expect(promoted == sub, "promoting sub-proxy returns cached proxy")
	end)
	host.Child = nil :: any
	expect(promoDestroyed == 0, "promoted proxy survives unlinking from original host while scope lives")
	promoScope:Destroy()
	expect(promoDestroyed == 1, "destroying promotion scope disposes promoted root proxy")
	Store.Destroy(host)

	-- 4. Store.insert with shared proxied table + reconcile with syncUnproxied/orphaned/cyclic/NaN keys
	const holder = Interfacer.CreateStore({ list = {}, sub = { old = { orphan = 1 } } } :: any)
	const sharedItem = Interfacer.CreateStore({ Id = 7 })
	const orphanChild = Interfacer.CreateStore({ Id = 9 })
	holder.sub.old.orphan = orphanChild
	const orphanObs = Interfacer.Computed(function()
		return orphanChild.Id
	end)
	expect(orphanObs() == 9, "observe orphanChild.id")
	orphanObs:Destroy()
	local orphanDisposed = 0
	(getmetatable(orphanChild) :: any).Nodes.Id:OnDestroy(function()
		orphanDisposed += 1
	end)
	Store.Insert(holder.list, Store.Unwrap(sharedItem))
	expect(holder.list[1].Id == 7, "Store.insert links existing proxy")

	const cyclicNext: { [any]: any } = { a = 1, b = "val" }
	cyclicNext.Loop = cyclicNext
	const arrHolder = Interfacer.CreateStore({
		sub = { Keep = { inner = 1 } },
		items = {},
		Nested = { rawObj = { Child = orphanChild } },
		keyed = { { Id = 0 / 0, v = 1 } },
	} :: any)
	const nestedRaw = Store.Unwrap(arrHolder.Nested)
	Store.Reconcile(arrHolder.keyed, { { Id = 0 / 0, v = 2 } }, "Id")
	expect(arrHolder.keyed[1].v == 2, "reconcile handles NaN keys")
	Store.Reconcile(arrHolder, {
		sub = { Keep = { inner = 2 } },
		items = { { Id = 1 } },
		Nested = { rawObj = {} },
		cyclic = cyclicNext,
	})
	Store.Reconcile(arrHolder.items, { { Id = 7, proxyRef = sharedItem } })
	expect(arrHolder.sub.Keep.inner == 2 and arrHolder.cyclic.a == 1, "reconcile handles cyclic tables")
	expect(nestedRaw ~= nil, "unwrapped helper reference exercised")
	Store.Destroy(arrHolder)
	Store.Destroy(holder)
	Store.Destroy(sharedItem)
end)

test("store · ephemeral nil-key cleanup, shared proxy migration, and nested reconcile replacement", function()
	-- 1. Reading missing key untracked at top level cleans up temporary node; inside computed stays live
	const st = Interfacer.CreateStore({} :: any)
	expect(st.missing == nil, "reading missing key returns nil")
	const meta = getmetatable(st) :: any
	expect(meta.Nodes.missing == nil, "unobserved unowned missing-key read cleans up temporary node")

	const baseHooks = Graph._internal.LiveHooks()
	const watched = Interfacer.Computed(function()
		return st.dynamicKey
	end)
	expect(watched() == nil, "lazy missing-key read starts nil")
	expect(
		meta.Nodes.dynamicKey == nil and Graph._internal.LiveHooks() == baseHooks,
		"lazy missing-key read does not leak node or hook"
	)
	st.dynamicKey = "hello"
	expect(watched() == "hello", "setting previously missing key updates lazy computed")
	expect(meta.Nodes.dynamicKey ~= nil, "populated key retains node once read")
	watched:Destroy()

	const observed = Interfacer.Computed(function()
		return st.observedDynamicKey
	end)
	local observedSeen: any = "init"
	const obsEff = Interfacer.Effect(function()
		observedSeen = observed()
	end)
	flush()
	expect(observedSeen == nil and meta.Nodes.observedDynamicKey ~= nil, "observed missing key retains node while live")
	st.observedDynamicKey = "world"
	flush()
	expect(observedSeen == "world", "setting observed missing key updates effect")
	obsEff:Destroy()
	observed:Destroy()
	expect(Graph._internal.LiveHooks() == baseHooks, "observed missing key leaves no stray hooks")
	Store.Destroy(st)

	-- 2. Moving a shared sub-proxy across stores preserves node until last parent releases it
	const src = Interfacer.CreateStore({ Item = { hp = 50 } } :: any)
	const dst = Interfacer.CreateStore({} :: any)
	const shared = src.Item
	const hpObs = Interfacer.Computed(function()
		return shared.hp
	end)
	expect(hpObs() == 50)
	hpObs:Destroy()
	local destroyed = 0
	(getmetatable(shared) :: any).Nodes.hp:OnDestroy(function()
		destroyed += 1
	end)
	dst.Slot = shared
	src.Item = nil
	expect(destroyed == 0, "migrated sub-proxy stays alive while dst still holds it")
	dst.Slot = 123
	expect(destroyed == 1, "overwriting last parent reference with primitive destroys orphaned sub-proxy")
	Store.Destroy(src)
	Store.Destroy(dst)

	-- 3. Array and object reconcile replaces incompatible nested proxy and links reused proxy
	const arrStore = Interfacer.CreateStore({
		list = { { Id = 1, v = { x = 1 } }, { Id = 2, v = { x = 2 } } },
	} :: any)
	const displaced = arrStore.list[2].v
	const dispObs = Interfacer.Computed(function()
		return displaced.x
	end)
	expect(dispObs() == 2)
	dispObs:Destroy()
	local dispCleaned = 0
	(getmetatable(displaced) :: any).Nodes.x:OnDestroy(function()
		dispCleaned += 1
	end)
	const listObs = Interfacer.Computed(function()
		return #arrStore.list .. ":" .. tostring(arrStore.list[1].v)
	end)
	expect(listObs() == "2:" .. tostring(arrStore.list[1].v))
	Store.Reconcile(arrStore.list, { { Id = 1, v = 99 } })
	expect(
		dispCleaned == 1 and #arrStore.list == 1 and arrStore.list[1].v == 99,
		"reconcile cleans removed proxies and updates leaves"
	)
	listObs:Destroy()
	Store.Destroy(arrStore)

	-- 4. Unproxied table reconcile (syncUnproxied removal & overwrite) + array [1] structural preservation
	const boxHost = Interfacer.CreateStore({ rawBox = { dropped = { x = 1 }, kept = { x = 2 } } } :: any)
	-- Never access boxHost.rawBox so rawBox stays unproxied (exercises syncUnproxied)
	Store.Reconcile(boxHost, { rawBox = { kept = 5 } })
	expect(
		Store.Unwrap(boxHost).rawBox.dropped == nil and Store.Unwrap(boxHost).rawBox.kept == 5,
		"reconciling over unproxied table drops omitted fields and updates kept fields"
	)

	const sparseHost = Interfacer.CreateStore({ arr = { 10, 20 } :: any })
	const lenObs = Interfacer.Computed(function()
		local count = 0
		for _ in sparseHost.arr do
			count += 1
		end
		return count
	end)
	expect(lenObs() == 2)
	Store.Reconcile(sparseHost.arr, { nil, 20 } :: any) -- slot 1 changes 10->nil (structural=true), slot 2 unchanged 20->20 (false)
	expect(lenObs() == 1, "reconcile preserves earlier structural flag across later unchanged slots")
	Store.Reconcile(sparseHost.arr, { 10 } :: any)
	expect(#sparseHost.arr == 1 and lenObs() == 1, "shrink updates length cleanly")
	Store.Reconcile(sparseHost.arr, { 10, 30 })
	expect(#sparseHost.arr == 2 and lenObs() == 2, "grow notifies structural array observers")
	lenObs:Destroy()
	Store.Destroy(sparseHost)
	Store.Destroy(boxHost)
end)

test(
	"store · keyed reconcile handles large displaced arrays and key deletion prunes signals inside a scope",
	function()
		const initial = {}
		for i = 1, 120 do
			initial[i] = { Id = i, Nested = { n = i } }
		end
		const large = Interfacer.CreateStore({ items = initial } :: any)
		for i = 1, 120 do
			const _ = large.items[i].Nested.n
		end
		const replacement = {}
		for i = 1, 60 do
			replacement[i] = { Id = i, Nested = { n = i * 10 } }
		end
		Store.Reconcile(large.items, replacement, "Id")
		expect(#large.items == 60 and large.items[60].Nested.n == 600, "keyed reconcile updates large array accurately")
		Store.Destroy(large)

		local pruned = 0
		local scopedStore: any
		const s = Interfacer.Scope(function()
			scopedStore = Interfacer.CreateStore({ temp = "value" :: string? } :: any)
			const obs = Interfacer.Computed(function()
				return scopedStore.temp
			end)
			expect.eq(obs(), "value", "computed creates key signal")
			obs:Destroy()
			const n = (getmetatable(scopedStore) :: any).Nodes
			n.temp:OnDestroy(function()
				pruned += 1
			end)
			scopedStore.temp = nil
			expect(pruned == 1 and n.temp == nil, "deleting key inside scope prunes unobserved node cleanly")
		end)
		s:Destroy()
	end
)

test(
	"store · 0.6.0 regressions: insert(s, 1, nil), syncUnproxied keyed match, Store.new(subProxy), s.a=s.a, unobserved key prune",
	function()
		-- 1. Store.insert(s, 1, nil) does not append the index 1
		const arr = Interfacer.CreateStore({ "a", "b" } :: { any })
		Store.Insert(arr, 1, nil)
		expect(
			arr[1] == nil and arr[2] == "a" and arr[3] == "b" and arr[4] == nil,
			"3-arg insert with nil does not append pos"
		)
		Store.Destroy(arr)

		-- 2. syncUnproxied preserves keyed matching for shared proxied elements
		const item1 = { Id = 1, Name = "A" }
		const item2 = { Id = 2, Name = "B" }
		const shared = Interfacer.CreateStore({ Active = item1, backup = { items = { item1, item2 } } })
		expect(shared.Active.Name == "A", "proxy only active, leaving backup unproxied")
		Store.Reconcile(shared, {
			Active = { Id = 1, Name = "A2" },
			backup = { items = { { Id = 2, Name = "B2" }, { Id = 1, Name = "A2" } } },
		}, "Id")
		expect(
			shared.Active.Id == 1 and shared.Active.Name == "A2",
			"keyed reconcile inside unproxied array preserves shared item identity"
		)
		Store.Destroy(shared)

		-- 3. Store.new(subProxy) promotes subProxy to root store
		const root = Interfacer.CreateStore({ a = { x = 1 } })
		const sub = Interfacer.CreateStore(root.a)
		local subRuns = 0
		const subEff = Interfacer.Effect(function()
			const _ = sub.x
			subRuns += 1
		end)
		flush()
		Store.Destroy(root)
		sub.x = 2
		flush()
		expect(subRuns == 2 and sub.x == 2, "Store.new(subProxy) promotes subProxy to independent root")
		subEff:Destroy()
		Store.Destroy(sub)

		-- 4. s.a = s.a does not spuriously trigger __iter observers
		const selfRef = Interfacer.CreateStore({ a = { k = 1 } })
		local iterRuns = 0
		const iterEff = Interfacer.Effect(function()
			for _ in selfRef do
			end
			iterRuns += 1
		end)
		flush()
		selfRef.a = selfRef.a
		flush()
		expect(iterRuns == 1, "re-assigning same table value does not spuriously fire __iter")
		iterEff:Destroy()
		Store.Destroy(selfRef)

		-- 5. Deleted observed key prunes its signal once observers disconnect
		const dyn = Interfacer.CreateStore({ temp = "hi" :: string? } :: any)
		const dynEff = Interfacer.Effect(function()
			const _ = dyn.temp
		end)
		flush()
		dyn.temp = nil
		flush()
		const metaNodes = (getmetatable(dyn) :: any).Nodes
		expect(metaNodes.temp ~= nil, "node stays alive while observed")
		dynEff:Destroy()
		expect(metaNodes.temp == nil, "deleted key signal prunes automatically once unobserved")
		Store.Destroy(dyn)
	end
)

test("store · 0.6.0 review fixes: deleted-key hook detach on reassign and insert(arr, pos, nil) observers", function()
	-- 1. Reassigning a non-nil value after setting nil detaches the prune hook cleanly without leaking or mis-pruning
	const s = Interfacer.CreateStore({ temp = "hi" :: string? } :: any)
	local observed: string? = nil
	const eff1 = Interfacer.Effect(function()
		observed = s.temp
	end)
	flush()
	expect(observed == "hi", "initial read tracked")

	const metaNodes = (getmetatable(s) :: any).Nodes
	const keyNode = metaNodes.temp
	const inner = rawget(keyNode, 1)

	s.temp = nil
	flush()
	expect(observed == nil and inner.Hooks ~= nil, "deleting observed key attaches prune hook")

	s.temp = "back"
	flush()
	expect(observed == "back" and inner.Hooks == nil, "reassigning non-nil value detaches prune hook immediately")

	eff1:Destroy()
	expect(metaNodes.temp == keyNode and s.temp == "back", "unobserving reassigned key does not prune its node")

	-- Re-observing and deleting again still prunes cleanly once unobserved
	const eff2 = Interfacer.Effect(function()
		const _ = s.temp
	end)
	flush()
	s.temp = nil
	flush()
	expect(metaNodes.temp == keyNode and inner.Hooks ~= nil, "subsequent delete re-attaches prune hook")
	eff2:Destroy()
	expect(metaNodes.temp == nil, "subsequent delete prunes once unobserved")
	Store.Destroy(s)

	-- 2. Store.insert(arr, 5, nil) notifies observers at both pos and shifted tail beyond new #target
	const arr = Interfacer.CreateStore({ "v1", "v2", "v3", "v4", "v5" } :: { string? })
	local seen5: string? = "unset"
	local seen6: string? = "unset"
	const eff5 = Interfacer.Effect(function()
		seen5 = arr[5]
	end)
	const eff6 = Interfacer.Effect(function()
		seen6 = arr[6]
	end)
	flush()
	expect(seen5 == "v5" and seen6 == nil, "baseline index observers")

	Store.Insert(arr, 5, nil)
	flush()
	expect(seen5 == nil and seen6 == "v5", "Store.insert(arr, 5, nil) updates both arr[5] and shifted arr[6] observers")

	eff5:Destroy()
	eff6:Destroy()
	Store.Destroy(arr)
end)

test("store · reactive #store length and __iter tracking on direct writes, insert, remove, and reconcile", function()
	const list = Interfacer.CreateStore({ "a", "b" } :: { string? })
	local lenRuns = 0
	const lenComp = Interfacer.Computed(function()
		lenRuns += 1
		return #list
	end)
	expect(lenComp() == 2 and lenRuns == 1, "baseline reactive #list")

	list[3] = "c"
	expect(lenComp() == 3 and lenRuns == 2, "direct append notifies #list")

	list[2] = "B"
	expect(lenComp() == 3 and lenRuns == 2, "same-length direct overwrite does not rerun #list")

	list[3] = nil
	expect(lenComp() == 2 and lenRuns == 3, "direct tail clear notifies #list")

	Store.Insert(list, "d")
	expect(lenComp() == 3 and lenRuns == 4, "Store.insert notifies #list")

	Store.Remove(list)
	expect(lenComp() == 2 and lenRuns == 5, "Store.remove notifies #list")

	Store.Reconcile(list, { "a", "b", "c", "d" })
	expect(lenComp() == 4 and lenRuns == 6, "reconcile grow notifies #list")

	Store.Reconcile(list, { "a", "b" })
	expect(lenComp() == 2 and lenRuns == 7, "reconcile shrink notifies #list")

	Store.Reconcile(list, { "x", "y" })
	expect(lenComp() == 2 and lenRuns == 7, "same-length reconcile skips #list rerun")

	const dict = Interfacer.CreateStore({ a = 1 } :: { [string]: number? })
	local iterRuns = 0
	const sumIter = Interfacer.Computed(function()
		iterRuns += 1
		local sum = 0
		for _, v in dict do
			sum += v :: number
		end
		return sum
	end)
	expect(sumIter() == 1 and iterRuns == 1, "baseline __iter")

	dict.b = 2
	expect(sumIter() == 3 and iterRuns == 2, "adding key notifies __iter")

	dict.a = 10
	expect(sumIter() == 12 and iterRuns == 3, "updating key notifies __iter")

	dict.b = nil
	expect(sumIter() == 10 and iterRuns == 4, "removing key notifies __iter")

	lenComp:Destroy()
	sumIter:Destroy()
	Store.Destroy(list)
	Store.Destroy(dict)
end)

test("store · insert, remove, and move validate boundary and non-integer positions", function()
	const arr = Interfacer.CreateStore({ "a", "b" } :: { string })
	Store.Insert(arr, 3, "c")
	expect(#arr == 3 and arr[3] == "c", "insert at #arr + 1 succeeds")

	sert.throws(function()
		Store.Insert(arr, 1.5, "x")
	end, "out of range")
	sert.throws(function()
		Store.Insert(arr, 0, "x")
	end, "out of range")
	sert.throws(function()
		Store.Insert(arr, #arr + 2, "x")
	end, "out of range")
	sert.throws(function()
		Store.Insert(arr, "1" :: any, "x")
	end, "must be a number")

	sert.throws(function()
		Store.Remove(arr, 1.5)
	end, "out of range")
	sert.throws(function()
		Store.Remove(arr, 0)
	end, "out of range")
	sert.throws(function()
		Store.Remove(arr, #arr + 1)
	end, "out of range")

	sert.throws(function()
		Store.Move(arr, 1.5, 1)
	end, "out of range")
	sert.throws(function()
		Store.Move(arr, 1, 0)
	end, "out of range")
	sert.throws(function()
		Store.Move(arr, 1, #arr + 1)
	end, "out of range")

	Store.Destroy(arr)
end)

test("store · parent/child proxy unlink, cached parent linking, and detached cycle teardown", function()
	-- 1. Self-reference does not create self parent/child edges
	const selfHost = Interfacer.CreateStore({ a = {} :: any })
	const selfSub = selfHost.a
	selfSub.self = selfSub
	const _ = selfSub.self
	const selfMeta = getmetatable(selfSub) :: any
	expect(
		selfMeta.Parents[selfSub] == nil and selfMeta.Children == nil,
		"self-reference does not create self parent/child edges"
	)
	Store.Destroy(selfHost)

	-- 2. Direct Store.Destroy(child) unlinks it from live parent.children
	const parent = Interfacer.CreateStore({ Child = { v = 1 } })
	const child = parent.Child
	expect((getmetatable(parent) :: any).Children[child] == true, "child linked in parent.children")
	Store.Destroy(child)
	expect(
		getmetatable(child) == nil and (getmetatable(parent) :: any).Children[child] == nil,
		"destroying child unlinks it from live parent"
	)
	Store.Destroy(parent)

	-- 3. Cached proxy read under second store links second parent; destroying first unlinks dead parent
	const sharedRaw = { hp = 10 }
	const p1 = Interfacer.CreateStore({ a = sharedRaw })
	const proxy1 = p1.a
	const p2 = Interfacer.CreateStore({ b = sharedRaw })
	const proxy2 = p2.b
	expect(proxy1 == proxy2, "shared raw table reuses cached proxy")
	Store.Destroy(p1)
	expect(
		getmetatable(proxy2) ~= nil and (getmetatable(proxy2) :: any).Parents[p1] == nil,
		"shared proxy survives p1 destroy and unlinks dead p1"
	)
	const hpObs = Interfacer.Computed(function()
		return proxy2.hp
	end)
	expect(hpObs() == 10, "surviving shared proxy remains readable")
	proxy2.hp = 20
	expect(hpObs() == 20, "surviving shared proxy remains reactive")
	hpObs:Destroy()
	Store.Destroy(p2)
	expect(getmetatable(proxy2) == nil, "destroying final parent tears down shared proxy")

	-- 4. Displacing a shared child from one parent unlinks parent.children without destroying child
	const shared2 = { v = 1 }
	const s1 = Interfacer.CreateStore({ Item = shared2 :: any })
	const s2 = Interfacer.CreateStore({ Item = shared2 :: any })
	const sp = s1.Item
	expect(s2.Item == sp, "both parents share one child proxy")
	s1.Item = nil
	expect(
		getmetatable(sp) ~= nil and (getmetatable(s1) :: any).Children[sp] == nil,
		"displacing shared child unlinks it from s1.children"
	)
	s2.Item = nil
	expect(getmetatable(sp) == nil, "displacing from final parent destroys shared child")
	Store.Destroy(s1)
	Store.Destroy(s2)

	-- 5. Store.insert, reconcileLeaf, and keyed reconcile link existing non-root sub-proxies
	const src1 = Interfacer.CreateStore({ Item = { x = 1 } :: any })
	const sub1 = src1.Item
	const arr1 = Interfacer.CreateStore({} :: { any })
	Store.Insert(arr1, sub1)
	src1.Item = nil
	expect(getmetatable(sub1) ~= nil and sub1.x == 1, "Store.insert links existing sub-proxy")

	const src2 = Interfacer.CreateStore({ Item = { x = 2 } :: any })
	const sub2 = src2.Item
	const dst2 = Interfacer.CreateStore({ Slot = 0 :: any })
	Store.Reconcile(dst2, { Slot = sub2 })
	src2.Item = nil
	expect(getmetatable(sub2) ~= nil and sub2.x == 2, "reconcileLeaf links existing sub-proxy")

	const src3 = Interfacer.CreateStore({ Item = { Id = 9, x = 3 } :: any })
	const sub3 = src3.Item
	const arr3 = Interfacer.CreateStore({ { Id = 1, x = 1 } } :: { any })
	Store.Reconcile(arr3, { { Id = 1, x = 1 }, sub3 }, "Id")
	src3.Item = nil
	expect(getmetatable(sub3) ~= nil and sub3.x == 3, "keyed reconcile links newly placed sub-proxy")

	Store.Destroy(src1)
	Store.Destroy(arr1)
	Store.Destroy(src2)
	Store.Destroy(dst2)
	Store.Destroy(src3)
	Store.Destroy(arr3)

	-- 6. Detached parent cycle tears down cleanly without infinite reachability traversal
	const cycRoot = Interfacer.CreateStore({ cyc = { next = {} :: any } :: any } :: any)
	const cycB = cycRoot.cyc
	const cycC = cycB.next
	cycC.back = cycB
	const leaves = {}
	for i = 1, 8 do
		cycRoot[`d{i}`] = { n = i }
		const leafProxy = cycRoot[`d{i}`]
		cycB[`d{i}`] = leafProxy
		leaves[i] = leafProxy
	end
	Store.Destroy(cycRoot)
	expect(getmetatable(cycB) == nil and getmetatable(cycC) == nil, "detached parent cycle tears down cleanly")
	for i = 1, 8 do
		expect(getmetatable(leaves[i]) == nil, "cycle-attached leaves are torn down")
	end
end)

test("store · pruneHooked cleans up on raw restore, re-delete, and store destroy", function()
	const s = Interfacer.CreateStore({ temp = "hi" :: string? } :: any)
	const eff1 = Interfacer.Effect(function()
		const _ = s.temp
	end)
	flush()

	const nodes = (getmetatable(s) :: any).Nodes
	const keyNode = nodes.temp
	const inner = rawget(keyNode, 1)
	local destroyed = 0
	keyNode:OnDestroy(function()
		destroyed += 1
	end)

	s.temp = nil
	flush()
	expect(inner.Hooks ~= nil, "deleting observed key attaches prune hook")

	Store.Unwrap(s).temp = "restored"
	eff1:Destroy()
	expect(
		nodes.temp == keyNode and destroyed == 0 and inner.Hooks == nil,
		"raw-restored key keeps node and detaches prune hook on unobserve"
	)

	const eff2 = Interfacer.Effect(function()
		const _ = s.temp
	end)
	flush()
	s.temp = nil
	flush()
	eff2:Destroy()
	expect(nodes.temp == nil and destroyed == 1, "re-deleting key prunes and destroys node once unobserved")
	Store.Destroy(s)

	const s2 = Interfacer.CreateStore({ k = "v" :: string? } :: any)
	const eff3 = Interfacer.Effect(function()
		const _ = s2.k
	end)
	flush()
	s2.k = nil
	flush()
	Store.Destroy(s2)
	eff3:Destroy()
	expect(getmetatable(s2) == nil, "destroying store with active prune hook cleans up cleanly")
end)

test(
	"store.reconcile · unproxied nested tables: keyed grow/shrink/reorder/duplicates, cycles, and shared proxies",
	function()
		-- 1. Unproxied keyed reorder, shared proxied element update, positional unkeyed, primitive, and frozen guard
		const item1 = { Id = 1, Name = "A" }
		const item2 = { Id = 2, Name = "B" }
		const unkeyed = { x = 1 }
		const frozen = table.freeze({ Id = 9, Name = "F" })
		const s = Interfacer.CreateStore({
			Active = item1,
			box = { items = { item1, item2, unkeyed, "prim", frozen } :: { any } },
		} :: any)
		const activeName = Interfacer.Computed(function()
			return s.Active.Name
		end)
		expect(activeName() == "A", "baseline shared proxied element")

		const uniqueWarnings = env.warnings(function()
			Store.Reconcile(s, {
				Active = item1,
				box = {
					items = {
						{ Id = 2, Name = "B2" },
						{ Id = 1, Name = "A2" },
						{ x = 2 },
						"prim2",
						{ Id = 9, Name = "F2" },
					},
				},
			}, "Id")
		end)
		const rawItems = Store.Unwrap(s).box.items
		expect(#uniqueWarnings == 0, "unique unproxied keys do not warn")
		expect(activeName() == "A2", "unproxied keyed reconcile updates shared proxied item reactively")
		expect(rawItems[1] == item2 and item2.Name == "B2", "unproxied keyed item2 reused and updated")
		expect(rawItems[2] == item1 and item1.Name == "A2", "unproxied keyed item1 reused and updated")
		expect(rawItems[3] == unkeyed and unkeyed.x == 2, "unproxied unkeyed element reused by position")
		expect(rawItems[4] == "prim2", "unproxied primitive element replaced")
		expect(rawItems[5] ~= frozen and rawItems[5].Name == "F2", "frozen unproxied element replaced without mutating")
		activeName:Destroy()
		Store.Destroy(s)

		-- 2. Unproxied keyed grow, shrink, sparse newData, and duplicate warning
		const gItem = { Id = 1, v = 1 }
		const gs = Interfacer.CreateStore({ box = { gItem } :: { any } } :: any)
		Store.Reconcile(gs, { box = { { Id = 2, v = 2 }, { Id = 1, v = 10 } } }, "Id")
		expect(Store.Unwrap(gs).box[2] == gItem and gItem.v == 10, "unproxied keyed grow reuses matched element")
		Store.Destroy(gs)

		const sItem1, sItem2 = { Id = 1, v = 1 }, { Id = 2, v = 2 }
		const ss = Interfacer.CreateStore({ box = { sItem1, sItem2 } :: { any } } :: any)
		Store.Reconcile(ss, { box = { { Id = 2, v = 20 } } }, "Id")
		expect(
			Store.Unwrap(ss).box[1] == sItem2 and sItem2.v == 20 and Store.Unwrap(ss).box[2] == nil,
			"unproxied keyed shrink reuses tail element"
		)
		Store.Destroy(ss)

		const sp1, sp2 = { Id = 1, v = 1 }, { Id = 2, v = 2 }
		const sps = Interfacer.CreateStore({ box = { sp1, sp2 } :: any } :: any)
		Store.Reconcile(sps, { box = { [2] = { Id = 1, v = 99 } } }, "Id")
		expect(
			Store.Unwrap(sps).box[2] == sp1 and sp1.v == 99,
			"unproxied keyed match runs even when newData[1] is nil"
		)
		Store.Destroy(sps)

		const ds = Interfacer.CreateStore({ box = { { Id = 1, v = 1 } } } :: any)
		const dupWarnings = env.warnings(function()
			Store.Reconcile(ds, { box = { { Id = 1, v = 2 }, { Id = 1, v = 3 } } }, "Id")
		end)
		expect(
			#dupWarnings == 1 and string.find(dupWarnings[1], "duplicate key", 1, true) ~= nil,
			"unproxied duplicate keys warn once"
		)
		Store.Destroy(ds)

		-- 3. Unproxied self-cycle reconciles without stack overflow
		const rawCyc: any = { a = 1 }
		rawCyc.self = rawCyc
		const cycStore = Interfacer.CreateStore({ box = rawCyc } :: any)
		const nextCyc: any = { a = 2 }
		nextCyc.self = nextCyc
		Store.Reconcile(cycStore, { box = nextCyc })
		expect(Store.Unwrap(cycStore).box.a == 2, "unproxied cyclic table reconciles cleanly")
		Store.Destroy(cycStore)

		-- 4. Dropping/overwriting a shared table in an unproxied branch spares still-root-reachable proxy
		const sharedAlive = { x = 1 }
		const keepStore = Interfacer.CreateStore({ Keep = sharedAlive })
		const keepProxy = keepStore.Keep
		const dropStore = Interfacer.CreateStore({ box = { drop = sharedAlive, swap = sharedAlive } :: any } :: any)
		Store.Reconcile(dropStore, { box = { swap = 99 } })
		expect(
			getmetatable(keepProxy) ~= nil and keepStore.Keep.x == 1,
			"unproxied field drop spares root-reachable proxy"
		)
		Store.Destroy(dropStore)
		Store.Destroy(keepStore)
	end
)

test("store.reconcile · proxied keyed/structural edge cases, self-cycles, and argument errors", function()
	-- 1. Argument error messages
	const errStore = Interfacer.CreateStore({ a = 1 })
	sert.throws(function()
		Store.Reconcile({} :: any, { a = 1 })
	end, "expects a store proxy")
	sert.throws(function()
		Store.Reconcile(errStore, 5 :: any)
	end, "must be a table")
	Store.Destroy(errStore)

	-- 2. Identical/deep-only reconcile avoids spurious parent __iter; deletion and mixed array+hash fire __iter
	const st = Interfacer.CreateStore({ a = 1, Keep = 2, Nested = { x = 1 } } :: any)
	local iterRuns = 0
	const iterCount = Interfacer.Computed(function()
		iterRuns += 1
		local count = 0
		for _ in st do
			count += 1
		end
		return count
	end)
	expect(iterCount() == 3 and iterRuns == 1, "baseline __iter count")

	Store.Reconcile(st, { a = 1, Keep = 2, Nested = { x = 1 } })
	expect(iterCount() == 3 and iterRuns == 1, "identical reconcile does not fire __iter")

	Store.Reconcile(st, { a = 1, Keep = 2, Nested = { x = 2 } })
	expect(st.Nested.x == 2 and iterCount() == 3 and iterRuns == 1, "deep-only leaf change does not fire parent __iter")

	Store.Reconcile(st, { a = 1, Nested = { x = 2 } })
	expect(iterCount() == 2 and iterRuns == 2, "key deletion fires __iter")
	iterCount:Destroy()
	Store.Destroy(st)

	const hyb = Interfacer.CreateStore({ [1] = "old", stay = 1 } :: any)
	local hybRuns = 0
	const hybFirst = Interfacer.Computed(function()
		hybRuns += 1
		local first: any = nil
		for k, v in hyb do
			if k == 1 then
				first = v
			end
		end
		return first
	end)
	expect(hybFirst() == "old" and hybRuns == 1, "baseline hybrid __iter")
	Store.Reconcile(hyb, { [1] = "new", stay = 1 })
	expect(hybFirst() == "new" and hybRuns == 2, "array structural change preserved across unchanged hash keys")
	hybFirst:Destroy()
	Store.Destroy(hyb)

	-- 3. Keyed reorder notifies both index and __iter observers
	const kArr = Interfacer.CreateStore({ { Id = 1, Name = "A" }, { Id = 2, Name = "B" } })
	const firstId = Interfacer.Computed(function()
		return kArr[1].Id
	end)
	const orderStr = Interfacer.Computed(function()
		local out = {}
		for i, v in kArr do
			out[i] = tostring(v.Id)
		end
		return table.concat(out, ",")
	end)
	expect(firstId() == 1 and orderStr() == "1,2", "baseline keyed order")
	Store.Reconcile(kArr, { { Id = 2, Name = "B" }, { Id = 1, Name = "A" } }, "Id")
	expect(firstId() == 2 and orderStr() == "2,1", "keyed reorder notifies index and __iter observers")
	firstId:Destroy()
	orderStr:Destroy()
	Store.Destroy(kArr)

	-- 4. Unkeyed replacement does not reuse keyed row; frozen keyed row replaces cleanly
	const keyedOld = Interfacer.CreateStore({ { Id = 1, v = 1 } } :: { any })
	const oldRow = keyedOld[1]
	Store.Reconcile(keyedOld, { { v = 2 } }, "Id")
	expect(
		keyedOld[1] ~= oldRow and keyedOld[1].Id == nil and keyedOld[1].v == 2 and getmetatable(oldRow) == nil,
		"unkeyed row does not reuse keyed old row"
	)
	Store.Destroy(keyedOld)

	const frozenRow = table.freeze({ Id = 1, v = 1 })
	const fArr = Interfacer.CreateStore({ frozenRow } :: { any })
	Store.Reconcile(fArr, { { Id = 1, v = 2 } }, "Id")
	expect(fArr[1] ~= frozenRow and fArr[1].v == 2, "frozen keyed element is replaced cleanly")
	Store.Destroy(fArr)

	-- 5. Displaced keyed element still referenced by another field on target survives teardown
	const keepRow = { Id = 1, v = 1 }
	const retStore = Interfacer.CreateStore({ [1] = keepRow, saved = keepRow } :: any)
	const keepRowProxy = retStore[1]
	Store.Reconcile(retStore, { [1] = { Id = 2, v = 2 }, saved = keepRow }, "Id")
	expect(
		getmetatable(keepRowProxy) ~= nil and retStore.saved == keepRowProxy,
		"displaced keyed element retained elsewhere in target survives"
	)
	Store.Destroy(retStore)

	-- 6. Keyed reconcile runs when target[1] is present even if newData[1] is nil
	const spArr = Interfacer.CreateStore({ { Id = 1, Name = "A" }, { Id = 2, Name = "B" } } :: any)
	const rowA = spArr[1]
	Store.Reconcile(spArr, { [2] = { Id = 1, Name = "A2" } } :: any, "Id")
	expect(spArr[2] == rowA and rowA.Name == "A2", "keyed reconcile still runs when newData[1] is nil")
	Store.Destroy(spArr)

	-- 7. Proxied self-cyclic store reconciles cleanly against cyclic newData
	const pCyc = Interfacer.CreateStore({ a = 1 } :: any)
	pCyc.Loop = pCyc
	const nextPCyc: any = { a = 2 }
	nextPCyc.Loop = nextPCyc
	Store.Reconcile(pCyc, nextPCyc)
	expect(pCyc.a == 2 and pCyc.Loop == pCyc, "proxied self-cyclic store reconciles cleanly")
	Store.Destroy(pCyc)
end)

test("store · deleting a key while tracking still attaches watchUnobserved and prunes once unobserved", function()
	-- 1. Key observed by an effect, deleted inside another effect (isTracking() == true, isObserved(node) == true)
	const s = Interfacer.CreateStore({ temp = "live" :: string?, temp2 = "first" :: string? } :: any)
	const meta = getmetatable(s) :: any
	const trig = Interfacer.Signal(false)

	const obsEff = Interfacer.Effect(function()
		const _ = s.temp
	end)
	flush()
	expect(meta.Nodes.temp ~= nil, "observed key has backing signal node")
	local pruned1 = 0
	meta.Nodes.temp:OnDestroy(function()
		pruned1 += 1
	end)

	const delEff = Interfacer.Effect(function()
		if trig() then
			s.temp = nil
		end
	end)
	flush()
	trig:Set(true)
	flush()
	expect(meta.Nodes.temp ~= nil and pruned1 == 0, "deleted key stays alive while still observed")

	obsEff:Destroy()
	expect(meta.Nodes.temp == nil and pruned1 == 1, "key deleted while tracking is pruned once last observer detaches")

	-- 2. Key read and deleted in the same first effect run (isTracking() == true, isObserved(node) == false pre-reconcile)
	local pruned2 = 0
	local hooked2 = false
	const selfDelEff = Interfacer.Effect(function()
		const _ = s.temp2
		if not hooked2 and meta.Nodes.temp2 ~= nil then
			hooked2 = true
			meta.Nodes.temp2:OnDestroy(function()
				pruned2 += 1
			end)
		end
		s.temp2 = nil
	end)
	flush()
	expect(meta.Nodes.temp2 ~= nil and pruned2 == 0, "key deleted during first read stays alive while subscribed")
	selfDelEff:Destroy()
	expect(meta.Nodes.temp2 == nil and pruned2 == 1, "first-run deleted key is pruned once effect is destroyed")

	delEff:Destroy()
	trig:Destroy()
	Store.Destroy(s)
end)

test(
	"store · reading absent keys prunes cached key nodes once unobserved and still reacts if set while observed",
	function()
		const s = Interfacer.CreateStore({} :: { [string]: string? })
		const meta = getmetatable(s) :: any

		-- 1. Absent key read inside a scope/effect prunes once the scope is destroyed
		local prunedAbsent = 0
		const sc1 = Interfacer.Scope(function()
			Interfacer.Effect(function()
				const _ = s.neverSet
			end)
		end)
		flush()
		expect(meta.Nodes.neverSet ~= nil, "absent key read caches a backing signal node while observed")
		meta.Nodes.neverSet:OnDestroy(function()
			prunedAbsent += 1
		end)
		sc1:Destroy()
		expect(
			meta.Nodes.neverSet == nil and prunedAbsent == 1,
			"absent key signal node prunes and destroys once scope/effect is destroyed"
		)

		-- 2. Absent key read reacts cleanly if populated while observed, and prunes again if later deleted + unobserved
		const seen: { string? } = {}
		const sc2 = Interfacer.Scope(function()
			Interfacer.Effect(function()
				table.insert(seen, s.lateKey or "nil")
			end)
		end)
		flush()
		expect(#seen == 1 and seen[1] == "nil", "initial effect sees absent key as nil")
		expect(meta.Nodes.lateKey ~= nil, "lateKey node cached while observed")

		s.lateKey = "arrived"
		flush()
		expect(#seen == 2 and seen[2] == "arrived", "setting previously absent key notifies observing effect")

		sc2:Destroy()
		expect(meta.Nodes.lateKey ~= nil, "populated key node stays cached after observer detaches")

		s.lateKey = nil
		expect(meta.Nodes.lateKey == nil, "deleting unobserved key prunes cached node")

		Store.Destroy(s)
	end
)

test("store · absent-key reads in lazy computed do not leak nodes or pin Graph.hasHooks", function()
	const baseHooks = Graph._internal.LiveHooks()
	const s = Interfacer.CreateStore({ other = 0, existing = "v" :: string?, untouched = "u" :: string? } :: { [string]: any })
	const meta = getmetatable(s) :: any

	-- 1. Lazy/unobserved computed reads via :peek() and () neither allocate meta.nodes[key] nor increment liveHooks
	const lazy = Interfacer.Computed(function()
		return s.neverObserved1 or s.neverObserved2
	end)
	expect(lazy:Peek() == nil, "lazy:peek() returns nil for absent keys")
	expect(lazy() == nil, "lazy() returns nil for absent keys")
	expect(
		meta.Nodes.neverObserved1 == nil and meta.Nodes.neverObserved2 == nil,
		"lazy absent-key reads do not leak meta.nodes entries"
	)
	expect(Graph._internal.LiveHooks() == baseHooks, "lazy absent-key reads do not add live hooks")
	lazy:Destroy()
	expect(
		meta.Nodes.neverObserved1 == nil
			and meta.Nodes.neverObserved2 == nil
			and Graph._internal.LiveHooks() == baseHooks,
		"post-Destroy state stays leak-free with liveHooks unchanged"
	)

	-- 2. Lazy computed reading absent key reacts when populated, including if observed by an effect afterwards
	const lazyLate = Interfacer.Computed(function()
		return s.lateLazy or "empty"
	end)
	expect(lazyLate:Peek() == "empty", "lazyLate initial peek")
	expect(meta.Nodes.lateLazy == nil and Graph._internal.LiveHooks() == baseHooks, "lazyLate leaves no leak or hook")
	local lateSeen = ""
	const lateEff = Interfacer.Effect(function()
		lateSeen = lazyLate()
	end)
	flush()
	expect(lateSeen == "empty", "effect observing previously-peeked lazy computed starts empty")
	s.lateLazy = "arrived"
	flush()
	expect(lateSeen == "arrived" and meta.Nodes.lateLazy ~= nil, "populating key updates effect through lazy computed")
	expect(Graph._internal.LiveHooks() == baseHooks, "liveHooks stays at baseline after population")
	lateEff:Destroy()
	lazyLate:Destroy()

	-- 3. Deleting a key inside a lazy/unobserved computed prunes immediately without adding live hooks
	local firstSeenExisting: string? = nil
	const lazyDel = Interfacer.Computed(function()
		const prev = s.existing
		if firstSeenExisting == nil then
			firstSeenExisting = prev
		end
		s.existing = nil
		return prev
	end)
	expect(lazyDel() == nil and firstSeenExisting == "v", "lazy computed reads, deletes, and settles to nil")
	expect(
		meta.Nodes.existing == nil and Graph._internal.LiveHooks() == baseHooks,
		"lazy delete prunes node without hooking"
	)
	lazyDel:Destroy()

	-- 4. Deleting an unobserved key inside an effect that did not read it prunes immediately without hooking
	const primeUntouched = Interfacer.Computed(function()
		return s.untouched
	end)
	expect(primeUntouched() == "u" and meta.Nodes.untouched ~= nil, "untouched key node exists unobserved")
	primeUntouched:Destroy()
	const delOtherEff = Interfacer.Effect(function()
		s.untouched = nil
	end)
	flush()
	expect(
		meta.Nodes.untouched == nil and Graph._internal.LiveHooks() == baseHooks,
		"deleting unread unobserved key inside effect prunes immediately without adding live hooks"
	)
	delOtherEff:Destroy()

	-- 5. Live observed computed reading absent key gets fine-grained node, ignores unrelated keys, and prunes cleanly
	local compRuns = 0
	const liveComp = Interfacer.Computed(function()
		compRuns += 1
		return s.compMissing or "none"
	end)
	local liveSeen = ""
	const liveEff = Interfacer.Effect(function()
		liveSeen = liveComp()
	end)
	flush()
	expect(
		liveSeen == "none" and compRuns == 1 and meta.Nodes.compMissing ~= nil,
		"live observed computed allocates fine-grained absent-key node"
	)
	s.other = 1
	flush()
	expect(compRuns == 1, "unrelated key write does not re-run live observed computed")
	liveEff:Destroy()
	liveComp:Destroy()
	expect(
		meta.Nodes.compMissing == nil and Graph._internal.LiveHooks() == baseHooks,
		"destroying live observer prunes absent-key node and restores liveHooks"
	)

	-- 6. Live effect reacting to absent key detaches prune hook on populate and restores liveHooks
	local effSeen: any = nil
	const popEff = Interfacer.Effect(function()
		effSeen = s.popLater
	end)
	flush()
	expect(effSeen == nil and meta.Nodes.popLater ~= nil, "live effect tracks absent key")
	s.popLater = "ok"
	flush()
	expect(
		effSeen == "ok" and Graph._internal.LiveHooks() == baseHooks,
		"populating key notifies effect and restores liveHooks"
	)
	popEff:Destroy()

	-- 7. Mid-run self-destroying one-shot effect prunes absent key and does not leak liveHooks
	local selfDest: any = nil
	selfDest = Interfacer.Effect(function()
		if s.oneShotNil == nil then
			selfDest:Destroy()
		end
	end)
	flush()
	expect(
		meta.Nodes.oneShotNil == nil and Graph._internal.LiveHooks() == baseHooks,
		"self-destroying one-shot effect prunes absent key node and restores liveHooks"
	)

	-- 8. Throwing computed destroyed mid-effect prunes absent key and does not leak liveHooks
	const badComp = Interfacer.Computed(function()
		const _ = s.throwCompNil
		error("boom", 0)
	end)
	const catchEff = Interfacer.Effect(function()
		const _ = pcall(function()
			return badComp()
		end)
		badComp:Destroy()
	end)
	flush()
	expect(
		meta.Nodes.throwCompNil == nil and Graph._internal.LiveHooks() == baseHooks,
		"throwing computed destroyed mid-effect prunes absent key and restores liveHooks"
	)
	catchEff:Destroy()

	-- 9. Self-destroying effect after reading computed that read absent key prunes node without leaking liveHooks
	const compMid = Interfacer.Computed(function()
		return s.midCompNil
	end)
	local midEff: any = nil
	midEff = Interfacer.Effect(function()
		const _ = compMid()
		midEff:Destroy()
	end)
	flush()
	expect(
		meta.Nodes.midCompNil == nil and Graph._internal.LiveHooks() == baseHooks,
		"self-destroying effect after computed absent-key read prunes node and restores liveHooks"
	)
	s.midCompNil = "later"
	expect(compMid() == "later", "surviving computed still reacts when key is later populated")
	compMid:Destroy()

	-- 10. Direct e:peek() self-destroy (outside flush) also prunes absent key cleanly
	local peekSelfDest: any = nil
	peekSelfDest = Interfacer.Effect(function()
		if s.peekOneShot == nil then
			peekSelfDest:Destroy()
		end
	end)
	peekSelfDest:Peek()
	expect(
		meta.Nodes.peekOneShot == nil and Graph._internal.LiveHooks() == baseHooks,
		"top-level e:peek() self-destroying effect prunes absent key and restores liveHooks"
	)

	-- 11. User onUnobserved callback on an unobserved signal does not falsely fire on 0 -> 0
	const plainSig = Interfacer.Signal(0)
	local userUnobs = 0
	plainSig:OnUnobserved(function()
		userUnobs += 1
	end)
	local skipEff: any = nil
	skipEff = Interfacer.Effect(function()
		const _ = plainSig()
		skipEff:Destroy()
	end)
	flush()
	expect(userUnobs == 0, "user onUnobserved does not fire on 0 -> 0 mid-run self-destroy")
	plainSig:Destroy()
	expect(Graph._internal.LiveHooks() == baseHooks, "destroying plainSig restores baseline liveHooks")

	Store.Destroy(s)
end)

test("store · tracked and untracked reads of nil and NaN keys return nil without crashing", function()
	const baseHooks = Graph._internal.LiveHooks()
	const s = Interfacer.CreateStore({ labels = { a = "Alpha", b = "Beta" } :: { [any]: string? } })
	const labelsMeta = getmetatable(s.labels) :: any
	const nan = 0 / 0

	-- 1. Untracked reads
	expect(s.labels[nil] == nil, "untracked nil key returns nil")
	expect(s.labels[nan] == nil, "untracked NaN key returns nil")

	-- 2. Tracked computed indexed by nullable / NaN signal
	const selected = Interfacer.Signal(nil :: any)
	const label = Interfacer.Computed(function()
		return s.labels[selected()] or "None"
	end)
	expect(label() == "None", "tracked nil key returns nil cleanly")
	selected:Set(nan)
	expect(label() == "None", "tracked NaN key returns nil cleanly")
	selected:Set("a")
	expect(label() == "Alpha", "switching to valid key reacts cleanly")
	selected:Set(nil)
	expect(label() == "None", "switching back to nil returns nil cleanly")
	label:Destroy()
	selected:Destroy()

	-- 3. Tracked effect reads of nil and NaN do not crash, allocate nodes, or add live hooks
	local nilVal: any = "init"
	local nanVal: any = "init"
	const eff = Interfacer.Effect(function()
		nilVal = s.labels[nil]
		nanVal = s.labels[nan]
	end)
	flush()
	expect(nilVal == nil and nanVal == nil, "effect reads of nil and NaN return nil")
	expect(Graph._internal.LiveHooks() == baseHooks, "nil and NaN reads do not add live hooks")
	expect(next(labelsMeta.Nodes) == nil or labelsMeta.Nodes.a ~= nil, "no bogus node entries for nil/NaN")
	eff:Destroy()

	Store.Destroy(s)
end)

test("store · NaN SameValueZero suppresses spurious iteration wakes on direct write and reconcile", function()
	const s = Interfacer.CreateStore({ x = 0 / 0 })
	local runs = 0
	const eff = Interfacer.Effect(function()
		runs += 1
		for _k, _v in s do
		end
	end)
	flush()
	expect.eq(runs, 1, "initial iteration run")
	s.x = 0 / 0
	flush()
	expect.eq(runs, 1, "writing NaN over NaN does not re-run iteration effect")
	Store.Reconcile(s, { x = 0 / 0 })
	flush()
	expect.eq(runs, 1, "reconciling NaN over NaN does not re-run iteration effect")
	eff:Destroy()
	Store.Destroy(s)
end)

test("store · absent-key reads survive GC while referenced and collect once dropped", function()
	if not fullCollect() then
		return
	end

	const s = Interfacer.CreateStore({ other = 0 } :: { [string]: any })
	const meta = getmetatable(s) :: any

	-- 1. Dormant computed survives GC and reacts to both direct writes and Store.reconcile
	const directComp = Interfacer.Computed(function()
		return s.direct
	end)
	const reconcileComp = Interfacer.Computed(function()
		return s.reconciled
	end)
	expect.eq(directComp:Get(), nil, "directComp starts nil")
	expect.eq(reconcileComp:Get(), nil, "reconcileComp starts nil")
	expect(
		meta.Absent ~= nil and meta.Absent.direct ~= nil and meta.Absent.reconciled ~= nil,
		"dormant absent-key reads register weak raw signals"
	)
	fullCollect()
	expect(
		meta.Absent.direct ~= nil and meta.Absent.reconciled ~= nil,
		"absent raw signals survive GC while dormant computeds depend on them"
	)
	s.direct = "written"
	expect(meta.Nodes.direct ~= nil, "first write promotes absent key into meta.nodes")
	expect.eq(directComp:Get(), "written", "direct write wakes dormant computed after GC")
	s.direct = "written2"
	expect.eq(directComp:Get(), "written2", "subsequent write uses promoted meta.nodes entry")
	Store.Reconcile(s, { other = 0, direct = "written2", reconciled = "synced" })
	expect.eq(reconcileComp:Get(), "synced", "Store.reconcile wakes dormant computed after GC")
	directComp:Destroy()
	reconcileComp:Destroy()

	-- 2. Dormant absent-key computed promoted to live via effect (or direct live read) survives GC
	const promotedComp = Interfacer.Computed(function()
		return s.promoted or "empty"
	end)
	expect.eq(promotedComp:Peek(), "empty", "promotedComp initial peek")
	fullCollect()
	local promotedSeen = ""
	const promotedEff = Interfacer.Effect(function()
		promotedSeen = promotedComp()
	end)
	flush()
	expect.eq(promotedSeen, "empty", "effect sees initial empty value")
	fullCollect()
	s.promoted = "arrived"
	flush()
	expect.eq(
		promotedSeen,
		"arrived",
		"populating key updates live effect through previously dormant computed after GC"
	)
	promotedEff:Destroy()
	promotedComp:Destroy()

	const sharedComp = Interfacer.Computed(function()
		return s.Shared
	end)
	expect.eq(sharedComp:Get(), nil, "sharedComp starts nil")
	fullCollect()
	local sharedSeen: any = "init"
	const sharedEff = Interfacer.Effect(function()
		sharedSeen = s.Shared
	end)
	flush()
	expect(
		sharedSeen == nil and meta.Nodes.Shared ~= nil and meta.Absent.Shared == nil,
		"live read promotes absent key"
	)
	s.Shared = "both"
	flush()
	expect.eq(sharedSeen, "both", "live effect sees promoted write")
	expect.eq(sharedComp:Get(), "both", "dormant computed shares promoted signal and sees write")
	sharedEff:Destroy()
	sharedComp:Destroy()

	-- 3. Dropped/destroyed dormant computed allows meta.absent entry to collect (no leak)
	do
		local dropped: any = Interfacer.Computed(function()
			return s.ephemeral
		end)
		expect.eq(dropped:Get(), nil, "dropped computed reads absent key")
		expect(meta.Absent.ephemeral ~= nil, "ephemeral key tracked while computed is alive")
		dropped:Destroy()
		dropped = nil
	end
	fullCollect()
	expect(meta.Absent.ephemeral == nil, "absent raw signal collects once dormant computed is dropped")

	-- 4. Store.Destroy cleanly disposes surviving meta.absent entries
	const tornComp = Interfacer.Computed(function()
		return s.torn
	end)
	expect.eq(tornComp:Get(), nil, "tornComp reads absent key")
	const tornRaw = meta.Absent.torn
	expect(tornRaw ~= nil, "torn key present in meta.absent before Store.Destroy")
	local tornSeen: any = "init"
	const tornEff = Interfacer.Effect(function()
		tornSeen = tornComp()
	end)
	flush()
	expect.eq(tornSeen, nil, "tornEff observes tornComp")
	const tornWrap = Graph._internal.WrapSignal(tornRaw)
	expect(Graph._internal.IsObserved(tornWrap), "tornRaw is observed before Store.Destroy")
	Store.Destroy(s)
	expect(meta.Absent == nil, "Store.Destroy clears meta.absent")
	expect(not Graph._internal.IsObserved(tornWrap), "Store.Destroy disposes surviving meta.absent raw signal")
	tornEff:Destroy()
	tornComp:Destroy()
end)
