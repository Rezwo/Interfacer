--!strict
--!optimize 2
--[[
Keyboard and gamepad shortcuts scoped to the screens and components that register them. A binding fires only while its
`when` condition holds and never while the player is typing unless opted in; when active bindings share a combo, the
highest `priority` (then the newest binding) wins.

```luau
Hotkeys.Bind("Ctrl+K", openPalette, { Description = "Search commands", Group = "General" })
```
]]

const Interfacer = require("../Core")
const Input = require("./Input")
const LayerHost = require("./LayerHost")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")

const Enum = Interfacer.Compat.Enum
const UNKNOWN_KEY: any = if Enum ~= nil and Enum.KeyCode ~= nil then (Enum.KeyCode :: any).Unknown else nil

--[[
Parsed key combination returned by `Hotkeys.Parse` and stored on `Binding.Combos`.
]]
export type Combo = {
	--[[
	Trigger key name (`Enum.KeyCode` name).
	]]
	Key: string,
	--[[
	Non-modifier keys that must already be held when `key` is pressed.
	]]
	Held: { string },
	--[[
	Requires Ctrl (`LeftControl` / `RightControl`).
	]]
	Ctrl: boolean,
	--[[
	Requires Shift (`LeftShift` / `RightShift`).
	]]
	Shift: boolean,
	--[[
	Requires Alt (`LeftAlt` / `RightAlt`).
	]]
	Alt: boolean,
	--[[
	Requires Meta / Command / Super.
	]]
	Meta: boolean,
	--[[
	Matches either Ctrl or Meta.
	]]
	Mod: boolean,
}

--[[
Configuration passed to `Hotkeys.Bind`.
]]
export type Options = {
	--[[
	Reactive condition that must evaluate to `true` for the binding to fire.
	]]
	When: Interfacer.Reactive<boolean>?,
	--[[
	Resolution priority over competing active bindings for the same combo (default `0`; newest wins ties).
	]]
	Priority: number?,
	--[[
	Allows the binding to fire even when `gameProcessedEvent` is `true`.
	]]
	Processed: boolean?,
	--[[
	Allows the binding to fire while a text box or chat input is focused.
	]]
	Typing: boolean?,
	--[[
	Human-readable description included by `Hotkeys.List()` for shortcuts sheets.
	]]
	Description: string?,
	--[[
	Optional section group label used when sorting `Hotkeys.List()` entries.
	]]
	Group: string?,
	--[[
	Optional `GuiObject` scoping input to its `PluginGui` host when global `UserInputService` is unavailable.
	]]
	Target: GuiObject?,
}

--[[
Registered shortcut handle returned by `Hotkeys.Bind`.
]]
export type Binding = {
	--[[
	Parsed combos registered for this binding.
	]]
	read Combos: { Combo },
	--[[
	Unregisters the binding and tears down any associated watchers.
	]]
	read Destroy: (self: unknown) -> (),
}

--[[
Described shortcut entry returned by `Hotkeys.List()`.
]]
export type Entry = {
	--[[
	Display label formatted by `Hotkeys.Label` (for example, `"Ctrl+Shift+O"` or `"Y"`).
	]]
	Label: string,
	--[[
	Canonical combo string formatted by `Hotkeys.Format` (for example, `"Ctrl+Shift+O"` or `"ButtonY"`).
	]]
	Combo: string,
	--[[
	Shortcut description provided in `Options.Description`.
	]]
	Description: string,
	--[[
	Optional group label provided in `Options.Group`.
	]]
	Group: string?,
	--[[
	Whether the binding's `when` condition currently holds.
	]]
	Active: boolean,
}

--[[
Roblox `InputBinding` instance or compatible table accepted by `Hotkeys.FromBinding`, `Hotkeys.FormatBinding`, and
`Hotkeys.ApplyBinding`.
]]
export type InputBindingLike = InputBinding | {
	KeyCode: any,
	PrimaryModifier: any?,
	SecondaryModifier: any?,
}

--- @ignore
type Record = {
	Combos: { Combo },
	Callback: (input: any?) -> (),
	Options: Options,
	Order: number,
	Index: number,
	KeyIndices: { [string]: number },
	Destroy: (_self: any?) -> (),
}

const MODIFIERS: { [string]: string } = {
	ctrl = "Ctrl",
	control = "Ctrl",
	shift = "Shift",
	alt = "Alt",
	option = "Alt",
	meta = "Meta",
	cmd = "Meta",
	command = "Meta",
	win = "Meta",
	mod = "Mod",
}

