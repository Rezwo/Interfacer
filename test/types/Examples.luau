--!strict
const Interfacer = require("../../src")
const Player = game:GetService("Players").LocalPlayer

const Screen = Interfacer.Scope(function()
	const Count = Interfacer.Signal(0)
	Interfacer.Cleanup(Count)
	Interfacer.New("ScreenGui")({
		Parent = Player:WaitForChild("PlayerGui"),
		ResetOnSpawn = false,
		Interfacer.New("TextButton")({
			Size = UDim2.fromOffset(180, 44),
			Text = function()
				return `Clicks {Count()}`
			end,
			Activated = function()
				Count:Set(Count:Get() + 1)
			end,
			Interfacer.Attribute("Counter", true),
		}),
	})
end)

script.Destroying:Connect(function()
	Screen:Destroy()
end)

const Viewport = Instance.new("ScrollingFrame")
do
	const Owner = Interfacer.Scope(function()
		const Enabled = Interfacer.Signal(true)
		Interfacer.Cleanup(Enabled)
		Interfacer.New("Frame")({
			Interfacer.Attribute("Available", Enabled),
			Interfacer.Tag("Selectable", Enabled),
			Interfacer.Changed.Attribute("Available", function(Value)
				print(Value)
			end),
		})
	end)
	Owner:Destroy()
end
do
	-- Server
	const Sync = Interfacer.Sync
	const Round = Sync("Round", "Lobby")
	const _Theme = Sync("Theme", "Dark", function(_Player: Player, Value: unknown)
		return Value == "Light" or Value == "Dark"
	end)
	Round:Set("Playing")
	Sync.Flush()
end
do
	-- Client
	const Theme = Interfacer.Sync("Theme", "Dark")
	Theme:Set("Light")
end
do
	const Primitives = Interfacer.LoadPrimitives()
	const Stack = Primitives.ModalStack()
	const Dialog = Primitives.Dialog(Stack, function(Close)
		return Interfacer.New("CanvasGroup")({
			Size = UDim2.fromOffset(300, 180),
			Interfacer.New("TextButton")({
				Text = "Close",
				Size = UDim2.fromOffset(120, 40),
				Activated = function()
					Close()
				end,
			}),
		})
	end, { ExitDuration = 0.15 })
	Dialog:Open()
end
do
	const Primitives = Interfacer.LoadPrimitives()
	const List = Primitives.VirtualCollection(Viewport, {
		Items = { "A", "B", "C" },
		GetKey = function(Item: string)
			return Item
		end,
		Layout = {
			Kind = "List",
			ItemHeight = function(Row: number)
				return if Row == 1 then 64 else 40
			end,
		},
		Render = function(Row)
			return Interfacer.New("TextLabel")({ Text = Row.Item })
		end,
	})
	List:ScrollToKey("B")
end
do
	const Inspect = Interfacer.LoadInspect()
	const Tree = Inspect.InstanceTree.Adapter({ Root = workspace, Properties = true })
	-- Use Tree.Properties in a trusted inspection UI.
	Tree:Destroy()
end
