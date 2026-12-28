local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local StudioTestService = game:GetService("StudioTestService")

local PlayModeRunner = {}
local TAG = "_EvalRunnerPlayMode"

-----------------------------------------------------------------------
-- Generated server script:
--   1. Set up RemoteFunction/Event handlers for client coordination
--   2. Run check_game + serverCheck
--   3. Wait for all client results via RemoteEvent
--   4. Call EndTest with combined JSON results
-----------------------------------------------------------------------
local function generateServerScript(evalName: string, clientCount: number): string
	return [[
local StudioTestService = game:GetService("StudioTestService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

local expectedClients = ]] .. clientCount .. [[

-- Set up client coordination immediately (before clients try to connect)
local nextIdx = 0
local assignFn = ReplicatedStorage:WaitForChild("_EvalRunnerAssignIndex")
assignFn.OnServerInvoke = function(_player)
	nextIdx += 1
	return nextIdx
end

local clientResults = {}
local resultEvent = ReplicatedStorage:WaitForChild("_EvalRunnerResultEvent")
local resultConn = resultEvent.OnServerEvent:Connect(function(_player, resultJson)
	local ok, parsed = pcall(function() return HttpService:JSONDecode(resultJson) end)
	if ok and parsed then table.insert(clientResults, parsed) end
end)

-- Run server-side checks once the session is steady: a check that times the game must not
-- start in the slow frames of a starting play test or of a joining player
task.wait(1)
do
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local start = os.clock()
	local function joined()
		local players = Players:GetPlayers()
		if #players < math.max(1, expectedClients) then return false end
		for _, player in players do
			if not player.Character then return false end
		end
		return true
	end
	while not joined() and os.clock() - start < 20 do task.wait(0.25) end
	local steady = 0
	while steady < 30 and os.clock() - start < 30 do
		steady = if RunService.Heartbeat:Wait() < 0.1 then steady + 1 else 0
	end
end

local allResults = {}
local failures = {}

local LoadedCode = game:FindFirstChild("LoadedCode")
if not LoadedCode then
	table.insert(allResults, {source="server",checks=0,passes=0,fails=0,error="LoadedCode not found"})
else
	local ok1, utils_checks = pcall(require, LoadedCode.EvalUtils.utils_checks)
	if not ok1 then
		table.insert(allResults, {source="server",checks=0,passes=0,fails=0,error="utils_checks: "..tostring(utils_checks)})
	else
		local evalsFolder = ServerStorage:FindFirstChild("Evals")
		local evalModule = evalsFolder and evalsFolder:FindFirstChild("]] .. evalName .. [[")
		if not evalModule then
			table.insert(allResults, {source="server",checks=0,passes=0,fails=0,error="Eval not found: ]] .. evalName .. [["})
		else
			local ok2, eval = pcall(require, evalModule)
			if not ok2 then
				table.insert(allResults, {source="server",checks=0,passes=0,fails=0,error="require: "..tostring(eval)})
			else
				utils_checks.checks = 0
				utils_checks.fails = 0
				utils_checks.passes = 0
				utils_checks.interruptions = {}
				utils_checks.warning = ""
				utils_checks.printPrefix = "[EvalRunner:Server]"

				local expect = utils_checks.expect
				utils_checks.expect = function(cond, message, ...)
					if not cond then table.insert(failures, tostring(message)) end
					return expect(cond, message, ...)
				end

				local errors = {}

				if eval.check_game then
					local ok3, err = pcall(function()
						utils_checks.runChecks(eval.check_game, {}, "game", "Game Check")
					end)
					if not ok3 then table.insert(errors, "check_game: " .. tostring(err)) end
				end

				if eval.runConfig and eval.runConfig.serverCheck then
					local ok3, err = pcall(function()
						utils_checks.runChecks(eval.runConfig.serverCheck, {}, "serverCheck", "Server Check")
					end)
					if not ok3 then table.insert(errors, "serverCheck: " .. tostring(err)) end
				end

				table.insert(allResults, {
					source = "server",
					checks = utils_checks.checks,
					passes = utils_checks.passes,
					fails = utils_checks.fails,
					failures = failures,
					error = if #errors > 0 then table.concat(errors, "\n") else "",
				})
			end
		end
	end
end

-- Wait for client results
if expectedClients > 0 then
	local start = os.clock()
	while #clientResults < expectedClients and (os.clock() - start) < 60 do
		task.wait(0.5)
	end
end
resultConn:Disconnect()

for _, cr in clientResults do
	table.insert(allResults, cr)
end

if ReplicatedStorage:GetAttribute("OpenGameEvalPhase") == "play" then
	-- A driver started this play test (auto-run with OpenGameEvalPlay = "driver"), so there is no
	-- StudioTestService call to answer: the run ends here, on this DataModel's copy of the attributes
	local report = HttpService:JSONDecode(ReplicatedStorage:GetAttribute("OpenGameEvalResult"))
	local r = report.evals["]] .. evalName .. [["]
	for _, pr in allResults do
		r.checks += pr.checks
		r.passes += pr.passes
		r.fails += pr.fails
		if pr.error ~= "" then
			r.error = if r.error ~= "" then r.error .. "\n" .. pr.error else pr.error
		end
		local prefix = if pr.index then "[" .. pr.source .. ":" .. pr.index .. "]" else "[" .. pr.source .. "]"
		if pr.fails > 0 then
			table.insert(r.failures, prefix .. " " .. pr.passes .. "/" .. pr.checks .. " passed")
		end
		for _, message in pr.failures or {} do
			table.insert(r.failures, prefix .. " " .. message)
		end
	end
	r.passed = r.fails == 0 and r.error == ""
	ReplicatedStorage:SetAttribute("OpenGameEvalResult", HttpService:JSONEncode(report))
	ReplicatedStorage:SetAttribute("OpenGameEvalPhase", "done")
else
	StudioTestService:EndTest(HttpService:JSONEncode(allResults))
end
]]
end

-----------------------------------------------------------------------
-- Generated client script:
--   1. Get assigned index from server via RemoteFunction
--   2. Set up VirtualInput for sendKeyEvent / sendMouseButtonClick
--   3. Run clientChecks[myIndex]
--   4. Report results to server via RemoteEvent
-----------------------------------------------------------------------
local function generateClientScript(evalName: string): string
	return [[
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

-- In multi-client tests, LoadedCode is only in ReplicatedStorage.
-- Copy it to game root so all modules find it via game:FindFirstChild("LoadedCode")
if not game:FindFirstChild("LoadedCode") then
	local lc = ReplicatedStorage:WaitForChild("LoadedCode", 10)
	if lc then
		local copy = lc:Clone()
		if copy then copy.Parent = game end
	end
end

local player = Players.LocalPlayer
if not player.Character then player.CharacterAdded:Wait() end

-- Wait until character is fully alive (Humanoid.Health > 0)
-- Character may briefly have 0 health during spawn or if killed immediately
local function waitForAliveCharacter()
	for _ = 1, 20 do
		local char = player.Character
		if char then
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then return end
		end
		-- If character died, wait for respawn
		if not char or (char:FindFirstChildOfClass("Humanoid") and char:FindFirstChildOfClass("Humanoid").Health <= 0) then
			player.CharacterAdded:Wait()
			task.wait(0.5)
		else
			task.wait(0.5)
		end
	end
end
waitForAliveCharacter()

local resultEvent = ReplicatedStorage:WaitForChild("_EvalRunnerResultEvent", 10)
local assignFn = ReplicatedStorage:WaitForChild("_EvalRunnerAssignIndex", 10)
if not resultEvent or not assignFn then return end

local myIndex = assignFn:InvokeServer()
if not myIndex then return end

local function sendError(msg)
	resultEvent:FireServer(HttpService:JSONEncode({source="client",index=myIndex,checks=0,passes=0,fails=0,error=msg}))
end

local LoadedCode = game:FindFirstChild("LoadedCode")
if not LoadedCode then sendError("LoadedCode not found") return end

local ok1, utils_checks = pcall(require, LoadedCode.EvalUtils.utils_checks)
if not ok1 then sendError("utils_checks: "..tostring(utils_checks)) return end

local ok_runs, utils_runs = pcall(require, LoadedCode.EvalUtils.utils_runs)
if ok_runs then
	local vi = UIS:CreateVirtualInput()
	utils_runs.sendKeyEvent = function(isPressed, keyCode)
		vi:SendKey(isPressed, keyCode, false)
	end
	utils_runs.sendMouseButtonClick = function(x, y, inputType)
		vi:SendMouseButton(Vector2.new(x, y), inputType, true, 0)
		vi:SendMouseButton(Vector2.new(x, y), inputType, false, 0)
	end
end

local evalReplica = ReplicatedStorage:FindFirstChild("_EvalRunnerModule")
if not evalReplica then sendError("Eval module not replicated") return end

local ok2, eval = pcall(require, evalReplica)
if not ok2 then sendError("require: "..tostring(eval)) return end

if not (eval.runConfig and eval.runConfig.clientChecks and eval.runConfig.clientChecks[myIndex]) then
	resultEvent:FireServer(HttpService:JSONEncode({source="client",index=myIndex,checks=0,passes=0,fails=0,error=""}))
	return
end

utils_checks.checks = 0
utils_checks.fails = 0
utils_checks.passes = 0
utils_checks.interruptions = {}
utils_checks.warning = ""
utils_checks.printPrefix = "[EvalRunner:Client" .. myIndex .. "]"

local failures = {}
local expect = utils_checks.expect
utils_checks.expect = function(cond, message, ...)
	if not cond then table.insert(failures, tostring(message)) end
	return expect(cond, message, ...)
end

local errors = {}
local fn = eval.runConfig.clientChecks[myIndex]
local ok3, err = pcall(function()
	utils_checks.runChecks(fn, {}, "clientCheck", "Client Check [" .. myIndex .. "]")
end)
if not ok3 then table.insert(errors, "clientCheck: " .. tostring(err)) end

resultEvent:FireServer(HttpService:JSONEncode({
	source = "client",
	index = myIndex,
	checks = utils_checks.checks,
	passes = utils_checks.passes,
	fails = utils_checks.fails,
	failures = failures,
	error = if #errors > 0 then table.concat(errors, "\n") else "",
}))
]]
end

-----------------------------------------------------------------------
-- Public API
-----------------------------------------------------------------------

function PlayModeRunner.hasPlayModeChecks(eval: any): boolean
	if eval.check_game then return true end
	if eval.runConfig then
		if eval.runConfig.serverCheck then return true end
		if eval.runConfig.clientChecks and #eval.runConfig.clientChecks > 0 then return true end
	end
	return false
end

function PlayModeRunner.clientCount(eval: any): number
	return if eval.runConfig and eval.runConfig.clientChecks then #eval.runConfig.clientChecks else 0
end

function PlayModeRunner.inject(evalInfo: { name: string, module: ModuleScript, meta: any }, clientCount: number): ()
	PlayModeRunner.cleanup()

	StarterPlayer.LoadCharacterAppearance = false

	-- Replicate LoadedCode into ReplicatedStorage so it reaches client DataModels
	-- in multi-client tests (game root children don't replicate).
	-- The client script copies it to game root before requiring anything.
	local loadedCode = game:FindFirstChild("LoadedCode")
	if loadedCode then
		local lcReplica = Instance.new("Folder")
		lcReplica.Name = "LoadedCode"
		lcReplica:SetAttribute(TAG, true)

		for _, child in loadedCode:GetChildren() do
			if child:IsA("Folder") then
				local folderCopy = Instance.new("Folder")
				folderCopy.Name = child.Name
				folderCopy.Parent = lcReplica
				for _, gc in child:GetChildren() do
					if gc:IsA("ModuleScript") then
						local ms = Instance.new("ModuleScript")
						ms.Name = gc.Name
						ms.Source = gc.Source
						ms.Parent = folderCopy
					end
				end
			elseif child:IsA("ModuleScript") then
				local ms = Instance.new("ModuleScript")
				ms.Name = child.Name
				ms.Source = child.Source
				ms.Parent = lcReplica
			end
		end

		lcReplica.Parent = ReplicatedStorage
	end

	-- Eval module replica for client access
	local evalClone = evalInfo.module:Clone()
	evalClone.Name = "_EvalRunnerModule"
	evalClone:SetAttribute(TAG, true)
	evalClone.Parent = ReplicatedStorage

	-- Communication channels
	local remoteEvent = Instance.new("RemoteEvent")
	remoteEvent.Name = "_EvalRunnerResultEvent"
	remoteEvent:SetAttribute(TAG, true)
	remoteEvent.Parent = ReplicatedStorage

	local remoteFn = Instance.new("RemoteFunction")
	remoteFn.Name = "_EvalRunnerAssignIndex"
	remoteFn:SetAttribute(TAG, true)
	remoteFn.Parent = ReplicatedStorage

	-- Server script (always injected -- handles coordination + server checks)
	local s = Instance.new("Script")
	s.Name = "_EvalRunnerServerCheck"
	s.Source = generateServerScript(evalInfo.name, clientCount)
	s:SetAttribute(TAG, true)
	s.Disabled = false
	s.Parent = ServerScriptService

	-- Client script (if there are client checks)
	if clientCount > 0 then
		local starterScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
		if not starterScripts then
			starterScripts = Instance.new("StarterPlayerScripts")
			starterScripts.Parent = StarterPlayer
		end
		local ls = Instance.new("LocalScript")
		ls.Name = "_EvalRunnerClientCheck"
		ls.Source = generateClientScript(evalInfo.name)
		ls:SetAttribute(TAG, true)
		ls.Disabled = false
		ls.Parent = starterScripts
	end
end

function PlayModeRunner.cleanup()
	for _, inst in ServerScriptService:GetChildren() do
		if inst:GetAttribute(TAG) then inst:Destroy() end
	end
	local starterScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	if starterScripts then
		for _, inst in starterScripts:GetChildren() do
			if inst:GetAttribute(TAG) then inst:Destroy() end
		end
	end
	for _, inst in ReplicatedStorage:GetChildren() do
		if inst:GetAttribute(TAG) then inst:Destroy() end
	end
	StarterPlayer.LoadCharacterAppearance = true
end

--- Run play-mode checks for an eval.
--- Injects scripts, starts play via StudioTestService, waits for results, cleans up.
--- Returns array of result tables: { {source, checks, passes, fails, error}, ... }
function PlayModeRunner.execute(evalInfo: { name: string, module: ModuleScript, meta: any }): { any }
	-- Determine client count from eval definition
	local evalClone = evalInfo.module:Clone()
	evalClone.Name = "_tmp_pm"
	evalClone.Parent = evalInfo.module.Parent
	local ok, eval = pcall(require, evalClone)
	evalClone:Destroy()
	if not ok or type(eval) ~= "table" then return {} end

	local clientCount = PlayModeRunner.clientCount(eval)

	PlayModeRunner.inject(evalInfo, clientCount)

	-- Start play mode via StudioTestService
	local resultJson: string?
	local execOk, execErr = pcall(function()
		if clientCount > 1 then
			resultJson = StudioTestService:ExecuteMultiplayerTestAsync(clientCount, "EvalRunner")
		else
			resultJson = StudioTestService:ExecutePlayModeAsync("EvalRunner")
		end
	end)

	PlayModeRunner.cleanup()

	if not execOk then
		return {{ source = "play", checks = 0, passes = 0, fails = 0, error = "StudioTestService: " .. tostring(execErr) }}
	end
	if not resultJson or resultJson == "" then return {} end

	local decodeOk, results = pcall(function() return HttpService:JSONDecode(resultJson) end)
	return if decodeOk and type(results) == "table" then results else {}
end

--- Merge play-mode result entries into an edit-mode result table
function PlayModeRunner.merge(result: any, playResults: { any })
	for _, pr in playResults do
		result.checks += pr.checks or 0
		result.passes += pr.passes or 0
		result.fails += pr.fails or 0
		if pr.error and pr.error ~= "" then
			result.error = (if result.error ~= "" then result.error .. "\n" else "") .. pr.error
		end
		local src = pr.source or "?"
		local idx = pr.index
		local prefix = if idx then `[{src}:{idx}]` else `[{src}]`
		table.insert(result.details, {
			index = #result.details + 1,
			passed = (pr.fails or 0) == 0,
			message = `{prefix} {pr.passes or 0}/{pr.checks or 0} passed`,
		})
		for _, message in pr.failures or {} do
			table.insert(result.details, { index = #result.details + 1, passed = false, message = `{prefix} {message}` })
		end
	end
end

return PlayModeRunner
