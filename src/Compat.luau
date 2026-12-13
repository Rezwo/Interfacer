--!strict
--!optimize 2
--[[
Cross-runtime environment bridge exposing Roblox datatypes in headless Luau and the read-only `Interfacer.Compat` proxy.
]]

const ClockModule = require("./Clock")
const Clock = ClockModule.Clock
const IS_ROBLOX = game ~= nil

--- @ignore
type Task = {
	Spawn: (any, ...any) -> thread,
	Defer: (any, ...any) -> thread,
	Delay: (number?, any, ...any) -> thread,
	Wait: (number?) -> number,
	Cancel: (thread) -> (),
}

--[[
Read-only cross-runtime datatypes and `isRoblox`/`typeof` helpers exposed as `Interfacer.Compat`.
]]
export type Datatypes = {
	read IsRoblox: boolean,
	read TypeOf: (value: any) -> string,
	read Color3: typeof(Color3),
	read UDim: typeof(UDim),
	read UDim2: typeof(UDim2),
	read Vector2: typeof(Vector2),
	read Vector3: typeof(Vector3),
	read CFrame: typeof(CFrame),
	read Rect: typeof(Rect),
	read NumberRange: typeof(NumberRange),
	read Font: typeof(Font),
	read TweenInfo: typeof(TweenInfo),
	read Enum: typeof(Enum),
	read ColorSequence: typeof(ColorSequence),
	read ColorSequenceKeypoint: typeof(ColorSequenceKeypoint),
	read NumberSequence: typeof(NumberSequence),
	read NumberSequenceKeypoint: typeof(NumberSequenceKeypoint),
	read Content: typeof(Content),
}

--- @ignore
type Compat = Datatypes & {
	Traceback: (any, number?) -> any,
	Warn: (...any) -> (),
	SetWarnHook: (((string) -> ())?) -> (),
	Task: Task,
	Clock: () -> number,
	GetService: (string) -> any,
	RequireRoblox: (string) -> (),
	Services: { [string]: any },
	Instance: any,
	Public: Datatypes,
}

const RawWarn: (...any) -> () = warn or print
local WarnHook: ((message: string) -> ())? = nil

const function Warn(...: any)
	const Hook = WarnHook
	if Hook then
		const Parts: any = table.pack(...)
		for Index = 1, Parts.n do
			Parts[Index] = tostring(Parts[Index])
		end
		Hook(table.concat(Parts, " ", 1, Parts.n))
		return
	end
	RawWarn(...)
end

ClockModule._internal.SetReport(Warn)

const function BuildHeadlessContent(): any
	const Cst: any = if Enum ~= nil then (Enum :: any).ContentSourceType else nil
	const SrcNone = if Cst then Cst.None else table.freeze({ Name = "None", Value = 0 })
	const SrcUri = if Cst then Cst.Uri else table.freeze({ Name = "Uri", Value = 1 })
	const SrcObject = if Cst then Cst.Object else table.freeze({ Name = "Object", Value = 2 })
	const ContentMT = table.freeze({
		__type = "Content",
		__eq = function(A: any, B: any): boolean
			return type(A) == "table"
				and type(B) == "table"
				and A.SourceType == B.SourceType
				and A.Uri == B.Uri
				and A.Object == B.Object
		end,
		__tostring = function(S: any): string
			return if S.Uri ~= nil then S.Uri elseif S.Object ~= nil then tostring(S.Object) else ""
		end,
	})
	const function Make(St: any, UriLocal: string?, Obj: any?): any
		return table.freeze(setmetatable({ SourceType = St, Uri = UriLocal, Object = Obj }, ContentMT))
	end
	const Empty = Make(SrcNone, nil, nil)
	return table.freeze({
		none = Empty,
		fromUri = function(UriLocal: string): any
			return if UriLocal == "" then Empty else Make(SrcUri, UriLocal, nil)
		end,
		fromAssetId = function(Id: number): any
			return Make(SrcUri, `rbxassetid://{Id}`, nil)
		end,
		fromObject = function(Obj: any): any
			return if Obj == nil then Empty else Make(SrcObject, nil, Obj)
		end,
	})
