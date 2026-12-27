-- The in-run player list for 3 players or more, over the blind box at the top of the
-- left HUD. Before the PvP blind each row is "name: [blind icon] what they do"; in it, the rows show
-- scores, highest first. During a normal blind the box holds the target score, so the list
-- closes to a button there. Rules: lib/player_board.lua.
local Board = PVP.PlayerBoard
local Mode = Board.Mode

local REFRESH_SECONDS = 0.2

local view = { box = nil, signature = nil, open = false, context = nil, offset = 0, row_count = 0, wait = 0 }

local function current_lobby()
	local lobby = MPAPI.get_current_lobby()
	return lobby and lobby.mod_id == PVP.id and lobby or nil
end

local function own_location()
	return Board.parse_location(PVP.GAME.location_full)
end

local function read_mode(lobby)
	return Board.mode({
		in_run = G.STAGE == G.STAGES.RUN
			and G.STATE ~= G.STATES.GAME_OVER
			and G.HUD ~= nil
			and not PVP.GAME.eliminated
			and not PVP.is_practice_mode(),
		disabled = PVP.current_ruleset().enemy_location_disabled or PVP.LOBBY.config.disable_live_and_timer_hud,
		player_count = #lobby:get_players(),
		is_pvp = PVP.is_pvp_boss(),
		own = own_location(),
	})
end

local function marked_opponent()
	if view.duel_id ~= nil then return view.duel_id end
	return PVP.current_target_id()
end

local function read_rows(lobby, mode)
	local sources = {
		ref_players = PVP.REF and PVP.REF.players,
		self_id = lobby.player_id,
		own_lives = PVP.GAME.lives,
		cache = PVP._player_lives_cache,
		starting_lives = PVP.LOBBY.config.starting_lives,
	}
	local players = {}
	for i, p in ipairs(lobby:get_players()) do
		players[i] = {
			id = p.id,
			name = p.displayName or p.id,
			away = p.is_away,
			catching_up = lobby:is_player_catching_up(p.id),
			lives = tonumber(PVP.lives_of(p.id, sources)),
		}
	end
	return Board.rows({
		mode = mode,
		players = players,
		state = Board.state(PVP.GAME),
		self_id = lobby.player_id,
		target_id = marked_opponent(),
		own_location = own_location(),
		revealed = G.GAME.current_round and (G.GAME.current_round.hands_played or 0) > 0,
	})
end

local LOCATION_KEYS = {
	loc_shop = "k_board_shop",
	loc_selecting = "k_board_choosing",
	loc_playing = "k_board_playing",
	loc_ready = "k_board_ready",
}

local function status_text(row)
	if row.out then return localize("k_board_out") end
	if row.away then return localize("k_board_offline") end
	if row.catching_up then return localize("k_catching_up") end
	if row.score then return row.masked and "???" or PVP.Score.display(row.score) end
	local key = row.location and LOCATION_KEYS[row.location.type]
	return key and localize(key) or "..."
end

-- The blind a row's icon shows: the one being played, or the next one from the shop.
local function blind_of(row)
	local known = row.location and not (row.out or row.away or row.catching_up)
	return known and G.P_BLINDS[row.location.blind] and row.location.blind or nil
end

local function blind_icon(key)
	local blind = G.P_BLINDS[key]
	local icon = SMODS.create_sprite(0, 0, 0.4, 0.4, blind.atlas or "blind_chips", blind.pos)
	icon:define_draw_steps({
		{ shader = "dissolve", shadow_height = 0.05 * 0.4 * 0.75 },
		{ shader = "dissolve" },
	})
	return icon
end

local function text_node(text, scale, colour, maxw)
	return {
		n = G.UIT.T,
		config = { text = text, scale = scale, colour = colour, shadow = true, maxw = maxw },
	}
end

