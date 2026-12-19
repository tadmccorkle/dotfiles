-- Prune confirmed orphaned Rex snapshots. A preview updates the same
-- missing-pane observations but never deletes a snapshot.
local uv = vim.uv
local grace = 5 * 60 -- Measured from first absence, not when the file was saved.

-- One Rex connection, batched full-ID lookups across all sessions. Looking
-- up the session containing each pane also covers detached panes.
local query = [[
local server = assert(rex.call("server.status", {}))
local lookup = assert(rex.call("target.resolve", { kinds = { "session" }, queries = rex.args.panes }))
return { instance = assert(server.instance_id), results = lookup.results }
]]

local function read_meta(path)
	local file = io.open(path .. ".origin", "r")
	if not file then
		return
	end
	local line = file:read("*l") or ""
	file:close()
	local instance, missing = line:match("^([%x%-]+) (%d+)$")
	return instance, tonumber(missing)
end

local function write_meta(path, instance, missing)
	local fd, tmp = uv.fs_mkstemp(path .. ".origin-XXXXXX")
	if not fd then
		return
	end
	local value = ("%s %d\n"):format(instance, missing)
	local written = uv.fs_write(fd, value, 0)
	uv.fs_close(fd)
	if written ~= #value or not uv.fs_rename(tmp, path .. ".origin") then
		uv.fs_unlink(tmp)
	end
end

local function remove_if_unchanged(entry, instance, missing)
	-- A concurrent restore/save may have replaced the file or its ownership
	-- metadata while the Rex lookup was in flight.
	local file = uv.fs_lstat(entry.path)
	local latest_origin, latest_missing = read_meta(entry.path)
	if
		entry.file
		and file
		and file.type == "file"
		and file.dev == entry.file.dev
		and file.ino == entry.file.ino
		and latest_origin == instance
		and latest_missing == missing
		and uv.fs_unlink(entry.path)
	then
		uv.fs_unlink(entry.path .. ".origin")
	end
end

return function(dir, current, pane, preview)
	local function notify(msg)
		if preview then
			vim.notify("Rex snapshot dry run: " .. msg)
		end
	end

	local endpoint = vim.env.REX_SERVER
	-- Never fall back to a different server if the pane's server is unavailable.
	if not endpoint or endpoint == "" or vim.fn.executable("rex") ~= 1 then
		notify("cannot identify the pane's Rex server; no changes")
		return
	end
	local scan = uv.fs_scandir(dir)
	if not scan then
		return
	end
	local panes, seen, entries = { pane }, { [pane] = true }, {}
	local legacy = 0
	while true do
		local name, kind = uv.fs_scandir_next(scan)
		if not name then
			break
		end
		if kind == "file" and name:match("^session%-.*%.vim$") then
			local path = dir .. "/" .. name
			local id = name:match("^session%-([%x%-]+)%-%w%w%w%w%w%w%.vim$")
			if path ~= current then
				if not id then
					legacy = legacy + 1
				else
					id = "block:" .. id
					entries[#entries + 1] = { path = path, pane = id, file = uv.fs_lstat(path) }
					if not seen[id] then
						panes[#panes + 1] = id
						seen[id] = true
					end
				end
			end
		end
	end

	vim.system(
		{ "rex", "--autostart=false", "--server", endpoint, "do", "-e", query, "--args", "-" },
		{
			stdin = vim.json.encode({ panes = panes }),
			text = true,
			timeout = 5000,
		},
		vim.schedule_wrap(function(result)
			local ok, report = pcall(vim.json.decode, result.stdout or "")
			if
				result.code ~= 0
				or not ok
				or type(report) ~= "table"
				or type(report.results) ~= "table"
				or type(report.instance) ~= "string"
				or not report.instance:match("^[%x%-]+$")
			then
				notify("could not verify Rex's state; no changes")
				return
			end
			local states = {}
			for _, row in ipairs(report.results) do
				states[row.query] = row.status
			end
			if states[pane] ~= "resolved" then
				notify("current pane not found on that Rex server; no changes")
				return
			end

			local instance = report.instance
			if current and uv.fs_stat(current) and read_meta(current) ~= instance then
				write_meta(current, instance, 0)
			end
			local now, pending, unverified = os.time(), 0, legacy
			local eligible = {}
			for _, entry in ipairs(entries) do
				local origin, missing = read_meta(entry.path)
				local status = states[entry.pane]
				if origin ~= instance or not missing then
					unverified = unverified + 1
				elseif status == "resolved" then
					if missing ~= 0 then
						write_meta(entry.path, instance, 0)
					end
				elseif status == "not_found" then
					if missing == 0 or missing > now then
						write_meta(entry.path, instance, now)
						pending = pending + 1
					elseif now - missing < grace then
						pending = pending + 1
					elseif preview then
						eligible[#eligible + 1] = vim.fs.basename(entry.path)
					else
						remove_if_unchanged(entry, instance, missing)
					end
				end
			end
			table.sort(eligible)
			local summary = ("%d eligible, %d in grace period, %d unverified. No snapshots deleted."):format(
				#eligible,
				pending,
				unverified
			)
			notify(summary .. (#eligible > 0 and ("\nWould remove:\n" .. table.concat(eligible, "\n")) or ""))
		end)
	)
end
