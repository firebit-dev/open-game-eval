local lib = { thisIsEvalFramework = true }

export type Snapshot = {
	instance_map: { [Instance]: boolean },
	parent: Instance,
	shallow: boolean,
}

function lib.snapshot(parent: Instance?, shallow: boolean?): Snapshot
	local snapshot = {
		instance_map = {},
		parent = parent or game :: Instance,
		shallow = shallow or false,
	}
	local fnc: (Instance) -> { Instance } = if snapshot.shallow
		then snapshot.parent.GetChildren
		else snapshot.parent.GetDescendants
	for _, v in fnc(snapshot.parent) do
		snapshot.instance_map[v] = true
	end
	return snapshot
end

function lib.diff(snapshot: Snapshot): { added: { Instance }, removed: { Instance } }
	local ret = { added = {}, removed = {} }
	local accountedFor = {}
	local fnc: (Instance) -> { Instance } = if snapshot.shallow
		then snapshot.parent.GetChildren
		else snapshot.parent.GetDescendants
	for _, v in fnc(snapshot.parent) do
		accountedFor[v] = true
		if not snapshot.instance_map[v] then
			table.insert(ret.added, v)
		end
	end
	for v, _ in snapshot.instance_map do
		if not accountedFor[v] then
			table.insert(ret.removed, v)
		end
	end

	return ret
end

function lib.waitForDiff(snapshot: Snapshot, maxWait: number?): { added: { Instance }, removed: { Instance } }
	local timeout = maxWait or 240
	local elapsed = 0
	while elapsed < timeout do
		local diff = lib.diff(snapshot)
		if #diff.added > 0 then
			return diff
		end
		task.wait(2)
		elapsed += 2
	end
	return lib.diff(snapshot)
end

function lib.variance(array: { number }): (number, number)
	local sum = 0
	for _, value in array do
		sum = sum + value
	end
	local mean = sum / #array
	local sumSquares = 0
	for _, value in array do
		sumSquares = sumSquares + (value - mean) ^ 2
	end
	return (sumSquares / #array), mean
end

function lib.deviation(array: { number }): (number, number)
	local variance, mean = lib.variance(array)
	return math.sqrt(variance), mean
end

return lib
