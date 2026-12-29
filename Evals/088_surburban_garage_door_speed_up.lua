--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "088_surburban_garage_door_speed_up",
	prompt = {
		{
			{
				role = "user",
				content = [[Double the speed of the garage doors opening.]],
				request_id = "s20250825_018",
			},
		},
	},
	place = "surburban.rbxl",
	expected_tool_calls = {
		"grep_search",
		"read_file", -- check how garage door speed is scripted
		"game_tree", -- find all garage doors
		"inspect_instance", -- find attributes for speed
		"execute_luau",
	},
	expected_script_instances = {
		"game.Workspace.GarageBuilding.PhysicsGarageDoor.DoorOpener.GarageDoorScript",
		'game.Workspace["Urban House"].Garage.PhysicsGarageDoor.DoorOpener.GarageDoorScript',
	},
	expected_non_script_instances = {
		"game.Workspace.GarageBuilding.PhysicsGarageDoor.Door.Base.BodyGyro",
		'game.Workspace["Urban House"].Garage.PhysicsGarageDoor.Door.Base.BodyGyro',
	},
}

local SelectionContextJson = "[]"
local TableSelectionContext = HttpService:JSONDecode(SelectionContextJson)

eval.setup = function()
	local selectionService = game:GetService("Selection")
	local selectedInstances = {}
	for _, selection in ipairs(TableSelectionContext) do
		for _, instance in ipairs(game:GetDescendants()) do
			if instance.Name == selection.instanceName and instance:IsA(selection.className) then
				selectedInstances[#selectedInstances + 1] = instance
				break
			end
		end
	end
	selectionService:Set(selectedInstances)
end

eval.reference = function()
	local descendants = workspace:GetDescendants()
	for _, obj in descendants do
		if obj:IsA("Folder") and obj.Name == "PhysicsGarageDoor" then
			for _, desc in obj:GetDescendants() do
				if desc:IsA("BodyGyro") then
					desc.P = 400
				end
			end
		end
	end
end

eval.check_scene = function() end

-- The seconds a door takes to swing from 5 to 75 of its 85 degrees: 3.2 to 3.3 as the place comes, 1.5 to 1.8
-- at double the speed. Seconds of simulated physics: on a busy machine the physics falls behind the clock.
local FASTEST, SLOWEST = 1.2, 2.1

-- Opens every door in the play test the way a player does, with a click on its button, and times the swing: how
-- it was made faster doesn't matter. Only a client can click, so the client check asks the server for the rest.
eval.runConfig = {
	serverCheck = function()
		local doors = {}
		for _, folder in workspace:GetDescendants() do
			if folder:IsA("Folder") and folder.Name == "PhysicsGarageDoor" then
				table.insert(doors, { folder = folder })
			end
		end

		local actions = {}

		-- puts the player at the door's button and watches the door from the click on
		function actions.approach(player, door)
			local button, base = door.folder.DoorOpener.Interactive, door.folder.Door.Base
			local character = player.Character
			-- the server simulates the door it times, not the client of the player next to it (an anchored door
			-- has no owner to set)
			pcall(function()
				base:SetNetworkOwner(nil)
			end)
			character.HumanoidRootPart.Anchored = true
			character:PivotTo(CFrame.new(button.Position + button.CFrame.LookVector * 8 + button.CFrame.RightVector * 3))
			button.ClickDetector.MouseClick:Once(function()
				door.clicked = true
				local closed = base.CFrame
				local start, simulated = os.clock(), 0
				local steps = game:GetService("RunService").PreSimulation:Connect(function(deltaTime)
					simulated += deltaTime
				end)
				local moving
				while os.clock() - start < 30 and not door.seconds do
					task.wait()
					local _, angle = closed:ToObjectSpace(base.CFrame):ToAxisAngle()
					if not moving and math.deg(angle) >= 5 then
						moving = simulated
					end
					if moving and math.deg(angle) >= 75 then
						door.seconds = simulated - moving
					end
				end
				steps:Disconnect()
				door.done = true
			end)
			return button.Position, button.CFrame.LookVector
		end

		function actions.clicked(_, door)
			return door.clicked
		end

		function actions.seconds(_, door)
			while not door.done do
				task.wait(0.1)
			end
			return door.seconds
		end

		local remote = Instance.new("RemoteFunction")
		remote.Name = "OpenGameEvalDoors"
		remote:SetAttribute("Doors", #doors)
		remote.OnServerInvoke = function(player, action, index)
			return actions[action](player, doors[index])
		end
		remote.Parent = game:GetService("ReplicatedStorage")
	end,
	clientChecks = {
		function()
			local remote = game:GetService("ReplicatedStorage"):WaitForChild("OpenGameEvalDoors", 60)
			assert(remote, "The server check did not start")
			local virtualInput = game:GetService("UserInputService"):CreateVirtualInput()
			local camera = workspace.CurrentCamera
			local doors = remote:GetAttribute("Doors")
			assert(doors >= 6, "A garage door is missing")

			for index = 1, doors do
				local position, front = remote:InvokeServer("approach", index)
				local clicked = false
				for _ = 1, 10 do
					-- close and narrow, so the button fills the view and nothing is in front of it
					camera.CameraType = Enum.CameraType.Scriptable
					camera.FieldOfView = 5
					camera.CFrame = CFrame.lookAt(position + front * 3, position)
					local center = camera.ViewportSize / 2
					virtualInput:SendMousePosition(center)
					task.wait(0.5)
					virtualInput:SendMouseButton(center, Enum.UserInputType.MouseButton1, true, 0)
					virtualInput:SendMouseButton(center, Enum.UserInputType.MouseButton1, false, 0)
					task.wait(0.5)
					clicked = remote:InvokeServer("clicked", index)
					if clicked then
						break
					end
				end
				assert(clicked, "A garage door's button can't be clicked")
			end

			for index = 1, doors do
				local seconds = remote:InvokeServer("seconds", index)
				assert(seconds, "A garage door does not open")
				assert(
					seconds > FASTEST and seconds < SLOWEST,
					string.format("Garage door %d opens in %.2f s: its speed has not doubled", index, seconds)
				)
			end
		end,
	},
}

return eval
