--!nonstrict
-- Noctalia launcher provider for Firefox Bookmarks.
-- Search bookmarks using `/b <search>` or refresh the cache with `/b refresh`.

local function getCachePath()
	local dataDir = noctalia.pluginDataDir()
	if dataDir == nil then
		return nil
	end
	return dataDir .. "/firefox_bookmarks.json"
end

local function findPlacesDb()
	local searchPaths = {
		"~/.config/mozilla/firefox",
		"~/.mozilla/firefox",
		"~/.var/app/org.mozilla.firefox/.mozilla/firefox",
	}

	for _, relPath in ipairs(searchPaths) do
		local baseDir = noctalia.expandPath(relPath)
		if baseDir and noctalia.fileExists(baseDir) then
			local profilesIni = baseDir .. "/profiles.ini"
			if noctalia.fileExists(profilesIni) then
				local content = noctalia.readFile(profilesIni)
				if content then
					for pPath in content:gmatch("Path=([^\r\n]+)") do
						local fullPath = baseDir .. "/" .. pPath .. "/places.sqlite"
						if noctalia.fileExists(fullPath) then
							return fullPath
						end
					end
				end
			end
		end
	end

	-- Fallback search for default-release profile pattern
	local fallback = noctalia.expandPath("~/.config/mozilla/firefox/7tgmw7u6.default-release/places.sqlite")
	if fallback and noctalia.fileExists(fallback) then
		return fallback
	end

	return nil
end

local function extractDomain(url)
	local domain = url:match("^https?://([^/]+)")
	if domain then
		domain = domain:gsub("^.*@", "")
	end
	return domain
end

local function syncBookmarks(onComplete)
	local dbPath = findPlacesDb()
	if not dbPath then
		noctalia.log("firefox-bookmarks: could not locate places.sqlite")
		if onComplete then onComplete(false, "places.sqlite not found") end
		return
	end

	-- Query places.sqlite using sqlite3 in immutable mode so database locks don't interfere
	local querySql = "SELECT b.title, p.url FROM moz_bookmarks b JOIN moz_places p ON b.fk = p.id WHERE b.type = 1 AND p.url LIKE 'http%';"
	local cmd = string.format("sqlite3 -json \"file://%s?immutable=1\" \"%s\"", dbPath, querySql)

	noctalia.runAsync(cmd, function(res)
		if res.exitCode ~= 0 then
			noctalia.log("firefox-bookmarks: sqlite3 query failed: " .. tostring(res.stderr))
			if onComplete then onComplete(false, res.stderr or "sqlite3 query failed") end
			return
		end

		local bookmarks = {}
		local decoded = noctalia.json.decode(res.stdout or "[]")
		if type(decoded) == "table" then
			for _, item in ipairs(decoded) do
				if item.title and item.url then
					local title = noctalia.string.trim(item.title)
					local url = noctalia.string.trim(item.url)
					if title ~= "" and url ~= "" then
						table.insert(bookmarks, {
							title = title,
							url = url,
							domain = extractDomain(url)
						})
					end
				end
			end
		end

		local cachePath = getCachePath()
		if cachePath then
			noctalia.writeFile(cachePath, noctalia.json.encode(bookmarks))
		end

		noctalia.log("firefox-bookmarks: successfully cached " .. #bookmarks .. " bookmarks")
		if onComplete then onComplete(true, #bookmarks) end
	end)
end

local function loadBookmarks()
	local cachePath = getCachePath()
	if cachePath and noctalia.fileExists(cachePath) then
		local raw = noctalia.readFile(cachePath)
		if raw then
			local decoded = noctalia.json.decode(raw)
			if type(decoded) == "table" then
				return decoded
			end
		end
	end
	return nil
end

local function faviconCachePath(domain)
	if not domain or domain == "" then return nil end
	local dataDir = noctalia.pluginDataDir() or (noctalia.expandPath("~/.cache/noctalia"))
	local safe = domain:gsub("[^%w%.%-]", "_")
	local dir = dataDir .. "/favicons"
	return dir .. "/" .. safe .. ".ico", dir
end

local function downloadFavicon(domain, onDone)
	if not domain or domain == "" then return end
	local path, dir = faviconCachePath(domain)
	if not path then return end

	if noctalia.fileExists(path) then
		onDone(path)
		return
	end

	noctalia.mkdirAll(dir)
	local url = "https://www.google.com/s2/favicons?sz=64&domain=" .. noctalia.string.urlEncode(domain)
	noctalia.download(url, path, function(ok)
		if ok then
			onDone(path)
		end
	end)
end

function onQuery(query)
	local text = noctalia.string.trim(query)
	local lowerText = text:lower()

	if lowerText == "refresh" then
		launcher.setResults(query, {
			{
				id = "action:refresh",
				title = "Refresh Firefox Bookmarks",
				subtitle = "Re-index bookmarks from Firefox database",
				glyph = "refresh",
				score = 100,
			}
		})
		return
	end

	local bookmarks = loadBookmarks()

	if not bookmarks then
		-- Initial load if cache doesn't exist
		syncBookmarks(function(ok)
			if ok then
				onQuery(query)
			end
		end)
		launcher.setResults(query, {
			{
				id = "status:loading",
				title = "Loading Firefox Bookmarks...",
				subtitle = "Type /b refresh to sync manually",
				glyph = "clock",
				score = 1,
			}
		})
		return
	end

	local results = {}
	local needFavicons = false

	for _, item in ipairs(bookmarks) do
		local iconPath = faviconCachePath(item.domain)
		local hasIcon = iconPath and noctalia.fileExists(iconPath)

		local glyphVal = hasIcon and nil or "bookmark"
		local iconVal = hasIcon and iconPath or nil

		if not hasIcon and item.domain then
			downloadFavicon(item.domain, function()
				launcher.setResults(query, results)
			end)
		end

		if text == "" then
			table.insert(results, {
				id = item.url,
				title = item.title,
				subtitle = item.url,
				glyph = glyphVal,
				icon = iconVal,
				score = 0,
			})
		else
			local scoreTitle = noctalia.fuzzyScore(text, item.title)
			local scoreUrl = noctalia.fuzzyScore(text, item.url)
			local score = math.max(scoreTitle or 0, scoreUrl or 0)

			if scoreTitle ~= nil or scoreUrl ~= nil then
				table.insert(results, {
					id = item.url,
					title = item.title,
					subtitle = item.url,
					glyph = glyphVal,
					icon = iconVal,
					score = score,
				})
			end
		end
	end

	table.sort(results, function(a, b)
		return (a.score or 0) > (b.score or 0)
	end)

	if #results == 0 then
		table.insert(results, {
			id = "status:empty",
			title = "No bookmarks found",
			subtitle = "Type /b refresh to update index",
			glyph = "bookmark-off",
		})
	end

	launcher.setResults(query, results)
end

local function shellEscape(raw)
	return "'" .. raw:gsub("'", "'\\''") .. "'"
end

function onActivate(id)
	if id == "action:refresh" then
		syncBookmarks(function(ok, detail)
			if ok then
				noctalia.notify("Firefox Bookmarks", "Indexed " .. tostring(detail) .. " bookmarks!")
			else
				noctalia.notifyError("Firefox Bookmarks", "Failed to refresh: " .. tostring(detail))
			end
		end)
		return
	end

	if id:match("^https?://") then
		local command = "xdg-open"
		noctalia.runAsync(command .. " " .. shellEscape(id))
	end
end
