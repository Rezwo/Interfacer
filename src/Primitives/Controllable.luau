--!strict
--!optimize 2
--[[
Controlled, uncontrolled, and two-way state for inputs, overlays, formatted draft fields, and single/multi-value
selections. A component reads `value` and calls `set`; the caller picks the mode through its props.

```luau
local checked = Controllable.field(props, "checked", false) -- checked, defaultChecked, onCheckedChange
```
]]

const Interfacer = require("../Core")

--[[
Prop descriptor accepted by `Controllable.value`.
]]
export type Props<T> = {
	-- A value, node, or getter (controlled), or `Interfacer.Model(signal)` (two-way).
	read Value: unknown,
	read DefaultValue: T?,
	read OnValueChange: ((value: T) -> ())?,
}

--[[
Reactive controllable state handle returned by `Controllable.value` and `Controllable.field`.
]]
export type Controllable<T> = {
	--[[
	Read-only node reflecting the current resolved value.
	]]
	read Value: Interfacer.Node<T>,
	--[[
	`true` when the caller owns the state (controlled or two-way `Interfacer.Model`).
	]]
	read Controlled: boolean,
	--[[
	Writes `value` (or invokes `onValueChange` when controlled) if it differs from the current value.
	]]
	read Set: (value: T) -> (),
	--[[
	Derives the next value from `fn(current)` untracked and passes it to `set`.
	]]
	read Update: (fn: (current: T) -> T) -> (),
}

const function SameValue<T>(ALocal: T, B: T): boolean
	return ALocal == B or (ALocal ~= ALocal and B ~= B)
end

const function ControllableLocal<T>(Properties: Props<T>, Fallback: T): Controllable<T>
	const Source = Properties.Value
	const OnValueChange = Properties.OnValueChange
	local Value: Interfacer.Node<T>
	const ControlledLocal = Source ~= nil
	local Set: (T) -> ()

	const Model = Interfacer.ModelNode(Source)
	if Model then
		const NodeLocal: Interfacer.State<T> = Model :: any
		Value = NodeLocal
		Set = function(Next: T)
			if not SameValue(NodeLocal:Peek(), Next) then
				NodeLocal:Set(Next)
				if OnValueChange then
					OnValueChange(Next)
				end
			end
		end
	elseif ControlledLocal then
		Value = Interfacer.Computed(function(): T
			return Interfacer.Read(Source) :: T
		end)
		-- The caller decides what shows, so an equal value asks for nothing.
		const Shown = Value
		Set = function(Next: T)
			if OnValueChange and not SameValue(Shown:Peek(), Next) then
				OnValueChange(Next)
			end
		end
	else
		const Initial: T = if Properties.DefaultValue ~= nil then Properties.DefaultValue :: T else Fallback
		const Internal = Interfacer.Signal(Initial)
		Value = Internal
		Set = function(Next: T)
			if not SameValue(Internal:Peek(), Next) then
				Internal:Set(Next)
				if OnValueChange then
					OnValueChange(Next)
				end
			end
		end
	end

	return table.freeze({
		Value = Value,
		Controlled = ControlledLocal,
		Set = Set,
		Update = function(Callback: (T) -> T)
			Set(Callback(Value:Peek()))
		end,
	})
end

--[[
Prop descriptor accepted by `Controllable.open`.
]]
export type OpenProps = {
	read Open: unknown,
	read DefaultOpen: boolean?,
	read OnOpenChange: ((open: boolean) -> ())?,
}

--[[
Boolean open-state handle returned by `Controllable.open`.
]]
export type Open = {
	--[[
	Read-only boolean node reflecting whether the overlay is open.
	]]
	read Open: Interfacer.Node<boolean>,
	--[[
	`true` when the caller owns the open state (controlled or two-way `Interfacer.Model`).
	]]
	read Controlled: boolean,
	--[[
	Sets the open state (or invokes `onOpenChange` when controlled).
	]]
	read SetOpen: (open: boolean) -> (),
	--[[
	Requests closing (`setOpen(false)`).
	]]
	read Close: () -> (),
	--[[
	Toggles the current open state (`setOpen(not open:peek())`).
	]]
	read Toggle: () -> (),
}

