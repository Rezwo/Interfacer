--!nonstrict
const env = require("./env")

const GraphModel = {}

export type Options = {
	faults: boolean?, -- fault injection: a fault signal makes bodies throw after their reads
	teardown: boolean?, -- weight scopes, destroys, children and cleanups up
	trackedOnly: boolean?, -- bodies read tracked only, so quiescent values don't depend on run order
	lazy: boolean?, -- check laziness (default true)
	solid: boolean?, -- exercise getter/setter/createSignal/createMemo/createEffect
}

GraphModel.RERUN_LIMIT = 100
const RUNAWAY = 1000 -- runs of one node within one top-level op that count as a hang
const FALLBACK = 7 -- Interfacer.Safe's fallback

const Fault = {
	__tostring = function(fault)
		return `[GraphModel] injected fault {fault.fault}`
	end,
}

const function modEq(a: any, b: any): boolean
	if type(a) == "number" and type(b) == "number" then
		return a % 10 == b % 10
	end
	return a == b
end

const function rawEq(a: any, b: any): boolean
	return a == b
end

const function norm(v: any): number
	return if type(v) == "number" then v % 10 else 0
end

--------------------------------------------------------------------------------------------------------------------
-- Generator

const TRACKED = { get = true, read = true, pcallRaw = true, getter = true }

type Def = { Kind: string, level: number, closure: { [number]: boolean }, Dead: boolean, Owner: number? }

const function closureOfBody(defs: { Def }, body: any): ({ [number]: boolean }, number)
	local set, level = {}, -1
	const function add(id: number)
		if set[id] then
			return
		end
		set[id] = true
		const def = defs[id]
		if def.Kind == "signal" then
			level = math.max(level, def.level)
		end
		for other in def.closure do
			if not set[other] then
				add(other)
			end
		end
	end
	for _, read in body.reads do
		add(read.Id)
	end
	if body.Child then
		for _, read in body.Child.body.reads do
			add(read.Id)
		end
	end
	return set, level
end