end

const Compat: any = {
	--- @ignore
	IsRoblox = IS_ROBLOX,
	--- @ignore
	Warn = Warn,
	--- @ignore
	Clock = Clock.Now,
	--- @ignore
	TypeOf = typeof,
	--- @ignore
	Instance = if IS_ROBLOX then Instance else nil,
	--- @ignore
	Traceback = function(Failure: any, Level: number?): any
		return if type(Failure) == "string" then debug.traceback(Failure, Level) else Failure
	end,
	--- @ignore
	SetWarnHook = function(Hook: ((message: string) -> ())?)
		WarnHook = Hook
	end,
	--- @ignore
	Task = table.freeze({
		--- @ignore
		Spawn = ClockModule._internal.Spawn,
		Defer = Clock.Defer,
		Delay = Clock.Delay,
		Wait = Clock.Wait,
		Cancel = Clock.Cancel,
	}),
	--- @ignore
	Color3 = Color3,
	--- @ignore
	UDim = UDim,
	--- @ignore
	UDim2 = UDim2,
	--- @ignore
	Vector2 = Vector2,
	--- @ignore
	Vector3 = Vector3,
	--- @ignore
	CFrame = CFrame,
	--- @ignore
	Rect = Rect,
	--- @ignore
	NumberRange = NumberRange,
	--- @ignore
	Font = Font,
	--- @ignore
	TweenInfo = TweenInfo,
	--- @ignore
	Enum = Enum,
	--- @ignore
	ColorSequence = ColorSequence,
	--- @ignore
	ColorSequenceKeypoint = ColorSequenceKeypoint,
	--- @ignore
	NumberSequence = NumberSequence,
	--- @ignore
	NumberSequenceKeypoint = NumberSequenceKeypoint,
	--- @ignore
	Content = if (Content :: any) ~= nil then Content else BuildHeadlessContent(),
	--- @ignore
	Services = if IS_ROBLOX
		then setmetatable({}, {
			__index = function(self: { [string]: any }, NameLocal: string): any
				const Succeeded, Service = pcall(game.GetService, game, NameLocal)
				if Succeeded and Service ~= nil then
					self[NameLocal] = Service
					return Service
				end
				return nil
			end,
		})
		else {} :: { [string]: any },
}

const COMPAT_KEYS = {
	"IsRoblox",
	"TypeOf",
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
const COMPAT_WHITELIST: { [string]: boolean } = {}
for _, Key in COMPAT_KEYS do
	COMPAT_WHITELIST[Key] = true
end

--[[
Read-only cross-runtime datatypes and `isRoblox`/`typeof` helpers for downstream libraries and headless specs.
]]
Compat.Public = table.freeze(setmetatable(
	{},
	table.freeze({
		__index = function(_: any, Key: any): any
			return if COMPAT_WHITELIST[Key] then Compat[Key] else nil
		end,
		__newindex = function(_: any, Key: any)
			error(`Interfacer.Compat is read-only (attempted to assign key "{tostring(Key)}")`, 2)
		end,
		__iter = function(): (any, any)
			local Idx = 0
			return function(): (string?, any)
				Idx += 1
				const Key = COMPAT_KEYS[Idx]
				return Key, if Key ~= nil then Compat[Key] else nil
			end
		end,
	})
) :: any) :: Datatypes

--- @ignore
function Compat.GetService(NameLocal: string): any
	return Compat.Services[NameLocal]
end
--- @ignore
function Compat.RequireRoblox(NameLocal: string)
	if Compat.Instance == nil then
		error(`{NameLocal} requires a Roblox environment`, 3)
	end
end

if IS_ROBLOX then
	table.freeze(Compat)
end

return Compat :: Compat