const ALIASES: { [string]: string } = {
	esc = "Escape",
	escape = "Escape",
	enter = "Return",
	["return"] = "Return",
	del = "Delete",
	delete = "Delete",
	backspace = "Backspace",
	space = "Space",
	tab = "Tab",
	up = "Up",
	down = "Down",
	left = "Left",
	right = "Right",
	home = "Home",
	["end"] = "End",
	pageup = "PageUp",
	pagedown = "PageDown",
	insert = "Insert",
	["0"] = "Zero",
	["1"] = "One",
	["2"] = "Two",
	["3"] = "Three",
	["4"] = "Four",
	["5"] = "Five",
	["6"] = "Six",
	["7"] = "Seven",
	["8"] = "Eight",
	["9"] = "Nine",
	["'"] = "Quote",
	["/"] = "Slash",
	["\\"] = "BackSlash",
	["`"] = "Backquote",
	[","] = "Comma",
	["."] = "Period",
	[";"] = "Semicolon",
	["-"] = "Minus",
	["="] = "Equals",
	["["] = "LeftBracket",
	["]"] = "RightBracket",
	plus = "Plus",
}

const LABELS: { [string]: string } = {
	Return = "Enter",
	Escape = "Esc",
	Delete = "Del",
	PageUp = "PgUp",
	PageDown = "PgDn",
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
	Quote = "'",
	Slash = "/",
	BackSlash = "\\",
	Backquote = "`",
	Comma = ",",
	Period = ".",
	Semicolon = ";",
	Minus = "-",
	Equals = "=",
	LeftBracket = "[",
	RightBracket = "]",
	Plus = "+",
	ButtonA = "A",
	ButtonB = "B",
	ButtonX = "X",
	ButtonY = "Y",
	ButtonL1 = "LB",
	ButtonR1 = "RB",
	ButtonL2 = "LT",
	ButtonR2 = "RT",
	ButtonL3 = "LS",
	ButtonR3 = "RS",
	ButtonStart = "Menu",
	ButtonSelect = "View",
	DPadUp = "D-pad Up",
	DPadDown = "D-pad Down",
	DPadLeft = "D-pad Left",
	DPadRight = "D-pad Right",
	LeftShift = "Left Shift",
	RightShift = "Right Shift",
	LeftControl = "Left Ctrl",
	RightControl = "Right Ctrl",
	LeftAlt = "Left Alt",
	RightAlt = "Right Alt",
}

-- The modifier a modifier key sets itself, which a combo for that key ignores.
const SELF_MODIFIERS: { [string]: string } = {
	LeftControl = "Ctrl",
	RightControl = "Ctrl",
	LeftShift = "Shift",
	RightShift = "Shift",
	LeftAlt = "Alt",
	RightAlt = "Alt",
	LeftMeta = "Meta",
	RightMeta = "Meta",
	LeftSuper = "Meta",
	RightSuper = "Meta",
}

const IS_ROBLOX = game ~= nil

const Hotkeys = {}

local KeyNames: { [string]: string }? = nil
const HEADLESS_KEYS: { [string]: string } = {
	f1 = "F1",
	f2 = "F2",
	f3 = "F3",
	f4 = "F4",
	f5 = "F5",
	f6 = "F6",
	f7 = "F7",
	f8 = "F8",
	f9 = "F9",
	f10 = "F10",
	f11 = "F11",
	f12 = "F12",
	dpaddown = "DPadDown",
	dpadleft = "DPadLeft",
	dpadright = "DPadRight",
	dpadup = "DPadUp",
}
for NameLocal in LABELS do
	HEADLESS_KEYS[string.lower(NameLocal)] = NameLocal
end
for NameLocal in SELF_MODIFIERS do
	HEADLESS_KEYS[string.lower(NameLocal)] = NameLocal
end

const function KeyNameOf(Part: string): string
	const Lower = string.lower(Part)
	const Alias = ALIASES[Lower]
	if Alias then
		return Alias
	elseif #Part == 1 and string.match(Part, "%a") then
		return string.upper(Part)
	elseif not IS_ROBLOX then
		return HEADLESS_KEYS[Lower] or (string.upper(string.sub(Part, 1, 1)) .. string.sub(Part, 2))
	end
	const Names: { [string]: string } = KeyNames or {}
	if KeyNames == nil then
		for _, Item in Enum.KeyCode:GetEnumItems() do
			Names[string.lower(Item.Name)] = Item.Name
		end
		KeyNames = Names
	end
	return Names[Lower] or error(`unknown key "{Part}"`, 3)
end

