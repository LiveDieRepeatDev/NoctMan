--!nonstrict
-- Decide whether a newer NoctMan release or commit is available from GitHub.
-- The service installs a newer copy automatically. Older remotes are refused.

local M = {}

M.REPO = "LiveDieRepeatDev/NoctMan"
M.REPO_URL = "https://github.com/LiveDieRepeatDev/NoctMan"
M.CLONE_URL = "https://github.com/LiveDieRepeatDev/NoctMan.git"
M.RELEASES_URL = "https://api.github.com/repos/LiveDieRepeatDev/NoctMan/releases/latest"
M.COMMIT_URL = "https://api.github.com/repos/LiveDieRepeatDev/NoctMan/commits/main"
M.COMMIT_REF_URL = "https://api.github.com/repos/LiveDieRepeatDev/NoctMan/commits/%s"
M.PLUGIN_TOML_URL = "https://raw.githubusercontent.com/LiveDieRepeatDev/NoctMan/%s/pacman-updates/plugin.toml"
M.ARCHIVE_URL = "https://github.com/LiveDieRepeatDev/NoctMan/archive/%s.tar.gz"
M.COMPARE_URL = "https://api.github.com/repos/LiveDieRepeatDev/NoctMan/compare/%s...%s"

local function trim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

function M.parseVersion(text)
	if type(text) ~= "string" then
		return nil
	end
	local version = string.match(text, 'version%s*=%s*"([^"]+)"')
	if version == nil then
		version = string.match(text, "^%s*v?(%d+%.%d+%.%d+)")
	end
	return version
end

function M.versionParts(version)
	if type(version) ~= "string" then
		return nil
	end
	local cleaned = string.gsub(version, "^v", "")
	local major, minor, patch = string.match(cleaned, "^(%d+)%.(%d+)%.(%d+)")
	if major == nil then
		return nil
	end
	return { tonumber(major), tonumber(minor), tonumber(patch) }
end

-- 1 if a > b, -1 if a < b, 0 if equal or unreadable.
function M.compareVersion(a, b)
	local left = M.versionParts(a)
	local right = M.versionParts(b)
	if left == nil or right == nil then
		return 0
	end
	for i = 1, 3 do
		if left[i] > right[i] then
			return 1
		end
		if left[i] < right[i] then
			return -1
		end
	end
	return 0
end

function M.parseRelease(body)
	if type(body) ~= "string" or trim(body) == "" or trim(body) == "[]" then
		return nil
	end
	local tag = string.match(body, '"tag_name"%s*:%s*"([^"]+)"')
	if tag == nil or tag == "" then
		return nil
	end
	return {
		kind = "release",
		tag = tag,
		version = string.gsub(tag, "^v", ""),
		ref = tag,
	}
end

function M.parseCommit(body)
	if type(body) ~= "string" then
		return nil
	end
	local sha = string.match(body, '"sha"%s*:%s*"([0-9a-f]+)"')
	if sha == nil or #sha < 7 then
		return nil
	end
	return {
		kind = "commit",
		sha = sha,
		ref = sha,
	}
end

function M.parseCompare(body)
	if type(body) ~= "string" then
		return nil
	end
	-- The compare object's status is the one next to ahead_by. Per-file
	-- statuses come later and must not win, including on one compact line.
	local head = string.match(body, "^(.-)%s*\"files\"%s*:") or body
	local status = string.match(head, '"status"%s*:%s*"([^"]+)"')
	if status == nil or status == "" then
		return nil
	end
	return {
		status = status,
		aheadBy = tonumber(string.match(head, '"ahead_by"%s*:%s*(%d+)')),
		behindBy = tonumber(string.match(head, '"behind_by"%s*:%s*(%d+)')),
	}
end

-- GitHub compare base...head reports "ahead" when head is a descendant of base.
function M.isDescendant(compare)
	if type(compare) ~= "table" then
		return false
	end
	if compare.status ~= "ahead" then
		return false
	end
	if compare.behindBy ~= nil and compare.behindBy > 0 then
		return false
	end
	if compare.aheadBy ~= nil and compare.aheadBy < 1 then
		return false
	end
	return true
end

-- installed: { version, commit }
-- remote: { version, commit, kind, ref, descendant }
-- Newer means a higher plugin.toml version, or the same version when the
-- remote commit is a proven descendant of the installed commit.
-- A different commit is not enough. If ancestry cannot be proven, this is false.
function M.isNewer(installed, remote)
	if type(remote) ~= "table" then
		return false
	end
	local localVersion = installed ~= nil and installed.version or nil
	local remoteVersion = remote.version
	local cmp = M.compareVersion(remoteVersion, localVersion)
	if cmp > 0 then
		return true
	end
	if cmp < 0 then
		return false
	end
	local localCommit = installed ~= nil and installed.commit or nil
	local remoteCommit = remote.commit or remote.sha
	if type(localCommit) ~= "string" or localCommit == "" then
		return false
	end
	if type(remoteCommit) ~= "string" or remoteCommit == "" then
		return false
	end
	if localCommit == remoteCommit then
		return false
	end
	return remote.descendant == true
end

function M.isDowngrade(installedVersion, remoteVersion)
	return M.compareVersion(remoteVersion, installedVersion) < 0
end

-- A release or commit install must record the same SHA that the archive uses.
-- mainSha is ignored: a release must not be labeled with the latest main commit.
function M.bindRelease(release, tagSha, _mainSha)
	if type(release) ~= "table" or type(tagSha) ~= "string" or tagSha == "" then
		return nil
	end
	return {
		kind = "release",
		tag = release.tag,
		version = release.version,
		ref = tagSha,
		commit = tagSha,
		sha = tagSha,
	}
end

function M.bindCommit(sha)
	if type(sha) ~= "string" or sha == "" then
		return nil
	end
	return {
		kind = "commit",
		ref = sha,
		commit = sha,
		sha = sha,
	}
end

-- Never mark an unknown local tree as the remote commit just because versions match.
function M.shouldAdoptRemoteCommit(_installedCommit, _remoteVersion, _localVersion)
	return false
end

function M.shouldInstall(installed, remote)
	if type(remote) ~= "table" then
		return false
	end
	if type(remote.ref) == "string" and type(remote.commit) == "string" and remote.ref ~= remote.commit then
		return false
	end
	if M.isDowngrade(installed ~= nil and installed.version or nil, remote.version) then
		return false
	end
	return M.isNewer(installed, remote)
end

function M.tomlUrl(ref)
	return string.format(M.PLUGIN_TOML_URL, ref)
end

function M.archiveUrl(ref)
	return string.format(M.ARCHIVE_URL, ref)
end

function M.compareUrl(installedCommit, remoteCommit)
	return string.format(M.COMPARE_URL, installedCommit, remoteCommit)
end

function M.commitRefUrl(ref)
	return string.format(M.COMMIT_REF_URL, ref)
end

return M
