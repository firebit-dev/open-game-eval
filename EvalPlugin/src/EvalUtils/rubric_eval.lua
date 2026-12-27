--!nocheck

local LoadedCode = game:FindFirstChild("LoadedCode")
assert(LoadedCode, "Failed to find LoadedCode")

local types = require(LoadedCode.EvalUtils.types)
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
type BaseEval = types.BaseEval

local STUB_SCRIPT = "-- TODO: implement"
local STUB_MODULE = "-- TODO: implement\nreturn nil"
local SOURCE_CAP = 100000
local TOTAL_CAP = 600000

local ROOTS = {
	"ServerScriptService", "ReplicatedStorage", "ServerStorage",
	"StarterGui", "StarterPlayer", "ReplicatedFirst", "Workspace", "Lighting",
}

local function resolveInstance(path)
	local parts = string.split(path, ".")
	local parent = game
	for i, part in ipairs(parts) do
		if i == 1 and (part == "game" or part == "Game") then
			parent = game
			continue
		end
		local ok, inst = pcall(function()
			return (parent :: any)[part]
		end)
		if not ok or not inst then
			local found
			for _, child in ipairs(parent:GetChildren()) do
				if child.Name == part then
					found = child
					break
				end
			end
			if not found then
				for _, child in ipairs(parent:GetChildren()) do
					if string.lower(child.Name) == string.lower(part) then
						found = child
						break
					end
				end
			end
			if not found then
				return nil
			end
			inst = found
		end
		parent = inst
	end
	return parent
end

local function djb2(value)
	local hash = 5381
	for i = 1, #value do
		hash = (hash * 33 + string.byte(value, i)) % 2147483647
	end
	return hash
end

local function serialize(value)
	local valueType = typeof(value)
	if valueType == "Vector3" then
		return string.format("v3(%.4g,%.4g,%.4g)", value.X, value.Y, value.Z)
	elseif valueType == "Vector2" then
		return string.format("v2(%.4g,%.4g)", value.X, value.Y)
	elseif valueType == "CFrame" then
		return "cf(" .. tostring(value) .. ")"
	elseif valueType == "Color3" then
		return string.format("c3(%.4g,%.4g,%.4g)", value.R, value.G, value.B)
	elseif valueType == "EnumItem" then
		return "enum:" .. tostring(value)
	elseif valueType == "UDim2" then
		return "ud2(" .. tostring(value) .. ")"
	elseif valueType == "UDim" then
		return "ud(" .. tostring(value) .. ")"
	elseif valueType == "Instance" then
		return "ref:" .. value:GetFullName()
	elseif valueType == "boolean" or valueType == "number" or valueType == "string" then
		return tostring(value)
	end
	return valueType .. ":" .. tostring(value)
end

local CURATED = {
	{ cls = "BasePart", props = { "Size", "Color", "Material", "Transparency", "Anchored", "CanCollide", "Reflectance", "CastShadow" } },
	{ cls = "ValueBase", props = { "Value" } },
	{ cls = "GuiObject", props = { "Position", "Size", "Visible", "BackgroundColor3", "BackgroundTransparency" } },
	{ cls = "TextLabel", props = { "Text", "TextColor3", "TextScaled" } },
	{ cls = "TextButton", props = { "Text", "TextColor3", "TextScaled" } },
	{ cls = "Light", props = { "Brightness", "Color", "Range", "Enabled" } },
	{ cls = "Humanoid", props = { "WalkSpeed", "JumpPower", "MaxHealth", "Health" } },
	{ cls = "Sound", props = { "SoundId", "Volume", "Looped", "Playing" } },
	{ cls = "Decal", props = { "Texture", "Transparency" } },
	{ cls = "Lighting", props = { "Ambient", "OutdoorAmbient", "ClockTime", "Brightness", "FogColor", "FogEnd", "FogStart", "GeographicLatitude" } },
	{ cls = "WorldRoot", props = { "Gravity" } },
}

local function fingerprint(instance)
	local parts = {}
	local attributesOk, attributes = pcall(function()
		return instance:GetAttributes()
	end)
	if attributesOk and attributes then
		local attributeKeys = {}
		for key in pairs(attributes) do
			table.insert(attributeKeys, key)
		end
		table.sort(attributeKeys)
		for _, key in ipairs(attributeKeys) do
			table.insert(parts, "@" .. key .. "=" .. serialize(attributes[key]))
		end
	end

	local tagsOk, tags = pcall(function()
		return CollectionService:GetTags(instance)
	end)
	if tagsOk and tags and #tags > 0 then
		table.sort(tags)
		table.insert(parts, "#" .. table.concat(tags, ","))
	end

	for _, group in ipairs(CURATED) do
		if instance:IsA(group.cls) then
			for _, property in ipairs(group.props) do
				local propertyOk, value = pcall(function()
					return (instance :: any)[property]
				end)
				if propertyOk then
					table.insert(parts, property .. "=" .. serialize(value))
				end
			end
		end
	end
	return table.concat(parts, "|")
