--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "084_platformer_roblonk_rotate",
	prompt = {
		{
			{
				role = "user",
				content = [[Can you rotate roblonk by 90 degrees?]],
				request_id = "s20250825_014",
			},
		},
	},
	place = "platformer.rbxl",
	expected_tool_calls = { "execute_luau" },
	expected_script_instances = {},
	expected_non_script_instances = {
		"game.Workspace.LevelArt.SkyMeshes.RoBlonk",
	},
}

local SelectionContextJson = "[]"
local TableSelectionContext = HttpService:JSONDecode(SelectionContextJson)

local workspace = game:GetService("Workspace")
local startCFrame = nil

-- The mesh a player sees, which has to turn whichever part or model was rotated
local function findRoblonk()
	return workspace.LevelArt.SkyMeshes.RoBlonk.Roblonx
end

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

	startCFrame = findRoblonk().CFrame
end

eval.reference = function()
	local roblonk = workspace.LevelArt.SkyMeshes.RoBlonk
	roblonk:PivotTo(roblonk:GetPivot() * CFrame.Angles(0, math.rad(90), 0))
end

-- By 90 degrees about any axis and either way: the request names neither
eval.check_scene = function()
	local _, angle = startCFrame:ToObjectSpace(findRoblonk().CFrame):ToAxisAngle()
	local degrees = math.deg(math.abs(angle))
	assert(math.abs(degrees - 90) < 0.5, string.format("Roblonk was rotated by %.1f degrees, not 90", degrees))
end

eval.check_game = function() end

return eval
