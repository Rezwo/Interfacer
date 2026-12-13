--!strict
const Sync = require(game:GetService("ReplicatedStorage").Interfacer).Sync
const Players = game:GetService("Players")
const Stage = Sync("Stage", "joining")
const Identity = Sync("Identity", "", function(Player: Player, Input: unknown): (boolean, string?)
	if Input == "accept" then
		return true, Player.Name
	end
	return false, nil
end)
const Done = Sync("Done", false, function(_: Player, Input: unknown)
	return Input == true
end)
const Deadline = os.clock() + 90
repeat
	task.wait()
	assert(os.clock() < Deadline, "Start a server with two clients")
until #Players:GetPlayers() >= 2
const Clients = Players:GetPlayers()
Stage:Set("ready")
Sync.Flush()
for _, Player in Clients do
	repeat
		task.wait()
		assert(os.clock() < Deadline, "Missing client acknowledgement for " .. Player.Name)
	until Done:Of(Player):Get()
	assert(Identity:Of(Player):Get() == Player.Name)
end
assert(Identity:Get() == "" and not Done:Get())
Stage:Set("passed")
Sync.Flush()
print("SYNC SERVER PASS", #Clients)