--[[
Configuration options accepted by `Controllable.draft`.
]]
export type DraftOptions = {
	-- Formatted text representation read reactively so the field follows external value changes.
	Format: () -> string,
	-- Called on each edit with the typed text to update the underlying value eagerly when valid.
	Input: ((text: string) -> ())?,
	-- Called on blur or Enter; return `true` to keep the typed text on screen until the value changes.
	Commit: ((text: string, typed: boolean) -> boolean?)?,
	-- Returns `true` while typed text still matches the underlying value (e.g. `"90m"` for `5400` seconds).
	Holds: ((text: string) -> boolean)?,
}

--[[
Draft text handle returned by `Controllable.draft`.
]]
export type Draft = {
	--[[
	Reactive node holding the text currently displayed by the field.
	]]
	read Text: Interfacer.Node<string>,
	--[[
	Reactive boolean node that is `true` while user-typed `text` differs from the formatted value.
	]]
	read Editing: Interfacer.Node<boolean>,
	--[[
	Updates `text` to the typed string and forwards it to `options.input`.
	]]
	read Set: (text: string) -> (),
	--[[
	Marks the field as focused so external value updates do not overwrite typed text.
	]]
	read Focus: () -> (),
	--[[
	Clears focus, passes `(text, typed)` to `options.commit`, and resets `text` unless `commit` returns `true`.
	]]
	read Commit: () -> (),
	--[[
	Resets `text` back to the current formatted value and clears the dirty flag.
	]]
	read Reset: () -> (),
	--[[
	Stops tracking `options.format` and disposes the draft's reactive nodes.
	]]
	read Destroy: (self: unknown) -> (),
}

--[[
Single selected value, list of selected values, or `nil` when nothing is selected.
]]
export type ListValue = string | { string } | nil

--[[
Configuration for `Controllable.list` helpers controlling single vs. multi-selection, required constraints, and sort
order.
]]
export type ListOptions = {
	-- Hold a list of values rather than a single string.
	read Multiple: boolean?,
	-- Prevent removing or toggling off the last selected value.
	read Required: boolean?,
	-- Canonical value order for multi-select lists; unlisted entries sort last in their original relative order.
	read Order: { string }?,
}

const EMPTY_LIST_OPTIONS: ListOptions = table.freeze({}) :: ListOptions

const function OrderList(List: { string }, CanonicalLocal: { string }): { string }
	const Count = #List
	if Count <= 1 or #CanonicalLocal == 0 then
		return table.clone(List)
	end
	const Rank: { [string]: number } = {}
	for Index, Value in CanonicalLocal do
		if Rank[Value] == nil then
			Rank[Value] = Index
		end
	end
	const Indices = table.create(Count) :: { number }
	for I = 1, Count do
		Indices[I] = I
	end
	table.sort(Indices, function(I: number, Cursor: number): boolean
		const Ra = Rank[List[I]] or math.huge
		const Rb = Rank[List[Cursor]] or math.huge
		if Ra ~= Rb then
			return Ra < Rb
		end
		return I < Cursor
	end)
	const Result = table.create(Count) :: { string }
	for I = 1, Count do
		Result[I] = List[Indices[I]]
	end
	return Result
end

const ListHelpers = {}

--[[
Normalizes `value` to a fresh string array: clones tables, wraps a single string in a 1-element array, or returns `{}`
for `nil`.
]]
function ListHelpers.Of(Value: ListValue): { string }
	if type(Value) == "table" then
		return table.clone(Value)
	elseif type(Value) == "string" then
		return { Value }
	end
	return {}
end

--[[
Returns `true` if `value` equals `entry` or contains `entry` when `value` is a list.
]]
function ListHelpers.Has(Value: ListValue, Entry: string): boolean
	if type(Value) == "table" then
		return table.find(Value, Entry) ~= nil
	end
	return Value == Entry
end

--[[
Returns a new string array ordered according to `canonical`, placing unlisted items last while preserving their original
relative order.
]]
function ListHelpers.Order(List: { string }, CanonicalLocal: { string }): { string }
	return OrderList(List, CanonicalLocal)
end

