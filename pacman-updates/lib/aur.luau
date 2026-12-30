--!nonstrict
-- Parse `yay -Qu` output and drop packages that pacman already lists.
-- yay reports both repo and AUR upgrades, so the AUR icon keeps only names
-- that are absent from the pacman/checkupdates list.

local function loadParse()
	local ok, mod = pcall(require, "./parse.luau")
	if ok and mod ~= nil then
		return mod
	end
	ok, mod = pcall(require, "./lib/parse.luau")
	if ok and mod ~= nil then
		return mod
	end
	local source = debug.getinfo(1, "S").source
	if type(source) == "string" and string.sub(source, 1, 1) == "@" then
		local dir = string.match(string.sub(source, 2), "^(.*)/[^/]+$")
		if dir ~= nil then
			return assert(dofile(dir .. "/parse.luau"))
		end
	end
	return assert(dofile("../pacman-updates/lib/parse.luau"))
end

local parse = loadParse()

local M = {}

local function trim(s)
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

function M.parse(stdout)
	return parse.parse(stdout)
end

function M.names(packages)
	local names = {}
	if type(packages) ~= "table" then
		return names
	end
	for _, pkg in ipairs(packages) do
		if type(pkg) == "table" and type(pkg.name) == "string" and pkg.name ~= "" then
			names[pkg.name] = true
		elseif type(pkg) == "string" and pkg ~= "" then
			names[pkg] = true
		end
	end
	return names
end

function M.excludePacman(yayPackages, pacmanPackages)
	local skip = M.names(pacmanPackages)
	local kept = {}
	if type(yayPackages) ~= "table" then
		return kept
	end
	for _, pkg in ipairs(yayPackages) do
		local name = nil
		if type(pkg) == "table" then
			name = pkg.name
		elseif type(pkg) == "string" then
			name = pkg
		end
		if type(name) == "string" and name ~= "" and not skip[name] then
			table.insert(kept, pkg)
		end
	end
	return kept
end

function M.interpret(exitCode, stdout, stderr, timedOut, stdoutTruncated)
	if timedOut then
		return { ok = false, error = "yay timed out", packages = {}, count = 0 }
	end
	if stdoutTruncated then
		return { ok = false, error = "yay output was truncated", packages = {}, count = 0 }
	end
	local packages = M.parse(stdout)
	-- yay -Qu follows pacman -Qu: 0 when upgrades are listed. Some builds
	-- return 1 when the list is empty, or 1 while still printing upgrades.
	if exitCode == 0 or (exitCode == 1 and (stderr == nil or trim(stderr) == "" or #packages > 0)) then
		return { ok = true, packages = packages, count = #packages }
	end
	local err = stderr
	if err == nil or trim(err) == "" then
		err = "yay failed (exit " .. tostring(exitCode) .. ")"
	else
		err = trim(err)
	end
	return { ok = false, error = err, packages = {}, count = 0 }
end

function M.filterResult(yayResult, pacmanResult)
	if yayResult == nil or yayResult.ok ~= true then
		local err = "yay failed"
		if yayResult ~= nil and yayResult.error ~= nil then
			err = yayResult.error
		end
		return { ok = false, error = err, packages = {}, count = 0 }
	end
	if pacmanResult == nil or pacmanResult.ok ~= true then
		local err = "could not list pacman updates to exclude from the AUR list"
		if pacmanResult ~= nil and pacmanResult.error ~= nil then
			err = pacmanResult.error
		end
		return { ok = false, error = err, packages = {}, count = 0 }
	end
	local packages = M.excludePacman(yayResult.packages, pacmanResult.packages)
	return { ok = true, packages = packages, count = #packages }
end

return M
