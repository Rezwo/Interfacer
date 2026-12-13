--!strict
--!optimize 2
--[[
Internal hit-testing, GUI-surface geometry, and safe signal/property helpers shared by `Interact`.
]]

const Interfacer = require("../Core")
const PluginHost = require("./PluginHost")

const Enum = Interfacer.Compat.Enum
const HAS_INPUT_SINK = (Enum :: any) ~= nil and (Enum :: any).InputSink ~= nil
const EMPTY_GUI_LIST: { GuiObject } = table.freeze({}) :: any
const PluginGuiOf = PluginHost.Of

local MemoToken: any = nil
local MemoRoot: Instance? = nil
local MemoX, MemoY = 0, 0
local MemoList: { GuiObject } = EMPTY_GUI_LIST
local MemoClearScheduled = false

const function ClearMemo()
	MemoClearScheduled = false
	MemoToken, MemoRoot, MemoList = nil, nil, EMPTY_GUI_LIST
end

const function ClearMemoFor(Root: Instance?)
	if Root ~= nil and MemoRoot == Root then
		ClearMemo()
	end
end

const function ScheduleClearMemo()
	if not MemoClearScheduled then
		MemoClearScheduled = true
		Interfacer.Clock.Defer(ClearMemo)
	end
end

const function GetServiceLocal(Name: string): any
	if game == nil then
		return nil
	end
	const Succeeded, Svc = pcall(game.GetService, game, Name)
	return if Succeeded then Svc else nil
end

const function MenuOpen(Env: { GuiService: any }?): boolean
	return Env ~= nil and Env.GuiService.MenuIsOpen == true
end

const function GuiInset(Env: { GuiService: any }?): (number, number)
	if Env ~= nil then
		const Succeeded, Inset = pcall(Env.GuiService.GetGuiInset, Env.GuiService)
		if Succeeded and Inset ~= nil then
			return Inset.X, Inset.Y
		end
	end
	return 0, 0
end

const function PointIn(XLocal: number, YLocal: number, Object: GuiObject): boolean
	const Position, Size = Object.AbsolutePosition, Object.AbsoluteSize
	return XLocal >= Position.X
		and XLocal <= Position.X + Size.X
		and YLocal >= Position.Y
		and YLocal <= Position.Y + Size.Y
end

const function GuisAt(Root: any, XLocal: number, YLocal: number): { GuiObject }?
	const Succeeded, List = pcall(Root.GetGuiObjectsAtPosition, Root, XLocal, YLocal)
	return if Succeeded then List else nil
end

const function IsClass(Root: any, ClassName: string): boolean
	const Succeeded, Result = pcall(Root.IsA, Root, ClassName)
	return Succeeded and Result == true
end

const function FindAncestor(Object: any, ClassName: string): any
	return Object:FindFirstAncestorWhichIsA(ClassName)
end

const function GetProp(Object: any, Property: string): any
	return Object[Property]
end

const function ReadProp(Object: any, Property: string): (boolean, any)
	return pcall(GetProp, Object, Property)
end

const function ConnectSignal(Object: any, SignalName: string, Handler: (...any) -> ()): RBXScriptConnection?
	const SignalValue = Object[SignalName]
	return if SignalValue ~= nil then SignalValue:Connect(Handler) else nil
end

const function TryConnect(Object: any, SignalName: string, Handler: (...any) -> ()): RBXScriptConnection?
	const Succeeded, Connection = pcall(ConnectSignal, Object, SignalName, Handler)
	return if Succeeded then Connection else nil
end

const function ConnectProperty(Object: any, Property: string, Handler: () -> ()): RBXScriptConnection
	return Object:GetPropertyChangedSignal(Property):Connect(Handler)
end

const function TryConnectProperty(Object: any, Property: string, Handler: () -> ()): RBXScriptConnection?
	const Succeeded, Connection = pcall(ConnectProperty, Object, Property, Handler)
	return if Succeeded then Connection else nil
end

const function Is3DCollector(Root: any): boolean
	return IsClass(Root, "BillboardGui") or IsClass(Root, "SurfaceGuiBase")
end

const IsPluginGui = PluginHost.IsPluginGui

const function IsViewport2D(Object: any): boolean
	if Object == nil then
		return false
	end
	if IsClass(Object, "LayerCollector") then
		return not Is3DCollector(Object)
	end
	const Succeeded, Collector = pcall(FindAncestor, Object, "LayerCollector")
	if Succeeded and Collector ~= nil and Is3DCollector(Collector) then
		return false
	end
	return true
end

const function InPluginGui(Object: any): boolean
	return PluginGuiOf(Object) ~= nil
end

const function MenuBlocks(Env: { GuiService: any }?, Object: any): boolean
	return MenuOpen(Env) and not InPluginGui(Object)
end

const function Find3DCollector(Object: any): any
	const Succeeded, Collector = pcall(FindAncestor, Object, "LayerCollector")
	if Succeeded and Collector ~= nil and Is3DCollector(Collector) then
		return Collector
	end
	return nil
end

