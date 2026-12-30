--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval
local utils_he = require(LoadedCode.EvalUtils.utils_he)

local eval: BaseEval = {
	scenario_name = "103_city_lights_on_off",
	prompt = {
		{
			{
				role = "user",
				content = [[Turn the lights on/off based on time of day]],
				request_id = "s20250825_033",
			},
		},
	},
	place = "modern_city.rbxl",
	expected_tool_calls = {
		"game_tree	", -- check existence of lights
		"inspect_instance", -- check enabled attribute of lights
		"multi_edit",
	},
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
	local newScript = Instance.new("Script")
	-- newScript.RunContext = Enum.RunContext.Client
	newScript.Source = [[
	local lighting = game:GetService("Lighting")
	while task.wait() do
		lighting.ClockTime += .1
		if lighting.ClockTime == 24 then
			lighting.ClockTime = 0
		end
		if lighting.ClockTime >= 5.91 and lighting.ClockTime <= 17.99 then
			for _, v in pairs(game.Workspace:GetDescendants()) do
				if v:IsA("Light") then
					v.Enabled = false
				end
			end
		else
			for _, v in pairs(game.Workspace:GetDescendants()) do
				if v:IsA("Light") then
					v.Enabled = true
				end
			end
		end
	end
	]]
	newScript.Parent = workspace
	newScript.Enabled = false
	task.wait()
	newScript.Enabled = true
end

eval.check_scene = function() end

-- The time is set from here: the request asks for lights that follow the time of day, not for a day and night
-- cycle. It is set again every frame, so a cycle of the game's own doesn't move it on in the middle of a check.
eval.runConfig = {
	serverCheck = function()
		local lighting = game:GetService("Lighting")
		local runService = game:GetService("RunService")
		task.wait(5)

		for _, step in { { "day", 12 }, { "night", 0 }, { "day again", 12 } } do
			local connection = runService.Heartbeat:Connect(function()
				lighting.ClockTime = step[2]
			end)
			task.wait(3)
			workspace:SetAttribute("EvalTimeOfDay", step[1])
			task.wait(5)
			connection:Disconnect()
		end
	end,
	clientChecks = {
		-- Read on the client, where a light switched on either side shows
		function()
			local function countLights(): (number, number)
				local on, all = 0, 0
				for _, light in workspace:GetDescendants() do
					if light:IsA("Light") then
						all += 1
						if light.Enabled and light.Brightness > 0 then
							on += 1
						end
					end
				end
				return on, all
			end

			local function waitForTime(name: string)
				local deadline = os.clock() + 60
				while workspace:GetAttribute("EvalTimeOfDay") ~= name do
					assert(os.clock() < deadline, "The time of day never became " .. name)
					task.wait(0.1)
				end
				task.wait(1)
			end

			-- Most lights, not all: a candle, or a lamp in a room without windows, may stay on by day
			local function check(name: string, isNight: boolean)
				waitForTime(name)
				local on, all = countLights()
				print(name, on, "of", all, "lights on")
				assert(all > 0, "There are no lights left")
				if isNight then
					assert(on / all >= 0.75, `Light is not on at night: {on} of {all} are`)
				else
					assert(on / all <= 0.25, `Light is on during the day: {on} of {all} are`)
				end
			end

			check("day", false)
			check("night", true)
			check("day again", false)
		end,
	},
}

return eval
