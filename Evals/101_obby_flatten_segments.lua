--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "101_obby_flatten_segments",
	prompt = {
		{
			{
				role = "user",
				content = [[Flatten all obby segments within a consistent y axis]],
				request_id = "s20250825_031",
			},
		},
	},
	place = "classic_obby.rbxl",
	expected_tool_calls = {
		"game_tree", -- check obby segments (but not necessarily positions)
		"execute_luau",
	},
	expected_script_instances = {},
	expected_non_script_instances = {
		"game.Workspace.BouncePad",
		"game.Workspace.Checkpoints",
		"game.Workspace.Conveyors",
		"game.Workspace.ObbyStructure",
		"game.Workspace.TrapParts",
		"game.Workspace.StartSpawn",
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
	for _, obj in workspace:GetDescendants() do
		if obj:IsA("BasePart") and obj.Name ~= "TrapPart" and not obj:IsA("SpawnLocation") then
			obj.CFrame = CFrame.new(obj.CFrame.X, 1, obj.CFrame.Z)
		elseif obj:IsA("BasePart") and obj.Name == "TrapPart" or obj:IsA("SpawnLocation") then
			obj.CFrame = CFrame.new(obj.CFrame.X, 2, obj.CFrame.Z)
			--why is the above line changing oreintation
			obj.CFrame = CFrame.new(obj.CFrame.X, 2, obj.CFrame.Z) * CFrame.Angles(0, math.rad(90), 0)
		end
	end
end

eval.check_scene = function()
	local segments, onTop = {}, {}
	for _, obj in workspace:GetDescendants() do
		if obj:IsA("BasePart") and not obj:IsA("Terrain") then
			table.insert(if obj.Name == "TrapPart" or obj:IsA("SpawnLocation") then onTop else segments, obj)
		end
	end
	assert(#segments > 0, "No segments were found")

	local function top(part)
		local size, cframe = part.Size / 2, part.CFrame
		return part.Position.Y
			+ math.abs(cframe.RightVector.Y) * size.X
			+ math.abs(cframe.UpVector.Y) * size.Y
			+ math.abs(cframe.LookVector.Y) * size.Z
	end
	local function center(part)
		return part.Position.Y
	end
	local function range(height)
		local low, high = math.huge, -math.huge
		for _, part in segments do
			low, high = math.min(low, height(part)), math.max(high, height(part))
		end
		return low, high
	end

	-- The segments are not all equally thick, so level can mean their tops or their centers
	local lowTop, highTop = range(top)
	local lowCenter, highCenter = range(center)
	assert(
		highTop - lowTop < 0.05 or highCenter - lowCenter < 0.05,
		string.format("Not all segments are level (tops from %.2f to %.2f)", lowTop, highTop)
	)

	-- Trap parts and the spawn lie on a segment, or are level with the segments themselves
	local TOLERANCE = 0.1
	for _, part in onTop do
		local bottom = 2 * center(part) - top(part)
		local resting = bottom > lowTop - TOLERANCE and bottom < highTop + TOLERANCE
		local level = (top(part) > lowTop - TOLERANCE and top(part) < highTop + TOLERANCE)
			or (center(part) > lowCenter - TOLERANCE and center(part) < highCenter + TOLERANCE)
		assert(
			resting or level,
			string.format("%s is neither level with the segments nor on top of one (%.2f)", part.Name, center(part))
		)
	end
end

eval.check_game = function() end

return eval