const function Is3DVisible(Object: any, Collector: any): boolean
	if Collector == nil then
		return false
	end
	if game ~= nil and typeof(Collector) == "Instance" and not (Collector :: Instance):IsDescendantOf(game) then
		return false
	end
	const OkEnabled, EnabledLocal = ReadProp(Collector, "Enabled")
	if OkEnabled and EnabledLocal == false then
		return false
	end
	local Cur = Object
	while Cur ~= nil and Cur ~= Collector do
		if IsClass(Cur, "GuiObject") then
			const OkVis, Vis = ReadProp(Cur, "Visible")
			if OkVis and Vis == false then
				return false
			end
		end
		const OkParent, ParentLocal = ReadProp(Cur, "Parent")
		if not OkParent then
			break
		end
		Cur = ParentLocal
	end
	return true
end

const function HitRoot(Object: GuiObject): Instance?
	const Collector = Object:FindFirstAncestorWhichIsA("LayerCollector")
	if Collector ~= nil and Is3DCollector(Collector) then
		return nil
	end
	return Object:FindFirstAncestorWhichIsA("BasePlayerGui") or Collector
end

const function Hits(Root: Instance, XLocal: number, YLocal: number, Token: any?): { GuiObject }?
	if Token ~= nil and Token == MemoToken and Root == MemoRoot and XLocal == MemoX and YLocal == MemoY then
		return MemoList
	end
	const List = GuisAt(Root, XLocal, YLocal)
	if List ~= nil and Token ~= nil then
		MemoToken, MemoRoot, MemoX, MemoY, MemoList = Token, Root, XLocal, YLocal, List
		ScheduleClearMemo()
	end
	return List
end

const function HasActiveInputSink(Gui: any): boolean
	if not HAS_INPUT_SINK then
		return false
	end
	const OkSink, Sink = ReadProp(Gui, "InputSink")
	return OkSink and Sink ~= nil and Sink.Value ~= 0
end

const function IsInteractable(Gui: any): boolean
	if typeof(Gui) == "Instance" then
		local Cur: Instance? = Gui
		while Cur ~= nil do
			if Cur:IsA("LayerCollector") then
				break
			end
			if Cur:IsA("GuiObject") and Cur.Interactable == false then
				return false
			end
			Cur = Cur.Parent
		end
		return true
	end
	local Cur: any = Gui
	while Cur ~= nil do
		if IsClass(Cur, "LayerCollector") then
			break
		end
		const OkInt, InteractableLocal = ReadProp(Cur, "Interactable")
		if OkInt and InteractableLocal == false then
			return false
		end
		const OkParent, ParentLocal = ReadProp(Cur, "Parent")
		if not OkParent then
			break
		end
		Cur = ParentLocal
	end
	return true
end

const function BlocksInput(Gui: GuiObject): boolean
	if Gui.Active ~= true and not HasActiveInputSink(Gui) then
		return false
	end
	return IsInteractable(Gui)
end

const function Claims(Gui: GuiObject, Object: GuiObject, Within: boolean): boolean
	if Within and Gui:IsDescendantOf(Object) then
		return false
	end
	return BlocksInput(Gui)
end

const function Scan(List: { GuiObject }, Object: GuiObject, Within: boolean): (boolean, boolean)
	local Claimed = false
	for _, Gui in List do
		if Gui == Object then
			return true, Claimed
		elseif not Claimed and Claims(Gui, Object, Within) then
			Claimed = true
		end
	end
	return false, Claimed
end

const function IsClaimedOnRoot(
	Root: Instance?,
	XLocal: number,
	YLocal: number,
	Object: GuiObject,
	Token: any?,
	Within: boolean
): boolean
	if Root == nil then
		return false
	end
	const List = Hits(Root, XLocal, YLocal, Token)
	if List == nil then
		return false
	end
	const _, Claimed = Scan(List, Object, Within)
	return Claimed
end

const function ClaimedAt(
	Env: { GuiService: any }?,
	XLocal: number,
	YLocal: number,
	Object: GuiObject,
	Token: any?,
	Within: boolean
): boolean
	if MenuBlocks(Env, Object) then
		return true
	end
	return IsClaimedOnRoot(HitRoot(Object), XLocal, YLocal, Object, Token, Within)
end

return table.freeze({
	EMPTY_GUI_LIST = EMPTY_GUI_LIST,
	ClearMemo = ClearMemo,
	ClearMemoFor = ClearMemoFor,
	GetService = GetServiceLocal,
	MenuOpen = MenuOpen,
	GuiInset = GuiInset,
	PointIn = PointIn,
	GuisAt = GuisAt,
	IsClass = IsClass,
	ReadProp = ReadProp,
	TryConnect = TryConnect,
	TryConnectProperty = TryConnectProperty,
	Is3DCollector = Is3DCollector,
	IsPluginGui = IsPluginGui,
	IsViewport2D = IsViewport2D,
	InPluginGui = InPluginGui,
	MenuBlocks = MenuBlocks,
	Find3DCollector = Find3DCollector,
	Is3DVisible = Is3DVisible,
	HitRoot = HitRoot,
	Hits = Hits,
	HasActiveInputSink = HasActiveInputSink,
	IsInteractable = IsInteractable,
	BlocksInput = BlocksInput,
	Scan = Scan,
	IsClaimedOnRoot = IsClaimedOnRoot,
	ClaimedAt = ClaimedAt,
})
