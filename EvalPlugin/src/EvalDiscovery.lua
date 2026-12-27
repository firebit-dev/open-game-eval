local EvalDiscovery = {}

function EvalDiscovery.discover(evalsFolder: Folder): { { name: string, module: ModuleScript, meta: any } }
	local results = {}
	for _, child in evalsFolder:GetChildren() do
		if not child:IsA("ModuleScript") then
			continue
		end

		local meta = { hasReference = false, hasCheckScene = false, hasCheckGame = false, hasSetup = false, hasRunConfig = false, promptCount = 0 }
		-- Clone to bypass require() cache so discovery sees latest source
		local clone = child:Clone()
		clone.Name = child.Name .. "_disc"
		clone.Parent = child.Parent
		local ok, eval = pcall(require, clone)
		clone:Destroy()
		if ok and type(eval) == "table" then
			meta.hasReference = type(eval.reference) == "function"
			meta.hasCheckScene = eval.check_scene ~= nil
			meta.hasCheckGame = eval.check_game ~= nil
			meta.hasSetup = type(eval.setup) == "function"
			meta.hasRunConfig = eval.runConfig ~= nil
			if type(eval.prompt) == "table" then
				meta.promptCount = #eval.prompt
			end
		end

		table.insert(results, {
			name = child.Name,
			module = child,
			meta = meta,
		})
	end

	table.sort(results, function(a, b)
		return a.name < b.name
	end)
	return results
end

return EvalDiscovery
