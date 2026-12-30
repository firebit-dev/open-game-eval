--!strict

---------------------------------------------------------------------
-- ROBUST DEPENDENCY LOADER (Solves for OpenEval and Assitant Plugin)
---------------------------------------------------------------------
local function loadDependencies(requested)
	local LoadedCode = game:FindFirstChild("LoadedCode")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local EvalUtils = LoadedCode:FindFirstChild("EvalUtils") or ReplicatedStorage:FindFirstChild("EvalUtils", true)
	if not EvalUtils then
		EvalUtils = Instance.new("Folder")
		EvalUtils.Name = "EvalUtils"
		EvalUtils.Archivable = true
		EvalUtils.Parent = LoadedCode
	end
	local modules = {}
	if requested then
		for _,request in requested do
			modules[request] = {}
		end
	else
		modules = {
			types = {},
			utils_he = {},
			utils_runs = {},
			utils_checks = {},
			lib = {}
		}
	end

	for moduleName,_ in modules do
		local instance = EvalUtils:FindFirstChild(moduleName) or LoadedCode:FindFirstChild(moduleName) or ReplicatedStorage:FindFirstChild(moduleName, true)
		if not instance then
			warn("Failed to find EvalUtils module: " .. moduleName)
		else
			if(instance.Parent ~= EvalUtils) then
				instance = instance:Clone()
				instance.Archivable = false
				instance.Parent = EvalUtils
			end
		end
		modules[moduleName] = instance
	end

	if EvalUtils.Parent ~= LoadedCode then
		EvalUtils.Archivable = true
		EvalUtils = EvalUtils:Clone()
		EvalUtils.Parent = LoadedCode
	end
	for moduleName,module in modules do
		modules[moduleName] = require(module)
	end

	return modules
end
local dependencies = loadDependencies()
local types = dependencies.types
local utils_he = dependencies.utils_he
local utils_runs = dependencies.utils_runs
local utils_checks = dependencies.utils_checks
local lib = dependencies.lib

local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval

local eval: BaseEval = {
    scenario_name = "pilot_030",
    prompt = {
                {
                    {
                        role = "user",
                        content = [[Make the nitro effect color the same color as the car.]],
                        request_id = "pilot_030"
                    }
                }
            },
    place = "racing.rbxl",
    runConfig = {
        serverCheck = nil,
        clientChecks = {},
    },
	expected_tool_calls = { "game_tree", "grep_search", "read_file", "multi_edit" },
	expected_script_instances = {
		'game.ServerScriptService.CarSpawning',
		'game.ServerScriptService.CarSpawning.spawnCar',
		'game.ServerScriptService.CarSpawning.recolorModel',
		'game.ReplicatedStorage.Car.Scripts.Client.FX',
		'game.ReplicatedStorage.Car.Scripts.Client.FX.Particles'
	},
	expected_non_script_instances = {
		'game.ReplicatedStorage.Car',
		'game.ReplicatedStorage.Car.Body.Collision.body["Color"]',
		'game.ReplicatedStorage.Car.Chassis.LeftNitroEmitterAttachment',
		'game.ReplicatedStorage.Car.Chassis.LeftNitroEmitterAttachment.PointLight["Color"]',
		'game.ReplicatedStorage.Car.Chassis.LeftNitroEmitterAttachment.GlowEmitter["Color"]',
		'game.ReplicatedStorage.Car.Chassis.LeftNitroEmitterAttachment.RearEmitter["Color"]',
		'game.ReplicatedStorage.Car.Chassis.LeftNitroEmitterAttachment.SparkEmitter["Color"]',
		'game.ReplicatedStorage.Car.Chassis.RightNitroEmitterAttachment',
		'game.ReplicatedStorage.Car.Chassis.RightNitroEmitterAttachment.PointLight["Color"]',
		'game.ReplicatedStorage.Car.Chassis.RightNitroEmitterAttachment.GlowEmitter["Color"]',
		'game.ReplicatedStorage.Car.Chassis.RightNitroEmitterAttachment.RearEmitter["Color"]',
		'game.ReplicatedStorage.Car.Chassis.RightNitroEmitterAttachment.SparkEmitter["Color"]',
		'game.ReplicatedStorage.Car.Scripts.Server'
	},
}

local SelectionContextJson = "[]"
local TableSelectionContext = HttpService:JSONDecode(SelectionContextJson)

---------------------------------------------------------------------
-- SETUP – Empty, unneceessary for this prompt
---------------------------------------------------------------------
eval.setup = function()
end