local function row_node(row, width)
	local dim = row.out or row.away
	local name_colour = dim and G.C.UI.TEXT_INACTIVE or row.is_target and G.C.RED or G.C.WHITE
	local status_colour = dim and G.C.UI.TEXT_INACTIVE or row.score and G.C.GOLD or G.C.UI.TEXT_LIGHT
	local place_w, icon_w, name_w = row.place and 0.35 or 0, row.score and 0 or 0.5, width * 0.5
	local status_w = width - name_w - place_w - icon_w - 0.2
	local nodes = {}
	if row.place then
		nodes[1] = {
			n = G.UIT.C,
			config = { align = "cm", minw = place_w },
			nodes = { text_node(tostring(row.place), 0.32, G.C.UI.TEXT_LIGHT) },
		}
	end
	nodes[#nodes + 1] = {
		n = G.UIT.C,
		config = { align = "cl", minw = name_w, maxw = name_w },
		nodes = { text_node(row.name .. ":", 0.32, name_colour, name_w - 0.15) },
	}
	if not row.score then
		local blind = blind_of(row)
		nodes[#nodes + 1] = {
			n = G.UIT.C,
			config = { align = "cm", minw = icon_w, maxw = icon_w },
			nodes = blind and { { n = G.UIT.O, config = { object = blind_icon(blind) } } } or {},
		}
	end
	nodes[#nodes + 1] = {
		n = G.UIT.C,
		config = { align = row.score and "cr" or "cl", minw = status_w, maxw = status_w },
		nodes = { text_node(status_text(row), 0.32, status_colour, status_w - 0.1) },
	}
	return {
		n = G.UIT.R,
		config = {
			align = "cm",
			minh = 0.48,
			minw = width,
			r = 0.08,
			colour = row.is_self and G.C.DYN_UI.BOSS_MAIN or G.C.DYN_UI.BOSS_DARK,
		},
		nodes = nodes,
	}
end

local function arrow_node(label, button, enabled)
	return {
		n = G.UIT.C,
		config = {
			align = "cm",
			minw = 0.45,
			minh = 0.36,
			r = 0.08,
			colour = enabled and G.C.RED or G.C.UI.BACKGROUND_INACTIVE,
			button = enabled and button or nil,
			hover = enabled,
		},
		nodes = { text_node(label, 0.3, G.C.UI.TEXT_LIGHT) },
	}
end

local function header_node(row_count, width, scrolls)
	local arrows_w = scrolls and 1.1 or 0
	local nodes = {
		{
			n = G.UIT.C,
			config = {
				align = "cm",
				minw = width - arrows_w,
				minh = 0.4,
				r = 0.08,
				colour = G.C.DYN_UI.BOSS_MAIN,
				button = "mp_player_board_toggle",
				hover = true,
			},
			nodes = {
				text_node(
					localize({ type = "variable", key = "k_board_title", vars = { row_count } }),
					0.32,
					G.C.UI.TEXT_LIGHT
				),
			},
		},
	}
	if scrolls then
		nodes[2] = { n = G.UIT.B, config = { w = 0.1, h = 0.1 } }
		nodes[3] = arrow_node("^", "mp_player_board_up", view.offset > 0)
		nodes[4] = { n = G.UIT.B, config = { w = 0.1, h = 0.1 } }
		nodes[5] = arrow_node("v", "mp_player_board_down", view.offset < row_count - Board.VISIBLE_ROWS)
	end
	return { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = nodes }
end