end

local function eachScoped(callback)
	for _, rootName in ipairs(ROOTS) do
		local root = game:FindFirstChild(rootName)
		if root then
			callback(root)
			for _, descendant in ipairs(root:GetDescendants()) do
				callback(descendant)
			end
		end
	end
end

local rubricEval = {}

function rubricEval.buildEval(data): BaseEval
	local snapshot
	local sourceMap
	local fingerprintMap

	local eval = {} :: BaseEval
	eval.scenario_name = data.task_name
	eval.prompt = { { { role = "user", content = data.prompt, request_id = data.request_id } } }
	eval.place = data.place
	eval.difficulty = data.difficulty
	eval.tags = { "rubric" }

	eval.setup = function()
		local blanked, destroyed, missing = 0, 0, 0
		for _, target in ipairs(data.targets) do
			local instance = resolveInstance(target.path)
			if instance then
				if instance:IsA("LuaSourceContainer") then
					instance.Source = if instance:IsA("ModuleScript") then STUB_MODULE else STUB_SCRIPT
					blanked += 1
				elseif target.kind == "instance" then
					instance:Destroy()
					destroyed += 1
				end
			else
				missing += 1
			end
		end

		print(("SETUP_INFO:::%s:::END"):format(HttpService:JSONEncode({
			task_name = data.task_name,
			place = data.place,
			targets = #data.targets,
			blanked = blanked,
			destroyed = destroyed,
			missing = missing,
		})))

		snapshot = {}
		sourceMap = {}
		fingerprintMap = {}
		eachScoped(function(descendant)
			snapshot[descendant] = true
			fingerprintMap[descendant] = fingerprint(descendant)
			if descendant:IsA("LuaSourceContainer") then
				sourceMap[descendant] = djb2(descendant.Source)
			end
		end)
	end

	eval.check_scene = function()
		local solution = {
			added_scripts = {},
			modified_scripts = {},
			added_instances = {},
			property_changes = {},
			removed_paths = {},
			truncated = false,
		}

		pcall(function()
			local budget = TOTAL_CAP
			local function takeSource(source)
				if #source > SOURCE_CAP then
					source = string.sub(source, 1, SOURCE_CAP) .. "\n-- [...TRUNCATED...]"
					solution.truncated = true
				end
				if budget - #source < 0 then
					solution.truncated = true
					return "-- [...OMITTED (size budget)...]"
				end
				budget -= #source
				return source
			end

			local accounted = {}
			eachScoped(function(descendant)
				accounted[descendant] = true
				if not snapshot[descendant] then
					if descendant:IsA("LuaSourceContainer") then
						table.insert(solution.added_scripts, {
							path = descendant:GetFullName(),
							class_name = descendant.ClassName,
							source = takeSource(descendant.Source),
						})
					else
						table.insert(solution.added_instances, {
							path = descendant:GetFullName(),
							class_name = descendant.ClassName,
							fingerprint = fingerprint(descendant),
						})
					end
				else
					if descendant:IsA("LuaSourceContainer") then
						local initialHash = sourceMap[descendant]
						if initialHash ~= nil and djb2(descendant.Source) ~= initialHash then
							table.insert(solution.modified_scripts, {
								path = descendant:GetFullName(),
								class_name = descendant.ClassName,
								source = takeSource(descendant.Source),
							})
						end
					end

					local initialFingerprint = fingerprintMap[descendant]
					if initialFingerprint ~= nil then
						local finalFingerprint = fingerprint(descendant)
						if finalFingerprint ~= initialFingerprint then
							table.insert(solution.property_changes, {
								path = descendant:GetFullName(),
								class_name = descendant.ClassName,
								before = initialFingerprint,
								after = finalFingerprint,
							})
						end
					end
				end
			end)

			for instance in pairs(snapshot) do
				if not accounted[instance] then
					local nameOk, fullName = pcall(function()
						return instance:GetFullName()
					end)
					table.insert(solution.removed_paths, nameOk and fullName or "<destroyed>")
				end
			end
		end)

		print("SOLUTION_JSON:::" .. HttpService:JSONEncode(solution) .. ":::END")
		assert(true, "rubric_solution_captured")
	end

	return eval
end

return rubricEval
