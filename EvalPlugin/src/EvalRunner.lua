local EvalRunner = {}

export type EvalResult = {
	checks: number,
	passes: number,
	fails: number,
	interruptions: { { type: string, check: number } },
	error: string,
	warning: string,
	details: { { index: number, passed: boolean, message: string } },
}

local function getUtilsChecks(loadedCode: Folder)
	local evalUtils = loadedCode:FindFirstChild("EvalUtils")
	assert(evalUtils, "EvalUtils not found in LoadedCode")
	local mod = evalUtils:FindFirstChild("utils_checks")
	assert(mod, "utils_checks not found in EvalUtils")
	return require(mod)
end

local function getUtilsRuns(loadedCode: Folder)
	local evalUtils = loadedCode:FindFirstChild("EvalUtils")
	assert(evalUtils, "EvalUtils not found in LoadedCode")
	local mod = evalUtils:FindFirstChild("utils_runs")
	assert(mod, "utils_runs not found in EvalUtils")
	return require(mod)
end

local function resetChecksState(utils_checks: any)
	utils_checks.checks = 0
	utils_checks.fails = 0
	utils_checks.passes = 0
	utils_checks.interruptions = {}
	utils_checks.warning = ""
	utils_checks.printPrefix = "[EvalRunner]"
	utils_checks.verbose = 1
end

-- Simple EvalStorage implementation matching the types.EvalStorage interface
local function createEvalStorage(): any
	local data: { [string]: any } = {}
	local list: { string } = {}
	return {
		getAll = function() return data end,
		get = function(key: string) return data[key] end,
		set = function(key: string, value: any) data[key] = value end,
		setList = function(l: { string }) list = l end,
		getList = function() return list end,
	}
end

-- Shim callTool so reference implementations that call execute_luau work
local function installCallToolShim(utils_runs: any)
	utils_runs.callTool = function(toolName: string, toolArgs: { any }): any
		if toolName == "execute_luau" then
			local code = if type(toolArgs) == "table" then (toolArgs.code or toolArgs[1]) else nil
			if code then
				local fn, err = loadstring(code)
				if fn then
					return fn()
				else
					error("execute_luau loadstring failed: " .. tostring(err))
				end
			end
		end
		warn("[EvalRunner] callTool not supported for tool: " .. tostring(toolName))
		return nil
	end
end

-- Containers to snapshot before eval runs
local TRACKED_CONTAINERS = { "Workspace", "ServerScriptService", "ServerStorage", "ReplicatedStorage", "Lighting", "StarterPlayer", "StarterGui", "StarterPack", "SoundService", "Teams" }

local preRunSnapshot: { [Instance]: boolean } = {}

local function snapshotContainers()
	local snap: { [Instance]: boolean } = {}
	for _, name in TRACKED_CONTAINERS do
		local container = game:FindFirstChild(name)
		if container then
			for _, child in container:GetDescendants() do
				snap[child] = true
			end
			snap[container] = true
		end
	end
	return snap
end

function EvalRunner.undoPreviousRun()
	if not next(preRunSnapshot) then return end

	for _, name in TRACKED_CONTAINERS do
		local container = game:FindFirstChild(name)
		if not container then continue end
		-- Delete top-level children first (descendants go with them)
		for _, child in container:GetChildren() do
			if not preRunSnapshot[child] then
				pcall(function() child:Destroy() end)
			end
		end
	end
	preRunSnapshot = {}
end

function EvalRunner.run(evalInfo: { name: string, module: ModuleScript, meta: any }, loadedCode: Folder): EvalResult
	local utils_checks = getUtilsChecks(loadedCode)
	local utils_runs = getUtilsRuns(loadedCode)

	resetChecksState(utils_checks)
	installCallToolShim(utils_runs)

	local evalStorage = createEvalStorage()
	local errors: { string } = {}
	local details: { { index: number, passed: boolean, message: string } } = {}

	-- Snapshot containers BEFORE running so we know what to keep on reset
	preRunSnapshot = snapshotContainers()

	local clone = evalInfo.module:Clone()
	clone.Name = evalInfo.module.Name .. "_clone"
	clone.Parent = evalInfo.module.Parent
	local ok2, eval = pcall(require, clone)
	clone:Destroy()

	if not ok2 then
		return {
			checks = 0, passes = 0, fails = 0,
			interruptions = {}, error = "Failed to load eval: " .. tostring(eval), warning = "",
			details = {},
		}
	end

	if type(eval) ~= "table" then
		return {
			checks = 0, passes = 0, fails = 0,
			interruptions = {}, error = "Eval module did not return a table", warning = "",
			details = {},
		}
	end

	-- Check that reference exists
	if type(eval.reference) ~= "function" then
		return {
			checks = 0, passes = 0, fails = 0,
			interruptions = {}, error = "Eval has no reference() function", warning = "",
			details = {},
		}
	end

	-- 1. setup
	if type(eval.setup) == "function" then
		local ok, err = pcall(eval.setup, evalStorage)
		if not ok then
			table.insert(errors, "setup() error: " .. tostring(err))
		end
	end

	-- 2. reference
	local refOk, refErr = pcall(eval.reference, evalStorage)
	if not refOk then
		table.insert(errors, "reference() error: " .. tostring(refErr))
	end

	-- Wrap expect to capture per-check details
	local origExpect = utils_checks.expect
	local checkLog = details
	utils_checks.expect = function(cond: any, message: string?, ...)
		origExpect(cond, message, ...)
		table.insert(checkLog, {
			index = utils_checks.checks,
			passed = not not cond,
			message = tostring(message or ""),
		})
	end

	-- 3. check_scene (edit mode)
	if eval.check_scene then
		local ok, err = pcall(function()
			utils_checks.runChecks(eval.check_scene, {}, "scene", "Scene Check", evalStorage)
		end)
		if not ok then
			table.insert(errors, "check_scene error: " .. tostring(err))
		end
	end

	-- check_game, serverCheck, clientChecks are handled by PlayModeRunner
	-- (they need play mode to work properly)

	utils_checks.expect = origExpect

	return {
		checks = utils_checks.checks,
		passes = utils_checks.passes,
		fails = utils_checks.fails,
		interruptions = utils_checks.interruptions,
		error = if #errors > 0 then table.concat(errors, "\n") else "",
		warning = utils_checks.warning or "",
		details = details,
	}
end

return EvalRunner
