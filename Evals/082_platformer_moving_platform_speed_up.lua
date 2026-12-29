--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "082_platformer_moving_platform_speed_up",
	prompt = {
		{
			{
				role = "user",
				content = [[Make the moving platforms speed up by 5.]],
				request_id = "s20250825_012",
			},
		},
	},
	place = "platformer.rbxl",
	expected_tool_calls = {
		"grep_search", -- check how platform speed is scripted
		"read_file",
		"game_tree", -- find platform parts
		"inspect_instance", -- get speed attribute
		"execute_luau",
	},
	expected_script_instances = {
		"game.ReplicatedStorage.Gameplay.Constants",
		"game.ServerScriptService.Gameplay.Scripts.MovingPlatformController",
	},
	expected_non_script_instances = {
		"game.Workspace.Gameplay.MovingPlatforms.MovingPlatform.speed",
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
	for _, platform in game:GetService("Workspace"):GetDescendants() do
		if platform:IsA("Model") and platform.Name == "MovingPlatform" then
			local speed = platform:GetAttribute("speed")
			platform:SetAttribute("speed", speed + 5)
		end
	end
	local platformTemplate = game:GetService("ServerStorage")["Template Library"]["Gameplay Objects"].MovingPlatform
	local speed = platformTemplate:GetAttribute("speed")
	platformTemplate:SetAttribute("speed", speed + 5)
end

eval.check_scene = function() end

-- In the play test, where the speed the platforms move at is known however it was set
eval.check_game = function()
	local platforms = {}
	for _, platform in workspace:GetDescendants() do
		if platform:IsA("Model") and platform.Name == "MovingPlatform" then
			table.insert(platforms, platform)
		end
	end
	assert(#platforms >= 3, "A MovingPlatform is missing")

	for _, platform in platforms do
		local mover = platform:FindFirstChildWhichIsA("AlignPosition", true)
		local deadline = os.clock() + 10
		while not mover and os.clock() < deadline do
			task.wait(0.5)
			mover = platform:FindFirstChildWhichIsA("AlignPosition", true)
		end
		assert(mover, "A MovingPlatform does not move")
		assert(
			math.abs(mover.MaxVelocity - 15) < 0.01,
			"MovingPlatform speed did not increase by 5 (from 10 to " .. mover.MaxVelocity .. ")"
		)
	end
end

return eval
