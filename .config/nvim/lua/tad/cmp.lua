local luasnip = require("luasnip")
local float = require("tad.layout").hover_float_opts

for _, ft_path in ipairs(vim.api.nvim_get_runtime_file("lua/tad/snippets/*.lua", true)) do
	assert(loadfile(ft_path))()
end

local function in_comment()
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	-- In Insert mode check the byte before the cursor, including at end of line.
	if vim.api.nvim_get_mode().mode == "i" then
		col = col - 1
	end
	if col < 0 then
		return false
	end
	for _, capture in ipairs(vim.treesitter.get_captures(0, { row - 1, col })) do
		if capture.capture == "comment" then
			return true
		end
	end
	for _, id in ipairs(vim.fn.synstack(row, col + 1)) do
		if vim.fn.synIDattr(vim.fn.synIDtrans(id), "name") == "Comment" then
			return true
		end
	end
	return false
end

local function jump_back()
	if luasnip.locally_jumpable(-1) then
		vim.schedule(function()
			luasnip.jump(-1)
		end)
		return true
	end
end

require("blink.cmp").setup({
	fuzzy = {
		implementation = "lua",
		prebuilt_binaries = { download = false },
	},
	snippets = { preset = "luasnip" },
	keymap = {
		preset = "default",
		["<C-k>"] = false, -- Keep native Insert-mode digraphs.
		["<C-c>"] = { "cancel", "fallback" },
		["<C-n>"] = {
			function(cmp)
				return cmp.select_next({ auto_insert = true })
			end,
			"fallback",
		},
		["<C-p>"] = {
			function(cmp)
				return cmp.select_prev({ auto_insert = true })
			end,
			"fallback",
		},
		-- Custom functions also run in Select mode. Defer edits outside the expr mapping.
		["<Tab>"] = {
			function(cmp)
				return cmp.select_and_accept()
			end,
			"fallback",
		},
		["<C-l>"] = {
			function()
				if luasnip.expand_or_locally_jumpable() then
					vim.schedule(luasnip.expand_or_jump)
					return true
				end
			end,
			"fallback",
		},
		["<C-h>"] = { jump_back, "fallback" },
		["<S-Tab>"] = { jump_back, "fallback" },
	},
	completion = {
		list = { selection = { auto_insert = false } },
		accept = { auto_brackets = { enabled = false } },
		menu = {
			border = float.border,
			winhighlight = float.winhighlight,
			max_height = 12,
			-- Manual completion (Ctrl-Space) still works in comments.
			auto_show = function()
				return not in_comment()
			end,
			draw = { columns = { { "label" }, { "kind" }, { "label_description" } } },
		},
		documentation = {
			auto_show = true,
			auto_show_delay_ms = 250,
			window = vim.deepcopy(float),
		},
	},
	sources = {
		per_filetype = { lua = { inherit_defaults = true, "lazydev" } },
		providers = {
			lazydev = { name = "LazyDev", module = "lazydev.integrations.blink", score_offset = 100 },
			buffer = {
				min_keyword_length = function(ctx)
					return ctx.mode == "default" and 3 or 0
				end,
			},
			snippets = { opts = { show_autosnippets = false } },
		},
	},
})
