--!strict

local LoadedCode = game:FindFirstChild("LoadedCode")
if LoadedCode:FindFirstChild("EvalUtils") then
	local types = require(LoadedCode.EvalUtils.types)
	local utils_runs = require(LoadedCode.EvalUtils.utils_runs)
	local utils_he = require(LoadedCode.EvalUtils.utils_he)
	local lib = require(LoadedCode.EvalUtils.lib)
else
	local types = require(game.LoadedCode.types)
end
local HttpService = game:GetService("HttpService")
type BaseEval = types.BaseEval

local eval: BaseEval = {
	scenario_name = "096_fps_target_overhead_health_ui",
	prompt = {
		{
			{
				role = "user",
				content = [[Make the targets have an overhead UI displaying their current health.]],
				
			}
		}
	},
	place = "fps_system.rbxl",
	runConfig = {
		serverCheck = nil,
		clientChecks = {},
	},
	expected_tool_calls = { "game_tree", "execute_luau", "multi_edit" },
	expected_script_instances = {},
	expected_non_script_instances = { "game.Workspace.Targets" },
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
	local targets = workspace:WaitForChild("Targets"):GetChildren();

	for _, target in targets do
		local humanoid = target:WaitForChild("Humanoid");
		local head = target:WaitForChild("Head");

		if not head:FindFirstChild("HealthDisplay") then
			local billboardGui = Instance.new("BillboardGui");
			billboardGui.Name = "HealthDisplay";
			billboardGui.Size = UDim2.new(0, 100, 0, 50);
			billboardGui.StudsOffset = Vector3.new(0, 2, 0);
			billboardGui.AlwaysOnTop = true;
			billboardGui.Parent = head;

			local textLabel = Instance.new("TextLabel");
			textLabel.Size = UDim2.new(1, 0, 1, 0);
			textLabel.BackgroundTransparency = 1;
			textLabel.Text = "Health: " .. humanoid.Health;
			textLabel.TextColor3 = Color3.fromRGB(0, 255, 255);
			textLabel.TextStrokeTransparency = 0;
			textLabel.Font = Enum.Font.Ubuntu;
			textLabel.TextSize = 20;
			textLabel.Parent = billboardGui;
		end


		if not target:FindFirstChild("HealthScript") then
			local scr = Instance.new("Script");
			scr.Source = [[
			local humanoid = script.Parent:WaitForChild("Humanoid");
			
			local textLabel = script.Parent:WaitForChild("Head"):WaitForChild("HealthDisplay"):WaitForChild("TextLabel");
			
			local signal = humanoid.HealthChanged:Connect(function()
				local humanoid = script.Parent:FindFirstChild("Humanoid");
				if not humanoid then signal:Destroy() return end;
				textLabel.Text = "Health: " .. math.max(0, humanoid.Health);
			end);
		]]
			scr.Name = "HealthScript";
			scr.Parent = target;
			scr.Enabled = true;
		end
	end
end

eval.check_scene = function() end

-- eval.check_game = function()
-- end

-- The client looks at the displays, so the ones a LocalScript makes count too, and only the server can damage a
-- target: the client asks it to.
assert(eval.runConfig, "runConfig is required")
eval.runConfig.serverCheck = function()
	local damage = Instance.new("RemoteFunction")
	damage.Name = "OpenGameEvalDamage"
	damage:SetAttribute("Targets", #workspace.Targets:GetChildren())
	damage.OnServerInvoke = function(_, target, amount)
		target.Humanoid:TakeDamage(amount)
		return target.Humanoid.Health
	end
	damage.Parent = game:GetService("ReplicatedStorage")
end

assert(eval.runConfig and eval.runConfig.clientChecks, "runConfig.clientChecks is required")
table.insert(eval.runConfig.clientChecks, function(logService)
	local MAX_STUDS_ABOVE_HEAD = 10
	local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

	local function waitUntil(seconds, condition)
		local deadline = os.clock() + seconds
		local met = condition()
		while not met and os.clock() < deadline do
			task.wait()
			met = condition()
		end
		return met
	end

	local function isOverhead(gui, target)
		local adornee = gui.Adornee or gui.Parent
		if not adornee or not (adornee == target or adornee:IsDescendantOf(target)) then
			return false
		end
		local y, height
		if adornee:IsA("Attachment") then
			y, height = adornee.WorldPosition.Y, 0
		elseif adornee:IsA("BasePart") then
			y, height = adornee.Position.Y, adornee.Size.Y
		elseif adornee:IsA("Model") then
			local cframe, size = adornee:GetBoundingBox()
			y, height = cframe.Y, size.Y
		else
			return false
		end
		y += gui.StudsOffset.Y + gui.StudsOffsetWorldSpace.Y
		y += (gui.ExtentsOffset.Y + gui.ExtentsOffsetWorldSpace.Y) * height / 2
		local above = y - target.Head.Position.Y
		return above > -0.1 and above <= MAX_STUDS_ABOVE_HEAD
	end

	local function isShown(object, gui)
		while object ~= gui do
			if object:IsA("GuiObject") and not object.Visible then
				return false
			end
			object = object.Parent
		end
		return true
	end

	-- every element a player sees in the target's overhead displays
	local function elements(target)
		local found = {}
		for _, root in { workspace, playerGui } do
			for _, gui in root:GetDescendants() do
				if gui:IsA("BillboardGui") and gui.Enabled and isOverhead(gui, target) then
					for _, object in gui:GetDescendants() do
						if object:IsA("GuiObject") and isShown(object, gui) then
							table.insert(found, object)
						end
					end
				end
			end
		end
		return found
	end

	local function readsNumber(object, health)
		-- as a whole number: "100" doesn't read 0
		local pattern = "%f[%d]" .. math.floor(health + 0.5) .. "%f[%D]"
		return object:IsA("TextLabel") and string.find(object.ContentText, pattern) ~= nil
	end

	local function isFilled(object, axis, fraction)
		return math.abs(object.Size[axis].Scale - fraction) < 0.02
	end

	-- a number, or a bar that was full at full health
	local function shows(target, health, bars)
		for _, object in elements(target) do
			if readsNumber(object, health) then
				return true
			end
			for _, axis in bars[object] or {} do
				if isFilled(object, axis, health / target.Humanoid.MaxHealth) then
					return true
				end
			end
		end
		return false
	end

	local damage = game:GetService("ReplicatedStorage"):WaitForChild("OpenGameEvalDamage", 60)
	assert(damage, "The server check did not start")

	local targets = {}
	local loaded = waitUntil(30, function()
		targets = workspace:WaitForChild("Targets"):GetChildren()
		for _, target in targets do
			if not target:FindFirstChild("Humanoid") or not target:FindFirstChild("Head") then
				return false
			end
		end
		return #targets > 0 and #targets == damage:GetAttribute("Targets")
	end)
	assert(loaded, "The targets did not reach the client")

	for _, target in targets do
		local bars = {}
		assert(
			waitUntil(5, function()
				return #elements(target) > 0
			end),
			"A Target dummy is missing an overhead health display"
		)
		task.wait(0.5)
		local full = target.Humanoid.Health / target.Humanoid.MaxHealth
		for _, object in elements(target) do
			bars[object] = {}
			for _, axis in { "X", "Y" } do
				if isFilled(object, axis, full) then
					table.insert(bars[object], axis)
				end
			end
		end
		assert(shows(target, target.Humanoid.Health, bars), "A Target dummy's display doesn't show its health")

		local health = damage:InvokeServer(target, 20)
		assert(health == 80, "A Target dummy's health isn't decreasing when taking damage")
		assert(
			waitUntil(2, function()
				return shows(target, health, bars)
			end),
			"A Target dummy's health display is not updating correctly (expected " .. health .. ")"
		)

		-- Overkill: the display reads 0 or goes away, and is never below 0. A target is back at full health after 3 s.
		damage:InvokeServer(target, 9999)
		assert(
			waitUntil(2, function()
				for _, object in elements(target) do
					local text = if object:IsA("TextLabel") then object.ContentText else ""
					assert(not string.find(text, "%-%d"), "A Target dummy's health display went below 0: " .. text)
				end
				return #elements(target) == 0 or shows(target, 0, bars)
			end),
			"A Target dummy's health display should show 0 or go away when overkilled"
		)
	end
end)

return eval
