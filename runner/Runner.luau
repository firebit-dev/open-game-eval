--[[
Runs one OpenGameEval task in Roblox Studio, one phase at a time.

Nothing here clicks or starts anything by itself. A driver (a script that talks to Studio's MCP
server, or anything else that can run plugin-level Luau in a DataModel) puts this module and
EvalUtils under game.LoadedCode and calls

	require(game.LoadedCode.Runner).run(token, phase, options, wait)

in the DataModel the phase belongs to. The first call of a phase starts it; every call waits up
to wait seconds and answers the phase's result as JSON, or "running" while it is not done.

	phase      DataModel       options                      what runs
	setup      Edit            name, source                 the task's setup()
	check      Edit            reference: boolean           reference() when asked, then check_scene
	play       Server, Client  name, source                 Server: check_game and runConfig.serverCheck
	                                                        Client: runConfig.clientChecks[1]
	scripted   Edit            name, source, clients        a play test with several players, started
	                                                        here through StudioTestService (needs a
	                                                        Studio window): every side's checks

Every result holds { phase, side, checks, passes, fails, failures, error }. setup adds prompt (what
the task asks an agent for) and clients (how many client checks). check adds server
(the task has checks for a play test's server) and clients (how many client checks). scripted
answers { phase, side, parts }, one result a side. The task passed when no part has a failed
check or an error. README.md has the order of the calls.

The task's source is never put in the place: the driver hands it over with the call, so what
works in the place between setup and check (an AI agent) can't read the checks or the reference
solution. The token of the first call is needed by every later one, so it can't run them either.
The one exception is scripted, where the play test's own scripts have to require the task.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")

local Runner = {}

local SCRIPTED = "OpenGameEval" -- the folder in ReplicatedStorage a scripted play test works from

local token: string? = nil
local phases: { [string]: { result: string? } } = {}
local session: any = nil -- setup() and the checks share the task's upvalues, so the task table is kept
local before: { [Instance]: boolean } = {} -- what the place held before the task was loaded

local function evalUtils(name: string): any
	return require((game :: any).LoadedCode.EvalUtils[name])
end

local function side(): string
	return if not RunService:IsRunning() then "edit" elseif RunService:IsServer() then "server" else "client"
end

local function loadTask(options: any): any
	local module = options.module
	if not module then
		module = Instance.new("ModuleScript")
		module.Name = options.name
		module.Source = options.source
	end
	local eval = require(module) :: any
	assert(type(eval) == "table", "the task file did not return a table")
	return eval
end

-- What the task asks for, as one text: upstream nests a message in turns, or gives a bare string
local function promptText(node: any): string
	if type(node) ~= "table" then
		return tostring(node or "")
	elseif node.content then
		return promptText(node.content)
	end
	local texts = {}
	for _, child in node do
		table.insert(texts, promptText(child))
	end
	return table.concat(texts, "\n\n")
end

local function clientCount(eval: any): number
	return if eval.runConfig and eval.runConfig.clientChecks then #eval.runConfig.clientChecks else 0
end

-- Counts from zero. utils_checks keeps the counts, since the tasks' asserts report to it.
local function begin(prefix: string): any
	local checks = evalUtils("utils_checks")
	checks.checks, checks.passes, checks.fails = 0, 0, 0
	checks.failures, checks.interruptions, checks.warning = {}, {}, ""
	checks.printPrefix, checks.verbose = prefix, 1
	return checks
end

local function runChecks(checks: any, list: any, kind: string, name: string, storage: any, errors: { string })
	if list == nil then
		return
	end
	local ok, err = pcall(checks.runChecks, list, {}, kind, name, storage)
	if not ok then
		table.insert(errors, name .. ": " .. tostring(err))
	end
end

local function result(checks: any, errors: { string }): any
	return {
		checks = checks.checks,
		passes = checks.passes,
		fails = checks.fails,
		failures = checks.failures,
		error = table.concat(errors, "\n"),
	}
end

local function newStorage(): any
	-- isStudio: a real play test, where game scripts already hold the player's first character
	local data: { [string]: any }, list: { string } = { isStudio = true }, {}
	return {
		getAll = function() return data end,
		get = function(key: string) return data[key] end,
		set = function(key: string, value: any) data[key] = value end,
		setList = function(new: { string }) list = new end,
		getList = function() return list end,
	}
end

-- A check that times the game must not start in the slow first frames of a play test
local function settle(players: number)
	local start = os.clock()
	local function joined(): boolean
		local list = Players:GetPlayers()
		if #list < players then
			return false
		end
		for _, player in list do
			if not player.Character then
				return false
			end
		end
		return true
	end
	while not joined() and os.clock() - start < 20 do
		task.wait(0.25)
	end
	local steady = 0
	while steady < 30 and os.clock() - start < 30 do
		steady = if RunService.Heartbeat:Wait() < 0.1 then steady + 1 else 0
	end
end

local function aliveCharacter(player: Player)
	for _ = 1, 40 do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			return
		end
		task.wait(0.5)
	end
end

local function serverChecks(eval: any, players: number): any
	settle(players)
	local checks = begin("[OpenGameEval:Server]")
	local errors = {}
	local storage = newStorage()
	runChecks(checks, eval.check_game, "game", "Game Check", storage, errors)
	if eval.runConfig then
		runChecks(checks, eval.runConfig.serverCheck, "serverCheck", "Server Check", storage, errors)
	end
	return result(checks, errors)
end

local function clientChecks(eval: any, index: number): any
	aliveCharacter(Players.LocalPlayer)
	local checks = begin("[OpenGameEval:Client" .. index .. "]")
	local errors = {}
	local list = eval.runConfig and eval.runConfig.clientChecks
	runChecks(checks, list and list[index], "clientCheck", "Client Check [" .. index .. "]", newStorage(), errors)
	return result(checks, errors)
end

local PHASES = {}

function PHASES.setup(options: any): any
	for _, instance in evalUtils("utils_he").getAllReasonableItems() do
		before[instance] = true
	end
	local eval = loadTask(options)
	-- a reference solution may call the assistant's execute_luau tool
	evalUtils("utils_runs").callTool = function(tool: string, arguments: any): any
		assert(tool == "execute_luau", "callTool: only execute_luau is here, not " .. tostring(tool))
		return (assert(loadstring(arguments.code or arguments[1])))()
	end
	session = { eval = eval, storage = newStorage() }
	local errors = {}
	if type(eval.setup) == "function" then
		local ok, err = pcall(eval.setup, session.storage)
		if not ok then
			table.insert(errors, "setup: " .. tostring(err))
		end
	end
	return {
		checks = 0,
		passes = 0,
		fails = 0,
		failures = {},
		error = table.concat(errors, "\n"),
		prompt = promptText(eval.prompt),
		clients = clientCount(eval),
	}
end

function PHASES.check(options: any): any
	assert(session, "check before setup")
	local eval, storage = session.eval, session.storage
	local errors = {}
	if options.reference then
		if type(eval.reference) ~= "function" then
			table.insert(errors, "the task has no reference()")
		else
			local ok, err = pcall(eval.reference, storage)
			if not ok then
				table.insert(errors, "reference: " .. tostring(err))
			end
		end
	end
	local checks = begin("[OpenGameEval]")
	runChecks(checks, eval.check_scene, "scene", "Scene Check", storage, errors)
	local answer = result(checks, errors)
	answer.server = eval.check_game ~= nil or (eval.runConfig ~= nil and eval.runConfig.serverCheck ~= nil)
	answer.clients = clientCount(eval)
	if answer.server or answer.clients > 0 then
		-- a play test follows, the same on every machine: the plain default character, not the avatar
		-- of whoever is signed in (a task that checks the avatar asks for it), and no Shift Lock, which
		-- swallows LeftShift where that person's settings turn it on
		-- A task that compares the place with what it was takes its snapshot when it is loaded. The play
		-- test loads it again, after the edits, so what they added is tagged for utils_he.table_difference.
		local he = evalUtils("utils_he")
		for _, instance in he.getAllReasonableItems() do
			if not before[instance] then
				instance:AddTag(he.ADDED_TAG)
			end
		end
		StarterPlayer.LoadCharacterAppearance = eval.load_character_appearance == true
		StarterPlayer.EnableMouseLockOption = false
	end
	return answer
end

function PHASES.play(options: any): any
	assert(RunService:IsRunning(), "play outside a play test")
	local eval = loadTask(options)
	if RunService:IsServer() then
		return serverChecks(eval, 1)
	end
	return clientChecks(eval, 1)
end

function PHASES.scripted(options: any): any
	local folder = Instance.new("Folder")
	folder.Name = SCRIPTED
	folder:SetAttribute("Clients", options.clients)
	local module = Instance.new("ModuleScript")
	module.Name, module.Source, module.Parent = "Task", options.source, folder
	-- game.LoadedCode reaches the server of a play test and not its clients
	local copy = (game :: any).LoadedCode:Clone()
	copy.Parent = folder
	Instance.new("RemoteEvent", folder).Name = "Results"
	Instance.new("RemoteFunction", folder).Name = "Index"
	folder.Parent = ReplicatedStorage

	local server = Instance.new("Script")
	server.Name = SCRIPTED .. "Server"
	server.Source = 'require(game.LoadedCode.Runner).scriptedServer()'
	server.Parent = ServerScriptService
	local client = Instance.new("LocalScript")
	client.Name = SCRIPTED .. "Client"
	client.Source = table.concat({
		'if not game:IsLoaded() then game.Loaded:Wait() end',
		'local folder = game:GetService("ReplicatedStorage"):WaitForChild("' .. SCRIPTED .. '")',
		'if not game:FindFirstChild("LoadedCode") then folder:WaitForChild("LoadedCode"):Clone().Parent = game end',
		'require(game.LoadedCode.Runner).scriptedClient()',
	}, "\n")
	client.Parent = StarterPlayer:FindFirstChildOfClass("StarterPlayerScripts") or Instance.new("StarterPlayerScripts", StarterPlayer)

	local ok, answer = pcall(function()
		return game:GetService("StudioTestService"):ExecuteMultiplayerTestAsync(options.clients, {})
	end)
	folder:Destroy()
	server:Destroy()
	client:Destroy()
	assert(ok, "StudioTestService: " .. tostring(answer))
	return { parts = HttpService:JSONDecode(answer) }
end

local function failed(message: string): any
	return { checks = 0, passes = 0, fails = 0, failures = {}, error = message }
end

-- The server Script of a scripted play test: its own checks, then every client's result, back to Edit
function Runner.scriptedServer()
	local folder = ReplicatedStorage:WaitForChild(SCRIPTED)
	local clients = folder:GetAttribute("Clients")
	local nextIndex = 0
	folder.Index.OnServerInvoke = function()
		nextIndex += 1
		return nextIndex
	end
	local parts = {}
	folder.Results.OnServerEvent:Connect(function(_, json)
		table.insert(parts, HttpService:JSONDecode(json))
	end)
	local ok, answer = pcall(function()
		return serverChecks(loadTask({ module = folder.Task }), clients)
	end)
	local server = if ok then answer else failed("server: " .. tostring(answer))
	server.side = "server"
	local start = os.clock()
	while #parts < clients and os.clock() - start < 60 do
		task.wait(0.5)
	end
	if #parts < clients then
		table.insert(parts, failed(clients - #parts .. " of " .. clients .. " clients sent no result"))
	end
	table.insert(parts, 1, server)
	game:GetService("StudioTestService"):EndTest(HttpService:JSONEncode(parts))
end

function Runner.scriptedClient()
	local folder = ReplicatedStorage:WaitForChild(SCRIPTED)
	local index = folder.Index:InvokeServer()
	local ok, answer = pcall(function()
		return clientChecks(loadTask({ module = folder.Task }), index)
	end)
	local part = if ok then answer else failed("client " .. index .. ": " .. tostring(answer))
	part.side = "client" .. index
	folder.Results:FireServer(HttpService:JSONEncode(part))
end

function Runner.run(given: string, phase: string, options: any?, wait: number?): string
	token = token or given
	assert(given == token, "wrong token")
	local body = PHASES[phase]
	assert(body, "no phase " .. tostring(phase))
	local state = phases[phase]
	if not state then
		state = {}
		phases[phase] = state
		task.spawn(function()
			local ok, answer = pcall(body, options or {})
			if not ok then
				answer = failed(phase .. ": " .. tostring(answer))
			end
			answer.phase, answer.side = phase, side()
			state.result = HttpService:JSONEncode(answer)
		end)
	end
	local deadline = os.clock() + (wait or 0)
	while not state.result and os.clock() < deadline do
		task.wait(0.2)
	end
	return state.result or "running"
end

return Runner