--[[
Parses a combo string such as `"Ctrl+Shift+K"` or `"ButtonL1+ButtonA"` into a `Combo` record; errors on an empty or
unknown key.
]]
function Hotkeys.Parse(ComboLocal: string): Combo
	const Parts = string.split(ComboLocal, "+")
	if #Parts > 1 and Parts[#Parts] == "" and Parts[#Parts - 1] == "" then
		table.remove(Parts)
		Parts[#Parts] = "Plus"
	end
	const Result: Combo = { Key = "", Held = {}, Ctrl = false, Shift = false, Alt = false, Meta = false, Mod = false }
	for Index, Raw in Parts do
		const Part = string.match(Raw, "^%s*(.-)%s*$") or Raw
		if Part == "" then
			error(`empty key in combo "{ComboLocal}"`, 2)
		end
		const Modifier = MODIFIERS[string.lower(Part)]
		if Index < #Parts and Modifier ~= nil then
			const Flags: any = Result
			Flags[Modifier] = true
		elseif Index < #Parts then
			table.insert(Result.Held, KeyNameOf(Part))
		else
			Result.Key = KeyNameOf(Part)
		end
	end
	return Result
end

--[[
Formats a combo string or `Combo` into a human-readable shortcut label (for example, `"Ctrl+Shift+K"` or `"LB+A"`).
]]
function Hotkeys.Label(ComboLocal: string | Combo): string
	const ParsedLocal = if type(ComboLocal) == "string" then Hotkeys.Parse(ComboLocal) else ComboLocal
	const Parts: { string } = {}
	if ParsedLocal.Ctrl or ParsedLocal.Mod then
		table.insert(Parts, "Ctrl")
	end
	if ParsedLocal.Alt then
		table.insert(Parts, "Alt")
	end
	if ParsedLocal.Shift then
		table.insert(Parts, "Shift")
	end
	if ParsedLocal.Meta then
		table.insert(Parts, "Meta")
	end
	for _, Held in ParsedLocal.Held do
		table.insert(Parts, LABELS[Held] or Held)
	end
	table.insert(Parts, LABELS[ParsedLocal.Key] or ParsedLocal.Key)
	return table.concat(Parts, "+")
end

--[[
Formats a `Combo` into its canonical string form (`"Mod+Shift+K"`, `"ButtonL1+ButtonA"`) suitable for `Hotkeys.Parse`
and deduplication keys.
]]
function Hotkeys.Format(ComboLocal: Combo): string
	const Parts: { string } = {}
	if ComboLocal.Ctrl then
		table.insert(Parts, "Ctrl")
	end
	if ComboLocal.Mod then
		table.insert(Parts, "Mod")
	end
	if ComboLocal.Alt then
		table.insert(Parts, "Alt")
	end
	if ComboLocal.Shift then
		table.insert(Parts, "Shift")
	end
	if ComboLocal.Meta then
		table.insert(Parts, "Meta")
	end
	for _, Held in ComboLocal.Held do
		table.insert(Parts, Held)
	end
	table.insert(Parts, ComboLocal.Key)
	return table.concat(Parts, "+")
end

const function KeyCodesEnum(): any
	return if Enum ~= nil then Enum.KeyCode else nil
end

const function LookupKeyCode(KeyCodes: any, NameLocal: string): EnumItem?
	if KeyCodes == nil then
		return nil
	end
	const Succeeded, Item = pcall(function(): any
		return KeyCodes[NameLocal]
	end)
	if not Succeeded or Interfacer.Compat.TypeOf(Item) ~= "EnumItem" then
		return nil
	end
	return Item
end

const function ReadBindingKey(BindingLocal: any, Field: string): EnumItem?
	const Succeeded, Value = pcall(function(): any
		return BindingLocal[Field]
	end)
	if not Succeeded or Interfacer.Compat.TypeOf(Value) ~= "EnumItem" then
		return nil
	end
	const EnumTypeLocal = (Value :: any).EnumType
	if EnumTypeLocal ~= nil and tostring(EnumTypeLocal) ~= "KeyCode" then
		return nil
	end
	const NameLocal = Value.Name
	if NameLocal == "Unknown" or NameLocal == "None" or NameLocal == "" then
		return nil
	end
	return Value
end

--[[
Reads a Roblox `InputBinding` (or compatible table) into a `Combo` record, returning `nil` when unbound or invalid.
]]
function Hotkeys.FromBinding(BindingLocal: InputBindingLike?): Combo?
	if BindingLocal == nil then
		return nil
	end
	const KeyCodeLocal = ReadBindingKey(BindingLocal, "KeyCode")
	if KeyCodeLocal == nil then
		return nil
	end
	local CtrlLocal, AltLocal, ShiftLocal, MetaLocal = false, false, false, false
	const Held: { string } = {}
	for _, Field in { "PrimaryModifier", "SecondaryModifier" } do
		const Modifier = ReadBindingKey(BindingLocal, Field)
		if Modifier ~= nil then
			const NameLocal = Modifier.Name
			const Flag = SELF_MODIFIERS[NameLocal]
			if Flag == "Ctrl" then
				CtrlLocal = true
			elseif Flag == "Alt" then
				AltLocal = true
			elseif Flag == "Shift" then
				ShiftLocal = true
			elseif Flag == "Meta" then
				MetaLocal = true
			else
				table.insert(Held, NameLocal)
			end
		end
	end
	return {
		Key = KeyCodeLocal.Name,
		Held = Held,
		Ctrl = CtrlLocal,
		Shift = ShiftLocal,
		Alt = AltLocal,
		Meta = MetaLocal,
		Mod = false,
	}
end

--[[
Formats a Roblox `InputBinding` (or compatible table) into a canonical `Hotkeys` combo string (for example,
`"Ctrl+Shift+K"` or `"ButtonL1+ButtonA"`), or `nil` when unbound.
]]
function Hotkeys.FormatBinding(BindingLocal: InputBindingLike?): string?
	const ComboLocal = Hotkeys.FromBinding(BindingLocal)
	if ComboLocal == nil then
		return nil
	end
	const Formatted = Hotkeys.Format(ComboLocal)
	return if Formatted ~= "" then Formatted else nil
end

--[[
Writes a `Hotkeys` combo string or `Combo` onto a Roblox `InputBinding` (`KeyCode`, `PrimaryModifier`,
`SecondaryModifier`), or clears all three to `Enum.KeyCode.Unknown` when `combo` is `nil` or empty. Returns `false`
without mutating `binding` if `combo` is malformed, uses an invalid key, or requires more than two modifiers.
]]
function Hotkeys.ApplyBinding(BindingLocal: InputBindingLike?, ComboLocal: (string | Combo)?): boolean
	if BindingLocal == nil then
		return false
	end
	const KeyCodes = KeyCodesEnum()
	const UnknownKey = LookupKeyCode(KeyCodes, "Unknown") or LookupKeyCode(KeyCodes, "None")
	local ParsedLocal: Combo
	if ComboLocal == nil then
		const Succeeded = pcall(function()
			const Target: any = BindingLocal
			Target.KeyCode = UnknownKey
			Target.PrimaryModifier = UnknownKey
			Target.SecondaryModifier = UnknownKey
		end)
		return Succeeded
	elseif type(ComboLocal) == "string" then
		const Trimmed = string.match(ComboLocal, "^%s*(.-)%s*$") or ""
		if Trimmed == "" then
			const Succeeded = pcall(function()
				const Target: any = BindingLocal
				Target.KeyCode = UnknownKey
				Target.PrimaryModifier = UnknownKey
				Target.SecondaryModifier = UnknownKey
			end)
			return Succeeded
		end
		const OkParse, Result = pcall(Hotkeys.Parse, Trimmed)
		if not OkParse then
			return false
		end
		ParsedLocal = Result
	elseif type(ComboLocal) == "table" then
		if type(ComboLocal.Key) ~= "string" or ComboLocal.Key == "" then
			return false
		end
		ParsedLocal = ComboLocal
	else
		return false
	end
	const KeyCodeLocal = LookupKeyCode(KeyCodes, ParsedLocal.Key)
	if
		KeyCodeLocal == nil
		or KeyCodeLocal == UnknownKey
		or KeyCodeLocal.Name == "Unknown"
		or KeyCodeLocal.Name == "None"
	then
		return false
	end
	const ModifierNames: { string } = {}
	if ParsedLocal.Ctrl or ParsedLocal.Mod then
		table.insert(ModifierNames, "LeftControl")
	end
	if ParsedLocal.Alt then
		table.insert(ModifierNames, "LeftAlt")
	end
	if ParsedLocal.Shift then
		table.insert(ModifierNames, "LeftShift")
	end
	if ParsedLocal.Meta then
		table.insert(ModifierNames, "LeftMeta")
	end
	if type(ParsedLocal.Held) == "table" then
		for _, NameLocal in ParsedLocal.Held do
			table.insert(ModifierNames, NameLocal)
		end
	end
	if #ModifierNames > 2 then
		return false
	end
	const Modifiers: { EnumItem } = {}
	for _, NameLocal in ModifierNames do
		const ModKey = LookupKeyCode(KeyCodes, NameLocal)
		if ModKey == nil or ModKey == UnknownKey or ModKey.Name == "Unknown" or ModKey.Name == "None" then
			return false
		end
		table.insert(Modifiers, ModKey)
	end
	const OkWrite = pcall(function()
		const Target: any = BindingLocal
		Target.KeyCode = KeyCodeLocal
		Target.PrimaryModifier = Modifiers[1] or UnknownKey
		Target.SecondaryModifier = Modifiers[2] or UnknownKey
	end)
	return OkWrite
end

--[[
Returns Roblox's controller button icon asset URI for `keyName`, or `nil` if unavailable or off-Roblox.
]]
function Hotkeys.Image(KeyName: string): string?
	if not IS_ROBLOX then
		return nil
	end
	const Succeeded, Image = pcall(function(): string
		return game:GetService("UserInputService"):GetImageForKeyCode((Enum.KeyCode :: any)[KeyName])
	end)
	return if Succeeded and Image ~= "" then Image else nil
end

const Records: { Record } = {}
const RecordsByKey: { [string]: { Record } } = {}
local Suspended = 0
local Order = 0
local InputStop: (() -> ())? = nil
local RootWatch: Interfacer.Node<nil>? = nil
local GlobalRootStop: (() -> ())? = nil
const TestDown: { [string]: boolean } = {}

const function IsGamepadInput(InputLocal: any): boolean
	if InputLocal == nil then
		return false
	end
	const Kind = InputLocal.UserInputType
	return Kind ~= nil and type(Kind.Name) == "string" and string.sub(Kind.Name, 1, 7) == "Gamepad"
end

const KEYBOARD_INPUT = if Enum ~= nil and Enum.UserInputType ~= nil then Enum.UserInputType.Keyboard else nil
const MOD_CTRL = if Enum ~= nil and Enum.ModifierKey ~= nil then Enum.ModifierKey.Ctrl else nil
const MOD_SHIFT = if Enum ~= nil and Enum.ModifierKey ~= nil then Enum.ModifierKey.Shift else nil
const MOD_ALT = if Enum ~= nil and Enum.ModifierKey ~= nil then Enum.ModifierKey.Alt else nil
const MOD_META = if Enum ~= nil and Enum.ModifierKey ~= nil then Enum.ModifierKey.Meta else nil

const function KeyNameOfInput(InputLocal: any): (string?, boolean)
	if InputLocal == nil or InputLocal.UserInputType == nil then
		return nil, false
	end
	local GamepadLocal = false
	if InputLocal.UserInputType ~= KEYBOARD_INPUT then
		if not IsGamepadInput(InputLocal) then
			return nil, false
		end
		GamepadLocal = true
	end
	const KeyCodeLocal = InputLocal.KeyCode
	if KeyCodeLocal == nil or KeyCodeLocal == UNKNOWN_KEY then
		return nil, false
	end
	const NameLocal = KeyCodeLocal.Name
	return if NameLocal ~= nil then NameLocal else nil, GamepadLocal
end

const function ModifiersOfInput(InputLocal: any): (boolean, boolean, boolean, boolean)
	const IsModDown: any = if InputLocal ~= nil then InputLocal.IsModifierKeyDown else nil
	if type(IsModDown) == "function" then
		const Check = IsModDown :: (any, any) -> boolean
		return Check(InputLocal, MOD_CTRL),
			Check(InputLocal, MOD_SHIFT),
			Check(InputLocal, MOD_ALT),
			Check(InputLocal, MOD_META)
	end
	return false, false, false, false
end

const function EnumKeyCode(NameLocal: string): any
	if Enum == nil or Enum.KeyCode == nil then
		return nil
	end
	const Succeeded, Item = pcall(function(): any
		return (Enum.KeyCode :: any)[NameLocal]
	end)
	return if Succeeded then Item else nil
end

const function IsHeldDown(InputLocal: any, NameLocal: string, Source: PluginGui?, GamepadLocal: boolean): boolean
	if TestDown[NameLocal] then
		return true
	end
	const KeyCodeLocal = EnumKeyCode(NameLocal)
	if KeyCodeLocal == nil then
		return false
	end
	if Source ~= nil then
		return Input.IsKeyDown(KeyCodeLocal, Source)
	end
	if IS_ROBLOX and GamepadLocal then
		const Uis = game:GetService("UserInputService")
		const Succeeded, DownLocal = pcall(Uis.IsGamepadButtonDown, Uis, InputLocal.UserInputType, KeyCodeLocal)
		return Succeeded and DownLocal == true
	end
	return Input.IsKeyDown(KeyCodeLocal, nil)
end

const function Holds(RecordLocal: Record): boolean
	const When = RecordLocal.Options.When
	return When == nil or Interfacer.Raw(When) == true
end

const function HeldDownMatches(ComboLocal: Combo, InputLocal: any, Source: PluginGui?, GamepadLocal: boolean): boolean
	for _, Held in ComboLocal.Held do
		if not IsHeldDown(InputLocal, Held, Source, GamepadLocal) then
			return false
		end
	end
	return true
end

const function ModifiersMatch(
	ComboLocal: Combo,
	Own: string?,
	CtrlLocal: boolean,
	ShiftLocal: boolean,
	AltLocal: boolean,
	MetaLocal: boolean
): boolean
	if ComboLocal.Mod then
		if not (CtrlLocal or MetaLocal) then
			return false
		end
		CtrlLocal, MetaLocal = ComboLocal.Ctrl, ComboLocal.Meta
	end
	return (Own == "Ctrl" or CtrlLocal == ComboLocal.Ctrl)
		and (Own == "Shift" or ShiftLocal == ComboLocal.Shift)
		and (Own == "Alt" or AltLocal == ComboLocal.Alt)
		and (Own == "Meta" or MetaLocal == ComboLocal.Meta)
end

const function Outranks(RecordLocal: Record, Other: Record): boolean
	const Mine, Theirs = RecordLocal.Options.Priority or 0, Other.Options.Priority or 0
	return Mine > Theirs or (Mine == Theirs and RecordLocal.Order > Other.Order)
end

const DispatchScratch: { Record } = {}
local DispatchScratchBusy = false

const function SelectBest(
	Snapshot: { Record },
	BucketLen: number,
	KeyName: string,
	GamepadLocal: boolean,
	Own: string?,
	InputLocal: any,
	Processed: boolean,
	Source: PluginGui?
): Record?
	local ModsReady = GamepadLocal
	local CtrlLocal, ShiftLocal, AltLocal, MetaLocal = false, false, false, false
	local Typing: boolean? = nil
	local Best: Record? = nil
	for Idx = 1, BucketLen do
		const RecordLocal = Snapshot[Idx]
		if RecordLocal.Index == 0 then
			continue
		end
		const Target = RecordLocal.Options.Target
		if Target ~= nil then
			if
				(game ~= nil and typeof(Target) == "Instance" and not (Target :: Instance):IsDescendantOf(game))
				or PluginHost.Of(Target) ~= Source
			then
				continue
			end
		end
		if Processed and not RecordLocal.Options.Processed then
			continue
		end
		if Best ~= nil and Best.Index ~= 0 and not Outranks(RecordLocal, Best) then
			continue
		end
		local Matched = false
		const Combos = RecordLocal.Combos
		for Ci = 1, #Combos do
			const ComboLocal = Combos[Ci]
			if
				ComboLocal.Key ~= KeyName
				or (#ComboLocal.Held > 0 and not HeldDownMatches(ComboLocal, InputLocal, Source, GamepadLocal))
			then
				continue
			end
			if GamepadLocal then
				Matched = true
				break
			end
			if not ModsReady then
				ModsReady = true
				CtrlLocal, ShiftLocal, AltLocal, MetaLocal = ModifiersOfInput(InputLocal)
			end
			if ModifiersMatch(ComboLocal, Own, CtrlLocal, ShiftLocal, AltLocal, MetaLocal) then
				Matched = true
				break
			end
		end
		if not Matched then
			continue
		end
		if not RecordLocal.Options.Typing then
			if Typing == nil then
				Typing = Input.IsTyping()
			end
			if Typing then
				continue
			end
		end
		if Holds(RecordLocal) and RecordLocal.Index ~= 0 then
			Best = RecordLocal
		end
	end
	return Best
end

const function Dispatch(InputLocal: any, Processed: boolean, Source: PluginGui?)
	if Suspended > 0 then
		return
	end
	const KeyName, GamepadLocal = KeyNameOfInput(InputLocal)
	if KeyName == nil then
		return
	end
	const Bucket = RecordsByKey[KeyName]
	if Bucket == nil then
		return
	end
	const BucketLen = #Bucket
	if BucketLen == 0 then
		return
	end
	const Own = SELF_MODIFIERS[KeyName]
	local Snapshot: { Record }
	local UsingScratch = false
	if BucketLen == 1 then
		Snapshot = Bucket
	elseif not DispatchScratchBusy then
		DispatchScratchBusy = true
		UsingScratch = true
		table.move(Bucket, 1, BucketLen, 1, DispatchScratch)
		Snapshot = DispatchScratch
	else
		Snapshot = table.clone(Bucket)
	end
	local Best: Record?
	if UsingScratch then
		const Succeeded, Result =
			pcall(SelectBest, Snapshot, BucketLen, KeyName, GamepadLocal, Own, InputLocal, Processed, Source)
		table.clear(DispatchScratch)
		DispatchScratchBusy = false
		if not Succeeded then
			error(Result, 0)
		end
		Best = Result
	else
		Best = SelectBest(Snapshot, BucketLen, KeyName, GamepadLocal, Own, InputLocal, Processed, Source)
	end
	if Best ~= nil and Best.Index ~= 0 then
		(Best.Callback :: (InputObject) -> ())(InputLocal)
	end
end

const function WatchPluginTarget(Target: any): () -> ()
	const SyncPlugin, StopPlugin = PluginHost.Watch(Target)
	const AncestrySig = (Target :: any).AncestryChanged
	local AncestryConn: any = if AncestrySig ~= nil then AncestrySig:Connect(SyncPlugin) else nil
	local Stopped = false
	return function()
		if Stopped then
			return
		end
		Stopped = true
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		StopPlugin()
	end
end

const function Listen()
	if InputStop == nil then
		InputStop = Interfacer.WithOwner(nil, function(): () -> ()
			return Input.OnInputBegan(Dispatch)
		end)
	end
	if RootWatch == nil then
		RootWatch = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
			return Interfacer.Effect(function()
				const NextRoot = LayerHost.Root:Get()
				if GlobalRootStop ~= nil then
					GlobalRootStop()
					GlobalRootStop = nil
				end
				if NextRoot ~= nil then
					GlobalRootStop = WatchPluginTarget(NextRoot)
				end
			end)
		end)
	end
end

const function Unlisten()
	if #Records > 0 then
		return
	end
	if InputStop ~= nil then
		const Stop = InputStop
		InputStop = nil
		Stop()
	end
	if RootWatch ~= nil then
		RootWatch:Destroy()
		RootWatch = nil
	end
	if GlobalRootStop ~= nil then
		const Stop = GlobalRootStop
		GlobalRootStop = nil
		Stop()
	end
end

const function SwapRemoveRecord(RecordLocal: Record)
	const Index = RecordLocal.Index
	if Index == 0 then
		return
	end
	RecordLocal.Index = 0
	const LastIndex = #Records
	if Index ~= LastIndex then
		const Last = Records[LastIndex]
		Records[Index] = Last
		Last.Index = Index
	end
	Records[LastIndex] = nil :: any

	for Key, BucketIndex in RecordLocal.KeyIndices do
		const Bucket = RecordsByKey[Key]
		if Bucket ~= nil then
			const BucketLast = #Bucket
			if BucketIndex ~= BucketLast then
				const Moved = Bucket[BucketLast]
				Bucket[BucketIndex] = Moved
				Moved.KeyIndices[Key] = BucketIndex
			end
			Bucket[BucketLast] = nil :: any
			if BucketLast == 1 then
				RecordsByKey[Key] = nil
			end
		end
	end
	table.clear(RecordLocal.KeyIndices)
end

--[[
Binds one or more combo strings to `callback`, returning a `Binding` handle (also cleaned up with the caller's scope or
when `options.Target` is destroyed). Among active bindings whose `when` holds, the highest `priority` (then newest)
wins.
]]
function Hotkeys.Bind(ComboLocal: string | { string }, Callback: (input: any?) -> (), OptionsLocal: Options?): Binding
	const Combos: { Combo } = {}
	for _, Text in (if type(ComboLocal) == "table" then ComboLocal else { ComboLocal }) :: { string } do
		table.insert(Combos, Hotkeys.Parse(Text))
	end
	Order += 1
	const Opts: Options = OptionsLocal or {}
	const BoundRoot: any = if Opts.Target ~= nil then Opts.Target else LayerHost.CurrentRoot()
	local WatchStop: (() -> ())? = if BoundRoot ~= nil then WatchPluginTarget(BoundRoot) else nil
	local TargetDestroying: any = nil

	local Destroyed = false
	local RecordLocal: Record
	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		if TargetDestroying ~= nil then
			TargetDestroying:Disconnect()
			TargetDestroying = nil
		end
		if WatchStop ~= nil then
			WatchStop()
			WatchStop = nil
		end
		SwapRemoveRecord(RecordLocal)
		Unlisten()
	end

	if Opts.Target ~= nil then
		const DestroySig = (Opts.Target :: any).Destroying
		if DestroySig ~= nil then
			const OnceFn = DestroySig.Once
			TargetDestroying = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> any)(DestroySig, DestroyLocal)
				else DestroySig:Connect(DestroyLocal)
		end
	end

	const KeyIndices: { [string]: number } = {}
	const RecordIndex = #Records + 1
	RecordLocal = {
		Combos = Combos,
		Callback = Interfacer.BindContext(Callback),
		Options = Opts,
		Order = Order,
		Index = RecordIndex,
		KeyIndices = KeyIndices,
		Destroy = DestroyLocal,
	}
	Records[RecordIndex] = RecordLocal
	for _, Item in Combos do
		const Key = Item.Key
		if Key ~= "" and KeyIndices[Key] == nil then
			local Bucket = RecordsByKey[Key]
			if Bucket == nil then
				Bucket = { RecordLocal }
				RecordsByKey[Key] = Bucket
				KeyIndices[Key] = 1
			else
				const BucketIndex = #Bucket + 1
				Bucket[BucketIndex] = RecordLocal
				KeyIndices[Key] = BucketIndex
			end
		end
	end
	Listen()

	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end
	return table.freeze({ Combos = Combos, Destroy = DestroyLocal })
