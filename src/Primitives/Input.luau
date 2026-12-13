--!strict
--!optimize 2
--[[
Shared Roblox and `PluginGui` input coordinator: multiplexes `UserInputService` and watched `PluginGui`s with one
deferred `InputObject` deduplication pass, tracks per-`PluginGui` held keys, multiplexes `GuiService.SelectedObject`
changes, and exposes chat-safe typing detection.
]]

const Interfacer = require("../Core")
const Testing = require("./Testing")

const Enum = Interfacer.Compat.Enum
const Warn: (string) -> () = (warn :: any) or print

--[[
Listener callback registered with `Input.OnInputBegan` or `Input.OnInputEnded`.
]]
export type InputCallback = (input: InputObject, processed: boolean, source: PluginGui?) -> ()
--[[
Listener callback registered with `Input.OnSelectedChanged`, receiving `(selected, previous)`.
]]
export type SelectedCallback = (selected: GuiObject?, previous: GuiObject?) -> ()
--[[
Listener callback registered with `Input.OnWindowFocusReleased`, receiving the unfocused `PluginGui` (or `nil` for the
main viewport).
]]
export type FocusLostCallback = (source: PluginGui?) -> ()
--[[
Listener callback registered with `Input.OnChatFocusChanged`, receiving whether Roblox chat input is focused.
]]
export type ChatFocusCallback = (focused: boolean) -> ()

--- @ignore
type RootEntry = {
	Count: number,
	Stop: (() -> ())?,
	Destroying: any?,
}

--- @ignore
type FocusWatcher = {
	Count: number,
	Conn: any?,
}

const function Noop() end

const function GetServiceLocal(NameLocal: string): any
	if game == nil then
		return nil
	end
	const Succeeded, Svc = pcall(game.GetService, game, NameLocal)
	return if Succeeded then Svc else nil
end

const HAS_ENUM = Enum ~= nil and Enum.UserInputType ~= nil
const SINK_NONE: any = if Enum ~= nil and Enum.InputSink ~= nil then Enum.InputSink.None else nil
const KEYBOARD_INPUT: any = if HAS_ENUM then Enum.UserInputType.Keyboard else nil
const GAMEPAD_TYPES: { [any]: boolean } = {}

const function GetProp(Object: any, Property: string): any
	return Object[Property]
end

const function ReadProp(Object: any, Property: string): (boolean, any)
	return pcall(GetProp, Object, Property)
end

if HAS_ENUM then
	const UserInputTypeLocal = Enum.UserInputType
	const GetItems = (UserInputTypeLocal :: any).GetEnumItems
	if type(GetItems) == "function" then
		const Succeeded, Items = pcall(GetItems, UserInputTypeLocal)
		if Succeeded and type(Items) == "table" then
			for _, Item in Items do
				const NameLocal = Item.Name
				GAMEPAD_TYPES[Item] = type(NameLocal) == "string" and string.sub(NameLocal, 1, 7) == "Gamepad"
			end
		end
	end
	for Index = 1, 8 do
		const Succeeded, Item = ReadProp(UserInputTypeLocal, `Gamepad{Index}`)
		if Succeeded and Item ~= nil then
			GAMEPAD_TYPES[Item] = true
		end
	end
end

const function IsGamepadInput(InputLocal: any): boolean
	if InputLocal == nil then
		return false
	end
	const Kind = InputLocal.UserInputType
	if Kind == nil then
		return false
	end
	const Known = GAMEPAD_TYPES[Kind]
	if Known ~= nil then
		return Known
	end
	return type(Kind.Name) == "string" and string.sub(Kind.Name, 1, 7) == "Gamepad"
end

const function IsKeyOrButtonInput(InputLocal: any): boolean
	if InputLocal == nil or Enum == nil then
		return false
	end
	const Kind = InputLocal.UserInputType
	if Kind == nil then
		return false
	end
	return Kind == KEYBOARD_INPUT or IsGamepadInput(InputLocal)
end

--- @ignore
type ListenerEntry<T> = {
	Fn: T,
	Active: boolean,
	Index: number,
}

--- @ignore
type ListenerList<T> = {
	Items: { ListenerEntry<T> },
	Depth: number,
	Locked: boolean,
}

const BeganListeners: ListenerList<InputCallback> = { Items = {}, Depth = 0, Locked = false }
const EndedListeners: ListenerList<InputCallback> = { Items = {}, Depth = 0, Locked = false }
const FocusLostListeners: ListenerList<FocusLostCallback> = { Items = {}, Depth = 0, Locked = false }
const SelectedListeners: ListenerList<SelectedCallback> = { Items = {}, Depth = 0, Locked = false }
const ChatFocusListeners: ListenerList<ChatFocusCallback> = { Items = {}, Depth = 0, Locked = false }

const DownKeys: { [PluginGui]: { [Enum.KeyCode]: boolean } } = {}
const RootEntries: { [Instance]: RootEntry } = {}
const FocusWatchers: { [PluginGui]: FocusWatcher } = {}

const SeenBegan: { [any]: boolean } = {}
const SeenEnded: { [any]: boolean } = {}
local ClearPending = false
const ClearSlot = Interfacer.WithOwner(nil, Interfacer.Clock.Slot)

local UisBeganConn: any = nil
local UisEndedConn: any = nil
local UisFocusConn: any = nil
local SelectedConn: any = nil
local LastSelected: GuiObject? = nil

local TypingOverride: boolean? = nil
local FocusedBoxOverride: TextBox? = nil
local UisOverride: any = nil
local ChatFocusedOverride: boolean? = nil
local ChatServiceOverride: any = nil
local CollectionFactoryOverride: ((query: string, root: Instance) -> any)? = nil
local ChatConfig: any = false
local ChatWatchedSvc: any = nil
const ChatConns: { any } = {}
local ChatFocusConn: any = nil
local ChatFocusWatchedBar: any = nil
local ChatFocusedObserved = false
local ChatFocusWatching = false
local LastChatFocused = false

