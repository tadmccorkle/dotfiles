return {
	{
		"neovim/nvim-lspconfig",
		dependencies = {
			"saghen/blink.cmp", -- Register completion capabilities before enabling servers.
			"williamboman/mason.nvim",
			"williamboman/mason-lspconfig.nvim",
			"WhoIsSethDaniel/mason-tool-installer.nvim",
			"mfussenegger/nvim-lint",
			"stevearc/conform.nvim",
			"b0o/SchemaStore.nvim",
		},
		config = function()
			require("tad.extools")
		end,
	},
	{
		"folke/lazydev.nvim",
		ft = "lua",
		opts = {
			integrations = { cmp = false },
			library = {
				{ path = "${3rd}/luv/library", words = { "vim%.uv" } },
			},
		},
	},
}