end

const function ComboMatchesTrigger(Bound: Combo, Wanted: Combo, WantedKey: string): boolean
	if Hotkeys.Format(Bound) == WantedKey then
		return true
	end
	if Bound.Mod and not Wanted.Mod and (Wanted.Ctrl or Wanted.Meta) and not (Wanted.Ctrl and Wanted.Meta) then
		if Bound.Key ~= Wanted.Key or Bound.Shift ~= Wanted.Shift or Bound.Alt ~= Wanted.Alt then
			return false
		end
		if #Bound.Held ~= #Wanted.Held then
			return false
		end
		for I = 1, #Bound.Held do
			if Bound.Held[I] ~= Wanted.Held[I] then
				return false
			end
		end
		return true
	end
	return false
end

--[[
Triggers the highest-priority active binding matching `combo` (bypassing typing and processed-input checks), returning
`true` if a binding fired.
]]
function Hotkeys.Trigger(ComboLocal: string): boolean
	if Suspended > 0 or #Records == 0 then
		return false
	end
	const Wanted = Hotkeys.Parse(ComboLocal)
	const Bucket = RecordsByKey[Wanted.Key]
	if Bucket == nil then
		return false
	end
	const WantedKey = Hotkeys.Format(Wanted)
	local Found: Record? = nil
	for _, RecordLocal in table.clone(Bucket) do
		if RecordLocal.Index == 0 then
			continue
		end
		if Found ~= nil and Found.Index ~= 0 and not Outranks(RecordLocal, Found) then
			continue
		end
		local Matched = false
		for _, Bound in RecordLocal.Combos do
			if ComboMatchesTrigger(Bound, Wanted, WantedKey) then
				Matched = true
				break
			end
		end
		if Matched and Holds(RecordLocal) and RecordLocal.Index ~= 0 then
			Found = RecordLocal
		end
	end
	if Found ~= nil and Found.Index ~= 0 then
		Found.Callback(nil)
		return true
	end
	return false
