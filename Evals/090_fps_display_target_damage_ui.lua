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
    scenario_name = "pilot_023",
    prompt = {
                {
                    {
                        role = "user",
                        content = [[Make the targets display the damage with a UI after shooting the targets.]],
                        request_id = "pilot_023"
                    }
                }
            },
    place = "fps_system.rbxl",
    runConfig = {
        serverCheck = nil,
        clientChecks = {},
    },
	expected_tool_calls = { "game_tree", "execute_luau", "multi_edit" },
	expected_script_instances = {
        'game.ServerScriptService.Targets',
        'game.ServerScriptService.Blaster.Scripts.Blaster'
    },
	expected_non_script_instances = {
        'game.ServerScriptService.Blaster.Events.Tagged'
    },
}

local SelectionContextJson = "[]"
local TableSelectionContext = HttpService:JSONDecode(SelectionContextJson)

eval.setup = function()
    utils_runs.createPlayerScripts()
end

eval.reference = function()
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local StarterPlayer = game:GetService("StarterPlayer")
	local StarterPlayerScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")

	local damageDisplayEvent = Instance.new("RemoteEvent")
	damageDisplayEvent.Name = "DamageDisplayEvent"
	damageDisplayEvent.Parent = ReplicatedStorage
    
	-- local script for client-side damage display in UI
	local damageDisplayLocalScript = Instance.new("LocalScript")
	damageDisplayLocalScript.Name = "DamageDisplayHandler"
	damageDisplayLocalScript.Source = [[
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Players = game:GetService("Players")
	local TweenService = game:GetService("TweenService")

	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local damageGui = Instance.new("ScreenGui")
	damageGui.Name = "DamageDisplayGui"
	damageGui.Parent = playerGui

	local damageDisplayEvent = ReplicatedStorage:WaitForChild("DamageDisplayEvent")

	-- display damage at world position function
	local function displayDamage(targetPosition, damageAmount)
		local camera = workspace.CurrentCamera
		if not camera then return end

		-- convert world pos
		local screenPosition, onScreen = camera:WorldToScreenPoint(targetPosition)
		if not onScreen then return end

		-- create damage label
		local damageLabel = Instance.new("TextLabel")
		damageLabel.Name = "DamageNumber"
		damageLabel.Size = UDim2.new(0, 100, 0, 50)
		damageLabel.Position = UDim2.new(0, screenPosition.X - 50, 0, screenPosition.Y - 25)
		damageLabel.BackgroundTransparency = 1
		damageLabel.Text = tostring(damageAmount)
		damageLabel.TextColor3 = Color3.new(1, 0.2, 0.2)
		damageLabel.TextStrokeTransparency = 0.5
		damageLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
		damageLabel.Font = Enum.Font.GothamBold
		damageLabel.TextSize = 24
		damageLabel.TextScaled = false
		damageLabel.Parent = damageGui

		-- animate damage number (tween float up and fade out)
		local tweenInfo = TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local endPosition = UDim2.new(0, screenPosition.X - 50, 0, screenPosition.Y - 75)

		local moveTween = TweenService:Create(damageLabel, tweenInfo, {
			Position = endPosition,
			TextTransparency = 1,
			TextStrokeTransparency = 1
		})

		moveTween:Play()
		moveTween.Completed:Connect(function()
			damageLabel:Destroy()
		end)
	end

	-- listen for damage display events from server
	damageDisplayEvent.OnClientEvent:Connect(function(targetPosition, damageAmount)
		displayDamage(targetPosition, damageAmount)
	end)
	]]

	damageDisplayLocalScript.Parent = StarterPlayerScripts

	-- server script to detect damage and fire damage events
	local damageServerScript = Instance.new("Script")
	damageServerScript.Name = "DamageDisplayServer"
	damageServerScript.Source = [[
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Players = game:GetService("Players")

	local damageDisplayEvent = ReplicatedStorage:WaitForChild("DamageDisplayEvent")

	-- detect damage via humanoid health changes
	local function setupDamageDetection()
		for _, target in ipairs(workspace:GetDescendants()) do
			-- skip non models
			if not target:isA("Model") then continue end

			local humanoid = target:FindFirstChild("Humanoid")
			-- skip non humanoids
			if not humanoid then continue end

			local lastHealth = humanoid.Health
			humanoid.HealthChanged:Connect(function(newHealth)
				local damage = lastHealth - newHealth
				if damage > 0 then
					local targetPosition = target:GetPivot().Position
					for _, player in ipairs(Players:GetPlayers()) do
						damageDisplayEvent:FireClient(player, targetPosition, math.floor(damage))
					end
				end
				lastHealth = newHealth
			end)
		end
	end

	-- run setup
	setupDamageDetection()
	]]

	damageServerScript.Parent = ServerScriptService

end

eval.check_scene = function()    
end

-- eval.check_game = function()
-- end

assert(eval.runConfig, "runConfig is required")
eval.runConfig.serverCheck = function()
end

