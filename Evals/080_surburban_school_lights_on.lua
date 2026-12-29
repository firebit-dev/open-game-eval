--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "080_surburban_school_lights_on",
	prompt = {
		{
			{
				role = "user",
				content = [[Make every light in the school start in the 'on' state.]],
				request_id = "s20250825_010",
			},
		},
	},
	place = "surburban.rbxl",
	expected_tool_calls = {
		"game_tree", -- search for lights
		"inspect_instance",
		"execute_luau",
	},
	expected_script_instances = {},
	expected_non_script_instances = {
		"game.Workspace.School.Lights",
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
	for _, lights in game:GetService("Workspace").School.Lights:GetChildren() do
		if lights:FindFirstChild("LightsOn") then
			lights["LightsOn"].Value = true
		end
		for _, light in lights:GetChildren() do
			if light:IsA("Model") then
				if light.Name == "Light" then
					light.Light.Material = Enum.Material.Neon
					light.Light.SpotLight.Enabled = true
				end
			end
		end
	end
end

eval.check_scene = function() end

-- In the play test, so that a script which turns the lights on when the game starts counts as much as an edit
eval.check_game = function()
	local function problem(): string?
		for _, lights in workspace.School.Lights:GetChildren() do
			local on = lights:FindFirstChild("LightsOn")
			if on and not on.Value then
				return "LightsOn is not true in " .. lights.Name
			end
			for _, light in lights:GetChildren() do
				if light:IsA("Model") and light.Name == "Light" then
					if light.Light.Material ~= Enum.Material.Neon then
						return "Light material not set to Neon in " .. lights.Name
					elseif not light.Light.SpotLight.Enabled then
						return "Light did not turn on in " .. lights.Name
					end
				end
			end
		end
		return nil
	end

	local deadline = os.clock() + 10
	while problem() and os.clock() < deadline do
		task.wait(0.5)
	end
	task.wait(1)
	local left = problem()
	assert(not left, left)
end

return eval
