local ServerStorage = game:GetService("ServerStorage")
local HttpService = game:GetService("HttpService")

local EvalDiscovery = require(script.EvalDiscovery)
local EvalRunner = require(script.EvalRunner)
local PlayModeRunner = require(script.PlayModeRunner)
local UIBuilder = require(script.UIBuilder)

local EVAL_FOLDER_NAME = "Evals"
local LOADED_CODE_NAME = "LoadedCode"

local function injectEvalUtils()
	local loadedCode = game:FindFirstChild(LOADED_CODE_NAME)
	if not loadedCode then
		loadedCode = Instance.new("Folder")
		loadedCode.Name = LOADED_CODE_NAME
		loadedCode.Parent = game
	end

	local existing = loadedCode:FindFirstChild("EvalUtils")
	if existing then existing:Destroy() end

	local evalUtilsFolder = Instance.new("Folder")
	evalUtilsFolder.Name = "EvalUtils"
	evalUtilsFolder.Parent = loadedCode

	for _, child in script.EvalUtils:GetChildren() do
		if child:IsA("ModuleScript") then
			child:Clone().Parent = evalUtilsFolder
		end
	end

	return loadedCode
end

local function ensureEvalsFolder()
	local folder = ServerStorage:FindFirstChild(EVAL_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = EVAL_FOLDER_NAME
		folder.Parent = ServerStorage
	end
	return folder
end

local function cleanup()
	local loadedCode = game:FindFirstChild(LOADED_CODE_NAME)
	if loadedCode then
		local evalUtils = loadedCode:FindFirstChild("EvalUtils")
		if evalUtils then evalUtils:Destroy() end
		if #loadedCode:GetChildren() == 0 then loadedCode:Destroy() end
	end
end

---------------------------------------------------------------------
-- Plugin setup
---------------------------------------------------------------------
local toolbar = plugin:CreateToolbar("Eval Runner")
local toggleBtn = toolbar:CreateButton(
	"EvalRunner",
	"Open the Eval Runner panel",
	"rbxassetid://4458901886"
)

local widgetInfo = DockWidgetPluginGuiInfo.new(
	Enum.InitialDockState.Right,
	false, false,
	360, 600, 300, 400
)
local widget = plugin:CreateDockWidgetPluginGui("EvalRunnerWidget", widgetInfo)
widget.Title = "Eval Runner"

---------------------------------------------------------------------
-- State
---------------------------------------------------------------------
local loadedCode = injectEvalUtils()
local evalsFolder = ensureEvalsFolder()

local state = {
	evals = {},
	results = {},
	selected = nil,
	running = false,
}

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------
local ui -- forward declare

local function refreshEvals()
	state.evals = EvalDiscovery.discover(evalsFolder)
	state.results = {}
	state.selected = nil
	ui.refresh(state)
end

local function findEvalInfo(name: string)
	for _, e in state.evals do
		if e.name == name then return e end
	end
	return nil
end

--- Merge play-mode result entries into an edit-mode result table
local function mergePlayResults(result: any, playResults: { any })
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
	end
end

---------------------------------------------------------------------
-- Run single eval: edit checks + play checks (all in one click)
---------------------------------------------------------------------
local function runSingleEval(evalName: string)
	if state.running then return end
	state.running = true
	ui.setRunning(true, evalName)

	local evalInfo = findEvalInfo(evalName)
	if not evalInfo then
		state.running = false
		ui.setRunning(false)
		return
	end

	task.spawn(function()
		EvalRunner.undoPreviousRun()

		-- 1. Edit-mode checks (setup → reference → check_scene)
		ui.setStatus("Running edit checks: " .. evalName)
		local ok, result = pcall(function()
			return EvalRunner.run(evalInfo, loadedCode)
		end)

		if not ok then
			result = {
				checks = 0, passes = 0, fails = 0,
				interruptions = {}, error = tostring(result),
				warning = "", details = {},
			}
		end

		-- 2. Play-mode checks (auto-start via StudioTestService)
		local evalClone = evalInfo.module:Clone()
		evalClone.Name = evalInfo.module.Name .. "_pmcheck"
		evalClone.Parent = evalInfo.module.Parent
		local ok2, eval = pcall(require, evalClone)
		evalClone:Destroy()

		local hasPlayChecks = ok2 and type(eval) == "table" and PlayModeRunner.hasPlayModeChecks(eval)

		if hasPlayChecks then
			ui.setStatus("Starting play-mode checks...")
			local playResults = PlayModeRunner.execute(evalInfo)
			mergePlayResults(result, playResults)

			-- Print play-mode results to main console
			for _, pr in playResults do
				local src = pr.source or "?"
				local idx = pr.index
				local prefix = if idx then `[{src}:{idx}]` else `[{src}]`
				if (pr.checks or 0) > 0 then
					local status = if (pr.fails or 0) == 0 then "PASS" else "FAIL"
					print(`[EvalRunner] {prefix} {status} — {pr.passes or 0}/{pr.checks} checks passed`)
				end
				if pr.error and pr.error ~= "" then
					warn(`[EvalRunner] {prefix} Error: {pr.error}`)
				end
			end
		end

		-- Print summary
		local status = if result.fails == 0 and result.error == "" then "ALL PASSED" else "FAILED"
		print(`[EvalRunner] {evalName}: {status} — {result.passes}/{result.checks} checks passed`)
		if result.error ~= "" then
			warn("[EvalRunner] Error: " .. result.error)
		end

		state.results[evalName] = result
		state.running = false
		ui.setRunning(false)
		ui.setStatus("Ready")
		ui.showResult(evalName, result)
		ui.updateRow(evalName, result)
	end)
end

---------------------------------------------------------------------
-- Other callbacks
---------------------------------------------------------------------
local function exportResults()
	local out = {}
	for name, r in state.results do
		out[name] = {
			checks = r.checks, passes = r.passes, fails = r.fails,
			error = r.error or "", warning = r.warning or "",
		}
	end
	local json = HttpService:JSONEncode(out)

	local ok, _ = pcall(function()
		game:GetService("StudioService"):CopyToClipboard(json)
	end)
	if ok then
		print("[EvalRunner] Results copied to clipboard")
	else
		print("[EvalRunner] Results JSON:")
		print(json)
	end
end

local function resetScene()
	EvalRunner.undoPreviousRun()
	PlayModeRunner.cleanup()
	print("[EvalRunner] Scene reset to pre-eval state")
end

local function onEvalSelected(evalName: string)
	state.selected = evalName
	if state.results[evalName] then
		ui.showResult(evalName, state.results[evalName])
	else
		ui.clearResult()
	end
end

---------------------------------------------------------------------
-- Build UI
---------------------------------------------------------------------
ui = UIBuilder.build(widget, {
	onRefresh = refreshEvals,
	onRun = runSingleEval,
	onReset = resetScene,
	onExport = exportResults,
	onSelect = onEvalSelected,
})

toggleBtn.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)

widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	toggleBtn:SetActive(widget.Enabled)
end)

refreshEvals()

plugin.Unloading:Connect(function()
	PlayModeRunner.cleanup()
	cleanup()
end)