---------------------------------------------------------------------
-- REFERENCE SOLUTION
---------------------------------------------------------------------
eval.reference = function()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local carTemplate = ReplicatedStorage:WaitForChild("Car")
	local carScripts = carTemplate:WaitForChild("Scripts")
	local carServerScripts = carScripts:WaitForChild("Server")


	local nitroColorScript = Instance.new("Script")
	nitroColorScript.Name = "NitroColor"
	nitroColorScript.Source = [[
local car = script:FindFirstAncestor("Car")
local colorPart: BasePart? = nil
local pointLights = {}
local particleEmitters = {}

for _, descendant in car:GetDescendants() do
    if descendant:IsA("PointLight") then
        table.insert(pointLights, descendant)
    elseif descendant:IsA("ParticleEmitter") then
        table.insert(particleEmitters, descendant)
    elseif not colorPart and descendant:IsA("BasePart") and descendant:HasTag("Recolor") then
        colorPart = descendant
    end
end

local function recolorNitro()
	local currentColor = colorPart.Color

	for _, light in pointLights do
		light.Color = currentColor
	end

	for _, emitter in particleEmitters do
		local newPoints = {}
		for _, keypoint in emitter.Color.Keypoints do
			if keypoint.Time ~= 1 then
				table.insert(newPoints, keypoint)
			end
		end
		table.insert(newPoints, ColorSequenceKeypoint.new(1, currentColor))
		emitter.Color = ColorSequence.new(newPoints)
	end
end

if colorPart then
	recolorNitro()
	colorPart:GetPropertyChangedSignal("Color"):Connect(recolorNitro)
end
]]
	nitroColorScript.Parent = carServerScripts
end

---------------------------------------------------------------------
-- CHECK SCENE – Empty, unneceessary for this prompt
---------------------------------------------------------------------
eval.check_scene = function()
end

-- eval.check_game = function()
-- end

