local utils = {}
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")

utils.descendantsOfClass = function(className, descList)
	local out = {}
	descList = descList or game.Workspace:GetDescendants()
	for _, asset in pairs(descList) do
		if asset:IsA(className) then
			table.insert(out, asset)
		end
	end
	return out
end

utils.table_difference = function(t1, t2)
	local out = {}
	local cache = {}
	local first_t2 = t2[1] -- pop first element, it's gonna get compared to t1 as its converted to a dict

	if not first_t2 then
		warn("No differences between the tables detected.")
		return {} -- No differences
	end

	table.remove(t2, 1)

	local exists = false
	for _, v in ipairs(t1) do
		cache[v] = true
		if v == first_t2 then
			exists = true
		end
	end

	if not exists then
		table.insert(out, first_t2)
	end

	for _, v in ipairs(t2) do
		if not cache[v] then
			table.insert(out, v)
		end
	end

	return out
end

utils.descendantsOfPartialName = function(descList, partialName)
	local out = {}
	for _, asset in pairs(descList) do
		if asset.Name:lower():find(partialName) then
			table.insert(out, asset)
		end
	end
	return out
end

utils.getInstancesIds = function(instances: { Instance }): { string }
	local result: { string } = {}
	for _, instance in ipairs(instances) do
		local guid = instance:GetAttribute("AssistantEvalId")
		if not guid then
			guid = string.sub(HttpService:GenerateGUID(false), 1, 8)
			instance:SetAttribute("AssistantEvalId", guid)
		end
		assert(guid and typeof(guid) == "string", "GUID is not a string")
		table.insert(result, guid)
	end
	return result
end

utils.getDescendantsIds = function(instances: { Instance })
	local descendants = {}
	for _, location in ipairs(instances) do
		for _, v in ipairs(location:GetDescendants()) do
			table.insert(descendants, v)
		end
	end
	-- return utils.getInstancesIds(descendants)
	return descendants
end

utils.getAllReasonableItems = function()
	local services = {
		game:GetService("Workspace"),
		game:GetService("Lighting"),
		game:GetService("MaterialService"),
		game:GetService("ReplicatedFirst"),
		game:GetService("ReplicatedStorage"),
		game:GetService("ServerScriptService"),
		game:GetService("ServerStorage"),
		game:GetService("StarterGui"),
		game:GetService("StarterPack"),
		game:GetService("StarterPlayer"),
		game:GetService("Teams"),
		game:GetService("SoundService"),
	}
	return utils.getDescendantsIds(services)
end

utils.getInstanceById = function(id: string)
	for _, v in ipairs(game:GetDescendants()) do
		if v:GetAttribute("AssistantEvalId") == id then
			return v
		end
	end
	return nil
end

utils.getInstancesByIds = function(ids: { string })
	local idToInstance: { [string]: Instance } = {}
	for _, instance in ipairs(game:GetDescendants()) do
		local id = instance:GetAttribute("AssistantEvalId")
		if id then
			idToInstance[id] = instance
		end
	end

	local result = {}
	for _, id in ids do
		if idToInstance[id] then
			table.insert(result, idToInstance[id])
		end
	end
	return result
end

utils.markInstancesAlreadyExists = function(instances: { Instance })
	for _, instance in ipairs(instances) do
		CollectionService:AddTag(instance, "AssistantEval_AlreadyExists")
	end
end

utils.getInstancesDidNotAlreadyExist = function(instances: { Instance })
	local out = {}
	for _, instance in ipairs(instances) do
		if not CollectionService:HasTag(instance, "AssistantEval_AlreadyExists") then
			table.insert(out, instance)
		end
	end
	return out
end

utils.countOR = function(...)
	local successes = 0
	for _, v in pairs({ ... }) do
		successes += v and 1 or 0
	end
	return successes
end