local function definition(rows, open)
	local width = math.max(4, math.min(5, (G.HUD.T.w or 5) - 0.5))
	if not open then width = 2.2 end
	local nodes = { header_node(#rows, width, open and #rows > Board.VISIBLE_ROWS) }
	if open then
		for i = view.offset + 1, math.min(#rows, view.offset + Board.VISIBLE_ROWS) do
			nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = { row_node(rows[i], width) } }
		end
	end
	return {
		n = G.UIT.ROOT,
		config = { align = "tm", colour = open and G.C.BLACK or G.C.CLEAR, r = 0.1, padding = 0.05, minh = open and 3.6 or nil },
		nodes = nodes,
	}
end

-- Everything the drawn list depends on: it is rebuilt only when this changes.
local function signature(rows, open)
	local parts = { tostring(open), tostring(view.offset) }
	for _, row in ipairs(rows) do
		parts[#parts + 1] = table.concat({
			row.id,
			row.name,
			blind_of(row) or "",
			tostring(row.place),
			tostring(row.is_target),
			tostring(row.out or row.away),
			status_text(row),
		}, "\1")
	end
	return table.concat(parts, "\2")
end

local function close_box()
	if view.box and not view.box.REMOVED then view.box:remove() end
	view.box, view.signature = nil, nil
end

-- Blind select keeps the Reroll Boss button in the box the list covers.
local function boss_reroll_shown()
	local vouchers = G.GAME.used_vouchers or {}
	return G.STATE == G.STATES.BLIND_SELECT and (vouchers.v_directors_cut or vouchers.v_retcon) and true or false
end

function PVP.UI.refresh_player_board()
	local lobby = current_lobby()
	local mode = lobby and PVP.GAME and read_mode(lobby) or Mode.HIDDEN
	local anchor = mode ~= Mode.HIDDEN and G.HUD:get_UIE_by_ID("row_blind")
	if not anchor then
		view.open, view.context, view.duel_id = false, nil, nil
		return close_box()
	end
	if view.box and view.box.REMOVED then close_box() end

	-- A click on the title holds until the player moves on to another part of the run.
	local reroll = boss_reroll_shown()
	local context = mode .. tostring(reroll)
	if view.context ~= context then
		view.context, view.offset = context, 0
		view.open = mode ~= Mode.BLIND and not reroll
		-- The next pairing arrives while this PvP blind's results are still shown, so this
		-- one is kept: an id, or false for a player who sits out.
		view.duel_id = nil
		if mode == Mode.PVP and PVP.LOBBY.config.nemesis_pairing then
			view.duel_id = PVP.current_target_id() or false
		end
	end

	local rows = read_rows(lobby, mode)
	view.rows, view.row_count = rows, #rows
	view.offset = Board.clamp_offset(view.offset, #rows)
	local now = signature(rows, view.open)
	if view.box and view.signature == now then return end
	close_box()
	view.signature = now
	view.box = UIBox({
		definition = definition(rows, view.open),
		config = {
			align = view.open and "cm" or "tmi",
			offset = { x = 0, y = view.open and 0 or -0.45 },
			major = anchor,
			bond = "Weak",
		},
	})
end

-- For the scenarios: what is on screen now.
function PVP.UI.player_board_view()
	return { shown = view.box ~= nil, open = view.box ~= nil and view.open, rows = view.rows or {} }
end

local function scroll(by)
	view.offset = Board.clamp_offset(view.offset + by, view.row_count)
	PVP.UI.refresh_player_board()
end

function G.FUNCS.mp_player_board_toggle()
	view.open = not view.open
	PVP.UI.refresh_player_board()
end

function G.FUNCS.mp_player_board_up()
	scroll(-1)
end

function G.FUNCS.mp_player_board_down()
	scroll(1)
end

local wheelmoved_ref = love.wheelmoved
function love.wheelmoved(x, y)
	if view.box and view.open and not G.OVERLAY_MENU and y ~= 0 and view.box:collides_with_point(G.CURSOR.T) then
		return scroll(y > 0 and -1 or 1)
	end
	if wheelmoved_ref then return wheelmoved_ref(x, y) end
end

-- The open list takes the place of whatever the game shows in the blind box.
local function is_covered(object)
	return view.box ~= nil
		and view.open
		and not view.box.REMOVED
		and (object == G.HUD_blind or object == G.blind_prompt_box or object == G.SHOP_SIGN)
end

local uibox_draw_ref = UIBox.draw
function UIBox:draw(...)
	if is_covered(self) then return end
	return uibox_draw_ref(self, ...)
end

local blind_draw_ref = Blind.draw
function Blind:draw(...)
	if self == G.GAME.blind and is_covered(G.HUD_blind) then return end
	return blind_draw_ref(self, ...)
end

local update_ref = Game.update
function Game:update(dt)
	update_ref(self, dt)
	view.wait = view.wait - love.timer.getDelta()
	if view.wait > 0 then return end
	view.wait = REFRESH_SECONDS
	PVP.UI.refresh_player_board()
end