assert(eval.runConfig and eval.runConfig.clientChecks, "runConfig.clientChecks is required")
table.insert(eval.runConfig.clientChecks, function(logService)
	local Players = game:GetService("Players")
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui", 10)
	local character = player.Character or player.CharacterAdded:Wait()
	local humanoid = character:WaitForChild("Humanoid", 10)
	local rootPart = character:WaitForChild("HumanoidRootPart", 10)
	local camera = workspace.CurrentCamera

	local targets = {}
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("Model") and not Players:GetPlayerFromCharacter(descendant) then
			local targetHumanoid = descendant:FindFirstChildOfClass("Humanoid")
			if targetHumanoid and targetHumanoid.Health > 0 then
				table.insert(targets, descendant)
			end
		end
	end
	assert(#targets >= 2, "At least two targets with Humanoids should exist in workspace")

	local function isShown(label: Instance): boolean
		if (label :: any).TextTransparency > 0.95 then
			return false
		end
		local current: Instance? = label
		while current and current ~= playerGui and current ~= workspace do
			if current:IsA("GuiObject") and not current.Visible then
				return false
			elseif current:IsA("LayerCollector") and not current.Enabled then
				return false
			end
			current = current.Parent
		end
		return true
	end

	-- The texts shown on screen and on billboards right now
	local function shownTexts(): { [Instance]: string }
		local found = {}
		for _, root in { playerGui, workspace } do
			for _, label in root:GetDescendants() do
				if (label:IsA("TextLabel") or label:IsA("TextButton")) and isShown(label) then
					found[label] = label.Text
				end
			end
		end
		return found
	end

	-- "35", "-35" and "35 damage" all hold the number 35
	local function holdsNumber(text: string, number: number): boolean
		for match in string.gmatch(text, "[%d%.]+") do
			if tonumber(match) == number then
				return true
			end
		end
		return false
	end

	-- A place to stand about 15 studs from the target, with nothing in the line of fire
	local function findSpot(target: Model): (Vector3?, Vector3?)
		local aim = target:GetPivot().Position
		local torso = target:FindFirstChild("UpperTorso") or target:FindFirstChild("Torso") or target.PrimaryPart
		if torso then
			aim = torso.Position
		end
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { character }
		params.FilterType = Enum.RaycastFilterType.Exclude
		for _, distance in { 15, 10, 20 } do
			for angle = 0, 330, 30 do
				local direction = Vector3.new(math.cos(math.rad(angle)), 0, math.sin(math.rad(angle)))
				local above = aim + direction * distance + Vector3.new(0, 2, 0)
				local ground = workspace:Raycast(above, Vector3.new(0, -20, 0), params)
				if ground then
					local spot = ground.Position + Vector3.new(0, 3, 0)
					local eye = spot + Vector3.new(0, 1.5, 0)
					local hit = workspace:Raycast(eye, (aim - eye) * 1.1, params)
					if hit and hit.Instance:IsDescendantOf(target) then
						return spot, aim
					end
				end
			end
		end
		return nil, nil
	end

	task.wait(3)
	local backpack = player:WaitForChild("Backpack", 10)
	local tool = backpack:FindFirstChild("Blaster") or character:FindFirstChild("Blaster")
	assert(tool, "The Blaster is not in the player's backpack")
	humanoid:EquipTool(tool)
	task.wait(1)
	camera.CameraType = Enum.CameraType.Scriptable

	-- Shoot a target once and look for the health it lost as a number
	local function shootAndCheck(target: Model): (boolean, string)
		local spot, aim = findSpot(target)
		if not spot or not aim then
			return false, "no clear line of fire"
		end
		local targetHumanoid = target:FindFirstChildOfClass("Humanoid") :: Humanoid
		rootPart.CFrame = CFrame.lookAt(spot, Vector3.new(aim.X, spot.Y, aim.Z))
		-- long enough for the number of the target before to go away
		task.wait(3)

		for _ = 1, 5 do
			local eye = rootPart.Position + Vector3.new(0, 1.5, 0)
			camera.CFrame = CFrame.lookAt(eye, aim)
			task.wait(0.1)
			local health = targetHumanoid.Health
			local before = shownTexts()

			tool:Activate()
			task.wait(0.05)
			tool:Deactivate()

			local deadline = os.clock() + 1.5
			local lost = 0
			while os.clock() < deadline do
				lost = math.floor(health - targetHumanoid.Health + 0.5)
				if lost > 0 then
					for label, text in shownTexts() do
						if before[label] ~= text and holdsNumber(text, lost) then
							return true, ""
						end
					end
				end
				task.wait()
			end
			if lost > 0 then
				return false, `the target lost {lost} health and no text shows {lost}`
			end
		end
		return false, "five shots and the target lost no health"
	end

	local shown = 0
	local reasons = {}
	for _, target in targets do
		local passed, reason = shootAndCheck(target)
		if passed then
			shown += 1
		elseif reason ~= "no clear line of fire" then
			table.insert(reasons, target:GetFullName() .. ": " .. reason)
			break
		end
		if shown == 2 then
			break
		end
	end
	camera.CameraType = Enum.CameraType.Custom
	assert(#reasons == 0, "No damage shown after shooting. " .. table.concat(reasons, "; "))
	assert(shown == 2, "Could not shoot two targets, only " .. shown)
end)

return eval