--[[
Removes all occurrences of `entry` from `current` according to `options`, returning `current` unchanged if `entry` is
absent or `options.required` blocks removing the last value.
]]
function ListHelpers.Remove(Current: ListValue, Entry: string, Options: ListOptions?): ListValue
	const Opts: ListOptions = Options or EMPTY_LIST_OPTIONS
	if not Opts.Multiple then
		if type(Current) == "table" then
			const Remaining: { string } = {}
			local Found = false
			for _, Item in Current do
				if Item == Entry then
					Found = true
				else
					table.insert(Remaining, Item)
				end
			end
			if not Found then
				return Current
			end
			if #Remaining == 0 then
				return if Opts.Required then Current else nil
			end
			return if #Remaining == 1 then Remaining[1] else Remaining
		end
		if Current == Entry then
			return if Opts.Required then Current else nil
		end
		return Current
	end
	const List = ListHelpers.Of(Current)
	const Remaining: { string } = {}
	local Removed = false
	for _, Item in List do
		if Item == Entry then
			Removed = true
		else
			table.insert(Remaining, Item)
		end
	end
	if not Removed then
		return Current
	end
	if Opts.Required and #Remaining == 0 then
		return Current
	end
	return Remaining
end

--[[
Returns `current` with `entry` toggled according to `options`.
Single mode toggles between `entry` and `nil`; multi mode inserts `entry` (stably ordered by `options.order` when
provided) or removes all occurrences of `entry`. Returns `current` unchanged when `options.required` blocks removing the
last value, so `next ~= current` indicates a change.
]]
function ListHelpers.Toggle(Current: ListValue, Entry: string, Options: ListOptions?): ListValue
	const Opts: ListOptions = Options or EMPTY_LIST_OPTIONS
	if not Opts.Multiple then
		if type(Current) == "table" then
			local OnlyEntry = #Current > 0
			for _, Item in Current do
				if Item ~= Entry then
					OnlyEntry = false
					break
				end
			end
			if Opts.Required then
				return Entry
			elseif OnlyEntry then
				return nil
			end
			return Entry
		end
		if Current == Entry then
			return if Opts.Required then Current else nil
		end
		return Entry
	end
	const List = ListHelpers.Of(Current)
	const Remaining: { string } = {}
	local Found = false
	for _, Item in List do
		if Item == Entry then
			Found = true
		else
			table.insert(Remaining, Item)
		end
	end
	if Found then
		if Opts.Required and #Remaining == 0 then
			return Current
		end
		return Remaining
	end
	table.insert(List, Entry)
	const CanonicalLocal = Opts.Order
	if CanonicalLocal and #List > 1 then
		return OrderList(List, CanonicalLocal)
	end
	return List
end

const Controllable = {}

--[[
Creates a `Controllable<T>` from `props.value`, `props.defaultValue`, and `props.onValueChange`, falling back to
`fallback` when `defaultValue` is `nil`.
]]
Controllable.Value = ControllableLocal

--[[
Creates a `Controllable<T>` from a named prop `key` and its partners: `field(props, "checked", false)` reads
`checked`, `defaultChecked`, and `onCheckedChange`.
]]
function Controllable.Field<P, T>(Properties: P, Key: string, Fallback: T): Controllable<T>
	const Suffix = string.upper(string.sub(Key, 1, 1)) .. string.sub(Key, 2)
	const Named = Properties :: any
	return ControllableLocal({
		Value = Named[Key],
		DefaultValue = Named[`default{Suffix}`],
		OnValueChange = Named[`on{Suffix}Change`],
	}, Fallback)
end

