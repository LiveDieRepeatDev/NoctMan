--!nonstrict
-- Package selection for the updates panel. Every listed package starts
-- selected. Unchecked names are ignored by the full upgrade commands.

local M = {}

function M.packageName(pkg)
	if type(pkg) == "table" and type(pkg.name) == "string" then
		return pkg.name
	end
	if type(pkg) == "string" then
		return pkg
	end
	return nil
end

function M.names(packages)
	local names = {}
	if type(packages) ~= "table" then
		return names
	end
	for _, pkg in ipairs(packages) do
		local name = M.packageName(pkg)
		if name ~= nil and name ~= "" then
			table.insert(names, name)
		end
	end
	return names
end

-- selectedMap: name -> false means unchecked. Missing or true means selected.
function M.selectedNames(packages, selectedMap)
	local names = {}
	if type(packages) ~= "table" then
		return names
	end
	local map = selectedMap
	if type(map) ~= "table" then
		map = {}
	end
	for _, pkg in ipairs(packages) do
		local name = M.packageName(pkg)
		if name ~= nil and name ~= "" and map[name] ~= false then
			table.insert(names, name)
		end
	end
	return names
end

function M.excludedNames(packages, selectedMap)
	local names = {}
	if type(packages) ~= "table" then
		return names
	end
	local map = selectedMap
	if type(map) ~= "table" then
		map = {}
	end
	for _, pkg in ipairs(packages) do
		local name = M.packageName(pkg)
		if name ~= nil and name ~= "" and map[name] == false then
			table.insert(names, name)
		end
	end
	return names
end

function M.allSelected(packages, selectedMap)
	local names = M.names(packages)
	if #names == 0 then
		return false
	end
	return #M.selectedNames(packages, selectedMap) == #names
end

function M.noneSelected(packages, selectedMap)
	return #M.selectedNames(packages, selectedMap) == 0
end

-- Drop selection keys that are no longer in the current lists. New names stay
-- selected because they are absent from the map (absent ~= false).
function M.prune(selectedMap, pacmanPackages, aurPackages)
	local keep = {}
	local map = selectedMap
	if type(map) ~= "table" then
		map = {}
	end
	local function mark(packages)
		for _, name in ipairs(M.names(packages)) do
			if map[name] == false then
				keep[name] = false
			end
		end
	end
	mark(pacmanPackages)
	mark(aurPackages)
	return keep
end

function M.setAll(packages, selectedMap, selected)
	local map = selectedMap
	if type(map) ~= "table" then
		map = {}
	end
	for _, name in ipairs(M.names(packages)) do
		if selected then
			map[name] = nil
		else
			map[name] = false
		end
	end
	return map
end

return M