const function newGenerator(g: any, options: Options)
	const tiny = g.size < 8
	const maxDepth = if tiny then 1 else 3
	const st = { defs = {} :: { Def }, loopDone = false, written = {} }

	const function ids(filter: (Def) -> boolean): { number }
		const list = {}
		for id, def in st.defs do
			if filter(def) then
				table.insert(list, id)
			end
		end
		table.sort(list)
		return list
	end
	const function readables()
		return ids(function(def)
			return def.Kind == "signal" or def.Kind == "computed"
		end)
	end
	const function pool(owner: number?, encl: { number }?): { number }
		const chain = {}
		const function walk(id: number?)
			while id do
				chain[id] = true
				id = st.defs[id].Owner
			end
		end
		walk(owner)
		for _, id in encl or {} do
			walk(id)
		end
		const list = {}
		for _, id in readables() do
			local ok = not chain[id]
			if ok then
				for other in chain do
					if st.defs[id].closure[other] then
						ok = false
						break
					end
				end
			end
			if ok then
				table.insert(list, id)
			end
		end
		return list
	end
	const function with(encl: { number }, id: number?): { number }
		const list = table.clone(encl)
		if id then
			table.insert(list, id)
		end
		return list
	end
	const function signals()
		return ids(function(def)
			return def.Kind == "signal"
		end)
	end

	const function define(kind: string, level: number, closure, owner: number?): number
		table.insert(st.defs, { Kind = kind, level = level, closure = closure or {}, Dead = false, Owner = owner })
		return #st.defs
	end

	const function readMode(): string
		if options.trackedOnly then
			return if options.solid then g:pick({ "get", "read", "getter" }) else g:pick({ "get", "read" })
		elseif tiny then
			return g:pick({ "get", "peek" })
		elseif options.solid then
			return g:weighted({
				{ 4, "get" },
				{ 4, "getter" },
				{ 2, "read" },
				{ 1, "untrack" },
				{ 1, "peek" },
				{ 1, "raw" },
				{ 1, "rawGetter" },
				{ 2, "pcallRaw" },
			})
		end
		return g:weighted({
			{ 6, "get" },
			{ 2, "read" },
			{ 1, "untrack" },
			{ 1, "peek" },
			{ 1, "raw" },
			{ 1, "rawGetter" },
			{ 3, "pcallRaw" },
		})
	end

	const function genBody(kind: string, ctxKnown: boolean, child: boolean, owner: number?): any
		const body = { reads = {} }
		const pool = pool(owner)
		const count = if tiny then 1 else g:int(1, 3)
		for i = 1, count do
			const read = { Id = g:pick(pool), Mode = if kind == "on" then "get" else readMode() }
			if kind == "on" then
				read.dep = i == 1 or options.trackedOnly or g:bool(0.5)
				if not read.dep then
					read.Mode = "peek"
				end
			elseif not tiny and i > 1 and g:bool(0.25) then
				read.cond = { At = g:int(1, i - 1), k = g:int(0, 1) }
			end
			body.reads[i] = read
		end
		const pCleanup = if options.teardown then 0.6 else 0.35
		if g:bool(pCleanup) then
			body.Cleanup = {}
			if not tiny and g:bool(0.3) then
				body.Cleanup.Read = g:pick(signals())
			end
		end
		if options.faults and g:bool(0.35) then
			body.fault = true
		end
		if child then
			return body
		end
		if not tiny and g:bool(0.1) then
			body.Dispose = g:pick(signals())
		end
		if ctxKnown and not tiny and g:bool(0.3) then
			body.Ctx = true
		end
		if kind ~= "on" and not tiny and g:bool(if options.teardown then 0.35 else 0.15) then
			body.Child = { Kind = g:pick({ "effect", "computed" }), body = genBody("child", false, true, owner) }
		end
		if kind == "effect" then
			if not tiny and g:bool(0.1) then
				body.Flush = true
			end
			const _, level = closureOfBody(st.defs, body)
			local targets = ids(function(def)
				return def.Kind == "signal" and def.level > level
			end)
			if options.trackedOnly then
				const free = {}
				for _, id in targets do
					if not st.written[id] then
						table.insert(free, id)
					end
				end
				targets = free
			end
			if #targets > 0 and g:bool(0.3) then
				body.Write = { Id = g:pick(targets) }
				st.written[body.Write.Id] = true
			end
		end
		return body
	end

	local genOps

	const function genOp(depth: number, ctxKnown: boolean, owner: number?, encl: { number }): any
		const nRead, nSig = #pool(owner), #signals()
		const teardown = options.teardown
		const kind = g:weighted({
			{ if nRead == 0 then 10 else 3, "signal" },
			{ if nRead > 0 then 3 else 0, "computed" },
			{ if nRead > 0 then 3 else 0, "effect" },
			{ if nSig > 0 and not tiny and not options.trackedOnly then 1 else 0, "converge" },
			{ if nSig > 0 then 4 else 0, "set" },
			{ if nSig > 0 and not tiny then 1 else 0, "force" },
			{ if nSig > 0 and not tiny then 1 else 0, "update" },
			{ if #readables() > 0 then 2 else 0, "read" },
			{ if depth < maxDepth then (if teardown then 3 else 1) else 0, "scope" },
			{ if depth < 3 and not tiny then 1 else 0, "provide" },
			{ if depth < maxDepth and #st.defs > 0 then (if teardown then 2 else 1) else 0, "withOwner" },
			{ if depth == 0 and #st.defs > 0 then (if teardown then 3 else 1) else 0, "destroy" },
			{ if depth == 0 then 3 elseif tiny then 0 else 1, "flush" },
			{ if options.faults then 2 else 0, "fault" },
			{ if depth == 0 and not st.loopDone then 3 else 0, "loop" },
		})
		if kind == "signal" then
			const value, eqMod = g:int(0, if tiny then 1 else 9), not tiny and g:bool(0.25)
			const level = if tiny then 0 else g:int(0, 3)
			const id = define("signal", level, nil, nil)
			st.defs[id].closure = {}
			const solid = if options.solid then g:bool(0.5) else nil
			return {
				op = "signal",
				Id = id,
				Value = value,
				eqMod = eqMod or nil,
				level = level,
				OnDestroy = (not tiny and not solid and g:bool(0.2)) or nil,
				solid = solid or nil,
			}
		elseif kind == "computed" then
			const variant = if tiny then "computed" else g:weighted({ { 6, "computed" }, { 1, "safe" }, { 1, "on" } })
			const body = genBody(variant, ctxKnown, false, owner)
			const eqMod = not tiny and g:bool(0.25)
			const closure, level = closureOfBody(st.defs, body)
			const id = define("computed", level, closure, owner)
			const solid = if options.solid and variant == "computed" and body.Child == nil then g:bool(0.5) else nil
			return {
				op = "computed",
				Id = id,
				variant = variant,
				body = body,
				eqMod = eqMod or nil,
				OnDestroy = (not tiny and not solid and g:bool(0.2)) or nil,
				solid = solid or nil,
			}
		elseif kind == "effect" then
			const body = genBody("effect", ctxKnown, false, owner)
			const closure, level = closureOfBody(st.defs, body)
			const id = define("effect", level, closure, owner)
			const solid = if options.solid and body.Child == nil then g:bool(0.5) else nil
			return {
				op = "effect",
				Id = id,
				body = body,
				OnDestroy = (not tiny and not solid and g:bool(0.2)) or nil,
				solid = solid or nil,
			}
		elseif kind == "converge" then
			const target = g:pick(signals())
			const body = { reads = { { Id = target, Mode = "get" } }, Write = { Id = target, cap = g:int(1, 5) } }
			const extra = pool(owner)
			if #extra > 0 and g:bool(0.4) then
				table.insert(body.reads, { Id = g:pick(extra), Mode = readMode() })
			end
			if g:bool(0.3) then
				body.Cleanup = {}
			end
			const closure, level = closureOfBody(st.defs, body)
			const id = define("effect", level, closure, owner)
			return { op = "effect", Id = id, body = body }
		elseif kind == "set" or kind == "force" then
			const viaSetter = if options.solid then g:bool(0.5) else nil
			return {
				op = kind,
				Id = g:pick(signals()),
				Value = g:int(0, if tiny then 1 else 9),
				Setter = viaSetter or nil,
			}
		elseif kind == "update" then
			return { op = "update", Id = g:pick(signals()) }
		elseif kind == "read" then
			const modes = if options.solid then { "get", "peek", "raw", "getter" } else { "get", "peek", "raw" }
			return {
				op = "read",
				Id = g:pick(readables()),
				Mode = if tiny then "peek" else g:pick(modes),
			}
		elseif kind == "scope" then
			const id = define("scope", -1, nil, owner)
			const ops = genOps(depth + 1, ctxKnown, id, with(encl, id))
			return { op = "scope", Id = id, ops = ops, Cleanup = g:bool(0.4) or nil }
		elseif kind == "provide" then
			const value = g:int(1, 9)
			return { op = "provide", Value = value, ops = genOps(depth + 1, true, owner, encl) }
		elseif kind == "withOwner" then
			const owners = ids(function(def)
				return def.Kind == "scope" or def.Kind == "computed" or def.Kind == "effect"
			end)
			const target = if #owners > 0 and g:bool(0.8) then g:pick(owners) else nil
			return {
				op = "withOwner",
				Target = target,
				Cleanup = (target ~= nil and g:bool(0.4)) or nil,
				ops = genOps(depth + 1, ctxKnown, target, with(encl, target)),
			}
		elseif kind == "destroy" then
			const id = g:int(1, #st.defs)
			st.defs[id].Dead = true
			return { op = "destroy", Id = id }
		elseif kind == "flush" then
			const arg = if depth == 0 and g:bool(0.5) then 0.016 else nil
			return { op = "flush", arg = arg }
		elseif kind == "fault" then
			return { op = "fault", Value = g:int(0, if tiny then 1 else 2) }
		elseif kind == "loop" then
			st.loopDone = true
			const signalId = define("signal", 4, nil, nil)
			const id = define("effect", 4, { [signalId] = true }, owner)
			return { op = "loop", Signal = signalId, Id = id, Cleanup = g:bool(0.5) or nil }
		end
		error(`unknown op kind {kind}`)
	end

	function genOps(depth: number, ctxKnown: boolean, owner: number?, encl: { number }): { any }
		const max = if depth == 0 then g.size else (if tiny then 1 else 3)
		return g:list(function()
			return genOp(depth, ctxKnown, owner, encl)
		end, 1, max)
	end

	return genOps
end

local format

function GraphModel.generate(g: any, options: Options?): any
	const opts = options or {}
	const genOps = newGenerator(g, opts)
	const ops = genOps(0, false, nil, {})
	const program = { ops = ops }
	for _, op in ops do
		g:note("%s", format(op))
	end
	return program
end

function format(value: any): string
	if type(value) == "table" then
		if #value > 0 or next(value) == nil then
			const parts = {}
			for _, item in value do
				table.insert(parts, format(item))
			end
			return "{ " .. table.concat(parts, ", ") .. " }"
		end
		const keys = {}
		for key in value do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			if a == "op" then
				return b ~= "op"
			elseif b == "op" then
				return false
			end
			return tostring(a) < tostring(b)
		end)
		const parts = {}
		for _, key in keys do
			table.insert(parts, `{key} = {format(value[key])}`)
		end
		return "{ " .. table.concat(parts, ", ") .. " }"
	elseif type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

GraphModel.Format = format

--------------------------------------------------------------------------------------------------------------------
-- Model

const Model = {}
Model.__index = Model

const PREFIX = {
	Signal = "s",
	Computed = "c",
	Safe = "f",
	On = "o",
	Effect = "e",
	Scope = "x",
	Root = "r",
	Loop = "l",
}

const READERS = {
	Get = function(_, node)
		return node:Get()
	end,
	Getter = function(Interfacer, node)
		if rawget(node, "_solid") then
			return node:Get()
		end
		return Interfacer.Getter(node)()
	end,
	Read = function(Interfacer, node)
		if rawget(node, "_solid") then
			return Interfacer.Read(node._get)
		end
		return Interfacer.Read(node)
	end,
	Untrack = function(Interfacer, node)
		return Interfacer.Untrack(function()
			return node:Get()
		end)
	end,
	Peek = function(_, node)
		return node:Peek()
	end,
	Raw = function(Interfacer, node)
		if rawget(node, "_solid") then
			return Interfacer.Raw(node._get)
		end
		return Interfacer.Raw(node)
	end,
	RawGetter = function(Interfacer, node)
		return Interfacer.Raw(function()
			return node:Get()
		end)
	end,
	PcallRaw = function(Interfacer, node)
		pcall(Interfacer.Raw, function()
			node:Get()
			error("model: throwing getter", 0)
		end)
		return node:Get()
	end,
}

const function isComputed(rec: any): boolean
	return rec.Kind == "computed" or rec.Kind == "safe" or rec.Kind == "on"
end

function Model.new(Interfacer: any, options: Options)
	const self = setmetatable({}, Model)
	self.Interfacer = Interfacer
	self.Options = options
	self.lazy = options.lazy ~= false
	self.recs = {}
	self.All = {}
	self.epoch = 0
	self.seq = 0
	self.execs = 0
	self.fails = {}
	self.kills = 0
	self.curOwner = nil
	self.ctxVal = nil
	self.stack = {}
	self.pendingSafe = {}
	self.flushing = false
	self.dynamic = 0
	self.Tokens = {}
	self.Ctx = Interfacer.Context(0)
	self.F = self:newRec("signal", "F", nil)
	self.F.Name = "fault"
	self.F.Value, self.F.Held = 0, 0
	self.F.Node = Interfacer.Signal(0)
	return self
end

function Model:fail(message: string)
	table.insert(self.fails, message)
end

function Model:raise(where: string)
	const first = self.fails[1]
	if first then
		error(`{first}\n   (at {where}; {#self.fails} violation(s))`, 0)
	end
end

function Model:newRec(kind: string, id: any, owner: any): any
	const rec = {
		Kind = kind,
		Id = id,
		Owner = owner,
		Children = {},
		Tokens = {},
		dtokens = {},
		alive = true,
		lastChange = 0,
		burst = 0,
		closure = {},
		closureSet = {},
	}
	rec.Name = if type(id) == "number" then (PREFIX[kind] or "?") .. id else tostring(id)
	table.insert(self.All, rec)
	if owner then
		table.insert(owner.Children, rec)
	end
	return rec
end

function Model:setClosure(rec: any, body: any)
	const list, set = {}, {}
	const function add(target: any)
		if set[target] then
			return
		end
		set[target] = true
		table.insert(list, target)
		for _, other in target.closure do
			add(other)
		end
	end
	for _, read in body.reads do
		add(self.recs[read.Id])
	end
	if body.Child then
		for _, read in body.Child.body.reads do
			add(self.recs[read.Id])
		end
	end
	rec.closure, rec.closureSet = list, set
end

function Model:tainted(rec: any, dying: boolean?): boolean
	if rec.ctxTaint or (not rec.alive and not dying) then
		return true
	end
	for _, other in rec.closure do
		if not other.alive then
			return true
		end
	end
	return false
end

function Model:Changed(rec: any)
	self.epoch += 1
	rec.lastChange = self.epoch
end

function Model:Token(owner: any, kind: string, checkOld: boolean): any
	const token = { Owner = owner, Kind = kind, fired = 0, checkOld = checkOld }
	token.Name = `{kind} of {owner.Name}`
	table.insert(self.Tokens, token)
	return token
end

function Model:fire(token: any, old: any, destroyed: any)
	token.fired += 1
	self.seq += 1
	token.seq = self.seq
	if token.fired > 1 then
		self:fail(`{token.Name} ran {token.fired} times`)
	end
	token.old, token.destroyed = old, destroyed
end

function Model:expectFired(token: any, destroyed: boolean, old: any, why: string)
	if token.fired ~= 1 then
		self:fail(`{token.Name} ran {token.fired} times by {why}, expected once`)
		return
	end
	if token.Kind == "cleanup" and token.destroyed ~= destroyed then
		self:fail(`{token.Name} got destroyed = {token.destroyed} at {why}, expected {destroyed}`)
	end
	if token.checkOld and not self:tainted(token.Owner, true) then
		const eq = if token.Owner.eqMod then modEq else rawEq
		if not eq(token.old, old) then
			self:fail(`{token.Name} got old value {token.old} at {why}, expected {old}`)
		end
	end
end

const function subtreeMaxSeq(rec: any, acc: number): number
	for _, token in rec.Tokens do
		acc = math.max(acc, token.seq or 0)
	end
	for _, token in rec.dtokens do
		acc = math.max(acc, token.seq or 0)
	end
	for _, child in rec.Children do
		acc = subtreeMaxSeq(child, acc)
	end
	return acc
end

function Model:checkOrder(rec: any, children: { any }, tokens: { any }, why: string)
	local last = 0
	for _, child in children do
		last = subtreeMaxSeq(child, last)
	end
	for _, token in tokens do
		if token.seq and token.seq < last then
			self:fail(`{token.Name} ran before {rec.Name}'s children were torn down ({why})`)
			return
		end
	end
end

const function untrackedCause(rec: any): boolean
	const seen = {}
	while rec and not seen[rec] do
		seen[rec] = true
		const cur = rec.cur
		const cause = cur and not cur.ok and cur.cause
		if not cause or cause.fault then
			return false
		elseif not cause.Tracked then
			return true
		end
		rec = cause.rec
	end
	return false
end

function Model:flushSafe()
	if #self.pendingSafe == 0 then
		return
	end
	const pending = self.pendingSafe
	self.pendingSafe = {}
	for _, entry in pending do
		const why = `{entry.rec.Name}'s fallback`
		for _, child in entry.Children do
			self:kill(child, why)
		end
		self:checkOrder(entry.rec, entry.Children, entry.Tokens, why)
		for _, token in entry.Tokens do
			self:expectFired(token, false, entry.Held, why)
		end
	end
end

function Model:kill(rec: any, why: string)
	self:flushSafe()
	if not rec.alive then
		return
	end
	rec.alive = false
	self.kills += 1
	const children, tokens = rec.Children, rec.Tokens
	for _, child in children do
		self:kill(child, why)
	end
	if rec.Kind ~= "signal" then
		self:checkOrder(rec, children, tokens, why)
	end
	for _, token in tokens do
		self:expectFired(token, true, rec.Held, why)
	end
	for _, token in rec.dtokens do
		self:expectFired(token, true, rec.Held, why)
	end
	rec.Tokens = {}
end

function Model:reap(rec: any, why: string)
	if rec.alive then
		return
	end
	for _, child in rec.Children do
		self:kill(child, why)
	end
	for _, token in rec.Tokens do
		self:expectFired(token, true, nil, why)
	end
end

function Model:legitRun(rec: any): boolean
	for _, target in self.stack do
		if target == rec or target.closureSet[rec] then
			return true
		end
		if rec.dynamic and (target == rec.Owner or target.closureSet[rec.Owner]) then
			return true
		end
	end
	if self.flushing then
		if rec.dynamic then
			return true
		end
		for _, other in self.All do
			if other.Kind == "effect" and other.alive and other.closureSet[rec] then
				return true
			end
		end
	end
	return false
end

function Model:beginRun(rec: any)
	self:flushSafe()
	self.execs += 1
	rec.burst += 1
	rec.flushRuns = (rec.flushRuns or 0) + 1
	if rec.burst > RUNAWAY then
		self:fail(`{rec.Name} ran more than {RUNAWAY} times in one op (a loop the graph did not stop)`)
		error("[GraphModel] runaway", 0)
	end
	if not rec.alive then
		self:fail(`{rec.Name} ran after it was destroyed`)
	end
	if isComputed(rec) and self.lazy and not self:legitRun(rec) then
		self:fail(`{rec.Name} ran while nothing read it (not lazy)`)
	end

	const prev = rec.cur
	if prev and prev.ok and not rec.ctxTaint then
		local justified = false
		for _, read in prev.reads do
			if read.Tracked and (read.rec.lastChange > read.epoch or not read.rec.alive) then
				justified = true
				break
			end
		end
		if not justified then
			self:fail(`{rec.Name} re-ran though nothing it tracked changed (spurious run)`)
		end
	end

	const children, tokens = rec.Children, rec.Tokens
	for _, child in children do
		self:kill(child, `{rec.Name}'s re-run`)
	end
	self:checkOrder(rec, children, tokens, `{rec.Name}'s re-run`)
	for _, token in tokens do
		self:expectFired(token, false, rec.Held, `{rec.Name}'s re-run`)
	end
	rec.Children, rec.Tokens = {}, {}
	rec.cur = { reads = {} }
end

function Model:endRun(rec: any, ok: boolean, result: any)
	const cur = rec.cur
	if rec.Kind == "safe" and not ok then
		table.insert(self.pendingSafe, {
			rec = rec,
			Children = rec.Children,
			Tokens = rec.Tokens,
			Held = rec.Held,
		})
		rec.Children, rec.Tokens = {}, {}
		ok, result = true, FALLBACK
	end
	if rec.Kind == "effect" then
		result = nil
	end
	cur.ok = ok
	if ok then
		const eq = if rec.eqMod then modEq else rawEq
		if rec.lastOk ~= true or not eq(rec.Held, result) then
			self:Changed(rec)
			rec.Held = result
		end
		rec.lastOk = true
	else
		cur.Err = result
		self:Changed(rec)
		rec.lastOk = false
	end
end

function Model:readIn(rec: any, target: any, mode: string): any
	const stack = self.stack
	table.insert(stack, target)
	const ok, value = pcall(READERS[string.upper(string.sub(mode, 1, 1)) .. string.sub(mode, 2)], self.Interfacer, target.Node)
	table.remove(stack)
	self:flushSafe()
	const cur = rec.cur
	if not ok then
		cur.cause = { rec = target, Tracked = TRACKED[mode] == true }
		table.insert(cur.reads, { rec = target, Tracked = TRACKED[mode] == true, epoch = self.epoch, failed = true })
		error(value, 0)
	end
	table.insert(cur.reads, { rec = target, v = norm(value), Tracked = TRACKED[mode] == true, epoch = self.epoch })
	return value
end

function Model:Write(target: any, value: any, mode: string, useSetter: boolean?)
	if not target.alive then
		return
	end
	const node = target.Node
	if mode == "update" then
		node:Update()
		self:Changed(target)
		return
	end
	const eq = if target.eqMod then modEq else rawEq
	const changing = mode == "force" or not eq(target.Value, value)
	const setFn = if useSetter and not rawget(node, "_solid") then self.Interfacer.Setter(node) else nil
	if mode == "force" then
		if setFn then
			setFn(value, true)
		else
			node:Set(value, true)
		end
	else
		if setFn then
			setFn(value)
		else
			node:Set(value)
		end
	end
	if changing then
		target.Value, target.Held = value, value
		self:Changed(target)
	end
end

function Model:bodyFn(rec: any): (any) -> any
	const Interfacer = self.Interfacer
	const body = rec.body

	const function finish(total: number, raws: { any }): number
		if body.Ctx then
			total += norm(self.Ctx:Get())
		end
		if body.Dispose then
			const target = self.recs[body.Dispose]
			Interfacer.Dispose(function()
				target.Node:Get()
			end)
		end
		if body.Flush then
			Interfacer.Flush()
		end
		if body.fault then
			const fault = self:readIn(rec, self.F, "get")
			if norm(fault) ~= 0 then
				rec.cur.cause = { fault = true, Tracked = true }
				error(setmetatable({ fault = fault }, Fault), 0)
			end
		end
		const write = body.Write
		if write then
			const target = self.recs[write.Id]
			local value
			if write.cap then
				value = math.min((raws[1] or 0) + 1, write.cap)
				if value <= (raws[1] or 0) then
					value = nil
				end
			elseif write.Loop then
				value = (raws[1] or 0) + 1
			else
				value = total % 10
			end
			if value ~= nil then
				self:Write(target, value, "set")
				target.writer = rec
			end
		end
		return total
	end

	const function start()
		if body.Cleanup then
			const token = self:Token(rec, "cleanup", not rec.solid)
			const readId = body.Cleanup.Read
			Interfacer.Cleanup(function(old, destroyed)
				self:fire(token, old, destroyed)
				if readId then
					self.recs[readId].Node:Get()
				end
			end)
			table.insert(rec.Tokens, token)
		end
	end

	const function child(): number
		const spec = body.Child
		if not spec then
			return 0
		end
		self.dynamic += 1
		const kid = self:newRec(spec.Kind, `k{self.dynamic}<{rec.Name}`, rec)
		kid.dynamic = true
		kid.body = spec.body
		self:setClosure(kid, spec.body)
		const fn = self:bodyFn(kid)
		kid.Node = if spec.Kind == "effect" then Interfacer.Effect(fn) else Interfacer.Computed(fn)
		const token = self:Token(kid, "onDestroy", true)
		kid.Node:OnDestroy(function(old)
			self:fire(token, old, true)
		end)
		table.insert(kid.dtokens, token)
		if spec.Kind == "computed" then
			return norm(self:readIn(rec, kid, "get"))
		end
		return 0
	end

	local inner
	if rec.Kind == "on" then
		const deps, extras = {}, {}
		for _, read in body.reads do
			const target = self.recs[read.Id]
			if read.dep then
				table.insert(deps, function()
					return self:readIn(rec, target, "get")
				end)
			else
				table.insert(extras, target)
			end
		end
		if body.fault then
			table.insert(deps, function()
				return self:readIn(rec, self.F, "get")
			end)
		end
		const onFn = Interfacer.On(deps, function(input)
			local total = 0
			for i = 1, #input do
				if body.fault and i == #input then
					if norm(input[i]) ~= 0 then
						rec.cur.cause = { fault = true, Tracked = true }
						error(setmetatable({ fault = input[i] }, Fault), 0)
					end
				else
					total += norm(input[i])
				end
			end
			for _, target in extras do
				total += norm(self:readIn(rec, target, "peek"))
			end
			if body.Ctx then
				total += norm(self.Ctx:Get())
			end
			return total
		end)
		inner = function(prev)
			start()
			return onFn(prev)
		end
	else
		inner = function()
			start()
			local vals, raws, total = {}, {}, 0
			for i, read in body.reads do
				const cond = read.cond
				if cond and (vals[cond.At] == nil or vals[cond.At] % 2 ~= cond.k) then
					continue
				end
				const value = self:readIn(rec, self.recs[read.Id], read.Mode)
				raws[i] = value
				vals[i] = norm(value)
				total += vals[i]
			end
			total += child()
			return finish(total, raws)
		end
	end

	return function(prev)
		if self.closed then
			return 0
		end
		self:beginRun(rec)
		const ok, result = pcall(inner, prev)
		self:endRun(rec, ok, result)
		self:reap(rec, `the end of {rec.Name}'s run, after its death`)
		if not ok then
			error(result, 0)
		end
		return result
	end
end

const TAINT = { taint = true }
const ERR = { Err = true }

function Model:Ref(rec: any, memo: any): any
	if not rec.alive then
		return TAINT
	end
	if rec.Kind == "signal" then
		return { v = rec.Value }
	end
	if memo and memo[rec] then
		return memo[rec]
	end
	local result = self:cached(rec, memo)
	if result == nil then
		result = self:evalBody(rec, rec.body, memo)
		if rec.Kind == "safe" and result.Err then
			result = { v = FALLBACK }
		end
	end
	if memo then
		memo[rec] = result
	end
	return result
end

function Model:cached(rec: any, memo: any): any
	const last = rec.cur
	if last and not last.ok and untrackedCause(rec) then
		return TAINT
	elseif last == nil or not last.ok or rec.lastOk ~= true then
		return nil
	end
	for _, read in last.reads do
		if read.Tracked then
			const target = read.rec
			if not target.alive then
				return TAINT
			elseif target.lastChange > read.epoch then
				return nil
			elseif target.Kind ~= "signal" then
				const now = self:Ref(target, memo)
				if now.taint then
					return TAINT
				end
				const eq = if target.eqMod then modEq else rawEq
				if now.Err or target.lastOk ~= true or not eq(target.Held, now.v) then
					return nil
				end
			end
		end
	end
	return { v = rec.Held }
end

function Model:evalBody(rec: any, body: any, memo: any): any
	if rec.ctxTaint or self:tainted(rec) then
		return TAINT
	end
	local vals, total = {}, 0
	for i, read in body.reads do
		const cond = read.cond
		if cond and (vals[cond.At] == nil or vals[cond.At] % 2 ~= cond.k) then
			continue
		end
		const result = self:Ref(self.recs[read.Id], memo)
		if result.taint or result.Err then
			return result
		end
		vals[i] = norm(result.v)
		total += vals[i]
	end
	if body.Child and body.Child.Kind == "computed" then
		const result = self:evalBody({ closure = {}, alive = true }, body.Child.body, memo)
		if result.taint or result.Err then
			return result
		end
		total += norm(result.v)
	end
	if body.Ctx then
		total += norm(rec.Ctx)
	end
	if body.fault and norm(self.F.Value) ~= 0 then
		return ERR
	end
	return { v = total }
end

function Model:checkRead(rec: any, mode: string, memo: any)
	const Interfacer = self.Interfacer
	const kills = self.kills
	table.insert(self.stack, rec)
	const ok, value = pcall(READERS[string.upper(string.sub(mode, 1, 1)) .. string.sub(mode, 2)], Interfacer, rec.Node)
	table.remove(self.stack)
	self:flushSafe()
	if memo and self.kills ~= kills then
		table.clear(memo)
	end
	if not rec.alive then
		if not ok or value ~= nil then
			self:fail(`destroyed {rec.Name} read {if ok then tostring(value) else "an error"} via {mode}, expected nil`)
		end
		return
	end
	const ref = self:Ref(rec, memo)
	if ref.taint then
		return
	elseif ref.Err then
		if ok then
			self:fail(`{rec.Name} read {value} via {mode}, expected an error (fault)`)
		end
	elseif not ok then
		self:fail(`{rec.Name} raised via {mode}: {tostring(value)}; expected {ref.v}`)
	elseif norm(value) ~= norm(ref.v) then
		self:fail(`{rec.Name} read {value} via {mode}, expected {ref.v} (mod 10)`)
	end
end

function Model:idle(where: string)
	const message = env.idle(self.Interfacer, {
		contexts = { { Context = self.Ctx, Default = 0 } },
	})
	self:flushSafe()
	if message then
		self:fail(message)
	end
	self:raise(where)
end

function Model:quiescent(where: string)
	const Interfacer = self.Interfacer
	const execs = self.execs
	self.flushing = true
	const drained = env.drained(Interfacer)
	self.flushing = false
	self:flushSafe()
	if drained then
		self:fail(drained)
	end
	if self.execs ~= execs then
		self:fail(`{self.execs - execs} reaction run(s) were still pending after a flush`)
	end
	const memo = {}
	for _, rec in self.All do
		if rec.Kind == "effect" and rec.alive and not self:tainted(rec) then
			const last = rec.cur
			if last == nil then
				self:fail(`{rec.Name} never ran though it is alive after a flush`)
			elseif last.ok then
				local failing = false
				for _, read in last.reads do
					if read.Tracked and self:Ref(read.rec, memo).Err then
						failing = true
					end
				end
				for _, read in last.reads do
					if read.Tracked and not failing then
						const ref = self:Ref(read.rec, memo)
						if not ref.taint and norm(ref.v) ~= read.v then
							self:fail(
								`{rec.Name} last saw {read.rec.Name} = {read.v}, but it is {norm(ref.v)} (missed update)`
							)
						end
					end
				end
			else
				const cause = last.cause
				if cause == nil then
					self:fail(`{rec.Name} failed with an unexpected error: {tostring(last.Err)}`)
				elseif cause.fault then
					if norm(self.F.Value) == 0 then
						self:fail(`{rec.Name} failed on a fault that has been cleared (did not recover)`)
					end
				elseif cause.Tracked and not cause.rec.dynamic and not untrackedCause(cause.rec) then
					const ref = self:Ref(cause.rec, memo)
					if not ref.taint and not ref.Err then
						self:fail(`{rec.Name} failed reading {cause.rec.Name}, which has recovered (did not recover)`)
					end
				end
			end
		end
	end
	for _, rec in self.All do
		if isComputed(rec) and not rec.dynamic then
			self:checkRead(rec, "peek", memo)
		end
	end
	self:raise(where)
end

const function makeSolidSignalAdapter(Interfacer: any, value: any, eq: any): any
	local get, set
	const scope = Interfacer.Scope(function()
		get, set = Interfacer.CreateSignal(value, eq)
	end)
	local dead = false
	const function getWrapped()
		if dead then
			return nil
		end
		return get()
	end
	return {
		_solid = true,
		_get = getWrapped,
		Get = getWrapped,
		Peek = function()
			if dead then
				return nil
			end
			return Interfacer.Untrack(get)
		end,
		Set = function(_, v: any, force: boolean?)
			if not dead then
				set(v, force)
			end
		end,
		Update = function()
			if not dead then
				set(Interfacer.Untrack(get), true)
			end
		end,
		Destroy = function()
			if not dead then
				dead = true
				scope:Destroy()
			end
		end,
	}
end

const function makeSolidMemoAdapter(Interfacer: any, fn: any, eq: any): any
	local get
	const scope = Interfacer.Scope(function()
		get = Interfacer.CreateMemo(fn, eq)
	end)
	return {
		_solid = true,
		_get = get,
		Get = function()
			return get()
		end,
		Peek = function()
			return Interfacer.Untrack(get)
		end,
		Destroy = function()
			scope:Destroy()
		end,
	}
end

const function makeSolidEffectAdapter(Interfacer: any, fn: any): any
	const scope = Interfacer.Scope(function()
		Interfacer.CreateEffect(fn)
	end)
	return {
		_solid = true,
		Destroy = function()
			scope:Destroy()
		end,
	}
end

function Model:Create(op: any, kind: string): any
	const Interfacer = self.Interfacer
	const rec = self:newRec(kind, op.Id, if kind == "signal" then nil else self.curOwner)
	self.recs[op.Id] = rec
	rec.Ctx = self.ctxVal
	rec.solid = op.solid == true
	if kind == "signal" then
		rec.Value, rec.Held, rec.eqMod = op.Value, op.Value, op.eqMod
		const eq = if op.eqMod then modEq else nil
		rec.Node = if rec.solid then makeSolidSignalAdapter(Interfacer, op.Value, eq) else Interfacer.Signal(op.Value, eq)
	else
		rec.body = op.body
		rec.eqMod = op.eqMod
		if op.body.Ctx and rec.Ctx == nil then
			rec.ctxTaint = true
		end
		self:setClosure(rec, op.body)
		const fn = self:bodyFn(rec)
		const eq = if op.eqMod then modEq else nil
		if kind == "effect" then
			rec.Node = if rec.solid then makeSolidEffectAdapter(Interfacer, fn) else Interfacer.Effect(fn)
		elseif kind == "safe" then
			rec.Node = Interfacer.Safe(fn, FALLBACK, eq)
			self:flushSafe()
		else
			rec.Node = if rec.solid then makeSolidMemoAdapter(Interfacer, fn, eq) else Interfacer.Computed(fn, eq)
		end
	end
	if op.OnDestroy then
		const token = self:Token(rec, "onDestroy", kind ~= "scope")
		rec.Node:OnDestroy(function(old)
			self:fire(token, old, true)
		end)
		table.insert(rec.dtokens, token)
	end
	return rec
end

function Model:block(ops: { any }, depth: number)
	const Interfacer = self.Interfacer
	const owner = Interfacer.GetOwner()
	for _, op in ops do
		self:exec(op, depth)
		if Interfacer.GetOwner() ~= owner then
			self:fail(`the owner was not restored after {op.op} inside a block`)
		end
	end
end

function Model:exec(op: any, depth: number)
	const Interfacer = self.Interfacer
	const kind = op.op
	if kind == "signal" then
		self:Create(op, "signal")
	elseif kind == "computed" then
		self:Create(op, op.variant or "computed")
	elseif kind == "effect" then
		self:Create(op, "effect")
	elseif kind == "loop" then
		self:Create({ Id = op.Signal, Value = 0 }, "signal")
		const body = { reads = { { Id = op.Signal, Mode = "get" } }, Write = { Id = op.Signal, Loop = true } }
		if op.Cleanup then
			body.Cleanup = {}
		end
		const rec = self:Create({ Id = op.Id, body = body }, "effect")
		rec.Loop = true
		self.loopRec = rec
	elseif kind == "scope" then
		const rec = self:newRec("scope", op.Id, self.curOwner)
		self.recs[op.Id] = rec
		rec.Ctx = self.ctxVal
		const saved = self.curOwner
		rec.Node = Interfacer.Scope(function(node)
			rec.Node = node
			self.curOwner = rec
			self:block(op.ops, depth + 1)
			if op.Cleanup then
				const token = self:Token(rec, "cleanup", false)
				Interfacer.Cleanup(function(old, destroyed)
					self:fire(token, old, destroyed)
				end)
				table.insert(rec.Tokens, token)
			end
		end)
		self.curOwner = saved
		self:reap(rec, `the end of {rec.Name}'s body, after its death`)
	elseif kind == "withOwner" then
		const target = if op.Target then self.recs[op.Target] else nil
		local arg, ownerRec, root = nil, nil, nil
		if target and target.alive and not target.solid then
			arg, ownerRec = target.Node, target
		elseif target and not target.solid then
			arg = target.Node
			self.dynamic += 1
			root = self:newRec("root", `r{self.dynamic}`, nil)
			ownerRec = root
		end
		const savedOwner, savedCtx = self.curOwner, self.ctxVal
		self.curOwner = ownerRec
		if ownerRec == target and target and target.Ctx ~= nil then
			self.ctxVal = target.Ctx
		end
		Interfacer.WithOwner(arg, function()
			self:block(op.ops, depth + 1)
			if op.Cleanup and ownerRec then
				const token = self:Token(ownerRec, "cleanup", ownerRec ~= root and ownerRec.Kind ~= "scope")
				Interfacer.Cleanup(function(old, destroyed)
					self:fire(token, old, destroyed)
				end)
				table.insert(ownerRec.Tokens, token)
			end
		end)
		self.curOwner, self.ctxVal = savedOwner, savedCtx
		if root then
			self:kill(root, "the end of withOwner(destroyed owner)")
		elseif ownerRec then
			self:reap(ownerRec, `the end of withOwner({ownerRec.Name}), after its death`)
		end
	elseif kind == "provide" then
		const saved = self.ctxVal
		self.ctxVal = op.Value
		self.Ctx:Provide(op.Value, function()
			self:block(op.ops, depth + 1)
		end)
		self.ctxVal = saved
	elseif kind == "set" or kind == "force" then
		self:Write(self.recs[op.Id], op.Value, kind, op.Setter)
		self.recs[op.Id].writer = nil
	elseif kind == "update" then
		self:Write(self.recs[op.Id], nil, "update")
	elseif kind == "fault" then
		self:Write(self.F, op.Value, "set")
	elseif kind == "read" then
		self:checkRead(self.recs[op.Id], op.Mode)
	elseif kind == "destroy" then
		const rec = self.recs[op.Id]
		rec.Node:Destroy()
		self:kill(rec, `destroy {rec.Name}`)
	elseif kind == "flush" then
		for _, rec in self.All do
			rec.flushRuns = 0
		end
		const wasFlushing = self.flushing
		self.flushing = true
		if op.arg ~= nil then
			Interfacer.Flush(op.arg)
		else
			Interfacer.Flush()
		end
		self.flushing = wasFlushing
		self:flushSafe()
		const loop = self.loopRec
		if loop and loop.alive and loop.flushRuns > 1 then
			const limit = GraphModel.RERUN_LIMIT + 2
			if loop.flushRuns > limit then
				self:fail(`{loop.Name} ran {loop.flushRuns} times in one flush; the loop guard allows {limit}`)
			end
			self:kill(loop, "the loop guard")
		end
	else
		error(`unknown op {kind}`)
	end
end

function Model:Snapshot(): string
	const memos = { [false] = {}, [true] = {} }
	const function tainted(rec: any, writer: boolean?): boolean
		const memo = memos[writer == true]
		const known = memo[rec]
		if known ~= nil then
			return known
		end
		memo[rec] = false
		local result = self:tainted(rec, writer) or (rec.writer ~= nil and tainted(rec.writer, true))
		if not result then
			for _, other in rec.closure do
				if other.writer ~= nil and tainted(other.writer, true) then
					result = true
					break
				end
			end
		end
		memo[rec] = result
		return result
	end
	const parts = {}
	for _, rec in self.All do
		if rec.dynamic or rec.Kind == "root" then
			continue
		end
		local text = `{rec.Name}:{if rec.alive then "live" else "dead"}`
		if rec.alive and not tainted(rec) then
			if rec.Kind == "signal" then
				text ..= `={norm(rec.Value)}`
			elseif isComputed(rec) then
				table.insert(self.stack, rec)
				const ok, value = pcall(rec.Node.Peek, rec.Node)
				table.remove(self.stack)
				self:flushSafe()
				text ..= if ok then `={norm(value)}` else "=error"
			elseif rec.Kind == "effect" and rec.cur then
				if rec.cur.ok then
					const seen = {}
					for _, read in rec.cur.reads do
						if read.Tracked then
							table.insert(seen, `{if read.rec.dynamic then "child" else read.rec.Name}={read.v}`)
						end
					end
					text ..= ` saw[{table.concat(seen, ",")}]`
				else
					text ..= " failed"
				end
			end
		end
		table.insert(parts, text)
	end
	return table.concat(parts, "; ")
end

function Model:teardown()
	for index = #self.All, 1, -1 do
		const rec = self.All[index]
		if not rec.dynamic and rec.Kind ~= "root" and rec.alive and rec.Node then
			rec.Node:Destroy()
			self:kill(rec, `final destroy of {rec.Name}`)
		end
	end
	self.flushing = true
	self.Interfacer.Flush()
	self.flushing = false
	self:flushSafe()
	for _, token in self.Tokens do
		if token.fired ~= 1 then
			self:fail(`{token.Name} ran {token.fired} times by the end, expected once`)
		end
	end
end

function GraphModel.Run(Interfacer: any, program: any, options: Options?): string
	const opts = options or {}
	const model = Model.new(Interfacer, opts)
	const ok, result = pcall(function()
		model:idle("start")
		for index, op in program.ops do
			for _, rec in model.All do
				rec.burst = 0
			end
			model:exec(op, 0)
			const where = `op {index} ({op.op})`
			model:idle(where)
			if op.op == "flush" then
				model:quiescent(where)
			end
		end
		for _, rec in model.All do
			rec.burst = 0
		end
		model:exec({ op = "flush" }, 0)
		model:quiescent("the final flush")
		const snapshot = model:Snapshot()
		model:teardown()
		model:idle("teardown")
		return snapshot
	end)
	model.closed = true
	if not ok then
		for index = #model.All, 1, -1 do
			const rec = model.All[index]
			if rec.Node then
				pcall(rec.Node.Destroy, rec.Node)
			end
		end
		pcall(Interfacer.Flush)
		error(result, 0)
	end
	return result
end

return table.freeze(GraphModel)
