--!nonstrict
-- Parse `checkupdates` output and interpret its documented exit codes.
-- 0 = updates listed, 1 = failure, 2 = no updates.

local M = {}

local function trim(s)
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

function M.parse(stdout)
	local packages = {}
	if stdout == nil or stdout == "" then
		return packages
	end
	for line in string.gmatch(stdout, "[^\r\n]+") do
		local trimmed = trim(line)
		if trimmed ~= "" then
			local name, oldVer, newVer = string.match(trimmed, "^(%S+)%s+(%S+)%s+%->%s+(%S+)")
			if name ~= nil then
				table.insert(packages, {
					name = name,
					old = oldVer,
					new = newVer,
					line = trimmed,
				})
			else
				table.insert(packages, {
					name = trimmed,
					line = trimmed,
				})
			end
		end
	end
	return packages
end

function M.interpret(exitCode, stdout, stderr, timedOut, stdoutTruncated)
	if timedOut then
		return { ok = false, error = "checkupdates timed out", packages = {}, count = 0 }
	end
	if stdoutTruncated then
		return { ok = false, error = "checkupdates output was truncated", packages = {}, count = 0 }
	end
	if exitCode == 0 then
		local packages = M.parse(stdout)
		return { ok = true, packages = packages, count = #packages }
	end
	if exitCode == 2 then
		return { ok = true, packages = {}, count = 0 }
	end
	local err = stderr
	if err == nil or trim(err) == "" then
		err = "checkupdates failed (exit " .. tostring(exitCode) .. ")"
	else
		err = trim(err)
	end
	return { ok = false, error = err, packages = {}, count = 0 }
end

return M
