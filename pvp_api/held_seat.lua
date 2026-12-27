-- After a restart in the middle of a match, MPAPI offers the kept seat once, when it logs in
-- (ui/reconnect_prompt.lua). The login is often done before the main menu exists, and the menu
-- then opens without that prompt: the player has no way back and the seat runs out. So a seat
-- found before the menu is offered again on it, with MPAPI's own "Seat Still Held" prompt.
local pending = false

local function on_main_menu()
	return G.STAGE == G.STAGES.MAIN_MENU and G.STATE == G.STATES.MENU and G.MAIN_MENU_UI ~= nil
end

MPAPI.on_connection_state_change(function(state, context)
	if state == MPAPI.ConnectionState.CONNECTED and context and context.reconnected_lobby and not on_main_menu() then
		pending = true
	end
end)

-- MPAPI's prompt did reach the player: their answer stands.
for _, name in ipairs({ "mpapi_reconnect_prompt_reconnect", "mpapi_reconnect_prompt_leave" }) do
	local answer_ref = G.FUNCS[name]
	if answer_ref then
		G.FUNCS[name] = function(...)
			pending = false
			return answer_ref(...)
		end
	end
end

-- Called every frame; does nothing unless a seat is waiting for the menu.
function PVP.offer_pending_seat()
	if not pending then return end
	if MPAPI.get_current_lobby() or G.STAGE == G.STAGES.RUN then
		pending = false
		return
	end
	-- Another overlay (the age question, MPAPI's own prompt) comes first.
	if not on_main_menu() or G.OVERLAY_MENU then return end
	pending = false
	local offer = MPAPI._internal and MPAPI._internal.offer_held_seat
	if not offer then return end
	PVP.match_log("info", "Offering the seat kept from before the restart")
	-- Asks the server first: a seat that ran out meanwhile is not offered.
	offer(function() end)
end

local update_ref = Game.update
function Game:update(dt)
	update_ref(self, dt)
	PVP.offer_pending_seat()
end
