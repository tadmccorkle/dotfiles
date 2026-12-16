return {
	{
		"saghen/blink.cmp",
		version = "1.*",
		dependencies = {
			{
				"L3MON4D3/LuaSnip",
				opts = {
					update_events = "TextChanged,TextChangedI",
					region_check_events = "CursorMoved,InsertEnter",
				},
			},
		},
		config = function()
			require("tad.cmp")
		end,
	},
}
