--[[
Auto-run: the evals run with no click when the place says it is an evals build.

A place is an evals build when ReplicatedStorage carries the attribute OpenGameEval:

  "reference"  every eval in ServerStorage.Evals: setup() -> reference() -> checks
  "agent"      the one eval in ServerStorage.Evals: setup(), then wait. Something else edits
               the place (an AI agent); setting OpenGameEvalPhase to "check" then runs the
               checks on what it left, with no reference()

The run reports through two more attributes on ReplicatedStorage:

  OpenGameEvalPhase   "running", "ready" (agent mode: setup() is done, waiting for "check"), "done"
  OpenGameEvalResult  JSON, written before "done":
                      { error: string, evals: { [name]: { passed, checks, passes, fails,
                        error, warning, failures: { string } } } }

A Studio with no window (headless) can't start a play test through StudioTestService. There,
set OpenGameEvalPlay to "driver" before OpenGameEval, with one eval in ServerStorage.Evals:

  OpenGameEvalPhase   stops at "play" when the eval has play-mode checks, with the result so far
                      in OpenGameEvalResult. The driver then starts a play test itself. The play
                      test's server DataModel runs the checks and its own ReplicatedStorage reaches
                      "done" with the whole result: read both attributes there, then stop the test.
                      An eval without play-mode checks reaches "done" in the edit DataModel as usual.

The attribute may be saved in the place file or set after the place opens. A place without
it is left alone. To run again, clear OpenGameEval and set it again.

A Studio without the plugin installed can run the same code: put the plugin's Script in the
place (ServerStorage, where it never runs by itself) and call, from plugin-level code such as
a command bar,  require(thatScript.AutoRun).boot(thatScript).
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local EvalDiscovery = require(script.Parent.EvalDiscovery)
local EvalRunner = require(script.Parent.EvalRunner)
local PlayModeRunner = require(script.Parent.PlayModeRunner)

local MODE = "OpenGameEval"
local PHASE = "OpenGameEvalPhase"
local RESULT = "OpenGameEvalResult"
local PLAY = "OpenGameEvalPlay"

local AutoRun = {}

local busy = false

local function report(result: any)
	local failures = {}
	for _, detail in result.details or {} do
		if not detail.passed then
			table.insert(failures, detail.message)
		end
	end
	return {
		passed = result.fails == 0 and result.error == "",
		checks = result.checks,
		passes = result.passes,
		fails = result.fails,
		error = result.error or "",
		warning = result.warning or "",
		failures = failures,
	}
end

local function crashed(err: any)
	return { checks = 0, passes = 0, fails = 0, error = tostring(err), warning = "", details = {} }
end

local function driverPlays(): boolean
	return ReplicatedStorage:GetAttribute(PLAY) == "driver"
end

-- The checks on the place as it stands, then the play-mode checks when the eval has any.
-- Also returns true when those are injected and wait for a play test the driver starts.
local function checks(evalInfo: any, session: any, runReference: boolean): (any, boolean)
	local result = EvalRunner.check(session, runReference)
	if not PlayModeRunner.hasPlayModeChecks(session.eval) then
		return result, false
	end
	if not driverPlays() then
		PlayModeRunner.merge(result, PlayModeRunner.execute(evalInfo))
		return result, false
	end
	local clients = PlayModeRunner.clientCount(session.eval)
	if clients > 1 then
		local message = `a play test the driver starts has one client, this eval checks {clients}`
		result.error = if result.error ~= "" then result.error .. "\n" .. message else message
		return result, false
	end
	PlayModeRunner.inject(evalInfo, clients)
	return result, true
end

local function publish(evals: { [string]: any }, err: string, phase: string)
	ReplicatedStorage:SetAttribute(RESULT, HttpService:JSONEncode({ error = err, evals = evals }))
	ReplicatedStorage:SetAttribute(PHASE, phase)
end

local function finish(evals: { [string]: any }, err: string)
	for name, r in evals do
		local status = if r.passed then "ALL PASSED" else "FAILED"
		print(`[EvalRunner] {name}: {status} — {r.passes}/{r.checks} checks passed`)
	end
	if err ~= "" then
		warn("[EvalRunner] auto-run: " .. err)
	end
	publish(evals, err, "done")
end

-- The edit DataModel's part is over: the play test the driver starts finishes the run
local function handOver(evals: { [string]: any })
	print("[EvalRunner] auto-run: play-mode checks injected, waiting for a play test")
	publish(evals, "", "play")
end

local function run(mode: string, loadedCode: Folder, evalsFolder: Folder)
	ReplicatedStorage:SetAttribute(RESULT, nil)
	ReplicatedStorage:SetAttribute(PHASE, "running")
	local found = EvalDiscovery.discover(evalsFolder)
	print(`[EvalRunner] auto-run ({mode}): {#found} eval(s) in ServerStorage.Evals`)
	local evals = {}

	if #found == 0 then
		return finish(evals, "no eval in ServerStorage.Evals")
	end
	if driverPlays() and #found ~= 1 then
		return finish(evals, `a play test the driver starts takes one eval in ServerStorage.Evals, found {#found}`)
	end

	if mode == "reference" then
		for _, evalInfo in found do
			EvalRunner.undoPreviousRun()
			local ok, result, playPending = pcall(function()
				local session, failure = EvalRunner.setup(evalInfo, loadedCode, true)
				if not session then
					return failure, false
				end
				return checks(evalInfo, session, true)
			end)
			evals[evalInfo.name] = report(if ok then result else crashed(result))
			if ok and playPending then
				return handOver(evals)
			end
		end
		return finish(evals, "")
	end

	-- agent mode
	if #found ~= 1 then
		return finish(evals, `agent mode takes one eval in ServerStorage.Evals, found {#found}`)
	end
	local evalInfo = found[1]
	local ok, session, failure = pcall(EvalRunner.setup, evalInfo, loadedCode, false)
	if not ok or not session then
		evals[evalInfo.name] = report(if ok then failure else crashed(session))
		return finish(evals, "")
	end

	ReplicatedStorage:SetAttribute(PHASE, "ready")
	while ReplicatedStorage:GetAttribute(PHASE) ~= "check" do
		ReplicatedStorage:GetAttributeChangedSignal(PHASE):Wait()
	end
	ReplicatedStorage:SetAttribute(PHASE, "running")

	local checkOk, result, playPending = pcall(checks, evalInfo, session, false)
	evals[evalInfo.name] = report(if checkOk then result else crashed(result))
	if checkOk and playPending then
		return handOver(evals)
	end
	return finish(evals, "")
end

local function maybeRun(loadedCode: Folder, evalsFolder: Folder)
	local mode = ReplicatedStorage:GetAttribute(MODE)
	if busy or (mode ~= "reference" and mode ~= "agent") then
		return
	end
	busy = true
	task.spawn(function()
		local ok, err = pcall(run, mode, loadedCode, evalsFolder)
		if not ok then
			finish({}, tostring(err))
		end
		busy = false
	end)
end

-- Starts a run now when the place is an evals build, and later when it becomes one.
function AutoRun.start(loadedCode: Folder, evalsFolder: Folder)
	-- Studio loads plugins into the play test's DataModels too: only the edit one runs evals
	if not RunService:IsEdit() then
		return
	end
	ReplicatedStorage:GetAttributeChangedSignal(MODE):Connect(function()
		maybeRun(loadedCode, evalsFolder)
	end)
	-- a place saved after a finished run doesn't run again by being opened
	if ReplicatedStorage:GetAttribute(PHASE) ~= "done" then
		maybeRun(loadedCode, evalsFolder)
	end
end

-- For a Studio without the plugin installed: pluginScript is the plugin's Script, placed in the DataModel.
function AutoRun.boot(pluginScript: Instance)
	local loadedCode = EvalRunner.injectEvalUtils(pluginScript:FindFirstChild("EvalUtils") :: Instance)
	local evalsFolder = ServerStorage:FindFirstChild("Evals")
	if not evalsFolder then
		evalsFolder = Instance.new("Folder")
		evalsFolder.Name = "Evals"
		evalsFolder.Parent = ServerStorage
	end
	AutoRun.start(loadedCode, evalsFolder :: Folder)
end

return AutoRun