utils.color3SimilarColorByThreshold = function(c1, c2, d, debugColors) -- Color3-1, Color2-2, distance
	local h1, s1, v1 = c1:ToHSV()
	local h2, s2, v2 = c2:ToHSV()

	local lower, upper = (((h1 * 360) - d) % 360) / 360, (((h1 * 360) + d) % 360) / 360

	if debugColors then
		local lowerColor = Color3.fromHSV(lower, math.clamp(s1 - (40 / 100), 0, 1), math.clamp(v1 - (40 / 100), 0, 1))
		local upperColor = Color3.fromHSV(upper, math.clamp(s1 + (40 / 100), 0, 1), math.clamp(v1 + (40 / 100), 0, 1))
		print("Lower Color Threshold:", lowerColor, "Upper:", upperColor)
	end

	if math.abs(v2 - v1) >= (40 / 100) then
		return false
	end

	if math.abs(s2 - s1) >= (40 / 100) then
		return false
	end

	h1 *= 360
	h2 *= 360

	local dist = math.abs(h2 - h1)

	dist = dist <= 180 and dist or (360 - dist) -- if distance is over 180, the other way was shorter

	return dist <= d
end

utils.getSizeInfoOfModel = function(model)
	local _, size = model:GetBoundingBox()
	local o = {
		size = size,
		x = size.X,
		y = size.Y,
		z = size.Z,
	}

	for i, v in pairs(o) do
		o[string.upper(i)] = v
	end

	o.volume = o.x * o.y * o.z
	o.longestSide = math.max(o.x, o.y, o.z)
	o.shortestSide = math.min(o.x, o.y, o.z)
	o.ratioOfTwoSides = function(s1, s2)
		local options = { x = true, y = true, z = true }
		s1, s2 = s1:lower(), s2:lower()

		assert(
			options[s1] and options[s2],
			debug.traceback("ratioOfTwoSides needs two arguments, both strings of which can only be 'x', 'y', or 'z'!")
		)
		local max, min = math.max(o[s1], o[s2]), math.min(o[s1], o[s2])
		return max / min
	end
	return o
end

utils.ColorInHueRange = function(color, left_bound, right_bound, sat_val_min)
	sat_val_min = sat_val_min or 30
	local h, s, v = color:ToHSV()

	h *= 360
	s *= 100
	v *= 100

	if s < sat_val_min or v < sat_val_min then
		return false
	end

	local inRange: boolean
	if left_bound <= right_bound then -- normal
		inRange = (h >= left_bound and h <= right_bound)
	else -- wrap around
		inRange = (h >= left_bound or h <= right_bound)
	end

	return inRange
end

utils.GetSelected = function(TableSelectionContext)
	local TagService = game:GetService("CollectionService")
	local selectionService = game:GetService("Selection")
	local selectedInstances = {}

	local taggedInstances = TagService:GetTagged("SelectionContext")

	if #taggedInstances > 0 then
		for _, instance in ipairs(taggedInstances) do
			selectedInstances[#selectedInstances + 1] = instance
		end
	else
		for _, selection in ipairs(TableSelectionContext) do
			for _, instance in ipairs(game:GetDescendants()) do
				if instance.Name == selection.instanceName and instance:IsA(selection.className) then
					selectedInstances[#selectedInstances + 1] = instance
					TagService:AddTag(instance, "SelectionContext")
					break
				end
			end
		end
	end

	selectionService:Set(selectedInstances)

	return selectedInstances
end

utils.GetLocalPlayer = function()
	local players = game:GetService("Players")
	local player = players:GetPlayers()[1] or players.PlayerAdded:Wait()

	if not game:GetService("RunService"):IsClient() then
		player:LoadCharacter()
	end

	local character = player.Character or player.CharacterAdded:Wait()

	return player, character
end

utils.CreateScript = function(source, client_is_manditory, context)
	assert(
		client_is_manditory ~= nil and typeof(client_is_manditory) == "boolean",
		"The second argument of CreateScript is critical for operation. It needs to be a bool describing whether or not your code can run in server context."
	)
	context = context or Enum.RunContext.Client

	local newScript = Instance.new("Script")
	newScript.RunContext = context
	newScript.Source = source
	newScript.Parent = game:GetService("ReplicatedStorage")

	return newScript
end

return utils
