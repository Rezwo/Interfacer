--!strict
const Sync = require(game:GetService("ReplicatedStorage").Interfacer).Sync
const Player = game:GetService("Players").LocalPlayer
const Stage = Sync("Stage", "")
const Identity = Sync("Identity", "")
const Done = Sync("Done", false)
const function Await(Description: string, Check: () -> boolean)
	const Deadline = os.clock() + 60
	repeat
		task.wait()
		assert(os.clock() < Deadline, Description)
	until Check()
end
Await("initial snapshot", function()
	return Sync.Ready:Get() and Stage:Get() == "ready"
end)
assert(Identity:Get() == "")
Identity:Set("accept")
Sync.Flush()
Await("server replacement", function()
	return Identity:Get() == Player.Name
end)
Identity:Set("reject")
assert(Identity:Get() == "reject")
Sync.Flush()
Await("rollback", function()
	return Identity:Get() == Player.Name
end)
Done:Set(true)
Sync.Flush()
Await("both clients finished", function()
	return Stage:Get() == "passed"
end)
assert(Identity:Get() == Player.Name)
print("SYNC CLIENT PASS", Player.Name)