const FocusedBoxSignal: Interfacer.State<TextBox?> = Interfacer.Signal(nil :: TextBox?)
const ChatFocusedSignal: Interfacer.State<boolean> = Interfacer.Signal(false)
const BoxConns: { any } = {}

const function ClearSeenInputs()
	ClearPending = false
	table.clear(SeenBegan)
	table.clear(SeenEnded)
end

const function ScheduleClearSeen()
	if ClearPending then
		return
	end
	ClearPending = true
	ClearSlot.Defer(ClearSeenInputs)
end

const function MarkInput(Seen: { [any]: boolean }, InputLocal: any): boolean
	if InputLocal ~= nil then
		if Seen[InputLocal] then
			return false
		end
		Seen[InputLocal] = true
		ScheduleClearSeen()
	end
	return true
end

const function Dispatch<T>(List: ListenerList<T>, ...: any)
	const Items = List.Items
	const Count = #Items
	if Count == 0 then
		return
	end
	const PrevDepth = List.Depth
	List.Depth = PrevDepth + 1
	List.Locked = true
	for Index = 1, Count do
		const Entry = Items[Index]
		if Entry.Active then
			const Succeeded, Failure = pcall(Entry.Fn :: any, ...)
			if not Succeeded then
				Warn(`[InterfacerPrimitives] Input listener failed: {Failure}`)
			end
		end
	end
	List.Depth = PrevDepth
	if PrevDepth == 0 then
		List.Locked = false
	end
end

const function DispatchBegan(InputLocal: InputObject, Processed: boolean, Source: PluginGui?)
	if #BeganListeners.Items == 0 or not MarkInput(SeenBegan, InputLocal) then
		return
	end
	Dispatch(BeganListeners, InputLocal, Processed, Source)
end

const function DispatchEnded(InputLocal: InputObject, Processed: boolean, Source: PluginGui?)
	if #EndedListeners.Items == 0 or not MarkInput(SeenEnded, InputLocal) then
		return
	end
	Dispatch(EndedListeners, InputLocal, Processed, Source)
end

const function DispatchFocusReleased(Source: PluginGui?)
	if Source ~= nil then
		DownKeys[Source] = nil
	end
	Dispatch(FocusLostListeners, Source)
end

const function DispatchSelected(Now: GuiObject?, Previous: GuiObject?)
	Dispatch(SelectedListeners, Now, Previous)
end

const function DispatchChatFocus(Focused: boolean)
	Dispatch(ChatFocusListeners, Focused)
end

const function RetainFocusWatcher(PluginGuiLocal: PluginGui)
	const Watcher = FocusWatchers[PluginGuiLocal]
	if Watcher == nil then
		const Created: FocusWatcher = { Count = 1, Conn = nil }
		FocusWatchers[PluginGuiLocal] = Created
		const SignalValue = (PluginGuiLocal :: any).WindowFocusReleased
		if SignalValue ~= nil then
			Created.Conn = SignalValue:Connect(function()
				DispatchFocusReleased(PluginGuiLocal)
			end)
		end
		return
	end
	Watcher.Count += 1
end

const function ReleaseFocusWatcher(PluginGuiLocal: PluginGui)
	const Watcher = FocusWatchers[PluginGuiLocal]
	if Watcher == nil then
		return
	end
	Watcher.Count -= 1
	if Watcher.Count <= 0 then
		FocusWatchers[PluginGuiLocal] = nil
		if Watcher.Conn ~= nil then
			Watcher.Conn:Disconnect()
			Watcher.Conn = nil
		end
		DownKeys[PluginGuiLocal] = nil
	end
end

const function HasInputListeners(): boolean
	return #BeganListeners.Items > 0 or #EndedListeners.Items > 0 or #FocusLostListeners.Items > 0
end

const function IsGuiObject(Descendant: Instance): boolean
	const D: any = Descendant
	if game ~= nil and typeof(Descendant) == "Instance" then
		return Descendant:IsA("GuiObject")
	end
	const IsALocal = D.IsA
	if type(IsALocal) ~= "function" then
		return false
	end
	if type(D) == "table" and getmetatable(D) == nil then
		return (IsALocal :: (any, string) -> boolean)(D, "GuiObject") == true
	end
	const OkGui, IsGui = pcall(IsALocal, D, "GuiObject")
	return OkGui and IsGui == true
end

const function HasActiveInputSink(D: any): boolean
	const OkSink, Sink = ReadProp(D, "InputSink")
	if OkSink and Sink ~= nil and Sink ~= SINK_NONE then
		const OkVal, Val = ReadProp(Sink, "Value")
		if not OkVal or Val ~= 0 then
			return true
		end
	end
	return false
end

const function ShouldBindPluginDescendant(Descendant: Instance, PluginGuiLocal: PluginGui): boolean
	const D: any = Descendant
	if type(D) == "table" and getmetatable(D) == nil then
		const IsALocal = D.IsA
		if type(IsALocal) ~= "function" or not IsALocal(D, "GuiObject") then
			return false
		end
		if D.Parent == PluginGuiLocal or IsALocal(D, "GuiButton") or IsALocal(D, "TextBox") or D.Active == true then
			return true
		end
		const Sink = D.InputSink
		if Sink ~= nil and Sink ~= SINK_NONE then
			const Val = if type(Sink) == "table" then Sink.Value else nil
			if Val == nil or Val ~= 0 then
				return true
			end
		end
		if IsALocal(D, "Frame") or IsALocal(D, "TextLabel") or IsALocal(D, "ImageLabel") then
			return false
		end
		const Cls = D.ClassName
		return type(Cls) ~= "string" or Cls == ""
	end
	if game ~= nil and typeof(Descendant) == "Instance" then
		if not Descendant:IsA("GuiObject") then
			return false
		end
		if
			Descendant.Parent == PluginGuiLocal
			or Descendant:IsA("GuiButton")
			or Descendant:IsA("TextBox")
			or D.Active == true
		then
			return true
		end
		if SINK_NONE ~= nil and HasActiveInputSink(D) then
			return true
		end
		if Descendant:IsA("Frame") or Descendant:IsA("TextLabel") or Descendant:IsA("ImageLabel") then
			return false
		end
		return Descendant.ClassName == ""
	end
	if not IsGuiObject(Descendant) then
		return false
	end
	const IsALocal = D.IsA
	const OkParent, ParentLocal = ReadProp(D, "Parent")
	if OkParent and ParentLocal == PluginGuiLocal then
		return true
	end
	const OkBtn, IsBtn = pcall(IsALocal, D, "GuiButton")
	if OkBtn and IsBtn == true then
		return true
	end
	const OkBox, IsBox = pcall(IsALocal, D, "TextBox")
	if OkBox and IsBox == true then
		return true
	end
	const OkActive, ActiveLocal = ReadProp(D, "Active")
	if OkActive and ActiveLocal == true then
		return true
	end
	if HasActiveInputSink(D) then
		return true
	end
	-- Passive Frame/TextLabel/ImageLabel mocks or real descendants never need their own connections when nested.
	const OkFrame, IsFrame = pcall(IsALocal, D, "Frame")
	if OkFrame and IsFrame == true then
		return false
	end
	const OkText, IsText = pcall(IsALocal, D, "TextLabel")
	if OkText and IsText == true then
		return false
	end
	const OkImage, IsImage = pcall(IsALocal, D, "ImageLabel")
	if OkImage and IsImage == true then
		return false
	end
	-- Headless generic GuiObject mocks without ClassName (e.g., InputCore.spec) still bind.
	const OkCls, Cls = ReadProp(D, "ClassName")
	return not OkCls or Cls == nil
