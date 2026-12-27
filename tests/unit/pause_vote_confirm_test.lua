-- Plain Lua test: Draw vote and Seed Change in the pause menu ask before they vote.
-- Run from the repo root: luajit tests/unit/pause_vote_confirm_test.lua
local opened, closed, votes, contest

G = {
	C = { RED = "red", ORANGE = "orange", BLUE = "blue", GREY = "grey", UI = { TEXT_LIGHT = "light" } },
	UIT = { C = "C", R = "R" },
	UIDEF = {},
	FUNCS = {
		overlay_menu = function(args) opened = args.definition end,
		exit_overlay_menu = function() closed = closed + 1 end,
	},
	SETTINGS = {},
}
PVP = {
	UI = {
		UTILS = {
			create_row = function(config, nodes) return { config = config, nodes = nodes } end,
			create_text_node = function(text) return { text = text } end,
		},
	},
	cast_draw_vote = function() votes[#votes + 1] = "draw" end,
	cast_seed_vote = function() votes[#votes + 1] = "seed" end,
}
function UIBox_button(args) return { button = args.button } end
function create_UIBox_generic_options(args) return args end

local en = dofile("localization/en-us.lua").misc.dictionary
function localize(key) return assert(en[key], "no English text for " .. key) end

dofile("ui/contest_modal.lua")
dofile("ui/pvp_run_options.lua")
PVP.contest_offered = function() return contest end

local function buttons(node, found)
	found = found or {}
	if node.button then found[#found + 1] = node.button end
	for _, child in ipairs(node.nodes or node.contents or {}) do buttons(child, found) end
	return found
end

-- A matchmade match (contest offered) must not send Back to the Forfeit or Contest modal.
for _, offered in ipairs({ false, true }) do
	for button, vote in pairs({ mp_pvp_draw_vote = "draw", mp_pvp_seed_change = "seed" }) do
		opened, closed, votes, contest = nil, 0, {}, offered
		G.FUNCS[button]()
		assert(#votes == 0, button .. " voted without asking")
		assert(opened, button .. " did not ask")
		local shown = buttons(opened)
		assert(#shown == 2, button .. ": want a vote and a back button")

		opened = nil
		G.FUNCS[shown[2]]()
		assert(#votes == 0 and closed == 1 and not opened, button .. ": Back must only close")

		G.FUNCS[shown[1]]()
		assert(#votes == 1 and votes[1] == vote and closed == 2, button .. ": confirming must vote once")
	end
end

-- Forfeit and Contest keep their warning.
for _, kind in ipairs({ "forfeit", "contest" }) do
	local rows = G.UIDEF.pvp_confirm(kind).contents[1].nodes
	assert(#rows == 6 and rows[4].nodes[1].text == en["k_pvp_confirm_" .. kind .. "_warn"], kind .. " lost its warning")
end
print("ok   pause menu votes ask first")
