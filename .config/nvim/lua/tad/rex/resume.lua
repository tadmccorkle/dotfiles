local token = vim.env.OSC7577_TOKEN
vim.env.OSC7577_TOKEN = nil -- Don't pass the terminal's token to plugins' subprocesses.
local pane = (vim.env.REX_BLOCK or ""):match("^block:([%w%-]+)$")
if not token or token == "" or not pane then
	return
end

local uv = vim.uv
-- Keep this in sync with resume.trust.nvim in the Rex config, even with XDG_STATE_HOME set.
local dir = uv.os_homedir() .. "/.local/state/nvim/rex-sessions"
local prefix = "session-" .. pane .. "-"
-- The TUI is the parent of the Neovim server running this Lua code.
local tui_pid = uv.os_getppid()
local session

local function report(payload)
	local body = ("pid=%d:time=%d:%s"):format(tui_pid, os.time(), payload)
	assert(io.stderr:write("\27]7577;", body, ":mac=", vim.fn.sha256(body .. ":" .. token), "\27\\"))
	assert(io.stderr:flush())
end

local function snapshot()
	local previous = vim.v.this_session
	local options = vim.o.sessionoptions
	local fd, tmp = uv.fs_mkstemp(dir .. "/" .. prefix .. "XXXXXX")
	assert(fd, tmp)
	uv.fs_close(fd)
	session = session or (tmp .. ".vim")

	-- Don't restore terminal jobs or change the user's active session/options.
	vim.o.sessionoptions = "blank,buffers,curdir,folds,help,tabpages,winsize"
	local ok, err = pcall(vim.cmd.mksession, { args = { tmp }, bang = true, mods = { noautocmd = true } })
	vim.o.sessionoptions = options
	vim.v.this_session = previous
	if ok then
		-- Keep the old snapshot intact if Neovim is interrupted while writing.
		ok, err = uv.fs_rename(tmp, session)
	end
	if not ok then
		uv.fs_unlink(tmp)
		error(err)
	end

	local argv = vim.tbl_map(vim.base64.encode, { "nvim", "-S", session })
	report("argv=" .. table.concat(argv, ","))
end

-- Compare structure, not focus, split dimensions, cursor, or buffer contents.
local function editor_layout()
	local buffers = {}
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.fn.buflisted(buf) == 1 then
			buffers[#buffers + 1] = { buf, vim.api.nvim_buf_get_name(buf) }
		end
	end

	local function split_layout(node)
		if node[1] == "leaf" then
			local win = node[2]
			return { win, vim.api.nvim_win_get_buf(win) }
		end
		return { node[1], vim.tbl_map(split_layout, node[2]) }
	end

	local tabs = {}
	for nr, tab in ipairs(vim.api.nvim_list_tabpages()) do
		tabs[nr] = { tab, split_layout(vim.fn.winlayout(nr)) }
	end
	return { buffers, tabs }
end

vim.api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = function()
		if uv.guess_handle(2) ~= "tty" or #vim.api.nvim_list_uis() == 0 then
			return
		end
		vim.fn.mkdir(dir, "p", 448) -- 0700: snapshots are executable by :source.
		local stat = uv.fs_lstat(dir)
		local private = stat and stat.type == "directory"
		if private and not uv.os_uname().sysname == "Windows_NT" then
			private = stat.mode % 512 ~= 448 or stat.uid ~= uv.os_get_passwd().uid
		end
		if not private then
			vim.notify("Rex resume needs a private (0700) directory: " .. dir, vim.log.levels.WARN)
			return
		end
		-- Reuse a restored snapshot only in its original pane. Loading it in
		-- another pane must not let that editor overwrite or delete it.
		local name = vim.fs.basename(vim.v.this_session)
		if
			vim.fs.dirname(vim.v.this_session) == dir
			and name:sub(1, #prefix) == prefix
			and name:sub(#prefix + 1):match("^%w+%.vim$")
		then
			session = vim.v.this_session
		end

		vim.api.nvim_create_autocmd("VimLeavePre", {
			callback = function()
				-- Losing the TUI can also set exitreason to "quit", so check that it's still attached.
				if
					session
					and vim.v.exitreason == "quit"
					and vim.v.exiting == 0
					and vim.v.dying == 0
					and uv.os_getppid() == tui_pid
					and #vim.api.nvim_list_uis() > 0
					and pcall(report, "clear=1")
				then
					if uv.fs_unlink(session) then
						uv.fs_unlink(session .. ".origin")
					end
				end
			end,
		})

		local saved, observed, timer
		local function save(state)
			local ok, err = pcall(snapshot)
			if ok then
				saved = state
			else
				vim.notify_once("Rex snapshot failed: " .. tostring(err), vim.log.levels.WARN)
			end
		end

		local function cancel_timer()
			if timer then
				vim.fn.timer_stop(timer)
				timer = nil
			end
		end

		local function save_now()
			cancel_timer()
			observed = editor_layout()
			save(observed)
		end
		vim.api.nvim_create_user_command("RexSaveSession", save_now, { desc = "Checkpoint this editor for Rex resume" })
		save_now()

		local prune = require("tad.rex.prune")
		vim.api.nvim_create_user_command("RexPrunableSessions", function()
			prune(dir, session, "block:" .. pane, true)
		end, { desc = "Update missing-pane observations and preview pruning without deleting snapshots" })
		prune(dir, session, "block:" .. pane, false)

		-- Check after commands settle, including split rotations that emit no WinEnter.
		vim.api.nvim_create_autocmd("SafeState", {
			callback = function()
				if vim.fn.getcmdtype() ~= "" then
					return
				end
				local state = editor_layout()
				if vim.deep_equal(state, observed) then
					return
				end
				observed = state
				cancel_timer()
				if not vim.deep_equal(state, saved) then
					timer = vim.fn.timer_start(350, function()
						timer = nil
						if vim.fn.getcmdtype() ~= "" then
							observed = nil -- Recheck when leaving the command line.
							return
						end
						observed = editor_layout()
						if not vim.deep_equal(observed, saved) then
							save(observed)
						end
					end)
				end
			end,
		})
	end,
})
