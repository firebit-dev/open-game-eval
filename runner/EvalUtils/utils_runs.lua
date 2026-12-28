local utils = {}

local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local UserInputService = game:GetService("UserInputService")

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "LoadedCode not found")

local virtualInput

local function getVirtualInput()
	virtualInput = virtualInput or UserInputService:CreateVirtualInput()
	return virtualInput
end

utils.callTool = function(_toolName: string, _toolArgs: { any }): any
	error("CallTool is not implemented")
end

utils.GetObjects = function(_, name: string): { Instance }
	local objectsClone = game.LoadedCode:FindFirstChild(name):Clone()
	return objectsClone:GetChildren()
end

utils.waitForMessageOut = function()
	LogService.MessageOut:Wait()
	task.wait()
	task.wait()
end

utils.sendMouseButtonClick = function(x: number, y: number, inputType: Enum.UserInputType)
	local input = getVirtualInput()
	local position = Vector2.new(x, y)
	input:SendMouseButton(position, inputType, true, 0)
	input:SendMouseButton(position, inputType, false, 0)
end

utils.sendKeyEvent = function(isPressed: boolean, keyCode: Enum.KeyCode)
	getVirtualInput():SendKey(isPressed, keyCode, false)
end

utils.createPlayerScripts = function()
	local StarterPlayerScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	assert(StarterPlayerScripts, "StarterPlayerScripts not found")
	assert(LoadedCode, "LoadedCode not found")

	local playerScripts = LoadedCode:FindFirstChild("PlayerModule", true)

	-- PlayerModule is not authored into the harness LoadedCode in every
	-- environment (e.g. the devspace eval build). When it is absent, indexing
	-- it below crashes the eval's setup() before any bug is injected. That
	-- crash is silently non-fatal for the in-Studio assistant (its static
	-- check then passes trivially -> false pass) but aborts the whole
	-- cloud_agent case (setup gates the build -> n/a). Degrade gracefully
	-- instead: skip the play-mode player-scripts wiring (only the play/game
	-- checks need it) so setup() completes, the bug is actually injected, and
	-- the deterministic scene check reflects real quality for every agent.
	if not playerScripts then
		warn("createPlayerScripts: PlayerModule not found under LoadedCode; skipping player-scripts setup (play-mode controls unavailable)")
		return
	end

	playerScripts.Parent = StarterPlayerScripts

	local script = Instance.new("LocalScript")
	script.Name = "PlayerScriptsLoader"
	script.Source = [[
        require(script.Parent:WaitForChild("PlayerModule"))
    ]]
	script.Parent = StarterPlayerScripts
end

utils.loadPlayerScripts = function()
	local LocalPlayer = Players.LocalPlayer
	assert(LocalPlayer, "LocalPlayer not found")

	local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts", 5)
	assert(PlayerScripts, "PlayerScripts not found in LocalPlayer")

	local StarterPlayerScripts = StarterPlayer:FindFirstChildOfClass("StarterPlayerScripts")
	for _, instance in StarterPlayerScripts:GetChildren() do
		-- a real play test has copied these already, and what Studio put there itself can't be cloned
		local clonedInstance = if PlayerScripts:FindFirstChild(instance.Name) then nil else instance:Clone()
		if clonedInstance then
			clonedInstance.Parent = PlayerScripts
			warn(clonedInstance:GetFullName() .. " cloned to PlayerScripts")
		end
	end

	local PlayerScriptsLoader = PlayerScripts:WaitForChild("PlayerScriptsLoader", 5)
	assert(PlayerScriptsLoader, "PlayerScriptsLoader not found in PlayerScripts")

	local PlayerModule = PlayerScripts:WaitForChild("PlayerModule", 5)
	assert(PlayerModule, "PlayerModule not found in PlayerScripts")

	local ControlModule = PlayerModule:WaitForChild("ControlModule", 5)
	assert(ControlModule, "ControlModule not found in PlayerModule")
end

return utils