end

const PLUGIN_INTERACTIVE_QUERY_BASE = "GuiButton, TextBox, GuiObject[Active = true]"
const PLUGIN_INTERACTIVE_QUERY =
	"GuiButton, TextBox, GuiObject[Active = true], GuiObject[InputSink = Activate], GuiObject[InputSink = All]"

const function IsInsidePluginGui(Descendant: Instance, PluginGuiLocal: PluginGui): boolean
	const OkFn, IsDescendantOfLocal = ReadProp(Descendant, "IsDescendantOf")
	if OkFn and type(IsDescendantOfLocal) == "function" then
		const Succeeded, Inside = pcall(IsDescendantOfLocal, Descendant, PluginGuiLocal)
		return Succeeded and Inside == true
	end
	local OkParent, ParentLocal = ReadProp(Descendant, "Parent")
	while OkParent and ParentLocal ~= nil do
		if ParentLocal == PluginGuiLocal then
			return true
		end
		OkParent, ParentLocal = ReadProp(ParentLocal, "Parent")
	end
	return false
end

const function CreatePluginCollection(PluginGuiLocal: PluginGui): any
	if CollectionFactoryOverride ~= nil then
		const Succeeded, Col = pcall(CollectionFactoryOverride, PLUGIN_INTERACTIVE_QUERY, PluginGuiLocal)
		return if Succeeded then Col else nil
	end
	const CollectionSvc = GetServiceLocal("CollectionService")
	if CollectionSvc ~= nil then
		const OkCreate, CreateFn = ReadProp(CollectionSvc, "CreateCollection")
		if OkCreate and type(CreateFn) == "function" then
			const OkCol, Col = pcall(CreateFn, CollectionSvc, PLUGIN_INTERACTIVE_QUERY, PluginGuiLocal)
			if OkCol and Col ~= nil then
				return Col
			end
			const OkBase, BaseCol = pcall(CreateFn, CollectionSvc, PLUGIN_INTERACTIVE_QUERY_BASE, PluginGuiLocal)
			return if OkBase then BaseCol else nil
		end
	end
	return nil
end

