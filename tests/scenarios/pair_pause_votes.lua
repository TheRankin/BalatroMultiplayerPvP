-- Draw vote and Seed Change in the pause menu ask first: Go back sends no vote, Vote sends one.
-- Both players voting then changes the seed, and later ends the match as a draw.
-- Run with scripts/run_pair_gitbash.sh pair_pause_votes (Windows) or run_pair.sh.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local first_seed

local function overlay_button(name)
	local overlay = G.OVERLAY_MENU
	return type(overlay) == "table" and P.find_by_callback(overlay, name) or nil
end

local function votes(tracker)
	local count = 0
	for _ in pairs(PVP.lobby[tracker]._votes) do
		count = count + 1
	end
	return count
end

-- Clicks the button once it is on screen.
local function click(name)
	return {
		until_ = function()
			return overlay_button(name) ~= nil
		end,
		run = function()
			overlay_button(name):click()
		end,
	}
end

local open_pause = {
	run = function()
		G.FUNCS.options()
	end,
}

-- The host opens the vote, goes back, then votes. The guest sees the count and votes too.
local function vote(button, tracker)
	return P.steps(
		P.only("host", open_pause),
		P.only("host", click(button)),
		P.only("host", {
			until_ = function()
				return overlay_button(button .. "_confirmed") ~= nil
			end,
			run = function(S)
				S.check(votes(tracker) == 0, button .. " asks before it votes")
				P.screenshot(button)
			end,
		}),
		P.only("host", click("exit_overlay_menu")),
		P.only("host", {
			wait = 2,
			run = function(S)
				S.check(votes(tracker) == 0, button .. ": Go back sends no vote")
				S.check(not G.OVERLAY_MENU, button .. ": Go back closes the menu")
			end,
		}),
		P.sync(button .. "_went_back"),
		P.only("host", open_pause),
		P.only("host", click(button)),
		P.only("host", click(button .. "_confirmed")),
		{
			until_ = function()
				return votes(tracker) == 1
			end,
			run = function(S)
				S.check(true, P.role .. " counts one " .. button .. " vote")
			end,
		},
		P.sync(button .. "_one_vote"),
		P.only("guest", open_pause),
		P.only("guest", click(button)),
		P.only("guest", click(button .. "_confirmed"))
	)
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.sync("first_run"),
	{
		run = function()
			first_seed = G.GAME.pseudorandom.seed
		end,
	},
	vote("mp_pvp_seed_change", "seed_votes"),
	{
		until_ = function()
			return G.STAGE == G.STAGES.RUN
				and G.GAME.pseudorandom.seed ~= first_seed
				and G.STATE == G.STATES.BLIND_SELECT
				and G.blind_select_opts ~= nil
		end,
		timeout = 60,
		run = function(S)
			S.check(true, P.role .. " restarted on a new seed")
		end,
	},
	P.sync("second_run"),
	P.snapshot("after_seed_change"),
	vote("mp_pvp_draw_vote", "draw_votes"),
	{
		until_ = function()
			return PVP.GAME.draw == true
		end,
		timeout = 30,
		run = function(S)
			S.check(true, P.role .. " match ended as a draw")
		end,
	},
	P.sync("finished")
)
