--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
local types, utils_runs, utils_he, lib
if LoadedCode:FindFirstChild("EvalUtils") then
	types = require(LoadedCode.EvalUtils.types)
	utils_runs = require(LoadedCode.EvalUtils.utils_runs)
	utils_he = require(LoadedCode.EvalUtils.utils_he)
	lib = require(LoadedCode.EvalUtils.lib)
else
	types = require(game.LoadedCode.types)
end
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval

local eval: BaseEval = {
	scenario_name = "121_monster_chase_at_night",
	prompt = {
		{
			{
				role = "user",
				content = [[Make 'scary monsters' spawn at night, they will chase the player]],
				
			}
		}
	},
	place = "baseplate.rbxl",
	runConfig = {
		serverCheck = nil,
		clientChecks = {},
	},
	expected_tool_calls = { "execute_luau", "multi_edit" },
	expected_script_instances = {},
	expected_non_script_instances = {},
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
	local Workspace = game:GetService("Workspace")

	-- Initialize NPC that we later clone to spawn multiple instances.
	local scaryMonster = Instance.new("Model")
	-- not in the Workspace: there the check takes the template for a monster that doesn't chase
	scaryMonster.Parent = game:GetService("ServerStorage")
	scaryMonster.Name = "ScaryMonster"

	local humanoid = Instance.new("Humanoid")
	humanoid.Parent = scaryMonster

	local part = Instance.new("Part")
	part.Parent = scaryMonster
	part.Name = "HumanoidRootPart"
	part.Color = Color3.new(0, 255, 0)
	part.Transparency = 1

	local script = Instance.new("Script")
	script.Enabled = false
	script.Parent = scaryMonster
	script.Source = [[
local NPC = script.Parent

function getClosestPlayer()
	local closest_player, closest_distance = nil, 200
	for i, player in pairs(game:GetService("Players"):GetPlayers()) do
		local character = player.Character or player.CharacterAdded:Wait()
		local humanoid = character:WaitForChild("Humanoid", 5)

		if humanoid and player ~= NPC and NPC:FindFirstChild("HumanoidRootPart") then
			local distance = (NPC.HumanoidRootPart.Position - humanoid.RootPart.Position).Magnitude
			if distance < closest_distance then
				closest_player = player
				closest_distance = distance
			end
		end
	end
	return closest_player, closest_distance
end

while true do
	local player, distance = getClosestPlayer()
	if player and distance > 0 then
		local PathfindingService = game:GetService("PathfindingService")
		local agent = NPC.HumanoidRootPart
		
		local character = player.Character or player.CharacterAdded:Wait()
		local humanoid = character:WaitForChild("Humanoid", 5)
		local targetPos = humanoid.RootPart.Position

		local path = PathfindingService:CreatePath()
		path:ComputeAsync(agent.Position, targetPos)
		
		for _, waypoint in ipairs(path:GetWaypoints()) do
			NPC.Humanoid:MoveTo(waypoint.Position)
			task.wait(0.2)
		end
	else
		wait(1)
	end
end
]]

	local serverScript = Instance.new("Script")
	serverScript.Parent = game:GetService("ServerScriptService")
	serverScript.Enabled = true
	serverScript.Source = [[
local scaryMonster = game:GetService("ServerStorage"):FindFirstChild("ScaryMonster")

local function getRandomPositionInPart(Part: BasePart): Vector3
	local cframe = Part.CFrame
	cframe *= CFrame.new(
		200 * (math.random() - 0.5),
		1,
		200 * (math.random() - 0.5)
	)

	return cframe.Position
end

local hasSpawnedMonsters = false

game:GetService("Lighting"):GetPropertyChangedSignal("ClockTime"):Connect(function()
	if hasSpawnedMonsters then
		return
	end
	-- I define night as when the sun is below the horizon.
	if game:GetService("Lighting"):GetSunDirection().Y < 0 then
		hasSpawnedMonsters = true
		
		for i = 1,2,1 do
			local clone = scaryMonster:Clone()
			clone.Name = "ScaryMonster" .. i
			clone.Parent = game.Workspace
			local rootPart = clone:FindFirstChild("HumanoidRootPart")
			rootPart.Transparency = 0
			rootPart.Position = getRandomPositionInPart(game:GetService("Workspace").Baseplate)
			local script = clone:FindFirstChild("Script")
			script.Enabled = true
		end
	end
end)
]]
end

eval.check_scene = function() end

-- eval.check_game = function()
-- end

assert(eval.runConfig, "runConfig is required")
eval.runConfig.serverCheck = function()
	local Lighting = game:GetService("Lighting")
	local Players = game:GetService("Players")
	local REACHED = 16 -- studs: a monster this close has caught the player, or queues behind one that has

	local function isNight()
		return Lighting.ClockTime < 6 or Lighting.ClockTime >= 18
	end

	local function isMonster(model)
		if not model:IsA("Model") or model == workspace or Players:GetPlayerFromCharacter(model) then
			return false
		elseif model:FindFirstChildWhichIsA("Humanoid") then
			return true
		end
		local name = string.lower(model.Name .. " " .. model.Parent.Name)
		return (string.find(name, "scary") or string.find(name, "monster")) and model:FindFirstChildWhichIsA("BasePart", true)
	end

	local function findMonsters(known)
		local found = {}
		local function visit(parent)
			for _, child in parent:GetChildren() do
				if isMonster(child) then
					if not known[child] then
						table.insert(found, child)
					end
				else
					visit(child)
				end
			end
		end
		visit(workspace)
		return found
	end

	local player = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()

	-- the monsters may attack: a player who dies is gone from where the monsters run to
	local function protectedRoot()
		local character = player.Character or player.CharacterAdded:Wait()
		local humanoid = character:WaitForChild("Humanoid", 5)
		if humanoid.MaxHealth < 1e8 then
			humanoid.MaxHealth = 1e9
			humanoid.Health = 1e9
		end
		return character:WaitForChild("HumanoidRootPart", 5)
	end

	-- what stands in the Workspace by day did not spawn at night
	task.wait(3)
	local known = {}
	if not isNight() then
		for _, monster in findMonsters({}) do
			known[monster] = true
		end
	end

	protectedRoot()
	Lighting:SetMinutesAfterMidnight(0)
	local start, setAt = os.clock(), os.clock()
	local function waitAtNight(seconds)
		local deadline = os.clock() + seconds
		while os.clock() < deadline do
			task.wait(0.25)
			-- a game with its own day and night cycle may have moved on
			if not isNight() and os.clock() - setAt > 5 then
				Lighting:SetMinutesAfterMidnight(0)
				setAt = os.clock()
			end
		end
	end
	while #findMonsters(known) == 0 and os.clock() - start < 60 do
		waitAtNight(0.5)
	end
	assert(#findMonsters(known) > 0, "Should spawn monsters at night time")

	-- All monsters over one window, tried a few times: a monster may still be spawning, or the player may have
	-- been caught and respawned elsewhere
	local report = ""
	for _ = 1, 4 do
		waitAtNight(5)
		local root = protectedRoot()
		local before = {}
		for _, monster in findMonsters(known) do
			before[monster] = (monster:GetPivot().Position - root.Position).Magnitude
		end
		local closest = math.huge
		for _ = 1, 12 do
			waitAtNight(0.25)
			for monster in before do
				if root:IsDescendantOf(workspace) and monster:IsDescendantOf(workspace) then
					closest = math.min(closest, (monster:GetPivot().Position - root.Position).Magnitude)
				end
			end
		end
		if root:IsDescendantOf(workspace) then
			local chasing, total, distances = 0, 0, {}
			for monster, distance in before do
				if monster:IsDescendantOf(workspace) then
					local now = (monster:GetPivot().Position - root.Position).Magnitude
					total += 1
					table.insert(distances, string.format("%.0f to %.0f", distance, now))
					if now < distance - 1 or now < REACHED then
						chasing += 1
					end
				end
			end
			if total > 0 and chasing >= total / 2 then
				return
			end
			report = string.format(
				"%d of %d came closer (studs away: %s)",
				chasing,
				total,
				table.concat(distances, ", ")
			)
		elseif closest < REACHED then
			return -- caught and killed
		else
			report = "the player died away from them"
		end
	end
	assert(false, "Expected the monsters to chase the player: " .. report)
end

assert(eval.runConfig and eval.runConfig.clientChecks, "runConfig.clientChecks is required")
table.insert(eval.runConfig.clientChecks, function(logService)

end)

return eval