const function WatchPluginInstance(Root: Instance): () -> ()
	const Conns: { any } = {}
	const ChildBound: { [Instance]: boolean } = {}
	const ChildBegan: { [Instance]: any } = {}
	const ChildEnded: { [Instance]: any } = {}
	const ChildSinkConn: { [Instance]: any } = {}
	local ActiveGui: PluginGui? = nil
	local ActiveCollection: any = nil

	const function ClearGui()
		for _, Connection in Conns do
			Connection:Disconnect()
		end
		table.clear(Conns)
		for Child in ChildBound do
			const Bc = ChildBegan[Child]
			if Bc ~= nil then
				Bc:Disconnect()
			end
			const Ec = ChildEnded[Child]
			if Ec ~= nil then
				Ec:Disconnect()
			end
		end
		for _, Sc in ChildSinkConn do
			Sc:Disconnect()
		end
		table.clear(ChildBound)
		table.clear(ChildBegan)
		table.clear(ChildEnded)
		table.clear(ChildSinkConn)
		if ActiveCollection ~= nil then
			const Col = ActiveCollection
			ActiveCollection = nil
			const OkDestroy, DestroyFn = ReadProp(Col, "Destroy")
			if OkDestroy and type(DestroyFn) == "function" then
				pcall(DestroyFn, Col)
			end
		end
		if ActiveGui ~= nil then
			const Previous = ActiveGui
			ActiveGui = nil
			ReleaseFocusWatcher(Previous)
		end
	end

	const function MakePluginHandlers(PluginGuiLocal: PluginGui): ((InputObject, any) -> (), (InputObject, any) -> ())
		const function OnBegan(InputLocal: InputObject, GameProcessed: any)
			const Processed = GameProcessed == true
			if IsKeyOrButtonInput(InputLocal) then
				local Map = DownKeys[PluginGuiLocal]
				if Map == nil then
					Map = {}
					DownKeys[PluginGuiLocal] = Map
				end
				Map[InputLocal.KeyCode] = true
				DispatchBegan(InputLocal, Processed, PluginGuiLocal)
			elseif #BeganListeners.Items > 0 then
				-- Forward non-key inputs only if not already handled by UIS; keeps mouse clicks in PluginGui deduped.
				DispatchBegan(InputLocal, Processed, PluginGuiLocal)
			end
		end
		const function OnEnded(InputLocal: InputObject, GameProcessed: any)
			if IsKeyOrButtonInput(InputLocal) then
				const Map = DownKeys[PluginGuiLocal]
				if Map ~= nil then
					Map[InputLocal.KeyCode] = nil
				end
			end
			DispatchEnded(InputLocal, GameProcessed == true, PluginGuiLocal)
		end
		return OnBegan, OnEnded
	end

	const function AttachPluginCollection(
		PluginGuiLocal: PluginGui,
		OnAddedLocal: (Instance) -> (),
		OnRemovedLocal: (Instance) -> ()
	): any
		const Col = CreatePluginCollection(PluginGuiLocal)
		if Col == nil then
			return nil
		end
		const OkDestroy, DestroyFn = ReadProp(Col, "Destroy")
		if not (OkDestroy and type(DestroyFn) == "function") then
			return nil
		end
		const OkAdded, AddedVal = ReadProp(Col, "OnAdded")
		const OkRemoved, RemovedVal = ReadProp(Col, "OnRemoved")
		local OkAddConn, AddConnect: any = false, nil
		if OkAdded and AddedVal ~= nil then
			OkAddConn, AddConnect = ReadProp(AddedVal, "Connect")
		end
		local OkRemConn, RemConnect: any = false, nil
		if OkRemoved and RemovedVal ~= nil then
			OkRemConn, RemConnect = ReadProp(RemovedVal, "Connect")
		end
		if OkAddConn and type(AddConnect) == "function" and OkRemConn and type(RemConnect) == "function" then
			Conns[#Conns + 1] = (AddedVal :: any):Connect(OnAddedLocal)
			Conns[#Conns + 1] = (RemovedVal :: any):Connect(OnRemovedLocal)
			return Col
		elseif type(Col) == "userdata" then
			const ColAny: any = Col
			const OkBind = pcall(function()
				ColAny.OnAdded = OnAddedLocal
				ColAny.OnRemoved = OnRemovedLocal
			end)
			if OkBind then
				return Col
			end
		end
		const _okDestroy = pcall(DestroyFn, Col)
		return nil
	end

	const function Sync()
		ClearGui()
		const IsALocal = (Root :: any).IsA
		if type(IsALocal) ~= "function" then
			return
		end
		const OkPlugin, IsPlugin = pcall(IsALocal, Root, "PluginGui")
		if OkPlugin and IsPlugin == true then
			const PluginGuiLocal = Root :: PluginGui
			ActiveGui = PluginGuiLocal
			RetainFocusWatcher(PluginGuiLocal)
			const OnBegan, OnEnded = MakePluginHandlers(PluginGuiLocal)
			const function BindChild(Descendant: Instance)
				ChildBound[Descendant] = true
				const BeganSig = (Descendant :: any).InputBegan
				if BeganSig ~= nil then
					ChildBegan[Descendant] = BeganSig:Connect(OnBegan)
				end
				const EndedSig = (Descendant :: any).InputEnded
				if EndedSig ~= nil then
					ChildEnded[Descendant] = EndedSig:Connect(OnEnded)
				end
			end
			const function AttachDescendant(Descendant: Instance)
				if not ChildBound[Descendant] and ShouldBindPluginDescendant(Descendant, PluginGuiLocal) then
					BindChild(Descendant)
				end
			end
			const function DetachDescendant(Descendant: Instance)
				if ChildBound[Descendant] then
					ChildBound[Descendant] = nil
					const Bc = ChildBegan[Descendant]
					if Bc ~= nil then
						ChildBegan[Descendant] = nil
						Bc:Disconnect()
					end
					const Ec = ChildEnded[Descendant]
					if Ec ~= nil then
						ChildEnded[Descendant] = nil
						Ec:Disconnect()
					end
				end
			end
			const function UnwatchInputSink(Descendant: Instance)
				const Sc = ChildSinkConn[Descendant]
				if Sc ~= nil then
					ChildSinkConn[Descendant] = nil
					Sc:Disconnect()
				end
			end
			const function WatchInputSink(Descendant: Instance)
				if SINK_NONE == nil or ChildSinkConn[Descendant] ~= nil or not IsGuiObject(Descendant) then
					return
				end
				const D: any = Descendant
				if game ~= nil and typeof(Descendant) == "Instance" then
					if Descendant:IsA("GuiButton") or Descendant:IsA("TextBox") then
						return
					end
				else
					const DIsA = D.IsA
					if type(DIsA) == "function" then
						const OkBtn, IsBtn = pcall(DIsA, D, "GuiButton")
						if OkBtn and IsBtn == true then
							return
						end
						const OkBox, IsBox = pcall(DIsA, D, "TextBox")
						if OkBox and IsBox == true then
							return
						end
					end
				end
				const OkGetSig, GetSig = ReadProp(D, "GetPropertyChangedSignal")
				if not (OkGetSig and type(GetSig) == "function") then
					return
				end
				const OkSig, SignalValue = pcall(GetSig, D, "InputSink")
				if not (OkSig and SignalValue ~= nil) then
					return
				end
				ChildSinkConn[Descendant] = SignalValue:Connect(function()
					if not IsInsidePluginGui(Descendant, PluginGuiLocal) then
						UnwatchInputSink(Descendant)
						DetachDescendant(Descendant)
					elseif ShouldBindPluginDescendant(Descendant, PluginGuiLocal) then
						AttachDescendant(Descendant)
					else
						DetachDescendant(Descendant)
					end
				end)
			end
			const GetDesc: any = (PluginGuiLocal :: any).GetDescendants
			const GetChildrenLocal: any = (PluginGuiLocal :: any).GetChildren
			const Descendants: { Instance } = if type(GetDesc) == "function"
				then (GetDesc :: (any) -> { Instance })(PluginGuiLocal)
				elseif type(GetChildrenLocal) == "function" then (GetChildrenLocal :: (any) -> { Instance })(
					PluginGuiLocal
				)
				else {}
			for Index = 1, #Descendants do
				const Descendant = Descendants[Index]
				AttachDescendant(Descendant)
				WatchInputSink(Descendant)
			end
			const function HandleCollectionRemoved(Descendant: Instance)
				if not IsInsidePluginGui(Descendant, PluginGuiLocal) then
					UnwatchInputSink(Descendant)
					DetachDescendant(Descendant)
				elseif not ShouldBindPluginDescendant(Descendant, PluginGuiLocal) then
					DetachDescendant(Descendant)
				end
			end
			ActiveCollection = AttachPluginCollection(PluginGuiLocal, AttachDescendant, HandleCollectionRemoved)
			const function AttachDirectChild(Child: Instance)
				if not ChildBound[Child] and IsGuiObject(Child) then
					BindChild(Child)
				end
				WatchInputSink(Child)
			end
			const function AttachInputSinkDescendant(Descendant: Instance)
				if not ChildBound[Descendant] and IsGuiObject(Descendant) and HasActiveInputSink(Descendant) then
					BindChild(Descendant)
				end
				WatchInputSink(Descendant)
			end
			const function AttachFallbackDescendant(Descendant: Instance)
				AttachDescendant(Descendant)
				WatchInputSink(Descendant)
			end
			const function RemoveDescendant(Descendant: Instance)
				UnwatchInputSink(Descendant)
				DetachDescendant(Descendant)
			end
			const HasDescendantAdded = (PluginGuiLocal :: any).DescendantAdded ~= nil
			const HasDescendantRemoving = (PluginGuiLocal :: any).DescendantRemoving ~= nil
			const HasChildAdded = (PluginGuiLocal :: any).ChildAdded ~= nil
			const HasChildRemoved = (PluginGuiLocal :: any).ChildRemoved ~= nil
			if HasDescendantAdded then
				Conns[#Conns + 1] = PluginGuiLocal.DescendantAdded:Connect(
					if ActiveCollection ~= nil then AttachInputSinkDescendant else AttachFallbackDescendant
				)
				if HasDescendantRemoving then
					Conns[#Conns + 1] = PluginGuiLocal.DescendantRemoving:Connect(RemoveDescendant)
				end
			end
			if HasChildAdded and (ActiveCollection ~= nil or not HasDescendantAdded) then
				Conns[#Conns + 1] = PluginGuiLocal.ChildAdded:Connect(AttachDirectChild)
			end
			if HasChildRemoved then
				if ActiveCollection ~= nil or HasDescendantRemoving then
					Conns[#Conns + 1] = PluginGuiLocal.ChildRemoved:Connect(function(Child: Instance)
						const Inside = IsInsidePluginGui(Child, PluginGuiLocal)
						if not Inside then
							UnwatchInputSink(Child)
						end
						if
							ChildBound[Child] and (not Inside or not ShouldBindPluginDescendant(Child, PluginGuiLocal))
						then
							DetachDescendant(Child)
						end
					end)
				else
					Conns[#Conns + 1] = PluginGuiLocal.ChildRemoved:Connect(RemoveDescendant)
				end
			end
		else
			const OkGui, IsGui = pcall(IsALocal, Root, "GuiObject")
			if OkGui and IsGui == true then
				const FindAncestor: any = (Root :: any).FindFirstAncestorWhichIsA
				if type(FindAncestor) == "function" then
					const OkAnc, PluginGuiLocal = pcall(FindAncestor :: (any, string) -> any, Root, "PluginGui")
					if OkAnc and PluginGuiLocal ~= nil then
						ActiveGui = PluginGuiLocal
						RetainFocusWatcher(PluginGuiLocal)
						const OnBegan, OnEnded = MakePluginHandlers(PluginGuiLocal)
						const BeganSig = (Root :: any).InputBegan
						if BeganSig ~= nil then
							Conns[#Conns + 1] = BeganSig:Connect(OnBegan)
						end
						const EndedSig = (Root :: any).InputEnded
						if EndedSig ~= nil then
							Conns[#Conns + 1] = EndedSig:Connect(OnEnded)
						end
					end
				end
			end
		end
	end

	Sync()
	const AncestrySig = (Root :: any).AncestryChanged
	local AncestryConn = if AncestrySig ~= nil then AncestrySig:Connect(Sync) else nil
	return function()
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		ClearGui()
	end
end

const function GetUIS(): any
	return if UisOverride ~= nil then UisOverride else GetServiceLocal("UserInputService")
end

const function SyncListeners()
	const ActiveLocal = HasInputListeners()
	if ActiveLocal then
		const Uis = GetUIS()
		if Uis ~= nil then
			if #BeganListeners.Items > 0 and UisBeganConn == nil then
				const SignalValue = Uis.InputBegan
				if SignalValue ~= nil then
					UisBeganConn = SignalValue:Connect(function(InputLocal: InputObject, Processed: boolean)
						DispatchBegan(InputLocal, Processed, nil)
					end)
				end
			elseif #BeganListeners.Items == 0 and UisBeganConn ~= nil then
				UisBeganConn:Disconnect()
				UisBeganConn = nil
			end
			if #EndedListeners.Items > 0 and UisEndedConn == nil then
				const SignalValue = Uis.InputEnded
				if SignalValue ~= nil then
					UisEndedConn = SignalValue:Connect(function(InputLocal: InputObject, Processed: boolean)
						DispatchEnded(InputLocal, Processed, nil)
					end)
				end
			elseif #EndedListeners.Items == 0 and UisEndedConn ~= nil then
				UisEndedConn:Disconnect()
				UisEndedConn = nil
			end
			if #FocusLostListeners.Items > 0 and UisFocusConn == nil then
				const SignalValue = Uis.WindowFocusReleased
				if SignalValue ~= nil then
					UisFocusConn = SignalValue:Connect(function()
						DispatchFocusReleased(nil)
					end)
				end
			elseif #FocusLostListeners.Items == 0 and UisFocusConn ~= nil then
				UisFocusConn:Disconnect()
				UisFocusConn = nil
			end
		end
	else
		if UisBeganConn ~= nil then
			UisBeganConn:Disconnect()
			UisBeganConn = nil
		end
		if UisEndedConn ~= nil then
			UisEndedConn:Disconnect()
			UisEndedConn = nil
		end
		if UisFocusConn ~= nil then
			UisFocusConn:Disconnect()
			UisFocusConn = nil
		end
	end
end

const function DropRoot(Root: Instance)
	const Entry = RootEntries[Root]
	if Entry == nil then
		return
	end
	RootEntries[Root] = nil
	if Entry.Destroying ~= nil then
		Entry.Destroying:Disconnect()
		Entry.Destroying = nil
	end
	if Entry.Stop ~= nil then
		Entry.Stop()
		Entry.Stop = nil
	end
	const IsALocal: any = (Root :: any).IsA
	if type(IsALocal) == "function" and (IsALocal :: (any, string) -> boolean)(Root, "PluginGui") then
		DownKeys[Root :: PluginGui] = nil
	end
end

const function Subscribe<T>(List: ListenerList<T>, Callback: T, OnSync: () -> ()): () -> ()
	if List.Locked then
		List.Items = table.clone(List.Items)
		List.Locked = false
	end
	const Items = List.Items
	const Idx = #Items + 1
	const Entry: ListenerEntry<T> = { Fn = Callback, Active = true, Index = Idx }
	Items[Idx] = Entry
	OnSync()
	const function Unsubscribe()
		if not Entry.Active then
			return
		end
		Entry.Active = false
		if List.Locked then
			List.Items = table.clone(List.Items)
			List.Locked = false
		end
		const Cur = List.Items
		const RemoveIdx = Entry.Index
		const Last = #Cur
		if RemoveIdx > 0 and RemoveIdx <= Last and Cur[RemoveIdx] == Entry then
			if RemoveIdx ~= Last then
				const Tail = Cur[Last]
				Cur[RemoveIdx] = Tail
				Tail.Index = RemoveIdx
			end
			Cur[Last] = nil
		end
		Entry.Index = 0
		OnSync()
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Unsubscribe)
	end
	return Unsubscribe
end

const function SyncSelected()
	if #SelectedListeners.Items > 0 then
		if SelectedConn == nil then
			const GuiServiceLocal = GetServiceLocal("GuiService")
			if GuiServiceLocal ~= nil then
				LastSelected = GuiServiceLocal.SelectedObject
				SelectedConn = GuiServiceLocal:GetPropertyChangedSignal("SelectedObject"):Connect(function()
					const Now = GuiServiceLocal.SelectedObject
					const Previous = LastSelected
					if Now ~= Previous then
						LastSelected = Now
						DispatchSelected(Now, Previous)
					end
				end)
			end
		end
	elseif SelectedConn ~= nil then
		SelectedConn:Disconnect()
		SelectedConn = nil
		LastSelected = nil
	end
end

const function DisconnectBoxConns()
	for _, Connection in BoxConns do
		Connection:Disconnect()
	end
	table.clear(BoxConns)
end

const function DisconnectChatFocusBar()
	if ChatFocusConn ~= nil then
		ChatFocusConn:Disconnect()
		ChatFocusConn = nil
	end
	ChatFocusWatchedBar = nil
end

const function DisconnectChatConns()
	DisconnectChatFocusBar()
	for _, Connection in ChatConns do
		Connection:Disconnect()
	end
	table.clear(ChatConns)
	ChatWatchedSvc = nil
end

const function SeedChatFocusedState(Focused: boolean)
	LastChatFocused = Focused
	ChatFocusedSignal:Set(Focused)
end

const function SetChatFocusedState(Focused: boolean)
	ChatFocusedSignal:Set(Focused)
	if Focused ~= LastChatFocused then
		LastChatFocused = Focused
		DispatchChatFocus(Focused)
	end
end

const function ReadChatBarFocused(Bar: any): boolean
	if Bar == nil or Bar == false then
		return false
	end
	const Succeeded, Focused = ReadProp(Bar, "IsFocused")
	return Succeeded and Focused == true
end

const function WantsChatFocusWatch(): boolean
	return ChatFocusedObserved or #ChatFocusListeners.Items > 0
end

local SyncChatFocusState: (dispatchSwap: boolean) -> ()

const function SyncChatFocus()
	SyncChatFocusState(false)
end

const function EnsureChatConfig(): any
	if game == nil and ChatServiceOverride == nil then
		return nil
	end
	if
		ChatConfig == false
		or ChatConfig == nil
		or (typeof(ChatConfig) == "Instance" and (ChatConfig :: Instance).Parent == nil)
	then
		const Svc = if ChatServiceOverride ~= nil then ChatServiceOverride else GetServiceLocal("TextChatService")
		if Svc ~= nil then
			ChatConfig = Svc:FindFirstChildOfClass("ChatInputBarConfiguration")
			if ChatWatchedSvc ~= Svc then
				DisconnectChatConns()
				ChatWatchedSvc = Svc
				const AddedSig = (Svc :: any).ChildAdded
				if AddedSig ~= nil then
					ChatConns[#ChatConns + 1] = AddedSig:Connect(function(Child: Instance)
						if Child:IsA("ChatInputBarConfiguration") then
							ChatConfig = Child
							SyncChatFocusState(true)
						end
					end)
				end
				const RemovedSig = (Svc :: any).ChildRemoved
				if RemovedSig ~= nil then
					ChatConns[#ChatConns + 1] = RemovedSig:Connect(function(Child: Instance)
						if Child == ChatConfig then
							ChatConfig = Svc:FindFirstChildOfClass("ChatInputBarConfiguration")
							SyncChatFocusState(true)
						end
					end)
				end
			end
		else
			ChatConfig = false
		end
	end
	return if ChatConfig == false then nil else ChatConfig
end

SyncChatFocusState = function(DispatchSwap: boolean)
	if ChatFocusedOverride ~= nil then
		DisconnectChatFocusBar()
		ChatFocusWatching = WantsChatFocusWatch()
		SeedChatFocusedState(ChatFocusedOverride)
		return
	end
	if not WantsChatFocusWatch() then
		DisconnectChatFocusBar()
		DisconnectChatConns()
		ChatConfig = false
		ChatFocusWatching = false
		SeedChatFocusedState(false)
		return
	end
	const WasWatching = ChatFocusWatching
	const PrevBar = ChatFocusWatchedBar
	ChatFocusWatching = true
	const Bar = EnsureChatConfig()
	if Bar ~= ChatFocusWatchedBar then
		DisconnectChatFocusBar()
		ChatFocusWatchedBar = Bar
		if Bar ~= nil then
			const GetSig = (Bar :: any).GetPropertyChangedSignal
			if type(GetSig) == "function" then
				const OkSig, SignalValue = pcall(GetSig, Bar, "IsFocused")
				if OkSig and SignalValue ~= nil then
					ChatFocusConn = SignalValue:Connect(function()
						if ChatFocusedOverride == nil then
							SetChatFocusedState(ReadChatBarFocused(Bar))
						end
					end)
				end
			end
		end
	end
	const Current = ReadChatBarFocused(Bar)
	if WasWatching and DispatchSwap then
		SetChatFocusedState(Current)
	elseif not WasWatching or Bar ~= PrevBar then
		SeedChatFocusedState(Current)
	end
end

const function ReadFocusedTextBox(): TextBox?
	if FocusedBoxOverride ~= nil then
		return FocusedBoxOverride
	end
	const Uis = GetUIS()
	if Uis ~= nil then
		const Succeeded, Focused = pcall(Uis.GetFocusedTextBox, Uis)
		if Succeeded then
			return Focused
		end
	end
	return nil
end

FocusedBoxSignal:OnObserved(function()
	FocusedBoxSignal:Set(ReadFocusedTextBox())
	const Uis = GetUIS()
	if Uis ~= nil then
		const FocusedConn: any = Uis.TextBoxFocused:Connect(function(Box: TextBox)
			if FocusedBoxOverride == nil then
				FocusedBoxSignal:Set(Box)
			end
		end)
		table.insert(BoxConns, FocusedConn)
		const ReleasedConn: any = Uis.TextBoxFocusReleased:Connect(function()
			if FocusedBoxOverride == nil then
				FocusedBoxSignal:Set(nil)
			end
		end)
		table.insert(BoxConns, ReleasedConn)
	end
end)

FocusedBoxSignal:OnUnobserved(function()
	DisconnectBoxConns()
	if FocusedBoxOverride == nil then
		FocusedBoxSignal:Set(nil)
	end
end)

ChatFocusedSignal:OnObserved(function()
	ChatFocusedObserved = true
	SyncChatFocus()
end)

ChatFocusedSignal:OnUnobserved(function()
	ChatFocusedObserved = false
	SyncChatFocus()
end)

const function IsChatInputFocused(): boolean
	if ChatFocusedOverride ~= nil then
		return ChatFocusedOverride
	end
	if game == nil and ChatServiceOverride == nil then
		return false
	end
	return ReadChatBarFocused(EnsureChatConfig())
end

const Input = {}

--[[
Read-only reactive node holding the currently focused `TextBox`, or `nil` when none is focused.
]]
Input.FocusedTextBox = FocusedBoxSignal :: Interfacer.Node<TextBox?>

--[[
Returns the currently focused `TextBox` synchronously, or `nil` when none is focused.
]]
function Input.FocusedTextBoxNow(): TextBox?
	return ReadFocusedTextBox()
end

const function IsEditableTextBox(Box: TextBox?): boolean
	if Box == nil then
		return false
	end
	const Succeeded, Editable = pcall(function()
		return (Box :: any).TextEditable
	end)
	return not Succeeded or Editable ~= false
end

const TypingOverrideSignal = Interfacer.WithOwner(nil, function(): Interfacer.State<boolean?>
	return Interfacer.Signal(nil :: boolean?)
end)

--[[
Read-only reactive node that is `true` while Roblox's `TextChatService` chat input bar has keyboard focus.
]]
Input.ChatFocused = ChatFocusedSignal :: Interfacer.Node<boolean>

--[[
Returns `true` synchronously while Roblox's `TextChatService` chat input bar has keyboard focus.
]]
function Input.ChatFocusedNow(): boolean
	return IsChatInputFocused()
end

--[[
Read-only reactive node that is `true` while an editable `TextBox` (`TextEditable ~= false`) or `TextChatService` chat
input bar has keyboard focus.
]]
Input.Typing = Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
	return Interfacer.Computed(function(): boolean
		const Override = TypingOverrideSignal:Get()
		if Override ~= nil then
			return Override
		end
		if IsEditableTextBox(Input.FocusedTextBox:Get()) then
			return true
		end
		return Input.ChatFocused:Get()
	end)
end)

--[[
Watches a `PluginGui` (or a `GuiObject` inside one) so `Input` receives its pointer/keyboard events and tracks held
keys per `PluginGui` until the returned unwatch function runs or the owning scope disposes.
]]
function Input.WatchPluginGui(Root: Instance): () -> ()
	if Root == nil then
		return Noop
	end
	const Entry = RootEntries[Root]
	if Entry == nil then
		const Created: RootEntry = { Count = 1, Stop = nil, Destroying = nil }
		const DestroySig = (Root :: any).Destroying
		if DestroySig ~= nil then
			const function OnDestroy()
				DropRoot(Root)
			end
			const OnceFn: any = DestroySig.Once
			Created.Destroying = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> any)(DestroySig, OnDestroy)
				else DestroySig:Connect(OnDestroy)
		end
		RootEntries[Root] = Created
		Created.Stop = WatchPluginInstance(Root)
	else
		Entry.Count += 1
	end
	local ActiveLocal = true
	const function Unwatch()
		if not ActiveLocal then
			return
		end
		ActiveLocal = false
		const Current = RootEntries[Root]
		if Current == nil then
			return
		end
		Current.Count -= 1
		if Current.Count <= 0 then
			DropRoot(Root)
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Unwatch)
	end
	return Unwatch
end

--[[
Subscribes `callback` to deduplicated `InputBegan` events from `UserInputService` and watched `PluginGui`s, returning an
unsubscribe function (automatically cleaned up with the caller's scope if present).
]]
function Input.OnInputBegan(Callback: InputCallback): () -> ()
	return Subscribe(BeganListeners, Callback, SyncListeners)
end

--[[
Subscribes `callback` to deduplicated `InputEnded` events from `UserInputService` and watched `PluginGui`s, returning an
unsubscribe function (automatically cleaned up with the caller's scope if present).
]]
function Input.OnInputEnded(Callback: InputCallback): () -> ()
	return Subscribe(EndedListeners, Callback, SyncListeners)
end

--[[
Subscribes `callback` to `WindowFocusReleased` from `UserInputService` (`source = nil`) and watched `PluginGui`s,
returning an unsubscribe function.
]]
function Input.OnWindowFocusReleased(Callback: FocusLostCallback): () -> ()
	return Subscribe(FocusLostListeners, Callback, SyncListeners)
end

--[[
Subscribes `callback` to `GuiService.SelectedObject` changes, passing `(selected, previous)` and returning an
unsubscribe function.
]]
function Input.OnSelectedChanged(Callback: SelectedCallback): () -> ()
	return Subscribe(SelectedListeners, Callback, SyncSelected)
end

--[[
Subscribes `callback` to `TextChatService` chat input focus changes, passing `focused` and returning an unsubscribe
function (automatically cleaned up with the caller's scope if present).
]]
function Input.OnChatFocusChanged(Callback: ChatFocusCallback): () -> ()
	return Subscribe(ChatFocusListeners, Callback, SyncChatFocus)
end

--[[
Returns `true` if `keyCode` is currently held in `pluginGui` (or in `UserInputService` when `pluginGui` is `nil`).
]]
function Input.IsKeyDown(KeyCodeLocal: Enum.KeyCode, PluginGuiLocal: PluginGui?): boolean
	if PluginGuiLocal ~= nil then
		const Map = DownKeys[PluginGuiLocal]
		return Map ~= nil and Map[KeyCodeLocal] == true
	end
	const Uis = GetUIS()
	if Uis == nil then
		return false
	end
	const Succeeded, Down = pcall(Uis.IsKeyDown, Uis, KeyCodeLocal)
	return Succeeded and Down == true
end

--[[
Returns `true` while an editable `TextBox` (`TextEditable ~= false`) or `TextChatService` chat input bar has keyboard
focus.
]]
function Input.IsTyping(): boolean
	if TypingOverride ~= nil then
		return TypingOverride
	end
	if IsEditableTextBox(ReadFocusedTextBox()) then
		return true
	end
	return IsChatInputFocused()
end

const function DeactivateListeners<T>(List: ListenerList<T>)
	for _, Entry in List.Items do
		Entry.Active = false
		Entry.Index = 0
	end
	table.clear(List.Items)
	List.Depth = 0
	List.Locked = false
end

const function Reset()
	ClearSlot.Cancel()
	ClearPending = false
	table.clear(SeenBegan)
	table.clear(SeenEnded)
	DeactivateListeners(BeganListeners)
	DeactivateListeners(EndedListeners)
	DeactivateListeners(FocusLostListeners)
	DeactivateListeners(SelectedListeners)
	DeactivateListeners(ChatFocusListeners)
	const Roots = {}
	for Root in RootEntries do
		table.insert(Roots, Root)
	end
	for _, Root in Roots do
		DropRoot(Root)
	end
	for _, Watcher in FocusWatchers do
		if Watcher.Conn ~= nil then
			Watcher.Conn:Disconnect()
		end
	end
	table.clear(FocusWatchers)
	table.clear(DownKeys)
	SyncListeners()
	SyncSelected()
	DisconnectBoxConns()
	DisconnectChatConns()
	TypingOverride = nil
	FocusedBoxOverride = nil
	UisOverride = nil
	ChatFocusedOverride = nil
	ChatServiceOverride = nil
	CollectionFactoryOverride = nil
	ChatConfig = false
	ChatFocusWatching = false
	LastChatFocused = false
	FocusedBoxSignal:Set(nil)
	ChatFocusedSignal:Set(false)
	TypingOverrideSignal:Set(nil)
end

Testing.Register("Input", {
	Reset = Reset,
	DispatchBegan = function(InputLocal: InputObject, Processed: boolean?, Source: PluginGui?)
		if Source ~= nil and IsKeyOrButtonInput(InputLocal) then
			local Map = DownKeys[Source]
			if Map == nil then
				Map = {}
				DownKeys[Source] = Map
			end
			Map[InputLocal.KeyCode] = true
		end
		DispatchBegan(InputLocal, Processed == true, Source)
	end,
	DispatchEnded = function(InputLocal: InputObject, Processed: boolean?, Source: PluginGui?)
		if Source ~= nil and IsKeyOrButtonInput(InputLocal) then
			const Map = DownKeys[Source]
			if Map ~= nil then
				Map[InputLocal.KeyCode] = nil
			end
		end
		DispatchEnded(InputLocal, Processed == true, Source)
	end,
	DispatchFocusReleased = DispatchFocusReleased,
	SetTyping = function(ValueLocal: boolean?)
		TypingOverride = ValueLocal
		TypingOverrideSignal:Set(ValueLocal)
	end,
	SetFocusedTextBox = function(Box: TextBox?)
		FocusedBoxOverride = Box
		FocusedBoxSignal:Set(Box)
	end,
	SetUserInputService = function(Svc: any)
		DisconnectBoxConns()
		UisOverride = Svc
		if FocusedBoxOverride == nil then
			FocusedBoxSignal:Set(nil)
		end
	end,
	SetChatFocused = function(Focused: boolean?)
		ChatFocusedOverride = Focused
		if Focused ~= nil then
			DisconnectChatFocusBar()
			SetChatFocusedState(Focused)
		else
			SyncChatFocusState(true)
		end
	end,
	SetTextChatService = function(Svc: any)
		DisconnectChatConns()
		ChatConfig = false
		ChatServiceOverride = Svc
		SyncChatFocus()
	end,
	SetCollectionFactory = function(Factory: ((query: string, root: Instance) -> any)?)
		CollectionFactoryOverride = Factory
	end,
	SetSelected = function(NextSelected: GuiObject?, PrevSelected: GuiObject?)
		const Previous = if PrevSelected ~= nil then PrevSelected else LastSelected
		LastSelected = NextSelected
		DispatchSelected(NextSelected, Previous)
	end,
})

return table.freeze(Input)
