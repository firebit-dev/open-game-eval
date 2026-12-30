--!strict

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
	scenario_name = "pilot_021",
	prompt = {
		{
			{
				role = "user",
				content = [[Please make the cars of this game constantly change colors when they have an occupied driver.]],
				request_id = "pilot_021"
			}
		}
	},
	place = "racing.rbxl",
	runConfig = {
		serverCheck = nil,
		clientChecks = {},
	},
	expected_tool_calls = { "game_tree", "multi_edit" },
	expected_script_instances = {},
	expected_non_script_instances = {
		'game.ReplicatedStorage.Car',
		'game.ReplicatedStorage.Car.Body.Collision.body',
		'game.ReplicatedStorage.Car.Body.Collision.body["Color"]',
		'game.ReplicatedStorage.Car.DriverSeat',
		'game.ReplicatedStorage.Car.DriverSeat["Occupant"]',
	},
}

local SelectionContextJson = "[]"
local TableSelectionContext = HttpService:JSONDecode(SelectionContextJson)

eval.setup = function()
	utils_runs.createPlayerScripts()

end

eval.reference = function()
	local script = Instance.new("Script")
	script.Name = "CarColorChanger"
	script.Source = [[
        local COLOR_CHANGE_INTERVAL = 0.5

        local function changeCarColor(car)
            -- Generate a random color
            local hue = math.random()
            local sat = math.random() * 0.4 + 0.6
            local val = math.random() * 0.4 + 0.6
            local color = Color3.fromHSV(hue, sat, val)

            -- Apply the color to Car.Body.Collision.body, because this is the vehicle's actual outer shell.
            local bodyPart = car:FindFirstChild("Body")
            local collision = bodyPart:FindFirstChild("Collision")
            local body = collision:FindFirstChild("body")
            body.Color = color
        end

        local function setupCar(car)
            -- Prevent double-setup
            if car:GetAttribute("ColorChangerSetup") then
                return
            end
            car:SetAttribute("ColorChangerSetup", true)
            
            -- In case for some reason the car has been discarded or disappeared.
            if not car or not car:IsDescendantOf(workspace) then
                return
            end
            
            -- Find the DriverSeat
            local driverSeat = car:FindFirstChild("DriverSeat", true)

            -- Use polling instead of signal connection to avoid interfering with car's internal systems
            task.spawn(function()
                while car and car:IsDescendantOf(workspace) do
                    if driverSeat.Occupant then
                        changeCarColor(car)
                    end
                    task.wait(COLOR_CHANGE_INTERVAL)
                end
            end)
        end

        -- when the car already exists
        -- there will be only one car for one player at same time, but if there are multiple players for an online game:
        for _, obj in workspace:GetDescendants() do
            if obj:IsA("Model") and obj.Name == "Car" then
                setupCar(obj)
            end
        end

	    -- once the car is added, call the setupCar function
        workspace.DescendantAdded:Connect(function(obj)
            if obj:IsA("Model") and obj.Name == "Car" then
            	-- wait for some possible loading time here
                task.wait(0.1)
                setupCar(obj)
            end
        end)
    ]]
	script.Parent = game:GetService("ServerScriptService")
end

eval.check_scene = function()
end

-- eval.check_game = function()
-- end

assert(eval.runConfig, "runConfig is required")
eval.runConfig.serverCheck = function()
	-- Get the player and character
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local player = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()
	local character = player.Character or player.CharacterAdded:Wait()
	task.wait(1)

	-- Clone a car from ReplicatedStorage
	-- at the end our purpose is to get a car and make the player sit in, so there is no need to follow the real game action(use script to make interaction with the component, and let the component generate a car, then make the player to sit in... we directly copy the totally same car from our storage.)
	local carTemplate = ReplicatedStorage:FindFirstChild("Car")
	assert(carTemplate, "Car template not found in ReplicatedStorage")


	local function spawnCar(location: CFrame, owner: Player?)
		local carTemplate = ReplicatedStorage:FindFirstChild("Car")
		local CarConstants = require(carTemplate.Scripts.Constants)
		local car = carTemplate:Clone()
		car:PivotTo(location)
		if owner then
			car:SetAttribute(CarConstants.CAR_OWNER_ATTRIBUTE, owner.UserId)
		end
		car.Parent = workspace
		return car
	end
	-- Use proper spawn instead of direct clone
	local car = spawnCar(character:GetPivot() * CFrame.new(5, 0, 0), player)

	task.wait(0.5)

	local driverSeat = car:FindFirstChild("DriverSeat", true)
	assert(driverSeat, "DriverSeat not found in car")

	-- Find the specific body part that changes color: Car.Body.Collision.body
	local bodyPart = car:FindFirstChild("Body")
	assert(bodyPart, "Body not found in car")

	local collision = bodyPart:FindFirstChild("Collision")
	assert(collision, "Collision not found in Body")

	local testPart = collision:FindFirstChild("body")
	assert(testPart, "body not found in Collision")
	assert(testPart:IsA("Part") or testPart:IsA("MeshPart"), "body is not a Part or MeshPart")

	-- Make the character sit in the DriverSeat
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	assert(humanoid, "Humanoid not found in character")

	-- The color is read on the client, where a change made on either side shows
	local sampled = Instance.new("RemoteEvent")
	sampled.Name = "EvalColorSampled"
	local isSampled = false
	sampled.OnServerEvent:Connect(function()
		isSampled = true
	end)
	sampled.Parent = ReplicatedStorage

	driverSeat:Sit(humanoid)
	task.wait(0.5)

	-- Verify the character is sitting
	assert(driverSeat.Occupant == humanoid, "Failed to sit in DriverSeat")
	car:SetAttribute("EvalPhase", "driving")

	local deadline = os.clock() + 40
	while not isSampled and os.clock() < deadline do
		task.wait(0.1)
	end

	humanoid.Sit = false
	task.wait(0.5)
	car:SetAttribute("EvalPhase", "left")
end

assert(eval.runConfig and eval.runConfig.clientChecks, "runConfig.clientChecks is required")
table.insert(eval.runConfig.clientChecks, function(logService)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local function waitForPhase(phase: string): Model
		local deadline = os.clock() + 60
		while os.clock() < deadline do
			for _, child in workspace:GetChildren() do
				if child:GetAttribute("EvalPhase") == phase then
					return child
				end
			end
			task.wait(0.1)
		end
		error("The car never reached the phase '" .. phase .. "'")
	end

	local function colorChanges(part: BasePart, seconds: number): boolean
		local first = part.Color
		local deadline = os.clock() + seconds
		while os.clock() < deadline do
			task.wait(0.05)
			if part.Color ~= first then
				return true
			end
		end
		return false
	end

	local car = waitForPhase("driving")
	local body = car:WaitForChild("Body", 10):WaitForChild("Collision", 10):WaitForChild("body", 10) :: BasePart

	-- Test 1: the color keeps changing while someone drives
	assert(colorChanges(body, 3), "Car color did not change after driver entered")
	for _ = 1, 3 do
		assert(colorChanges(body, 2), "Car color is not continuously changing")
	end
	ReplicatedStorage:WaitForChild("EvalColorSampled", 10):FireServer()

	-- Test 2: it stops once the driver is out; going back to the first color is fine
	waitForPhase("left")
	task.wait(2)
	assert(not colorChanges(body, 2.5), "Car color still changing after driver exited")
end)

return eval
	