end

--[[
Suspends all hotkey dispatching until the returned resume callback runs (supports nested suspension; each resume
decrements the count once and cleans up with the caller's scope if present).
]]
function Hotkeys.Suspend(): () -> ()
	Suspended += 1
	local Resumed = false
	const function Resume()
		if not Resumed then
			Resumed = true
			Suspended -= 1
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Resume)
	end
	return Resume
end

--[[
Returns `true` while one or more `Hotkeys.Suspend()` leases are active.
]]
function Hotkeys.Suspended(): boolean
	return Suspended > 0
end

--[[
Returns described bindings deduplicated by canonical `Hotkeys.Format` combo, sorted by `group`, `label`, and `combo`.
]]
function Hotkeys.List(): { Entry }
	const ByCombo: { [string]: Record } = {}
	const Combos: { [string]: Combo } = {}
	for _, RecordLocal in Records do
		if RecordLocal.Options.Description then
			for _, ComboLocal in RecordLocal.Combos do
				const Key = Hotkeys.Format(ComboLocal)
				const Current = ByCombo[Key]
				const Better = Current == nil
					or (
						if Holds(RecordLocal) ~= Holds(Current)
							then Holds(RecordLocal)
							else Outranks(RecordLocal, Current)
					)
				if Better then
					ByCombo[Key] = RecordLocal
					Combos[Key] = ComboLocal
				end
			end
		end
	end
	const Entries: { Entry } = {}
	for Key, RecordLocal in ByCombo do
		const ComboLocal = Combos[Key]
		table.insert(Entries, {
			Label = Hotkeys.Label(ComboLocal),
			Combo = Key,
			Description = RecordLocal.Options.Description :: string,
			Group = RecordLocal.Options.Group,
			Active = Holds(RecordLocal),
		})
	end
	table.sort(Entries, function(ALocal: Entry, BLocal: Entry): boolean
		if (ALocal.Group or "") ~= (BLocal.Group or "") then
			return (ALocal.Group or "") < (BLocal.Group or "")
		end
		if ALocal.Label ~= BLocal.Label then
			return ALocal.Label < BLocal.Label
		end
		return ALocal.Combo < BLocal.Combo
	end)
	return Entries