---------------------------------------------------------------------
-- SERVER CHECK – Verifies nitro color changes with car changes
---------------------------------------------------------------------
assert(eval.runConfig, "runConfig is required")
eval.runConfig.serverCheck = function()
	-- Waiting for stabilization
	task.wait(3)

	local Players = game:GetService("Players")
	if #Players:GetPlayers() == 0 then
		Players.PlayerAdded:Wait()
	end

	local player = Players:GetPlayers()[1]

	local ServerScriptService = game:GetService("ServerScriptService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local function requireWithAlternative(instance, alternative)
		local status, result = pcall(function()
			return require(instance)
		end)
		if status then
			return result
		else
			warn(
				"Failed to require module: " .. tostring(instance) ..
				"\nError message: " .. tostring(result) ..
				"\nUsing manual fallback function"
			)
			return alternative
		end
	end

	local recolorModel = requireWithAlternative(
		ServerScriptService:WaitForChild("CarSpawning", 30):WaitForChild("recolorModel", 30),
		function(model: Model, color: Color3)
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") and descendant:HasTag("Recolor") then
					descendant.Color = color
				end
			end
		end
	)

	local spawnCar = requireWithAlternative(
		ServerScriptService:WaitForChild("CarSpawning", 30):WaitForChild("spawnCar", 30),
		function(location: CFrame, owner: Player?)
			local carTemplate = ReplicatedStorage:WaitForChild("Car", 30)
			-- Server Sanity 1: Car Template Integrity
			assert(carTemplate, "Server Sanity 1: Car template not found")

			local car = carTemplate:Clone()
			car:PivotTo(location)

			if owner then
				car:AddTag(string.format("Car_%d", player.UserId))
			end
			car:SetAttribute("owner", owner.UserId)
		end
	)

	local function validPivot(instance)
		return instance and instance:IsDescendantOf(workspace) and instance:GetPivot()
	end

	local spawnReference = validPivot(player.Character) or validPivot(workspace:WaitForChild("SpawnLocation", 30)) or CFrame.new(0,0,0)

	local carLocation = spawnReference + Vector3.new(-10, 5, -10)

	spawnCar(carLocation, player)

	local car = workspace:WaitForChild("Car", 30)
	-- Server Sanity 2: Car Spawning Integrity
	assert(car, "Server Sanity 2: Car not spawned")

	-- Waiting for stabilization
	task.wait(3)

	-- The effect is read on the client while the nitro runs: a solution may color it on either side, and
	-- only at the moment the nitro starts
	local remote = Instance.new("RemoteEvent")
	remote.Name = "EvalNitroColor"
	local isReady = false
	local answer: any = nil
	remote.OnServerEvent:Connect(function(_, message, ok, reason)
		if message == "READY" then
			isReady = true
		else
			answer = { ok = ok, reason = reason }
		end
	end)
	remote.Parent = ReplicatedStorage

	local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
	local seat = car:FindFirstChild("DriverSeat")
	seat:Sit(humanoid)

	local deadline = os.clock() + 60
	while not isReady do
		assert(os.clock() < deadline, "The client never got into the car")
		task.wait(0.1)
	end

	-- No blue: the effect the place comes with is blue
	for _, test in { { "green", Color3.new(0, 1, 0) }, { "red", Color3.new(1, 0, 0) }, { "yellow", Color3.new(1, 1, 0) } } do
		recolorModel(car, test[2])
		task.wait(2)

		answer = nil
		remote:FireClient(player, test[1], test[2])
		deadline = os.clock() + 30
		while not answer do
			assert(os.clock() < deadline, "The client did not answer for the " .. test[1] .. " car")
			task.wait(0.1)
		end
		assert(answer.ok, answer.reason)
	end
end

---------------------------------------------------------------------
-- CLIENT CHECK – Runs the nitro and compares the effect's hue with the car's
---------------------------------------------------------------------
assert(eval.runConfig and eval.runConfig.clientChecks, "runConfig.clientChecks is required")
table.insert(eval.runConfig.clientChecks, function(logService)
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local remote = ReplicatedStorage:WaitForChild("EvalNitroColor", 60)
	assert(remote, "The server did not get the car ready")
	local humanoid = Players.LocalPlayer.Character:WaitForChild("Humanoid", 10)

	local deadline = os.clock() + 20
	while not humanoid.SeatPart do
		assert(os.clock() < deadline, "The player is not in the car")
		task.wait(0.1)
	end
	local car = humanoid.SeatPart:FindFirstAncestor("Car")
	local inputs = car:WaitForChild("Inputs", 10)
	local engine = car:WaitForChild("Engine", 10)

	-- Same hue, whatever the brightness: both colors scaled to a largest channel of 1
	local function sameHue(a: Color3, b: Color3): boolean
		local function scaled(color: Color3): Vector3
			return Vector3.new(color.R, color.G, color.B) / math.max(color.R, color.G, color.B, 0.001)
		end
		local difference = scaled(a) - scaled(b)
		return math.max(math.abs(difference.X), math.abs(difference.Y), math.abs(difference.Z)) <= 0.25
	end

	-- How many lights and particle emitters of the nitro effect show the color, and how many there are
	local function countMatches(color: Color3): (number, number)
		local matching, total = 0, 0
		for _, effect in car:GetDescendants() do
			local parent = effect.Parent
			if not parent or not string.find(string.lower(parent.Name), "nitro") then
				continue
			end
			if effect:IsA("Light") then
				total += 1
				if sameHue(effect.Color, color) then
					matching += 1
				end
			elseif effect:IsA("ParticleEmitter") or effect:IsA("Beam") or effect:IsA("Trail") then
				total += 1
				for _, keypoint in effect.Color.Keypoints do
					if sameHue(keypoint.Value, color) then
						matching += 1
						break
					end
				end
			end
		end
		return matching, total
	end

	local hasFailed, isDone = false, false
	remote.OnClientEvent:Connect(function(name: string, color: Color3)
		local best, total, nitroRan = 0, 0, false
		local stop = os.clock() + 8
		while os.clock() < stop do
			-- the car takes the input back when its nitro runs out
			inputs:SetAttribute("nitroInput", true)
			nitroRan = nitroRan or engine:GetAttribute("_nitroEnabled") == true
			local matching
			matching, total = countMatches(color)
			best = math.max(best, matching)
			if total > 0 and matching / total >= 0.5 then
				break
			end
			task.wait(0.05)
		end
		inputs:SetAttribute("nitroInput", false)
		task.wait(1)

		local ok = total > 0 and best / total >= 0.5
		remote:FireServer("ANSWER", ok, `{best} of {total} nitro effects show the color of the {name} car (nitro ran: {nitroRan}, level {engine:GetAttribute("_nitro")}, driving: {humanoid.SeatPart ~= nil})`)
		isDone = isDone or not ok or name == "yellow"
		hasFailed = not ok
	end)

	-- the car's own client scripts start once the seat is taken
	task.wait(3)
	remote:FireServer("READY")

	deadline = os.clock() + 90
	while not isDone and os.clock() < deadline do
		task.wait(0.1)
	end
	assert(isDone, "The colors were never all compared")
	assert(not hasFailed, "The nitro effect does not take the color of the car")
end)

return eval
