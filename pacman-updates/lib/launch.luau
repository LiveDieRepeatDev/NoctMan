--!nonstrict
-- Build interactive full-upgrade commands. Unchecked packages are ignored.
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

function M.ignoreList(names)
	local kept = M.filterNames(names)
	if #kept == 0 then
		return ""
	end
	return table.concat(kept, ",")
end

-- kind: "pacman" | "yay" | "both"
-- selected*: names the user left checked
-- ignored*: unchecked names to pass to --ignore
-- Returns { ok, error, script, pacmanIgnore, aurIgnore, fullPacman, fullAur }
function M.plan(kind, pacmanSelected, aurSelected, pacmanIgnored, aurIgnored)
	local pacman = M.filterNames(pacmanSelected)
	local aur = M.filterNames(aurSelected)
	local pacmanIgnore = M.filterNames(pacmanIgnored)
	local aurIgnore = M.filterNames(aurIgnored)
	if kind == "pacman" then
		if #pacman == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		return {
			ok = true,
			script = "open-pacman.sh",
			pacmanIgnore = pacmanIgnore,
			aurIgnore = {},
			fullPacman = #pacmanIgnore == 0,
			fullAur = false,
		}
	end
	if kind == "yay" then
		if #aur == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		return {
			ok = true,
			script = "open-yay.sh",
			pacmanIgnore = {},
			aurIgnore = aurIgnore,
			fullPacman = false,
			fullAur = #aurIgnore == 0,
		}
	end
	if kind == "both" then
		if #pacman == 0 and #aur == 0 then
			return { ok = false, error = "nothing_selected" }
		end
		if #pacman == 0 then
			return {
				ok = true,
				script = "open-yay.sh",
				pacmanIgnore = {},
				aurIgnore = aurIgnore,
				fullPacman = false,
				fullAur = #aurIgnore == 0,
			}
		end
		if #aur == 0 then
			return {
				ok = true,
				script = "open-pacman.sh",
				pacmanIgnore = pacmanIgnore,
				aurIgnore = {},
				fullPacman = #pacmanIgnore == 0,
				fullAur = false,
			}
		end
		return {
			ok = true,
			script = "open-both.sh",
			pacmanIgnore = pacmanIgnore,
			aurIgnore = aurIgnore,
			fullPacman = #pacmanIgnore == 0,
			fullAur = #aurIgnore == 0,
		}
	end
	return { ok = false, error = "choose_target" }
end

function M.shellArgs(ignoreNames, quoteFn)
	local list = M.ignoreList(ignoreNames)
	if list == "" then
		return ""
	end
	return "--ignore " .. quoteFn(list)
end

return M