end

--[[
Returns `true` if `input` matches `combo` (either a combo string or parsed `Combo`).
]]
function Hotkeys.Matches(ComboLocal: string | Combo, InputLocal: unknown): boolean
	const KeyName, GamepadLocal = KeyNameOfInput(InputLocal)
	if KeyName == nil then
		return false
	end
	const ParsedLocal = if type(ComboLocal) == "string" then Hotkeys.Parse(ComboLocal) else ComboLocal
	if ParsedLocal.Key ~= KeyName or not HeldDownMatches(ParsedLocal, InputLocal, nil, GamepadLocal) then
		return false
	end
	if GamepadLocal then
		return true
	end
	const CtrlLocal, ShiftLocal, AltLocal, MetaLocal = ModifiersOfInput(InputLocal)
	return ModifiersMatch(ParsedLocal, SELF_MODIFIERS[KeyName], CtrlLocal, ShiftLocal, AltLocal, MetaLocal)
end

--[[
Returns `true` while a `TextBox` or `TextChatService` chat input bar has keyboard focus (delegates to `Input.IsTyping()`).
]]
function Hotkeys.Typing(): boolean
	return Input.IsTyping()
end

--[[
Returns the total number of currently registered hotkey bindings.
]]
function Hotkeys.Count(): number
	return #Records
end

const function Reset()
	for _, RecordLocal in table.clone(Records) do
		RecordLocal.Destroy()
	end
	table.clear(Records)
	table.clear(RecordsByKey)
	table.clear(TestDown)
	Suspended = 0
	Order = 0
	Unlisten()
end

Testing.Register("Hotkeys", {
	Reset = Reset,
	SetDown = function(NameLocal: string, DownLocal: boolean?)
		TestDown[NameLocal] = if DownLocal then true else nil
	end,
})

return table.freeze(Hotkeys)
