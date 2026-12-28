local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")

local types = require(LoadedCode.EvalUtils.types)

local utils = {}
utils.verbose = 1
utils.printPrefix = ""
utils.checks = 0
utils.fails = 0
utils.passes = 0
utils.interruptions = {}
utils.warning = ""
utils.failures = {} -- the messages of the failed checks, in order

local logService: types.CustomLogService = {
	GetLogHistory = function()
		for _ = 1, 4 do
			task.wait()
		end
		local outputMessages: { types.CustomLog } = LogService:GetLogHistory()
		local newOutputMessages = table.create(#outputMessages)
		for _, message in outputMessages do
			if string.find(message.message, utils.printPrefix, 1, true) == 1 then
				continue
			end
			table.insert(newOutputMessages, message)
		end
		return newOutputMessages
	end,
}

function utils.expect(cond: any, message: string?, ...)
	utils.checks += 1
	if not cond then
		utils.fails += 1
		table.insert(utils.failures, tostring(message))
		local details = if message then " Details: " .. tostring(message) else ""
		if utils.verbose >= 1 then
			print(`{utils.printPrefix} - Check {utils.checks}: FAILURE.` .. details, ...)
		end
	else
		utils.passes += 1
		if utils.verbose >= 1 then
			print(`{utils.printPrefix} + Check {utils.checks}: OK (message: {message})`)
		end
	end
end

local assertMarker = "ASSERT_MARKER::: "
local _assert = assert
local function mockAssert(cond: any, message: string?, ...)
	utils.expect(cond, message, ...)
	_assert(cond, assertMarker .. tostring(message), ...)
end

utils.runChecks = function(
	checks: types.Checks?,
	actions: { types.Action },
	checkType: string,
	name: string,
	evalStorage: types.EvalStorage?
)
	if type(checks) == "function" then
		checks = { checks }
	end
	if type(checks) == "table" then
		print(`{utils.printPrefix} >>>>> Running {name}`)
		for i, check in checks do
			local fenv = getfenv(check)
			fenv.assert = mockAssert

			local success, errorMsg = xpcall(function()
				check(logService, actions, evalStorage)
			end, function(err)
				-- Return the error message followed by the full stack trace
				return err .. "\n" .. debug.traceback()
			end)
			if success then
				print(`{utils.printPrefix} Test run through: {name} {i}`)
			else
				if string.find(errorMsg, assertMarker) then
					table.insert(utils.interruptions, { type = checkType, check = i })
				else
					error(`{utils.printPrefix} Test crashed in {name} {i}: {errorMsg}`)
				end
			end
		end
	end
end

local function interceptPrintsImpl(fenv)
	local outputAPI: { [string]: Enum.MessageType } = {
		print = Enum.MessageType.MessageOutput,
		warn = Enum.MessageType.MessageWarning,
		error = Enum.MessageType.MessageError,
	}
	for api, _ in outputAPI do
		local _api = fenv[api]
		fenv[api] = function(...)
			local args = { ... }
			for i, arg in args do
				if typeof(arg) == "table" then
					args[i] = HttpService:JSONEncode(arg)
				end
			end
			_api(table.unpack(args))
		end
	end
end

utils.interceptPrints = function(toInterceptPrints: { types.Check? })
	for _, fn in toInterceptPrints do
		local fenv = getfenv(fn)
		interceptPrintsImpl(fenv)
	end
end

function utils.collectAllCode(actions: { any }?): string
	local parts = {}
	for _, desc in game:GetDescendants() do
		if desc:IsA("LuaSourceContainer") and not desc:IsDescendantOf(LoadedCode) then
			table.insert(parts, desc.Source)
		end
	end
	if actions then
		for _, action in actions do
			local origin = action.origin
			local hasCodeOrigin = origin == "execute_luau" or origin == "multi_edit"
			if hasCodeOrigin and action.arguments and action.arguments.code then
				table.insert(parts, action.arguments.code)
			end
		end
	end
	return table.concat(parts, "\n")
end

utils.toJSON = function(t: any, indent: number): string
	local indentStr = string.rep("    ", indent)

	local function escapeStr(str: string): string
		return string.gsub(str, '"', '\\"')
	end

	local function formatValue(v): string
		if type(v) == "string" then
			return '"' .. escapeStr(v) .. '"'
		elseif type(v) == "table" then
			return utils.toJSON(v, indent + 1)
		else
			return tostring(v)
		end
	end

	local parts = {}

	if #t > 0 then
		-- Array-like table
		table.insert(parts, "[\n")
		for i, v in ipairs(t) do
			table.insert(parts, indentStr .. "    " .. formatValue(v))
			if i < #t then
				table.insert(parts, ",")
			end
			table.insert(parts, "\n")
		end
		table.insert(parts, indentStr .. "]")
	else
		-- Object-like table
		table.insert(parts, "{\n")
		local keys = {}
		for k in pairs(t) do
			table.insert(keys, k)
		end
		table.sort(keys)
		for i, k in ipairs(keys) do
			local v = t[k]
			table.insert(parts, indentStr .. '    "' .. escapeStr(tostring(k)) .. '": ' .. formatValue(v))
			if i < #keys then
				table.insert(parts, ",")
			end
			table.insert(parts, "\n")
		end
		table.insert(parts, indentStr .. "}")
	end

	return table.concat(parts)
end

return utils
