--!nonstrict
-- Build interactive pacman/yay launch commands from the selected package names.
-- Never adds --noconfirm. An empty selection does not start an update.

local M = {}

function M.validName(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	if string.sub(name, 1, 1) == "-" then
		return false
	end
	return string.match(name, "^[%w@._+:-]+$") ~= nil
end

function M.filterNames(names)
	local kept = {}
	if type(names) ~= "table" then
		return kept
	end
	for _, name in ipairs(names) do
		if M.validName(name) then
			table.insert(kept, name)
		end
	end
	return kept
end

-- kind: "pacman" | "yay" | "both"
-- Returns { ok, error, script, pacmanNames, aurNames }
function M.plan(kind, pacmanNames, aurNames)
	local pacman = M.filterNames(pacmanNames)
	local aur = M.filterNames(aurNames)
	if kind == "pacman" then
		if #pacman == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		return { ok = true, script = "open-pacman.sh", pacmanNames = pacman, aurNames = {} }
	end
	if kind == "yay" then
		if #aur == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		return { ok = true, script = "open-yay.sh", pacmanNames = {}, aurNames = aur }
	end
	if kind == "both" then
		if #pacman == 0 and #aur == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		if #pacman == 0 then
			return { ok = true, script = "open-yay.sh", pacmanNames = {}, aurNames = aur }
		end
		if #aur == 0 then
			return { ok = true, script = "open-pacman.sh", pacmanNames = pacman, aurNames = {} }
		end
		return { ok = true, script = "open-both.sh", pacmanNames = pacman, aurNames = aur }
	end
	return { ok = false, error = "choose_target" }
end

function M.shellArgs(names, quoteFn)
	local parts = {}
	for _, name in ipairs(names or {}) do
		table.insert(parts, quoteFn(name))
	end
	return table.concat(parts, " ")
end

return M