--[[
Creates an `Open` handle from `options.open`, `options.defaultOpen`, and `options.onOpenChange`, defaulting to `false`.
]]
function Controllable.Open(Options: OpenProps): Open
	const Source = Options.Open
	const OnOpenChange = Options.OnOpenChange
	const ControlledLocal = Source ~= nil
	local OpenLocal: Interfacer.Node<boolean>
	local SetOpen: (boolean) -> ()

	const Model = Interfacer.ModelNode(Source)
	if Model then
		const NodeLocal: Interfacer.State<boolean> = Model :: any
		const Shown = Interfacer.Computed(function(): boolean
			return NodeLocal:Get() == true
		end)
		OpenLocal = Shown
		SetOpen = function(Value: boolean)
			const NextBool = Value == true
			if Shown:Peek() ~= NextBool then
				NodeLocal:Set(NextBool)
				if OnOpenChange then
					OnOpenChange(NextBool)
				end
			end
		end
	elseif ControlledLocal then
		const Shown = Interfacer.Computed(function(): boolean
			return Interfacer.Read(Source) == true
		end)
		OpenLocal = Shown
		SetOpen = function(Value: boolean)
			const NextBool = Value == true
			if OnOpenChange and Shown:Peek() ~= NextBool then
				OnOpenChange(NextBool)
			end
		end
	else
		const Internal = Interfacer.Signal(Options.DefaultOpen == true)
		OpenLocal = Internal
		SetOpen = function(Value: boolean)
			const NextBool = Value == true
			if Internal:Peek() ~= NextBool then
				Internal:Set(NextBool)
				if OnOpenChange then
					OnOpenChange(NextBool)
				end
			end
		end
	end

	return table.freeze({
		Open = OpenLocal,
		Controlled = ControlledLocal,
		SetOpen = SetOpen,
		Close = function()
			SetOpen(false)
		end,
		Toggle = function()
			SetOpen(not OpenLocal:Peek())
		end,
	})
end

--[[
Creates a `Draft` text controller bound to `options.format`, cleaning up automatically under an active scope.
Displays the formatted value until typed into, preserves user-typed edits while focused, and commits on blur or Enter
without mistaking external value updates on an untouched focused field for user edits.
]]
function Controllable.Draft(Options: DraftOptions): Draft
	const FormattedLocal = Interfacer.Computed(function(): string
		return Options.Format()
	end)
	const Text = Interfacer.Signal(FormattedLocal:Peek())
	const Dirty = Interfacer.Signal(false)
	local Focused = false
	local Destroyed = false

	-- The value moved: show it, unless the field is focused with user edits or the text still represents it.
	const Watch = Interfacer.Effect(function()
		const Value = FormattedLocal:Get()
		if Focused and Dirty:Peek() then
			return
		end
		const Current = Text:Peek()
		if Current == Value then
			if not Focused and Dirty:Peek() then
				Dirty:Set(false)
			end
			return
		end
		const Holds = Options.Holds
		if Holds == nil or not Holds(Current) then
			Dirty:Set(false)
			Text:Set(Value)
		end
	end)

	const Editing = Interfacer.Computed(function(): boolean
		return Dirty:Get() and Text:Get() ~= FormattedLocal:Get()
	end)

	const function Reset()
		if Destroyed then
			return
		end
		Dirty:Set(false)
		Text:Set(FormattedLocal:Peek())
	end

	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		Watch:Destroy()
		Editing:Destroy()
		FormattedLocal:Destroy()
		Dirty:Destroy()
		Text:Destroy()
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end

	return table.freeze({
		Text = Text :: Interfacer.Node<string>,
		Editing = Editing,
		Set = function(Next: string)
			if Destroyed then
				return
			end
			if Next ~= Text:Peek() or Next ~= FormattedLocal:Peek() then
				Dirty:Set(true)
			end
			Text:Set(Next)
			if Options.Input then
				Options.Input(Next)
			end
		end,
		Focus = function()
			if Destroyed then
				return
			end
			Focused = true
		end,
		Commit = function()
			if Destroyed then
				return
			end
			Focused = false
			const CanonicalLocal = FormattedLocal:Peek()
			if not Dirty:Peek() then
				if Text:Peek() ~= CanonicalLocal then
					Text:Set(CanonicalLocal)
				end
				const Keep = if Options.Commit then Options.Commit(CanonicalLocal, false) else nil
				if Keep ~= true then
					Reset()
				end
				return
			end
			const Current = Text:Peek()
			const Keep = if Options.Commit then Options.Commit(Current, Current ~= CanonicalLocal) else nil
			if Keep ~= true then
				Reset()
			end
		end,
		Reset = Reset,
		Destroy = DestroyLocal,
	})
end

--[[
Selection state helpers (`of`, `has`, `toggle`, `remove`, `order`) for controls that hold one string or a list of
strings.
]]
Controllable.List = table.freeze(ListHelpers)

return table.freeze(Controllable)
