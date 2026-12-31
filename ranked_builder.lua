local VERSION = 6
local RELEASE = "2.2"
--[[
     ~ qLocalization
     ~ automatic localization wrapper for Lua menu interfaces

     ~ author: qfun (qfun_g9s)
]]

local qLocalization = (function()
	local lib = {}

	local a = function(...)
		return ...
	end

	local state = {
		lang = Menu.Find("SettingsHidden", "", "", "", "Main", "Language"),
		instances = {},
	}

	local setters = {
		ToolTip = "tooltip",
	}

	local helpers
	do
		helpers = {
			resolve = a(function(root, path)
				for key in path:gmatch("[^.]+") do
					if type(root) ~= "table" then
						return
					end

					root = root[key]
				end

				return root
			end),

			is_object = a(function(value)
				return type(value) == "table" or type(value) == "userdata"
			end),

			has_method = a(function(object, name)
				return helpers.is_object(object) and type(object[name]) == "function"
			end),

			is_menu_object = a(function(value)
				return helpers.has_method(value, "Name") and helpers.has_method(value, "Type")
			end),

			is_list = a(function(value)
				if type(value) ~= "table" or #value == 0 then
					return false
				end

				for i = 1, #value do
					if type(value[i]) ~= "string" then
						return false
					end
				end

				return true
			end),

			is_indexed_list = a(function(object)
				return helpers.has_method(object, "List") and not helpers.has_method(object, "ListEnabled")
			end),
		}
	end

	function lib.new(translations)
		local languages = {}

		for i, name in ipairs(state.lang and state.lang:List() or {}) do
			local code = name:match("%a+")

			if code and translations[code] then
				languages[i - 1] = code
			end
		end

		local localization = {
			translations = translations,
			languages = languages,
			objects = {},
		}

		local methods
		do
			methods = {
				get_language = a(function(language_index)
					if language_index == nil and state.lang then
						language_index = state.lang:Get()
					end

					return localization.languages[language_index] or "en"
				end),

				localize = a(function(path, language_index)
					if type(path) ~= "string" then
						return path
					end

					local language = methods.get_language(language_index)

					return helpers.resolve(localization.translations[language], path)
						or helpers.resolve(localization.translations.en, path)
						or path
				end),

				has = a(function(path)
					if type(path) ~= "string" then
						return false
					end

					return helpers.resolve(localization.translations.en, path) ~= nil
						or helpers.resolve(localization.translations[methods.get_language()], path) ~= nil
				end),

				localize_items = a(function(items, language_index)
					local result, localized = {}, false

					for i = 1, #items do
						local value = items[i]

						if methods.has(value) then
							result[i] = methods.localize(value, language_index)
							localized = true
						else
							result[i] = value
						end
					end

					return result, localized
				end),

				apply = a(function(object, kind, path, language_index)
					if kind == "label" then
						object:ForceLocalization(methods.localize(path, language_index))
					elseif kind == "tooltip" then
						object:ToolTip(methods.localize(path, language_index))
					elseif kind == "items" then
						local value = object:Get()

						object:Update((methods.localize_items(path, language_index)))
						object:Set(value)
					end
				end),

				track = a(function(object, kind, path, apply_now)
					local record = localization.objects[object]

					if record == nil then
						record = {}
						localization.objects[object] = record
					end

					record[kind] = path

					if apply_now then
						methods.apply(object, kind, path)
					end
				end),

				register = a(function(object, path)
					if not methods.has(path) or not helpers.has_method(object, "ForceLocalization") then
						return
					end

					methods.track(object, "label", path, true)
				end),

				update = a(function(language_index)
					for object, record in pairs(localization.objects) do
						for kind, path in pairs(record) do
							methods.apply(object, kind, path, language_index)
						end
					end
				end),

				wrap = a(function(target, bind_self)
					if not helpers.is_object(target) then
						return target
					end

					local proxy

					proxy = setmetatable({}, {
						__index = function(_, key)
							local member = target[key]

							if type(member) ~= "function" then
								return member
							end

							return function(...)
								local args = table.pack(...)

								if bind_self and args[1] == proxy then
									table.remove(args, 1)
									args.n = args.n - 1
								end

								if key == "Switch" and args.n < 2 then
									args[2] = false
									args.n = 2
								end

								local name_path, item_paths

								if setters[key] then
									if methods.has(args[1]) then
										methods.track(target, setters[key], args[1], false)

										args[1] = methods.localize(args[1])
									end
								else
									local name_index = bind_self and 1 or args.n

									if methods.has(args[name_index]) then
										name_path = args[name_index]
									end

									local items_index

									if key == "Combo" then
										items_index = 2
									elseif key == "Update" and helpers.is_indexed_list(target) then
										items_index = 1
									end

									if items_index ~= nil and helpers.is_list(args[items_index]) then
										local items, localized = methods.localize_items(args[items_index])

										if localized then
											item_paths = args[items_index]
											args[items_index] = items
										end
									end
								end

								local results

								if bind_self then
									results = table.pack(member(target, table.unpack(args, 1, args.n)))
								else
									results = table.pack(member(table.unpack(args, 1, args.n)))
								end

								for i = 1, results.n do
									local result = results[i]

									if helpers.is_menu_object(result) then
										if name_path then
											methods.register(result, name_path)
										end

										if item_paths then
											methods.track(result, "items", item_paths, false)
											item_paths = nil
										end

										results[i] = methods.wrap(result, true)
									end
								end

								if item_paths then
									methods.track(target, "items", item_paths, false)
								end

								return table.unpack(results, 1, results.n)
							end
						end,

						__newindex = function(_, key, value)
							target[key] = value
						end,
					})

					return proxy
				end),
			}
		end

		state.instances[methods] = true

		return {
			GetLanguage = methods.get_language,

			Get = methods.localize,
			Localize = methods.localize,

			Update = methods.update,
			Register = methods.register,

			Wrap = methods.wrap,

			WrapLibrary = function(library)
				return methods.wrap(library, false)
			end,
		}
	end

	if state.lang then
		state.lang:SetCallback(function(this)
			local language_index = this:Get()

			for methods in pairs(state.instances) do
				methods.update(language_index)
			end
		end, true)
	else
		Log.Write("[qLocalization] Language widget not found, using English fallback")
	end

	return lib
end)()
local localization = qLocalization.new({
	en = {
		rb_group_main = "Main",
		rb_group_look = "What to show",
		rb_enable = "Enable",
		rb_enable_tip = "Item build from a neural network\ntrained on matches of your rank",
		rb_gear_extra = "Extra",
		rb_debug = "Debug log",
		rb_debug_tip = "Writes what the script is doing\nto the log",
		rb_key = "Show or hide",
		rb_key_tip = "Press to hide the panel\nand press again to bring it back",
		rb_bind_name = "Ranked Builder",
		rb_rank = "Rank",
		rb_rank_tip = "Auto takes the lobby medal\nor your own MMR if it is hidden",
		rb_rank_auto = "Auto",
		rb_rank_1 = "Herald",
		rb_rank_2 = "Guardian",
		rb_rank_3 = "Crusader",
		rb_rank_4 = "Archon",
		rb_rank_5 = "Legend",
		rb_rank_6 = "Ancient",
		rb_rank_7 = "Divine",
		rb_role = "Role",
		rb_role_tip = "Auto takes the lane from the draft\nand later your place in team gold",
		rb_role_auto = "Auto",
		rb_role_1 = "Carry",
		rb_role_2 = "Mid",
		rb_role_3 = "Offlane",
		rb_role_4 = "Soft support",
		rb_role_5 = "Hard support",
		rb_foes = "COUNTER ITEMS",
		rb_control = "TEAM LACKS CONTROL", rb_control_tip = "allies with a reliable stun: %d",
		rb_scale = "Size",
		rb_odds = "bought by %d%%, wins %d%%",
		rb_odds_few = "bought by %d%%, few games",
		rb_odds_rare = "rarely bought here",
		rb_versus = "against", rb_vs_hero = "answer to %s: players buy it %.1fx more often", rb_vs_item = "%s has %s: players buy it %.1fx more often",
		rb_vs_mate = "%s already has %s, the aura does not stack", rb_vs_out = "replaces %s",
		rb_core = "core for the hero", rb_defer = "Delay", rb_samples = "similar purchases",
		rb_wait = "Thinking",
		rb_missing = "No model file for this rank",
		rb_server_missing = "Add server.txt to the ranked_builder folder",
		rb_server_down = "Advice server does not answer, trying again soon",
		rb_server_sec = "Server: answered %d s ago",
		rb_server_min = "Server: answered %d min ago",
		rb_unknown = "Select rank manually",
		rb_pick = "Waiting for the hero",
		rb_shop_role = "Role: %s, chosen by you",
		rb_shop_role_auto = "Role: %s, detected",
		rb_shop_start = "STARTING ITEMS",
		rb_shop_core = "RECOMMENDED BUILD", rb_shop_early = "EARLY ITEMS",
		rb_shop_sit = "ALSO BUILT",
		rb_shop_back = "Dota guide",
		rb_pos_1 = "Carry (1)",
		rb_pos_2 = "Mid (2)",
		rb_pos_3 = "Offlane (3)",
		rb_pos_4 = "Support (4)",
		rb_pos_5 = "Hard support (5)",
		rb_need = "%s gold to go",
		rb_enough = "Enough gold", rb_sell = "SELL", rb_sell_line = "No free slot: sell %s", rb_full = "No free slot",
		rb_status_quick = "Quick buy: %s",
		rb_rc_from = "Built from",
		rb_rc_whole = "Bought as is, no parts",
		rb_rc_into = "Builds into",
		rb_swap = "SELL AND REPLACE", rb_swap_out = "Sell %s", rb_swap_in = "Instead of %s", rb_swap_less = "%s has %s: players buy it %d%% less often",
		rb_after = "WHAT NEXT", rb_after_up = "Upgrade of %s",
		rb_unseen = "ENEMIES GO INVISIBLE", rb_unseen_tip = "Nobody in your team can see them:",
		rb_ransom_ok = "Buyback %s: enough gold", rb_ransom_low = "Buyback %s: %s short", rb_ransom_after = "Buyback %s: %s short after this purchase",
		rb_hidden = "HIDDEN BY YOU", rb_hidden_tip = "Left click the item to advise it again", rb_hide_on = "Do not advise: %s", rb_show_on = "Advise again: %s", rb_hide_all = "all heroes",
		rb_rc_hint = "Right click: buy · Shift: new quick buy · Ctrl+Shift: add",
		rb_shop = "Build in the shop",
		rb_shop_tip = "Replaces the Dota guide\nwhile the shop is open",
		rb_gpm = "%d / %d gold/min", rb_gpm_tip = "You / usual for this hero, role and rank", rb_wait_min = "%s more, ~%d min", rb_skill_at = "at level %d",
		rb_buy = "Buy", rb_buy_part = "Buy a part", rb_buy_quick = "To quick buy", rb_buy_tip = "Left click: buy · Shift: new quick buy · Ctrl+Shift: add",
		rb_hud = "Small panel outside the shop",
		rb_hud_tip = "Small panel on the screen\nwhile the shop is closed.\nDrag it anywhere with the mouse",
		rb_shop_role_none = "Role is not known yet",
		rb_shop_soon = "OFTEN BOUGHT NOW",
		rb_shop_vary_n = "Build %d of %d",
		rb_shop_fresh = "Refresh",
		rb_shop_fresh_tip = "Calculates the items again\nfrom what you own now",
		rb_status_buy = "Buying: %s",
		rb_server = "Advice from server",
		rb_server_tip = "Sends your Umbrella login and match data over HTTPS\nfor server advice and player statistics.",
		rb_update = "Auto update",
		rb_update_tip = "Downloads a new version outside a match\nfrom the server or from GitHub.\nInstalled version: " .. RELEASE,
		rb_update_now = "Update now",
		rb_update_now_tip = "Checks for a new version and installs it right away,\neven during a match. All scripts reload.",
		rb_update_busy = "Checking...",
		rb_update_latest = "Up to date, version " .. RELEASE,
		rb_update_failed = "Failed, try again",
		rb_update_name = "Rename the file to ranked_builder.lua",
		rb_update_out = "Version %s is out: settings, gear next to auto update",
		rb_update_later = "Version %s is out, installs after the match",
		rb_update_done = "Updated to version %s",
		rb_skill = "Level up hint",
		rb_skill_tip = "Shows the ability to level\nabove the ability bar\nwhile you have a free point",
		rb_level = "Level up",
		rb_shop_model = "%s model",
		rb_shop_skills = "SKILL ORDER",
		rb_shop_talents = "TALENTS",
		rb_shop_share = "%d%% pick this",
		rb_shop_neutrals = "NEUTRAL ITEMS, TIER %d",
		rb_pool = "My heroes",
		rb_pool_tip = "The draft shows the best of these first\nand then the best of all the others",
		rb_draft_own = "%s, my heroes",
		rb_draft_rest = "Best of the others",
		rb_draft_none = "None of your heroes fit this role",
		rb_draft = "Draft", rb_draft_top = "Top",
		rb_draft_tip = "Win chance, heroes to pick for you and the team,\nand who to fear after the picks",
		rb_draft_chance = "Win chance",
		rb_draft_pick = "Who to pick: %s",
		rb_draft_any = "Who to pick",
		rb_draft_empty = "Nobody else has picked yet",
		rb_draft_vs = "strong against %s",
		rb_draft_with = "good with %s",
		rb_draft_weak = "weak against %s",
		rb_draft_meta = "wins often on this rank",
		rb_draft_risk = "enemies can still answer with %s",
		rb_draft_ban = "Who to ban",
		rb_draft_often = "picked in %.0f%% of matches",
		rb_scale_tip = "Draft, small panel and level up hint.\nThe shop panel fits the shop itself",
		rb_gear_update = "Update",
		rb_draft_take = "Pick",
		rb_draft_fear = "Who to watch out for",
		rb_draft_team = "For teammates",
		rb_draft_seat = "chose this role",
		rb_draft_free = "open role",
		rb_draft_team_tip = "Click a hero to suggest it to the team",
		rb_draft_duels = "Who beats whom",
		rb_draft_duels_unit = "% to win chance",
		rb_foe_sil = "silence",
		rb_foe_inv = "goes invisible",
		rb_foe_jump = "jumps in",
		rb_foe_ill = "illusions, summons",
		rb_foe_heal = "heals",
		rb_foe_ctl = "control",
		rb_foe_tgt = "targets one hero",
		rb_draft_lane = "Lane: %s",
		rb_draft_gold = "%+d gold",
		rb_draft_easy = "easy lane %+d",
		rb_draft_hard = "hard lane %+d",
		rb_foe_esc = "slips away",
		rb_foe_mag = "magic damage",
		rb_foe_phys = "strong attacks",
		rb_foe_eva = "attacks miss it",
		rb_foe_pas = "strong passives",
		rb_foe_save = "saves allies",
		rb_foe_tank = "hard to kill",
		rb_rule_1 = "Removes silence",
		rb_rule_2 = "Hits through evasion",
		rb_rule_3 = "Saves from a sudden jump",
		rb_rule_4 = "Protects from magic damage",
		rb_rule_5 = "Blocks a targeted spell",
		rb_rule_5_lotus_orb = "Reflects targeted spells",
		rb_rule_6 = "Cuts healing",
		rb_rule_7 = "Reveals invisible heroes",
		rb_rule_8 = "Protects from attacks",
		rb_rule_9 = "Clears illusions",
	},
	ru = {
		rb_group_main = "Основное",
		rb_group_look = "Что показывать",
		rb_enable = "Включить",
		rb_enable_tip = "Сборка от нейросети, обученной\nна матчах твоего ранга",
		rb_gear_extra = "Дополнительно",
		rb_debug = "Отладка в лог",
		rb_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		rb_key = "Показать или скрыть",
		rb_key_tip = "Нажми, чтобы скрыть панель,\nи еще раз, чтобы вернуть",
		rb_bind_name = "Ranked Builder",
		rb_rank = "Ранг",
		rb_rank_tip = "Авто берет среднюю медаль лобби,\nа если она скрыта, твой MMR",
		rb_rank_auto = "Авто",
		rb_rank_1 = "Рекрут",
		rb_rank_2 = "Страж",
		rb_rank_3 = "Рыцарь",
		rb_rank_4 = "Герой",
		rb_rank_5 = "Легенда",
		rb_rank_6 = "Властелин",
		rb_rank_7 = "Божество",
		rb_role = "Роль",
		rb_role_tip = "Авто берет линию из драфта,\nа позже место по золоту в команде",
		rb_role_auto = "Авто",
		rb_role_1 = "Керри",
		rb_role_2 = "Мид",
		rb_role_3 = "Сложная",
		rb_role_4 = "Четверка",
		rb_role_5 = "Пятерка",
		rb_foes = "ПРОТИВ ВРАГОВ",
		rb_control = "МАЛО КОНТРОЛЯ", rb_control_tip = "союзников с надёжным станом: %d",
		rb_scale = "Размер",
		rb_odds = "берут %d%%, побед %d%%",
		rb_odds_few = "берут %d%%, игр мало",
		rb_odds_rare = "здесь берут редко",
		rb_versus = "против", rb_vs_hero = "ответ на %s: берут в %.1f раза чаще", rb_vs_item = "у %s есть %s: берут в %.1f раза чаще",
		rb_vs_mate = "у %s уже есть %s, аура не складывается", rb_vs_out = "вместо %s",
		rb_core = "основа героя", rb_defer = "Отложить", rb_samples = "похожих покупок",
		rb_wait = "Считаю",
		rb_missing = "Нет файла модели для этого ранга",
		rb_server_missing = "Положи server.txt в папку ranked_builder",
		rb_server_down = "Сервер не отвечает, скоро попробую снова",
		rb_server_sec = "Сервер: ответ %d сек назад",
		rb_server_min = "Сервер: ответ %d мин назад",
		rb_unknown = "Выбери ранг вручную",
		rb_pick = "Жду выбора героя",
		rb_shop_role = "Роль: %s, выбрана вручную",
		rb_shop_role_auto = "Роль: %s, автоматически",
		rb_shop_start = "НА СТАРТ",
		rb_shop_core = "МАРШРУТ СБОРКИ", rb_shop_early = "РАННИЕ ПРЕДМЕТЫ",
		rb_shop_sit = "АЛЬТЕРНАТИВЫ",
		rb_shop_back = "Гайд Доты",
		rb_pos_1 = "Керри (1)",
		rb_pos_2 = "Центр (2)",
		rb_pos_3 = "Сложная линия (3)",
		rb_pos_4 = "Поддержка (4)",
		rb_pos_5 = "Полная поддержка (5)",
		rb_need = "не хватает %s",
		rb_enough = "Хватает золота", rb_sell = "ПРОДАЙ", rb_sell_line = "Нет слота: продай %s", rb_full = "Нет свободного слота",
		rb_status_quick = "В квикбай: %s",
		rb_rc_from = "Собирается из",
		rb_rc_whole = "Покупается целиком",
		rb_rc_into = "Входит в",
		rb_swap = "ПРОДАЙ И ЗАМЕНИ", rb_swap_out = "Продай %s", rb_swap_in = "Вместо %s", rb_swap_less = "у %s есть %s: такой предмет берут на %d%% реже",
		rb_after = "ЧТО ДАЛЬШЕ", rb_after_up = "Улучшение %s",
		rb_unseen = "У ВРАГОВ НЕВИДИМОСТЬ", rb_unseen_tip = "В команде нечем увидеть:",
		rb_ransom_ok = "Выкуп %s: золота хватает", rb_ransom_low = "Выкуп %s: не хватает %s", rb_ransom_after = "Выкуп %s: после покупки не хватит %s",
		rb_hidden = "СКРЫТО ТОБОЙ", rb_hidden_tip = "Нажми на предмет левой, чтобы снова его советовать", rb_hide_on = "Не советовать: %s", rb_show_on = "Снова советовать: %s", rb_hide_all = "всем героям",
		rb_rc_hint = "ПКМ: купить · Shift: новый квикбай · Ctrl+Shift: добавить",
		rb_shop = "Сборка в лавке",
		rb_shop_tip = "Заменяет гайд Доты,\nпока открыт магазин",
		rb_gpm = "%d / %d золота/мин", rb_gpm_tip = "Ты / норма для героя, роли и ранга", rb_wait_min = "ещё %s, ~%d мин", rb_skill_at = "на %d уровне",
		rb_buy = "Купить", rb_buy_part = "Купить деталь", rb_buy_quick = "В квикбай", rb_buy_tip = "ЛКМ: купить · Shift: новый квикбай · Ctrl+Shift: добавить",
		rb_hud = "Мини-панель вне лавки",
		rb_hud_tip = "Небольшая панель на экране,\nпока магазин закрыт.\nПеретаскивается мышкой куда угодно",
		rb_shop_role_none = "Роль пока не определена",
		rb_shop_soon = "ЧАСТО ПОКУПАЮТ СЕЙЧАС",
		rb_shop_vary_n = "Сборка %d из %d",
		rb_shop_fresh = "Обновить",
		rb_shop_fresh_tip = "Считает предметы заново\nпо тому, что у тебя есть",
		rb_status_buy = "Покупаю: %s",
		rb_server = "Советы с сервера",
		rb_server_tip = "Передаёт логин Umbrella и данные матча по HTTPS\nдля рекомендаций и статистики игроков.",
		rb_update = "Автообновление",
		rb_update_tip = "Скачивает новую версию, пока ты не в матче,\nс сервера или с GitHub.\nСтоит версия " .. RELEASE,
		rb_update_now = "Обновить сейчас",
		rb_update_now_tip = "Ищет новую версию и сразу ставит её,\nдаже во время матча. Все скрипты перезагрузятся.",
		rb_update_busy = "Проверяю...",
		rb_update_latest = "Стоит последняя версия " .. RELEASE,
		rb_update_failed = "Не вышло, нажми ещё раз",
		rb_update_name = "Назови файл ranked_builder.lua",
		rb_update_out = "Вышла версия %s: настройки, шестерёнка у автообновления",
		rb_update_later = "Вышла версия %s, поставится после матча",
		rb_update_done = "Обновлено до версии %s",
		rb_skill = "Подсказка прокачки",
		rb_skill_tip = "Показывает над способностями,\nчто качать, пока есть\nсвободное очко",
		rb_level = "Качай",
		rb_shop_model = "Модель: %s",
		rb_shop_skills = "ПРОКАЧКА",
		rb_shop_talents = "ТАЛАНТЫ",
		rb_shop_share = "так выбирают %d%%",
		rb_shop_neutrals = "НЕЙТРАЛКИ, УРОВЕНЬ %d",
		rb_pool = "Мои герои",
		rb_pool_tip = "Драфт сначала покажет лучших из них,\nа ниже лучших из остальных",
		rb_draft_own = "%s, мои герои",
		rb_draft_rest = "Лучшие из остальных",
		rb_draft_none = "Из ваших героев на эту роль никого",
		rb_draft = "Драфт", rb_draft_top = "Топ",
		rb_draft_tip = "Шанс на победу, кого взять тебе и команде,\nа после пиков кого опасаться",
		rb_draft_chance = "Шанс на победу",
		rb_draft_pick = "Кого взять: %s",
		rb_draft_any = "Кого взять",
		rb_draft_empty = "Остальные ещё не выбрали",
		rb_draft_vs = "силён против %s",
		rb_draft_with = "хорош с %s",
		rb_draft_weak = "слаб против %s",
		rb_draft_meta = "часто побеждает на этом ранге",
		rb_draft_risk = "могут ответить: %s",
		rb_draft_ban = "Кого банить",
		rb_draft_often = "берут в %.0f%% матчей",
		rb_scale_tip = "Драфт, мини-панель и подсказка прокачки.\nПанель в лавке сама подстраивается под лавку",
		rb_gear_update = "Обновление",
		rb_draft_take = "Пикнуть",
		rb_draft_fear = "Кого опасаться",
		rb_draft_team = "Тиммейтам",
		rb_draft_seat = "выбрал эту роль",
		rb_draft_free = "свободная роль",
		rb_draft_team_tip = "Нажми на героя, чтобы предложить команде",
		rb_draft_duels = "Кто кого",
		rb_draft_duels_unit = "% к шансу",
		rb_foe_sil = "сайленс",
		rb_foe_inv = "инвиз",
		rb_foe_jump = "врывается",
		rb_foe_ill = "иллюзии, призывы",
		rb_foe_heal = "лечится",
		rb_foe_ctl = "контроль",
		rb_foe_tgt = "в одну цель",
		rb_draft_lane = "Линия: %s",
		rb_draft_gold = "%+d золота",
		rb_draft_easy = "лёгкая линия %+d",
		rb_draft_hard = "тяжёлая линия %+d",
		rb_foe_esc = "легко убегает",
		rb_foe_mag = "магия",
		rb_foe_phys = "сильные атаки",
		rb_foe_eva = "атаки мимо",
		rb_foe_pas = "пассивки",
		rb_foe_save = "спасает своих",
		rb_foe_tank = "живучий",
		rb_rule_1 = "Снимает безмолвие",
		rb_rule_2 = "Пробивает уклонение",
		rb_rule_3 = "Спасает от врыва",
		rb_rule_4 = "Защищает от магии",
		rb_rule_5 = "Блокирует направленное заклинание",
		rb_rule_5_lotus_orb = "Отражает направленные заклинания",
		rb_rule_6 = "Режет лечение",
		rb_rule_7 = "Раскрывает невидимых",
		rb_rule_8 = "Защищает от атак",
		rb_rule_9 = "Чистит иллюзии",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get

local K = {
	FOLDER = "scripts\\ranked_builder\\",
	BUDGET = 0.0007,
	STEP = 5,
	LOOK = 1,
	DEM_SHARE = 0.3,
	REFRESH = 30,
	FIGHT = 15,
	FIGHT_MEMORY = 180,
	HITS = 4096,
	DAMAGE_COL = { [1] = 9, [2] = 10, [4] = 11 },
	PLAYERS = 10,
	BAG = 9,
	CONTROL = {
		[2] = true, [3] = true, [7] = true, [14] = true, [16] = true, [18] = true, [19] = true, [20] = true,
		[26] = true, [27] = true, [28] = true, [29] = true, [33] = true, [37] = true, [38] = true, [41] = true,
		[42] = true, [49] = true, [65] = true, [69] = true, [71] = true, [81] = true, [84] = true, [86] = true,
		[88] = true, [96] = true, [97] = true, [104] = true, [112] = true, [129] = true, [137] = true,
	},
	PLAN_FROM = 0,
	PLAN_ANSWERS = 2,
	PLAN_CORE = 3,
	PLAN_CHANCE = 0.25,
	UNSEEN_FROM = 300,
	RANSOM_FROM = 1800,
	RANSOM_SUPPORT = 2400,
	RANSOM_REST = 480,
	UNSEEN = {
		[9] = true, [16] = true, [32] = true, [46] = true, [56] = true, [62] = true, [63] = true, [74] = true,
		[83] = true, [88] = true, [123] = true,
	},
	UNSEEN_ITEMS = { invis_sword = true, silver_edge = true, glimmer_cape = true, shadow_amulet = true },
	TRACKS = { [28] = true, [62] = true },
	CONTROL_FEW = 1,
	CONTROL_SHARE = 15,
	CONTROL_FROM = 900,
	STAY = 0.5,
	BEGUN = 0.45,
	SELL = 0.6,
	STEP_SHARE = 40,
	EARLY = 2,
	EARLY_SHARE = 30,
	EARLY_LAST = 900,
	SUPPORT_SLOTS = 4,
	VARIANTS = 3,
	VARY = 1.5,
	SOLID = 60,
	RARE = 7,
	RAW = {
		demon_edge = true, eagle = true, hyperstone = true, mystic_staff = true, reaver = true, relic = true, ultimate_orb = true,
	},
	STACK = {
		tango = 3, clarity = 1, flask = 1, enchanted_mango = 1, faerie_fire = 1, ward_observer = 1, ward_sentry = 1, smoke_of_deceit = 1,
		dust = 1,
	},
	WALK = { power_treads = true, phase_boots = true, arcane_boots = true, tranquil_boots = true },
	SLOTS = 6,
	KEEP = 0.3,
	ODDS_GAMES = 50,
	START_GOLD = 600,
	GOLD_CAP = 65535,
	REASON = 0.12,
	COUNTERS = 3,
	COUNTER_FLOOR = 25,
	LANE = { [1] = 1, [2] = 3, [4] = 2, [8] = 4, [16] = 5 },
	SIDES = { 0, 1, 1, 1, 1, 2, 2, 2, 2, 2 },
	BOOTS = { travel_boots = true, travel_boots_2 = true, guardian_greaves = true, boots_of_bearing = true },
	FREE = {
		tpscroll = true, aegis = true, cheese = true, courier = true, flying_courier = true, ward_observer = true, ward_sentry = true, ward_dispenser = true,
	},
	SKIP = {},
}
for _, key in ipairs({
	"clarity", "flask", "tango", "tango_single", "enchanted_mango", "faerie_fire", "blood_grenade",
	"ward_observer", "ward_sentry", "ward_dispenser", "dust", "smoke_of_deceit", "tpscroll", "cheese",
	"tome_of_knowledge", "courier", "flying_courier", "moon_shard_consumed",
}) do
	K.SKIP[key] = true
end

local function read_file(name, size, folder)
	local dir = Engine.GetCheatDirectory() or ""
	if dir ~= "" and not dir:match("[\\/]$") then dir = dir .. "\\" end
	local file = io.open(dir .. (folder or K.FOLDER) .. name, "rb")
	if not file then return nil end
	local body = file:read(size or "a")
	file:close()
	return body
end

local ui = {}
local pool = { ids = {}, items = {} }

do
	local tab = UI.Create("Scripts", "Scripts", "Ranked Builder")
	tab:Icon("\u{f5dc}")

	local page = tab:Create("Settings")
	local g_main = page:Create("rb_group_main", Enum.GroupSide.Left)
	local g_look = page:Create("rb_group_look", Enum.GroupSide.Right)

	ui.enable = g_main:Switch("rb_enable", true, "\u{f011}")
	ui.enable:ToolTip("rb_enable_tip")
	local g_gear = ui.enable:Gear("rb_gear_extra")
	ui.debug = g_gear:Switch("rb_debug", false, "\u{f188}")
	ui.debug:ToolTip("rb_debug_tip")

	ui.rank = g_main:Combo("rb_rank", { "rb_rank_auto", "rb_rank_1", "rb_rank_2", "rb_rank_3", "rb_rank_4", "rb_rank_5", "rb_rank_6", "rb_rank_7" }, 0)
	ui.rank:Icon("\u{f091}")
	ui.rank:ToolTip("rb_rank_tip")

	ui.role = g_main:Combo("rb_role", { "rb_role_auto", "rb_role_1", "rb_role_2", "rb_role_3", "rb_role_4", "rb_role_5" }, 0)
	ui.role:Icon("\u{f4d7}")
	ui.role:ToolTip("rb_role_tip")

	for id, unit, name in (read_file("draft.txt") or ""):gmatch("N\t(%d+)\t([%w_]+)\t([^\n]+)") do
		pool.ids[name] = tonumber(id)
		pool.items[#pool.items + 1] = { name, "panorama/images/heroes/icons/" .. unit .. "_png.vtex_c", false }
	end
	if #pool.items > 0 then
		ui.pool = g_main:MultiSelect("rb_pool", pool.items, false)
		ui.pool:ToolTip("rb_pool_tip")
	end

	ui.server = g_main:Switch("rb_server", true, "\u{f233}")
	ui.server:ToolTip("rb_server_tip")
	ui.update = g_main:Switch("rb_update", true, "\u{f021}")
	ui.update:ToolTip("rb_update_tip")
	ui.update_now = ui.update:Gear("rb_gear_update"):Button("rb_update_now", function() end)
	ui.update_now:ToolTip("rb_update_now_tip")

	ui.key = g_main:Bind("rb_key", Enum.ButtonCode.KEY_NONE, "\u{f11c}")
	ui.key:ToolTip("rb_key_tip")
	ui.key:Properties(L("rb_bind_name"))

	ui.shop = g_look:Switch("rb_shop", true, "\u{f07a}")
	ui.shop:ToolTip("rb_shop_tip")
	ui.hud = g_look:Switch("rb_hud", true, "\u{f108}")
	ui.hud:ToolTip("rb_hud_tip")
	ui.draft = g_look:Switch("rb_draft", true, "\u{f0c0}")
	ui.draft:ToolTip("rb_draft_tip")
	ui.skill = g_look:Switch("rb_skill", true, "\u{f062}")
	ui.skill:ToolTip("rb_skill_tip")
	ui.scale = g_look:Slider("rb_scale", 80, 160, 100, "%d%%")
	ui.scale:Icon("\u{f065}")
	ui.scale:ToolTip("rb_scale_tip")
end

local function refresh_disabled()
	local off = not ui.enable:Get()
	for name, widget in pairs(ui) do
		if name ~= "enable" then widget:Disabled(off) end
	end
end

ui.enable:SetCallback(refresh_disabled, true)

local LOG = Logger("Ranked Builder")

local function log(text)
	if ui.debug:Get() then
		LOG:info(text)
	end
end

local state = { next = 0, images = {}, titles = {}, history = {}, seen = {}, who = {}, notes = {}, hidden = false }

local function note(topic, text)
	if state.notes[topic] == text then return end
	state.notes[topic] = text
	log(text)
end

local net = { until_t = 0 }

function net.spent()
	local job = net.job
	if not job then return false end
	if job.moved and os.clock() >= net.until_t then return true end
	job.moved = true
	return false
end

function net.memo(fn)
	local job = net.job
	if not job then return fn() end
	local at = job.at
	at.n = at.n + 1
	local slot = at[at.n] or {}
	at[at.n] = slot
	if not slot.value then
		slot.n, job.at = 0, slot
		local value = fn()
		job.at = at
		if not value then return nil end
		for i = 1, slot.n do slot[i] = nil end
		slot.value = value
	end
	local copy = {}
	for key, value in pairs(slot.value) do copy[key] = value end
	return copy
end

function net.resume(job)
	job.root = job.root or {}
	job.root.n, job.at, job.moved, net.job = 0, job.root, false, job
	net.until_t = os.clock() + K.BUDGET
	local done = job.run()
	net.job = nil
	return done
end

function net.gelu_table()
	local values = {}
	for i = 0, 4097 do
		local x = (i - 2048) / 256
		local z = math.abs(x) / math.sqrt(2)
		local t = 1 / (1 + 0.5 * z)
		local erfc = t * math.exp(-z * z - 1.26551223 + t * (1.00002368 + t * (0.37409196 + t * (0.09678418
			+ t * (-0.18628806 + t * (0.27886807 + t * (-1.13520398 + t * (1.48851587 + t * (-0.82215223 + t * 0.17087277)))))))))
		values[i] = x * (x >= 0 and 1 - erfc / 2 or erfc / 2)
	end
	return values
end

function net.gelu(x)
	if x >= 7.99 then return x end
	if x <= -7.99 then return 0 end
	local p = (x + 8) * 256
	local i = math.floor(p)
	local a = net.curve[i]
	return a + (net.curve[i + 1] - a) * (p - i)
end

function net.open(body)
	local version, rank, matches, quality, names, at = body:match("^RB([134]) (%d+) (%d+) ([%d.]+)\n([^\n]+)\n()")
	if not rank then return nil end
	local model = { version = tonumber(version), rank = tonumber(rank), matches = tonumber(matches), quality = tonumber(quality) }
	local parts, sizes, stop = {}, {}, at - 1
	for name, count in names:gmatch("(%S+):(%d+)") do
		local size = tonumber(count)
		parts[#parts + 1] = { name = name, size = size }
		sizes[name], stop = size, stop + size * 4
	end
	if stop ~= #body then return nil end
	if model.version >= 3 and (sizes.scale ~= 87 or sizes["context.w"] ~= 87 * 96 or sizes["combat.w"] ~= 96 * 96) then return nil end
	net.curve = net.curve or net.gelu_table()
	return { body = body, model = model, parts = parts, part = 1, i = 1, at = at }
end

function net.load(body)
	if body then net.loading = net.open(body) end
	local file = net.loading
	if not file then return nil end
	local model, pack = file.model, "<" .. ("f"):rep(128)
	while file.parts[file.part] do
		local name, n = file.parts[file.part].name, file.parts[file.part].size
		local own = name:match("^base%.(.+)")
		if own and not model.base then model.base = { version = 1 } end
		local place, field = own and model.base or model, own or name
		local out = place[field] or {}
		place[field] = out
		while file.i <= n - n % 128 do
			if net.spent() then return nil end
			table.move({ string.unpack(pack, file.body, file.at) }, 1, 128, file.i, out)
			file.at, file.i = file.at + 512, file.i + 128
		end
		for i = file.i, n do
			out[i], file.at = string.unpack("<f", file.body, file.at)
		end
		file.part, file.i = file.part + 1, 1
	end
	net.loading = nil
	return model
end

function net.affine(model, name, x, from, to)
	return net.memo(function()
		if net.spent() then return nil end
		local w, b, n, out = model[name .. ".w"], model[name .. ".b"], #x, {}
		for i = from or 1, to or #b do
			local at, sum = (i - 1) * n, b[i]
			for j = 1, n do sum = sum + w[at + j] * x[j] end
			out[#out + 1] = sum
		end
		return out
	end)
end

function net.norm(model, name, x)
	if not x then return nil end
	local w, b, n, sum, var = model[name .. ".w"], model[name .. ".b"], #x, 0, 0
	for i = 1, n do sum = sum + x[i] end
	local mean = sum / n
	for i = 1, n do var = var + (x[i] - mean) ^ 2 end
	local scale = 1 / math.sqrt(var / n + 1e-5)
	for i = 1, n do x[i] = (x[i] - mean) * scale * w[i] + b[i] end
	return x
end

function net.layer(model, index, tokens, last)
	local count, mixed = #tokens, {}
	for i = 1, count do
		mixed[i] = net.affine(model, "in" .. index, tokens[i], last and i > 1 and 97 or 1, 288)
		if not mixed[i] then return nil end
		if last and i > 1 then mixed[i] = table.move(mixed[i], 1, 192, 97, {}) end
	end

	local function attend(i)
		local joined, q = {}, mixed[i]
		for head = 0, 3 do
			local from, weights, top, total = head * 24, {}, -math.huge, 0
			for k = 1, count do
				local key, dot = mixed[k], 0
				for d = from + 1, from + 24 do dot = dot + q[d] * key[96 + d] end
				weights[k] = dot / math.sqrt(24)
				if weights[k] > top then top = weights[k] end
			end
			for k = 1, count do
				weights[k] = math.exp(weights[k] - top)
				total = total + weights[k]
			end
			for d = from + 1, from + 24 do
				local sum = 0
				for k = 1, count do sum = sum + weights[k] * mixed[k][192 + d] end
				joined[d] = sum / total
			end
		end
		local x, add = {}, net.affine(model, "out" .. index, joined)
		if not add then return nil end
		for d = 1, 96 do x[d] = tokens[i][d] + add[d] end
		net.norm(model, "norm1" .. index, x)
		local wide = net.affine(model, "up" .. index, x)
		if not wide then return nil end
		for d = 1, #wide do wide[d] = net.gelu(wide[d]) end
		add = net.affine(model, "down" .. index, wide)
		if not add then return nil end
		for d = 1, 96 do x[d] = x[d] + add[d] end
		return net.norm(model, "norm2" .. index, x)
	end
	local out = {}
	for i = 1, last and 1 or count do
		out[i] = net.memo(function() return attend(i) end)
		if not out[i] then return nil end
	end
	return out
end

function net.append(out, w, id, n)
	for i = id * n + 1, id * n + n do out[#out + 1] = w[i] end
end

function net.run(model, input)
	local tokens, rows = {}, {}
	for i = 1, K.PLAYERS do
		local p, x = input.players[i], {}
		local raw = (model.version == 4 and p.observed) or p.items
		local ids = raw
		if i > 5 and model.notable then
			ids = {}
			for _, id in ipairs(raw) do
				local row = model.notable[id + 1]
				if row > 0 then ids[#ids + 1], rows[#rows + 1] = id, math.floor(row) end
			end
		end
		net.append(x, model.hero, p.hero, 40)
		for d = 1, 32 do
			local sum = 0
			for _, id in ipairs(ids) do sum = sum + model.item[id * 32 + d] end
			x[#x + 1] = sum / 2
		end
		net.append(x, model.side, K.SIDES[i], 8)
		x[81], x[82] = p.level / 15, p.gold / 12000
		tokens[i] = net.affine(model, "project", x)
		if not tokens[i] then return nil end
		if model.scale and p.dem and input.time > 0 then
			local ctx = {}
			for j, scale in ipairs(model.scale) do
				local value = p.dem[j] or 0
				if model.live and model.live[(i - 1) * #model.scale + j] == 0 then value = 0 end
				ctx[j] = math.min(5, math.max(0, value / scale))
			end
			local z = net.affine(model, "context", ctx)
			if not z then return nil end
			for j, v in ipairs(z) do z[j] = v / (1 + math.exp(-v)) end
			local residual = net.affine(model, "combat", z)
			if not residual then return nil end
			for j, v in ipairs(residual) do tokens[i][j] = tokens[i][j] + v end
		end
	end
	tokens = net.layer(model, 0, tokens, false)
	local top = tokens and net.layer(model, 1, tokens, true)
	if not top then return nil end
	local x = top[1]
	table.move(model.patch, 1, 12, 97, x)
	net.append(x, model.priority, input.priority, 8)
	x[117] = input.time / 1800
	x = net.norm(model, "norm", net.affine(model, "head", x))
	if not x then return nil end
	for i = 1, #x do x[i] = x[i] / (1 + math.exp(-x[i])) end
	x.foes, x.rows = {}, rows
	for i = 6, K.PLAYERS do x.foes[#x.foes + 1] = input.players[i].hero end
	return x
end

function net.scores(model, x, block, ids)
	local out, base = {}, block * state.items.count
	local w, b, n = model["last.w"], model["last.b"], #x
	local versus, counter, count = block < 3 and model.versus, block < 3 and model.counter, state.items.count
	for first = 1, #ids, 32 do
		local part = net.memo(function()
			if net.spent() then return nil end
			local rows = {}
			for i = first, math.min(first + 31, #ids) do
				local at = (base + ids[i]) * n
				local sum = b[base + ids[i] + 1]
				for j = 1, n do sum = sum + w[at + j] * x[j] end
				for _, hero in ipairs(versus and x.foes or {}) do sum = sum + (versus[(hero * 3 + block) * count + ids[i] + 1] or 0) end
				for _, row in ipairs(counter and x.rows or {}) do sum = sum + counter[((row - 1) * 3 + block) * count + ids[i] + 1] end
				rows[ids[i]] = sum
			end
			return rows
		end)
		if not part then return nil end
		for id, sum in pairs(part) do out[id] = sum end
	end
	return out
end

function net.logp(scores)
	local top, total, out = -math.huge, 0, {}
	for _, v in pairs(scores) do top = math.max(top, v) end
	for _, v in pairs(scores) do total = total + math.exp(v - top) end
	for id, v in pairs(scores) do out[id] = v - top - math.log(total) end
	return out
end

function net.blend(dem, base, share)
	share = share or K.DEM_SHARE
	local out = net.logp(dem)
	for id, v in pairs(net.logp(base)) do out[id] = share * out[id] + (1 - share) * v end
	return net.logp(out)
end

local function sorted(scores)
	local ids = {}
	for id in pairs(scores) do ids[#ids + 1] = id end
	table.sort(ids, function(a, b)
		if scores[a] == scores[b] then return a < b end
		return scores[a] > scores[b]
	end)
	return ids
end

local function load_items(body)
	local items = { count = 1, id = {}, key = {}, cost = {}, dota = {}, parts = {}, major = {}, late = {}, buy = {}, rules = {} }
	local marked = {}
	local function mark(list, id)
		if id and not marked[id] then
			marked[id] = true
			list[#list + 1] = id
		end
	end
	for key, cost, major, parts, dota in body:gmatch("I\t([^\t\n]+)\t(%d+)\t(%d)\t([^\t\n]*)\t?(%d*)") do
		local id = items.count
		items.count = id + 1
		items.id[key], items.key[id], items.cost[key], items.dota[key] = id, key, tonumber(cost), tonumber(dota)
		local list = {}
		for part in parts:gmatch("[^,]+") do list[#list + 1] = part end
		items.parts[key] = list
		if major == "1" then
			items.major[#items.major + 1] = id
			mark(items.late, id)
		end
		if not key:find("^recipe_") and not K.FREE[key] then items.buy[#items.buy + 1] = id end
	end
	for score, heroes, triggers, options in body:gmatch("R\t(%d+)\t([^\t]*)\t([^\t]*)\t([^\n]*)") do
		local rule = { score = tonumber(score), heroes = {}, triggers = {}, options = {}, text = "rb_rule_" .. #items.rules + 1 }
		for hero in heroes:gmatch("%d+") do rule.heroes[tonumber(hero)] = true end
		for key in triggers:gmatch("[^,]+") do rule.triggers[key] = true end
		for key in options:gmatch("[^,]+") do
			rule.options[#rule.options + 1] = key
			mark(items.late, items.id[key])
		end
		items.rules[#items.rules + 1] = rule
	end
	return items
end

local function contains(key, part)
	for _, k in ipairs(state.items.parts[key] or {}) do
		if k == part or contains(k, part) then return true end
	end
	return false
end

local function has(owned, key)
	if owned[key] then return true end
	for k in pairs(owned) do
		if contains(k, key) then return true end
	end
	return false
end

local function remaining(key, owned)
	local left, cost, need = {}, state.items.cost[key] or 0, {}
	for k, n in pairs(owned) do left[k] = n end
	local function walk(item)
		local recipe = "recipe_" .. item
		if (state.items.cost[recipe] or 0) > 0 and not left[recipe] then need[#need + 1] = recipe end
		for _, part in ipairs(state.items.parts[item] or {}) do
			if (left[part] or 0) > 0 then
				left[part] = left[part] - 1
				cost = cost - (state.items.cost[part] or 0)
			else
				if #(state.items.parts[part] or {}) == 0 then need[#need + 1] = part end
				walk(part)
			end
		end
	end
	walk(key)
	return math.max(0, cost), need
end

local function slots_for(input)
	local free = (input.owned.ultimate_scepter_2 and 1 or 0) + (input.owned.moon_shard and 1 or 0)
	return (input.role.id > 3 and K.SUPPORT_SLOTS or K.SLOTS) + free
end

local function choose_build(major, late, owned, slots)
	local items, set = state.items, {}
	local function add(key)
		for i = #set, 1, -1 do
			if set[i] == key or contains(set[i], key) or (K.BOOTS[key] and K.BOOTS[set[i]] and not contains(key, set[i])) then return end
		end
		for i = #set, 1, -1 do
			if contains(key, set[i]) then
				set[i] = key
				return
			end
		end
		if #set < slots then set[#set + 1] = key end
	end
	for _, id in ipairs(items.major) do
		if owned[items.key[id]] then add(items.key[id]) end
	end
	local pool = {}
	for _, id in ipairs(items.major) do pool[id] = K.RAW[items.key[id]] and -math.huge or late[id] end
	for _, id in ipairs(sorted(pool)) do
		if #set >= slots or pool[id] == -math.huge then break end
		add(items.key[id])
	end
	table.sort(set, function(a, b)
		local x, y = owned[a] ~= nil, owned[b] ~= nil
		if x ~= y then return x end
		if x then return a < b end
		return major[items.id[a]] > major[items.id[b]]
	end)
	return set
end

local function choose_start(scores, owned, cash, old)
	local items, have, planned, count = state.items, {}, {}, {}
	for key, n in pairs(owned or {}) do
		if (items.cost[key] or 0) > 0 and not K.FREE[key] then have[key] = n end
	end
	local order, kit, buy, follows = {}, {}, {}, old ~= nil
	for _, e in ipairs(old or {}) do planned[e.key] = (planned[e.key] or 0) + e.count end
	for key, n in pairs(have) do follows = follows and n <= (planned[key] or 0) end
	if follows then
		kit = old
	else
		for key, n in pairs(have) do order[#order + 1], count[key] = key, n end
		table.sort(order)
		local p, left = net.logp(scores), next(have) and math.min(K.START_GOLD, cash) or K.START_GOLD
		while true do
			local best, value = nil, 0
			for id, v in pairs(p) do
				local key = items.key[id]
				local n, cost = count[key] or 0, items.cost[key]
				local limit = cost == 0 and 1 or 4
				local rate = math.exp(v) / (n + 1)
				if n < limit and cost <= left and (rate > value or (rate == value and best and id < best)) then best, value = id, rate end
			end
			if not best or value < 0.01 then break end
			local key = items.key[best]
			if not count[key] then order[#order + 1] = key end
			count[key], left = (count[key] or 0) + 1, left - items.cost[key]
		end
		local placed = {}
		for _, e in ipairs(old or {}) do
			if count[e.key] and not placed[e.key] then
				kit[#kit + 1], placed[e.key] = { key = e.key, count = count[e.key] }, true
			end
		end
		for _, key in ipairs(order) do
			if not placed[key] then kit[#kit + 1] = { key = key, count = count[key] } end
		end
	end
	for _, e in ipairs(kit) do
		local n = e.count - (have[e.key] or 0)
		if n > 0 then buy[#buy + 1] = { key = e.key, count = n } end
	end
	return buy, kit
end

local function choose_counters(input, late, owned, times)
	local place, found, order = {}, {}, {}
	local known = state.roles.T[input.players[1].hero]
	for i, id in ipairs(sorted(late)) do place[id] = i end
	for _, rule in ipairs(state.items.rules) do
		local who, score, closed = {}, 0, false
		for _, key in ipairs(rule.options) do closed = closed or has(owned, key) end
		for i = 6, closed and 0 or K.PLAYERS do
			local foe = input.players[i]
			local shown = nil
			for key in pairs(foe.shown or {}) do
				if rule.triggers[key] and (not shown or key < shown) then shown = key end
			end
			if rule.heroes[foe.hero] or shown then
				who[#who + 1] = { hero = foe.hero, item = shown }
				score = math.max(score, rule.score + (shown and 3 or 0))
			end
		end
		local pick, best = nil, nil
		for _, key in ipairs(#who > 0 and rule.options or {}) do
			local rate = K.SKIP[key] and 0 or place[state.items.id[key]]
			local taken = not known or times[key] and times[key].share > 0
			if rate and taken and rate <= K.COUNTER_FLOOR and (not best or rate < best) then pick, best = key, rate end
		end
		if pick and not found[pick] then
			found[pick] = true
			order[#order + 1] = { key = pick, who = who, score = score + #who, text = rule.text .. (pick == "lotus_orb" and "_lotus_orb" or "") }
		end
	end
	table.sort(order, function(a, b)
		if a.score == b.score then return a.key < b.key end
		return a.score > b.score
	end)
	for i = #order, K.COUNTERS + 1, -1 do order[i] = nil end
	return order
end

local function without(input, slot)
	local players = table.move(input.players, 1, K.PLAYERS, 1, {})
	players[slot] = setmetatable({ hero = 0, items = {}, observed = {}, dem = {} }, { __index = input.players[slot] })
	return setmetatable({ players = players }, { __index = input })
end

local function without_foes(input)
	local players = {}
	for i, p in ipairs(input.players) do
		players[i] = i > 5 and { hero = p.hero, level = 0, gold = 0, items = {} }
			or { hero = p.hero, level = p.level, gold = p.gold, items = p.observed or p.items }
	end
	return setmetatable({ players = players }, { __index = input })
end

local function load_roles(body)
	local roles = { F = {}, S = {}, T = {}, P = {}, G = {} }
	for kind, hero, line in body:gmatch("([FSTPG])\t(%d+)\t([^\n]*)") do roles[kind][tonumber(hero)] = line end
	return roles
end

local function timing(hero, role)
	local out = {}
	local rows = state.roles.T
	local own = rows[hero + 1000 * (role or 0)] or rows[hero]
	for _, line in ipairs({ rows[0] or "", rows[hero] or "", own or "" }) do
		for item, second, share in line:gmatch("(%d+):(%d+)/(%d+)") do
			out[state.items.key[tonumber(item)]] = { at = tonumber(second), share = line == own and tonumber(share) or 0 }
		end
	end
	return out
end

local function set_pace(rank, input, rows)
	local curve = state.roles.P[(rank * 10 + input.role.id) * 1000 + input.players[1].hero]
	if not curve then return end
	local usual = {}
	for second in curve:gmatch("%d+") do usual[#usual + 1] = tonumber(second) end
	local spent, done, late = 0, {}, nil
	for n, row in ipairs(rows) do
		spent = spent + remaining(row.key, done)
		for part in pairs(done) do
			if contains(row.key, part) then done[part] = nil end
		end
		done[row.key] = 1
		local x = spent / 1000 - 1
		local i = math.max(1, math.min(#usual - 1, math.floor(x)))
		local at = math.max(0, usual[i] + (usual[i + 1] - usual[i]) * (x - i))
		if n == 1 then at = math.min(at, row.at or at) end
		if not row.owned then
			late = late or math.max(0, input.time - at)
			at = at + late
		end
		row.at = at
	end
end

local function early_items(times, owned)
	local items, big, out, shoes = state.items, {}, {}, nil
	for _, id in ipairs(items.major) do big[items.key[id]] = true end
	for key, t in pairs(times) do
		if K.WALK[key] and (not shoes or t.share > times[shoes].share or t.share == times[shoes].share and key < shoes) then shoes = key end
	end
	for key, t in pairs(times) do
		if not big[key] and not K.FREE[key] and t.share >= K.EARLY_SHARE and t.at <= K.EARLY_LAST and (not K.WALK[key] or key == shoes) then
			out[#out + 1] = { key = key, at = t.at, owned = has(owned, key) }
		end
	end
	table.sort(out, function(a, b)
		if a.at == b.at then return a.key < b.key end
		return a.at < b.at
	end)
	for i = #out, 7, -1 do out[i] = nil end
	return out
end

local function plan_route(set, major, owned, times)
	local items, steps, early = state.items, {}, {}
	local function at(key) return times[key] and times[key].at or math.huge end
	for _, key in ipairs(set) do
		steps[#steps + 1] = key
		for _, id in ipairs(owned[key] and {} or items.major) do
			local part = items.key[id]
			if #items.parts[part] > 0 and contains(key, part) and not has(owned, part) and times[part] and times[part].share >= K.STEP_SHARE then
				local between = false
				for _, other in ipairs(set) do
					between = between or other ~= key and not owned[other] and at(part) < at(other) and at(other) < at(key)
				end
				if between then early[#early + 1] = part end
			end
		end
	end
	table.sort(early, function(a, b) return at(a) < at(b) end)
	for i = 1, math.min(#early, K.EARLY) do steps[#steps + 1] = early[i] end
	local lead, best = nil, -math.huge
	for _, key in ipairs(steps) do
		for _, id in ipairs(owned[key] and {} or items.major) do
			local part = items.key[id]
			if major[id] > best and (part == key or contains(key, part)) then best = major[id] end
		end
	end
	for _, key in ipairs(steps) do
		for _, id in ipairs(owned[key] and {} or items.major) do
			local part = items.key[id]
			if major[id] == best and (part == key or contains(key, part)) and (not lead or at(key) < at(lead)) then lead = key end
		end
	end
	table.sort(steps, function(a, b)
		local x, y = owned[a] ~= nil, owned[b] ~= nil
		if x ~= y then return x end
		if x then return a < b end
		if (a == lead) ~= (b == lead) then return a == lead end
		if at(a) == at(b) then return major[items.id[a]] > major[items.id[b]] end
		return at(a) < at(b)
	end)
	return steps
end

local function lean(kind, input, belief, scores)
	local line = input.role.forced and input.role.id > 0 and state.roles[kind][input.players[1].hero]
	if not line then return scores end
	local out = {}
	for id, v in pairs(scores) do out[id] = v end
	for item, a, b, c, d, e in line:gmatch("(%d+):(%d+)/(%d+)/(%d+)/(%d+)/(%d+)") do
		local id = tonumber(item)
		if out[id] then
			local share, guess = { tonumber(a), tonumber(b), tonumber(c), tonumber(d), tonumber(e) }, 0
			for role = 1, 5 do guess = guess + math.exp(belief[role]) * share[role] end
			out[id] = out[id] + math.log(share[input.role.id] / guess)
		end
	end
	return out
end

do
	local function sigmoid(v)
		return 1 / (1 + math.exp(-v))
	end

	local function silu(x)
		if not x then return nil end
		for i, v in ipairs(x) do x[i] = v * sigmoid(v) end
		return x
	end

	local function pool(tokens)
		local out = {}
		for _, group in ipairs({ { 1, 1 }, { 2, 5 }, { 6, 10 } }) do
			for i = 1, 48 do
				local sum = 0
				for j = group[1], group[2] do sum = sum + tokens[j][i] end
				out[#out + 1] = sum / (group[2] - group[1] + 1)
			end
		end
		return out
	end

	local function encode(model, input, planner)
		local tokens, size, kind = {}, planner and 24 or 16, planner and "r." or "v."
		local items, heroes = model[kind .. "item"], model[kind .. "hero"]
		for i = 1, 10 do
			local p, x = input.players[i], {}
			local ids = p.items or {}
			if i > 5 then ids = not planner and p.observed or {} end
			net.append(x, heroes, p.hero, size)
			for j = 1, size do
				local sum = 0
				for _, id in ipairs(ids) do sum = sum + items[id * size + j] end
				x[size + j] = planner and sum or sum / 3
			end
			x[#x + 1] = i <= 5 and p.level / (planner and 30 or 15) or 0
			x[#x + 1] = i <= 5 and p.gold / (planner and 30000 or 12000) or 0
			if not planner then
				for j, scale in ipairs(model["v.scale"]) do
					local v = input.time > 0 and p.dem and p.dem[j] or 0
					if model["v.mask"][(i - 1) * #model["v.scale"] + j] == 0 then v = 0 end
					if j == 7 then v = math.min(1, v) end
					x[#x + 1] = math.min(5, math.max(0, v / scale))
				end
			end
			local token = silu(net.affine(model, kind .. "p", x))
			if token and planner then token = net.affine(model, "r.q", token) end
			if not token then return nil end
			tokens[i] = token
		end
		local x = pool(tokens)
		x[#x + 1] = input.time / 1800
		return { x = x, tokens = tokens }
	end

	local function value_state(model, input)
		local enc = net.memo(function() return encode(model, input, false) end)
		if not enc then return nil end
		local x = table.move(enc.x, 1, #enc.x, 1, {})
		x[#x + 1] = input.priority / 5
		local z = silu(net.affine(model, "v.ctx", x))
		local h = z and silu(net.affine(model, "v.state", z))
		if not h then return nil end
		local risk = {}
		for i = 6, 10 do
			local joint = table.move(h, 1, 64, 1, {})
			table.move(enc.tokens[i], 1, 48, 65, joint)
			z = silu(net.affine(model, "v.t", joint))
			local danger = z and net.affine(model, "v.risk", z)
			if not danger then return nil end
			risk[i - 5] = sigmoid(danger[1])
		end
		local baseline = net.affine(model, "v.base", h)
		return baseline and { h = h, threats = risk, baseline = sigmoid(baseline[1]) }
	end

	local function score(model, input, token, obs)
		local joint = table.move(obs.h, 1, 64, 1, {})
		net.append(joint, model["v.item"], model["r.ids"][token + 1], 16)
		local z = silu(net.affine(model, "v.act", joint))
		local values = z and net.affine(model, "v.value", z)
		if not values then return nil end
		local phases = model.route[4]
		local phase = math.max(0, math.min(phases - 1, math.floor(input.time / 1200)))
		local row = input.players[1].hero * phases + phase
		local n = model["v.counts"][row * #model["r.ids"] + token + 1]
		local qualified = model.route[2] == 1
		local supported = qualified and n >= model.route[3]
		local value = sigmoid(values[5])
		return {
			death = sigmoid(values[1]), fight = sigmoid(values[2]), control = sigmoid(values[3]),
			damage = sigmoid(values[4]), value = value, threats = obs.threats, baseline = obs.baseline,
			qualified = qualified, supported = supported, support = n,
			adjustment = supported and value - obs.baseline or 0,
		}
	end

	local function step(model, h, token)
		local x, out = {}, {}
		net.append(x, model["r.history"], token, 16)
		local a = net.affine(model, "r.ih", x)
		local b = a and net.affine(model, "r.hh", h)
		if not b then return nil end
		for j = 1, 128 do
			local r = sigmoid(a[j] + b[j])
			local update = sigmoid(a[128 + j] + b[128 + j])
			local v = a[256 + j] + r * b[256 + j]
			local candidate = 2 * sigmoid(2 * v) - 1
			out[j] = candidate + update * (h[j] - candidate)
		end
		return out
	end

	local function decode(model, h, prior, known, first)
		local used, items = {}, {}
		for i = math.max(1, #prior - 5), #prior do used[prior[i]] = true end
		local token = first
		for i = 1, 6 do
			if token == 0 then break end
			if not known[token] then items[#items + 1] = model["r.ids"][token + 1] end
			used[token] = true
			if i == 6 then break end
			h = net.memo(function() return step(model, h, token) end)
			local logits = h and net.affine(model, "r.out", h)
			if not logits then return nil end
			token = 0
			for j = 1, #logits - 1 do
				if not used[j] and logits[j + 1] > logits[token + 1] then token = j end
			end
		end
		return items
	end

	function net.routes(model, input)
		if not model.route then return {} end
		local ids, prior, known = {}, {}, {}
		for i, id in ipairs(model["r.ids"]) do if i > 1 then ids[id] = i - 1 end end
		for _, group in ipairs({ input.prefix or {}, input.players[1].items }) do
			for _, id in ipairs(group) do
				local token = ids[id]
				if token and not known[token] then
					prior[#prior + 1], known[token] = token, true
				end
			end
		end
		local enc = net.memo(function() return encode(model, input, true) end)
		if not enc then return nil end
		local x = table.move(enc.x, 1, #enc.x, 1, {})
		net.append(x, model["r.patch"], 0, 8)
		net.append(x, model["r.role"], input.priority, 8)
		for i = #prior - 5, #prior do net.append(x, model["r.history"], prior[i] or 0, 16) end
		local h = silu(net.norm(model, "r.norm", net.affine(model, "r.ctx", x)))
		local logits, choices = h and net.affine(model, "r.out", h), {}
		if not logits then return nil end
		for i = 1, #logits - 1 do
			if not known[i] then choices[i] = logits[i + 1] end
		end
		if not next(choices) then return {} end
		local logp, order = net.logp(choices), sorted(choices)
		choices[0] = logits[1]
		local continuing = 1 - math.exp(net.logp(choices)[0])
		local obs = net.memo(function() return value_state(model, input) end)
		if not obs then return nil end
		local plans = {}
		for i = 1, math.min(3, #order) do
			local token = order[i]
			plans[i] = net.memo(function()
				local plan = score(model, input, token, obs)
				if not plan then return nil end
				plan.probability = math.exp(logp[token])
				plan.continue_probability = continuing
				plan.items = decode(model, h, prior, known, token)
				return plan.items and plan
			end)
			if not plans[i] then return nil end
		end
		return plans
	end
end

function net.rare(times, input, key)
	local t = times[key]
	return state.roles.T[input.players[1].hero] and (not t or t.share < K.RARE) and not net.begun(key, input.owned)
end

function net.replan(model, input, major, view, rows_of, times)
	local function at(key) return times[key] and times[key].at or math.huge end
	local function begun(key) return net.begun(key, input.owned) end
	local plans = net.memo(function() return net.routes(model, input) end)
	if not plans then return false end
	if not plans[1] or plans[1].continue_probability < 0.5 then return true end
	local items, options, weights = state.items, {}, {}
	for _, plan in ipairs(plans) do
		local id = plan.items[1]
		if id and major[id] and not net.rare(times, input, items.key[id]) and not has(input.owned, items.key[id]) and not (input.hidden or {})[items.key[id]] then
			weights[id] = major[id]
			local entry = { plan = plan, risk = 0, id = id }
			options[#options + 1] = entry
			for _, rule in ipairs(items.rules) do
				for _, key in ipairs(rule.options) do
					if key == items.key[id] and plan.qualified then
						for j, risk in ipairs(plan.threats) do
							local enemy = input.players[5 + j]
							local trigger = rule.heroes[enemy.hero]
							for _, used in ipairs(enemy.observed or {}) do
								if rule.triggers[items.key[used]] then trigger = true end
							end
							if trigger and risk > entry.risk then
								entry.risk, entry.hero = risk, enemy.hero
								entry.rule = rule.text .. (key == "lotus_orb" and "_lotus_orb" or "")
							end
						end
					end
				end
			end
		end
	end
	if #options == 0 then return true end
	local normalized = net.logp(weights)
	local previous, kept = nil, {}
	for _, row in ipairs(state.view and state.view.rank == model.rank and state.view.role.id == input.role.id and state.view.set or {}) do
		if not has(input.owned, row.key) then
			previous = previous or items.id[row.key]
			kept[#kept + 1] = items.id[row.key]
		end
	end
	for _, e in ipairs(options) do
		e.popularity = e.plan.probability + math.exp(normalized[e.id]) + (e.id == previous and K.KEEP or 0)
	end
	table.sort(options, function(a, b)
		if (a.risk >= 0.7) ~= (b.risk >= 0.7) then return a.risk >= 0.7 end
		if a.popularity ~= b.popularity then return a.popularity > b.popularity end
		return a.id < b.id
	end)
	if (state.variant or 1) > 1 then
		for i, e in ipairs(options) do
			if e.id == previous then
				table.insert(options, math.min(state.variant, #options), table.remove(options, i))
				break
			end
		end
	end
	local builds, base = {}, view.builds[1] or {}
	local slots = slots_for(input)
	for _, e in ipairs(options) do
		local keys, had = {}, {}
		for _, row in ipairs(base) do
			if row.owned then had[#had + 1] = row end
		end
		for _, id in ipairs(e.id == previous and kept or e.plan.items) do
			local key = items.key[id]
			if key and not has(input.owned, key) and not net.rare(times, input, key) then keys[#keys + 1] = key end
		end
		local planned, lead = #keys, keys[1]
		for _, row in ipairs(base) do
			local fresh, final = not row.owned, #had + 1
			for i, key in ipairs(keys) do
				if key == row.key or contains(key, row.key) or (K.BOOTS[key] and K.BOOTS[row.key]) then fresh = false end
				local part = contains(row.key, key)
				for j = i + 1, #keys do part = part or contains(keys[j], key) end
				if not part then final = final + 1 end
			end
			local nearly = begun(row.key)
			if fresh and planned > 0 and (nearly or final <= slots) then
				local spot = #keys + 1
				for i = #keys, 2, -1 do
					if at(keys[i]) > at(row.key) then spot = i end
				end
				table.insert(keys, spot, row.key)
			end
		end
		local ready = 1
		for i, key in ipairs(keys) do
			if begun(key) then
				table.insert(keys, ready, table.remove(keys, i))
				ready = ready + 1
			end
		end
		local rows = rows_of(keys, true)
		local first
		for _, row in ipairs(rows) do
			if row.key == lead then first = row end
		end
		if first then
			first.evidence = { support = e.plan.support, risk = e.risk, enemy = e.hero,
				adjustment = e.plan.adjustment, observed = e.plan.supported }
			if e.hero then
				first.who = { { hero = e.hero, gain = e.risk } }
				first.reason = L(e.rule)
			end
			if #builds == 0 and previous and items.key[previous] ~= rows[1].key then first.deferred = items.key[previous] end
			builds[#builds + 1] = table.move(rows, 1, #rows, #had + 1, had)
		end
	end
	if #builds > 0 then
		view.builds = builds
		if options[1].risk >= 0.7 then state.variant = 1 end
	end
	return true
end

local function load_answers(body)
	local out = {}
	for kind, rank, source, line in body:gmatch("(%u)\t(%d)\t(%d+)\t([^\n]*)") do
		rank = tonumber(rank)
		out[rank] = out[rank] or { H = {}, I = {}, L = {}, A = {} }
		local rows = {}
		for id, lift in line:gmatch("(%d+):(%d+)") do rows[tonumber(id)] = tonumber(lift) / 100 end
		out[rank][kind][tonumber(source)] = rows
	end
	return out
end

function net.begun(key, owned)
	local items = state.items
	for _, id in ipairs(items.major) do
		local part = items.key[id]
		if owned[part] and not K.RAW[part] and contains(key, part) then return false end
	end
	return remaining(key, owned) <= items.cost[key] * K.BEGUN
end

function net.settle(model, input, view, rows_of, times, late, chosen, base)
	local items, owned, old = state.items, input.owned, state.view
	local book = state.answers[model.rank] or { H = {}, I = {}, A = {} }
	local slots, fresh = slots_for(input), view.builds
	local heroes, bag, shown, mates = {}, {}, {}, {}
	for i, p in ipairs(input.players) do
		heroes[i] = p.hero
		for _, id in ipairs(i > 1 and i <= 5 and p.items or {}) do
			if book.A[id] then mates[items.key[id]] = p.hero end
		end
		for key in pairs(i > 5 and p.shown or {}) do
			if book.I[items.id[key]] then shown[key] = true end
		end
	end
	heroes = table.concat(heroes, ".")
	local plan = old and old.rank == model.rank and old.role.id == input.role.id and old.plan or nil
	if plan and (plan.heroes ~= heroes or input.time < K.PLAN_FROM) then plan = nil end
	local before, known, vs = {}, {}, {}
	for _, key in ipairs(plan and plan.bag or {}) do before[key] = true end
	for _, key in ipairs(plan and plan.shown or {}) do known[key] = true end
	for key, e in pairs(plan and plan.vs or {}) do vs[key] = e end
	for _, id in ipairs(items.major) do
		local key = items.key[id]
		if owned[key] and not K.RAW[key] then bag[#bag + 1] = key end
	end

	local function at(key) return times[key] and times[key].at or math.huge end
	local function share(key) return times[key] and times[key].share / 100 or 0 end
	local function begun(key) return net.begun(key, owned) end
	local hidden = input.hidden or {}
	local function spare(key) return hidden[key] or mates[key] and not begun(key) end
	local function kin(a, b) return a == b or contains(a, b) or contains(b, a) end
	local function clash(keys, key)
		for _, other in ipairs(keys) do
			if kin(other, key) or K.BOOTS[key] and K.BOOTS[other] then return true end
		end
		return false
	end
	local had, kept = {}, {}
	for _, row in ipairs(fresh[1] or {}) do
		if row.owned then had[#had + 1] = row end
	end
	local turn = {}
	for i, id in ipairs(input.prefix or {}) do turn[items.key[id]] = i end
	table.sort(had, function(a, b)
		local x, y = turn[a.key] or math.huge, turn[b.key] or math.huge
		if x ~= y then return x < y end
		return a.key < b.key
	end)
	for i, row in ipairs(had) do kept[i] = row.key end

	local function size(keys)
		local n = #kept
		for i, key in ipairs(keys) do
			local part = false
			for j = i + 1, #keys do part = part or contains(keys[j], key) end
			for _, mine in ipairs(kept) do part = part or contains(key, mine) end
			if not part then n = n + 1 end
		end
		return n
	end

	local function broken(keys)
		for _, key in ipairs(bag) do
			local mine = before[key]
			for _, want in ipairs(keys) do mine = mine or want == key or contains(want, key) end
			if not mine then return true end
		end
		return false
	end

	local function place(keys, key)
		local spot = #keys + 1
		for i = #keys, 2, -1 do
			if at(keys[i]) > at(key) then spot = i end
		end
		table.insert(keys, spot, key)
	end

	local function answers(whole)
		local found, order = {}, {}
		local function add(hero, item, rows)
			for id, lift in pairs(rows or {}) do
				local key = items.key[id]
				if share(key) > 0 and not K.BOOTS[key] and not has(owned, key) and not spare(key) then
					local e = found[key]
					if not e then
						e = { key = key, chance = share(key), lift = 0 }
						found[key], order[#order + 1] = e, e
					end
					e.chance = math.min(0.95, e.chance * lift)
					e.fresh = e.fresh or whole or item and not known[item]
					if lift > e.lift then e.lift, e.hero, e.item = lift, hero, item end
				end
			end
		end
		for i = 6, #input.players do
			local p = input.players[i]
			add(p.hero, nil, book.H[p.hero])
			for key in pairs(p.shown or {}) do add(p.hero, key, book.I[items.id[key]]) end
		end
		table.sort(order, function(a, b)
			if a.chance ~= b.chance then return a.chance > b.chance end
			return a.key < b.key
		end)
		return order, found
	end

	local function respond(keys, whole)
		local order, found = answers(whole)
		local count = 0
		for _, key in ipairs(keys) do count = count + (vs[key] and vs[key].added and 1 or 0) end
		local main = table.move(kept, 1, #kept, 1, {})
		table.move(keys, 1, #keys, #main + 1, main)
		table.sort(main, function(a, b)
			if share(a) ~= share(b) then return share(a) > share(b) end
			return a < b
		end)
		local core = {}
		for i = 1, math.min(K.PLAN_CORE, #main) do core[main[i]] = true end
		for _, e in ipairs(order) do
			if e.fresh then
				local mark = { hero = e.hero, item = e.item, lift = e.lift }
				if clash(keys, e.key) then
					for _, key in ipairs(keys) do
						if key == e.key and not vs[key] then vs[key] = mark end
					end
				elseif count < K.PLAN_ANSWERS and e.chance >= K.PLAN_CHANCE then
					local victim
					if size(keys) >= slots then
						for i, key in ipairs(keys) do
							if i > 1 and not core[key] and not begun(key) and not K.BOOTS[key] and not found[key] and not (vs[key] and vs[key].added)
								and share(key) < e.chance and (not victim or (late[items.id[key]] or -math.huge) < (late[items.id[keys[victim]]] or -math.huge)) then
								victim = i
							end
						end
					end
					if victim or size(keys) < slots then
						mark.out = victim and table.remove(keys, victim) or nil
						mark.added, vs[e.key], count = true, mark, count + 1
						place(keys, e.key)
					end
				end
			end
		end
	end

	local function names(rows)
		local out = {}
		for _, row in ipairs(rows or {}) do
			if not row.owned then out[#out + 1] = row.key end
		end
		return out
	end

	local function strip(keys)
		local out, gone, seen = {}, nil, {}
		for _, key in ipairs(keys) do
			if not has(owned, key) and not seen[key] then
				seen[key] = true
				if spare(key) then gone = not hidden[key] and key or gone else out[#out + 1] = key end
			end
		end
		return out, gone
	end

	local function finish(keys, gone, source)
		for _, key in ipairs(source) do
			if not clash(keys, key) and not has(owned, key) and not spare(key) and not (K.BOOTS[key] and clash(kept, key)) and size(keys) < slots then
				keys[#keys + 1] = key
				if gone then vs[key], gone = vs[key] or { hero = mates[gone], mate = gone }, nil end
			end
		end
		local ready = 1
		for i, key in ipairs(keys) do
			if begun(key) then
				table.insert(keys, ready, table.remove(keys, i))
				ready = ready + 1
			end
		end
		return keys
	end

	local function follow(keys)
		for _, rows in ipairs(fresh) do
			local lead = names(rows)[1]
			for i, key in ipairs(keys) do
				if key == lead then return table.insert(keys, 1, table.remove(keys, i)) end
			end
		end
	end

	local function refill()
		local out = names(fresh[1])
		for _, key in ipairs(next(hidden) and names(base) or {}) do out[#out + 1] = key end
		return out
	end

	local function hold(n)
		local keys = plan and plan.builds[n]
		if not keys or broken(keys) then return nil end
		local gone
		keys, gone = strip(keys)
		local bought = false
		for _, key in ipairs(bag) do bought = bought or not before[key] end
		if bought and n == chosen then follow(keys) end
		respond(keys, false)
		if #keys == 0 then return nil end
		return finish(keys, gone, refill())
	end

	local function start(rows)
		local keys, gone = strip(names(rows))
		for _, key in ipairs(keys) do if vs[key] and vs[key].added then vs[key] = nil end end
		respond(keys, true)
		return finish(keys, gone, refill())
	end
	if not fresh[1] then return end
	local proof = {}
	for _, rows in ipairs(fresh) do
		for _, row in ipairs(rows) do
			if row.evidence then proof[row.key] = proof[row.key] or row end
		end
	end
	local main = hold(chosen) or start(fresh[chosen] or fresh[1])
	local other = chosen <= 2 and hold(3 - chosen) or nil
	if other and (not main[1] or kin(main[1], other[1])) then other = nil end
	for _, rows in ipairs(fresh) do
		local keys = not other and names(rows) or {}
		if keys[1] and not clash(main, keys[1]) then other = start(rows) end
	end
	if other and (not other[1] or kin(main[1], other[1])) then other = nil end
	state.variant = other and math.min(chosen, 2) or 1
	local lists = { main }
	if other then table.insert(lists, state.variant == 1 and 2 or 1, other) end
	view.builds = {}
	local used, seen = {}, {}
	for n, keys in ipairs(lists) do
		local rows = rows_of(keys, true)
		for _, row in ipairs(rows) do
			local known_row = proof[row.key]
			if known_row then row.evidence, row.reason, row.who = known_row.evidence, known_row.reason, known_row.who end
			row.vs = vs[row.key]
			used[row.key] = row.vs
			if row.vs and #row.who == 0 then row.who = { { hero = row.vs.hero, gain = 0 } } end
		end
		view.builds[n] = table.move(rows, 1, #rows, #had + 1, table.move(had, 1, #had, 1, {}))
	end
	for key in pairs(shown) do seen[#seen + 1] = key end
	table.sort(seen)
	view.plan = { heroes = heroes, bag = bag, shown = seen, builds = lists, vs = used }
end

local function think(model, input)
	local items, owned = state.items, input.owned
	local function rates(what, blocks, from)
		from = from or model
		local x = net.memo(function() return net.run(from, what) end)
		if not x then return nil end
		local out = {}
		for block, ids in pairs(blocks) do
			out[block] = net.memo(function() return net.scores(from, x, block, ids) end)
			if not out[block] then return nil end
		end
		return out
	end

	local function build(what, dem)
		if not model.base then return net.logp(dem[2]), net.logp(dem[3]) end
		local plain = rates(without_foes(what), { [2] = items.major, [3] = items.late }, model.base)
		if not plain then return nil end
		local share = model.blend and model.blend[1]
		return net.blend(dem[2], plain[2], share), net.blend(dem[3], plain[3], share)
	end
	local soon = input.time == 0 and 1 or 0
	local heroes = {}
	for i, p in ipairs(input.players) do heroes[i] = p.hero end
	local key = table.concat(heroes, ".")
	local first = net.memo(function()
		if state.first_key == key then return state.first end
		local clean = {}
		for i, p in ipairs(input.players) do clean[i] = { hero = p.hero, level = 0, gold = 0, items = {} } end
		local out = rates({ time = 0, priority = 0, players = clean }, { [1] = items.buy, [4] = { 1, 2, 3, 4, 5 } })
		if not out then return nil end
		return { start = out[1], belief = net.logp(out[4]) }
	end)
	if not first then return nil end
	state.first, state.first_key = first, key
	local base = net.memo(function() return rates(input, { [soon] = items.buy, [2] = items.major, [3] = items.late }) end)
	if not base then return nil end
	local lost = {}
	for i = 6, input.explain and K.PLAYERS or 0 do
		if input.players[i].hero > 0 then
			lost[i] = net.memo(function()
				local what = without(input, i)
				local rate = rates(what, { [2] = items.major, [3] = items.late })
				if not rate then return nil end
				local major, late = build(what, rate)
				return major and { major, late }
			end)
			if not lost[i] then return nil end
		end
	end
	local major, late = build(input, base)
	if not major then return nil end
	for key in pairs(input.hidden or {}) do
		local id = items.id[key]
		if late[id] then late[id] = -math.huge end
	end
	local plain = { major, late }
	major, late = lean("F", input, first.belief, major), lean("F", input, first.belief, late)
	local times = timing(input.players[1].hero, input.role.id)
	local view = {
		rank = model.rank, role = input.role, next = {}, set = {}, also = {},
		first = choose_start(lean("S", input, first.belief, first.start)),
		counters = choose_counters(input, late, owned, times),
	}
	local taste = input.players[1].hero .. "." .. input.role.id
	if soon == 1 then
		if state.taste ~= taste then state.kit = nil end
		local kit
		view.start, kit = choose_start(lean("S", input, first.belief, base[1]), owned, input.cash, state.kit or view.first)
		state.kit = kit ~= view.first and kit or nil
	else
		local chance = net.logp(base[0])
		for i, id in ipairs(sorted(chance)) do
			if i > 5 then break end
			view.next[i] = { key = items.key[id], chance = math.exp(chance[id]) }
		end
	end
	view.first = state.kit or view.first
	view.early = early_items(times, owned)
	if state.taste ~= taste then state.taste, state.variant, state.pins = taste, 1, {} end
	local function rows_of(set, route)
		local planned, rows = {}, {}
		for key, n in pairs(owned) do planned[key] = n end
		for i, key in ipairs(route and set or plan_route(set, major, owned, times)) do
			local id = items.id[key]
			local row = { key = key, owned = owned[key] ~= nil, cost = remaining(key, planned), at = times[key] and times[key].at, who = {} }
			if not row.owned then planned[key] = (planned[key] or 0) + 1 end
			for slot, rate in pairs(lost) do
				local gain = plain[1][id] and plain[2][id] and (plain[1][id] - rate[1][id] + plain[2][id] - rate[2][id]) / 2 or 0
				if not row.owned and gain >= K.REASON then row.who[#row.who + 1] = { hero = input.players[slot].hero, gain = gain } end
			end
			table.sort(row.who, function(a, b) return a.gain > b.gain end)
			if input.explain then state.who[key] = row.who else row.who = state.who[key] or row.who end
			rows[i] = row
		end
		return rows
	end
	local taste_late, seen = {}, {}
	for id, v in pairs(late) do taste_late[id] = v end
	if state.variant == 1 and state.view and state.view.rank == model.rank and state.view.role.id == input.role.id then
		for _, row in ipairs(state.view.set) do
			local id = items.id[row.key]
			if taste_late[id] then taste_late[id] = taste_late[id] + K.STAY end
		end
	end
	for id in pairs(taste_late) do
		if net.rare(times, input, items.key[id]) then taste_late[id] = -math.huge end
	end
	view.builds = {}
	for n = 1, K.VARIANTS do
		local scores = taste_late
		if state.pins[n] then
			scores = {}
			for id, v in pairs(late) do scores[id] = v + (state.pins[n][items.key[id]] and K.VARY * 2 or 0) end
		end
		local set = choose_build(major, scores, owned, slots_for(input))
		local names = table.move(set, 1, #set, 1, {})
		table.sort(names)
		local mark = table.concat(names, " ")
		if not seen[mark] or state.pins[n] then
			seen[mark] = true
			view.builds[#view.builds + 1] = rows_of(set)
		end
		for _, key in ipairs(set) do
			if not (times[key] and times[key].share >= K.SOLID) then taste_late[items.id[key]] = taste_late[items.id[key]] - K.VARY end
		end
	end
	local chosen, drawn = state.variant, view.builds[1]
	if model.route and not net.replan(model, input, major, view, rows_of, times) then return nil end
	net.settle(model, input, view, rows_of, times, late, chosen, drawn)
	if not view.builds[state.variant] then state.variant = 1 end
	view.set = view.builds[state.variant] or view.builds[1]
	for _, rows in ipairs(view.builds) do set_pace(model.rank, input, rows) end
	for _, id in ipairs(sorted(major)) do
		local key = items.key[id]
		local known = K.SKIP[key] or has(owned, key)
		for _, row in ipairs(view.set) do known = known or row.key == key or contains(row.key, key) end
		if not known then view.also[#view.also + 1] = key end
		if #view.also == 6 then break end
	end
	return view
end

local function courier_of(id)
	for _, courier in ipairs(Couriers.GetAll()) do
		if Courier.GetPlayerID(courier) == id then return courier end
	end
end

local function bag_of(unit, public, courier)
	local rows, owned = {}, {}
	for at = 0, public and 8 or courier and 23 or 14 do
		local stored = at > 14
		local item = NPC.GetItemByIndex(stored and courier or unit, stored and at - 15 or at)
		local key = item and Ability.GetName(item):match("^item_([%w_]+)$")
		if key and state.items.id[key] and not key:find("^recipe_") then
			local stack = K.STACK[key]
			local count = stack and math.max(1, math.ceil(Item.GetCurrentCharges(item) / stack)) or 1
			owned[key] = (owned[key] or 0) + count
			if not K.SKIP[key] then
				rows[#rows + 1] = { key = key, at = Item.GetAssembledTime(item), slot = at }
			end
		end
	end
	if not public then
		local eaten = {
			aghanims_shard = NPC.HasShard(unit),
			ultimate_scepter_2 = not owned.ultimate_scepter and NPC.HasScepter(unit),
			moon_shard = NPC.HasModifier(unit, "modifier_item_moon_shard_consumed"),
		}
		for key, there in pairs(eaten) do
			if there and not owned[key] then
				owned[key] = 1
				rows[#rows + 1] = { key = key, at = 0, slot = key == "aghanims_shard" and 24 or 25 }
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.at == b.at then return a.slot < b.slot end
		return a.at < b.at
	end)
	local ids = {}
	for i = math.max(1, #rows - K.BAG + 1), #rows do ids[#ids + 1] = state.items.id[rows[i].key] end
	return ids, owned
end

local function past(id, minute, now)
	if minute == 0 then return { gold = 0, level = 0 } end
	local rows = state.history[id]
	if not rows then
		rows = {}
		state.history[id] = rows
	end
	rows[minute] = rows[minute] or now
	return rows[minute - 1] or rows[minute]
end

local function hero_of(player)
	local data = Player.GetTeamData(player) or {}
	local unit = Player.GetAssignedHero(player)
	local id = data.selected_hero_id or 0
	if id <= 0 and unit then id = Engine.GetHeroIDByName(NPC.GetUnitName(unit)) or 0 end
	if id < 0 or id > 255 then id = 0 end
	return id, unit, data
end

local function observations()
	return { hits = {}, enemy = {}, units = {}, alive = {}, deaths = {}, prefix = {}, bought = {} }
end
local obs = observations()

local function team_sample(unit, id, now)
	local alive = Entity.IsAlive(unit)
	if not alive and obs.alive[id] then obs.deaths[id] = now end
	obs.alive[id] = alive
	local health, max_health = Entity.GetHealth(unit), Entity.GetMaxHealth(unit)
	if max_health <= 0 then return {} end
	local mana, max_mana = NPC.GetMana(unit), NPC.GetMaxMana(unit)
	local sample = {
		[28] = 1,
		[30] = health,
		[31] = max_health,
		[32] = 100 * health // max_health,
		[33] = mana,
		[34] = max_mana,
		[35] = 100 * mana // math.max(1, max_mana),
		[36] = alive and 0 or 1,
		[37] = NPC.GetCurrentLevel(unit),
	}
	for slot = 0, 14 do
		local item = NPC.GetItemByIndex(unit, slot)
		if item then
			local place = slot < 6 and 48 or slot < 9 and 49 or 50
			sample[place] = (sample[place] or 0) + 1
			if slot < 6 and Ability.GetCooldown(item) > 0 then sample[55] = (sample[55] or 0) + 1 end
		end
	end
	return sample
end

local function record_hurt(data)
	local source, target = obs.units[data.source], obs.units[data.target]
	local amount = tonumber(data.damage) or 0
	if not source or not target or source.ally == target.ally or amount <= 0 then return end
	if Entity.IsDormant(source.ally and data.target or data.source) then return end
	local col = not data.ability and 9 or K.DAMAGE_COL[Ability.GetDamageType(data.ability)] or 12
	local hits = obs.hits
	hits[#hits + 1] = { at = math.floor(GameRules.GetDOTATime()), source = source.id, target = target.id, value = math.min(amount, 100000), col = col }
	if #hits > K.HITS then table.remove(hits, 1) end
end

local function combat_features(players, now)
	local samples, allies, enemies, keep = {}, 0, 0, {}
	for _, p in ipairs(players) do
		p.dem = p.dem or {}
		if p.id then samples[p.id] = p.dem end
		local died = obs.deaths[p.id]
		if died and now - died < K.FIGHT_MEMORY and now - died >= 2 then p.dem[7] = 1 end
	end

	local function add(sample, col, value)
		sample[col] = (sample[col] or 0) + value
	end
	for _, hit in ipairs(obs.hits) do
		local age = now - hit.at
		if age >= 0 and age < K.FIGHT_MEMORY then
			keep[#keep + 1] = hit
			local source, target = samples[hit.source], samples[hit.target]
			if age >= 2 and source and target then
				for _, sample in ipairs({ source, target }) do
					add(sample, 2, 1)
					sample[3] = K.FIGHT_MEMORY - age
					if age < 30 then add(sample, 1, 1) end
				end
				add(source, hit.col, hit.value)
				if hit.target == players[1].id then add(source, 17, hit.value) end
				if age < 30 then
					add(source, 4, 1)
					add(source, 6, hit.value)
					add(target, 5, hit.value)
				end
			end
		end
	end
	obs.hits = keep
	for i, p in ipairs(players) do
		if p.dem[5] or p.dem[6] then
			if i <= 5 then allies = allies + 1 else enemies = enemies + 1 end
		end
	end
	for _, p in ipairs(players) do p.dem[20], p.dem[21] = allies, enemies end
end

local function sighted(id, unit)
	local seen, courier = obs.enemy[id], courier_of(id)
	if unit and not Entity.IsDormant(unit) then
		local ids, have = bag_of(unit, true)
		seen = { ids = ids, have = have, cargo = seen and seen.cargo or {} }
	end
	if courier and not Entity.IsDormant(courier) then
		seen = seen or { ids = {}, have = {} }
		local _, cargo = bag_of(courier, true)
		seen.cargo = cargo
	end
	obs.enemy[id] = seen
	if not seen then return {}, {} end
	local ids, have = table.move(seen.ids, 1, #seen.ids, 1, {}), {}
	for key, n in pairs(seen.have) do have[key] = n end
	for key, n in pairs(seen.cargo) do
		if not has(seen.have, key) then
			have[key] = n
			if not K.SKIP[key] then ids[#ids + 1] = state.items.id[key] end
		end
	end
	table.sort(ids)
	return ids, have
end

local function map(list, fn)
	local out = {}
	for i, value in ipairs(list or {}) do out[i] = fn(value) end
	return out
end

local remote = { WAIT = 4, REST = 60, retry = 0 }
do
	local config = read_file("server.txt") or ""
	local url = (config:match("^%s*(https://%S+)") or ""):gsub("/+$", "")
	if url:match("^https://[^/]") then
		remote.url, remote.json = url, require("assets.JSON")
	else
		remote.problem = "rb_server_missing"
	end
end

function remote.match()
	if not state.match then
		local id = GameRules.GetMatchID()
		state.match = id > 0 and string.format("%.0f", id) or string.format("r%d-%d", math.floor(os.clock() * 1000), math.random(1, 1 << 30))
	end
	return state.match
end

function remote.ready()
	return remote.url and ui.server:Get() and os.clock() >= remote.retry
end

function remote.status()
	if not remote.url or not ui.server:Get() then return nil end
	if remote.problem then return remote.problem ~= state.problem and L(remote.problem) or nil end
	if not remote.last then return nil end
	local ago = math.floor(os.clock() - remote.last)
	return ago < 60 and string.format(L("rb_server_sec"), ago) or string.format(L("rb_server_min"), ago // 60)
end

function remote.live(rank)
	if state.model and state.model.rank == rank then return state.model.live ~= nil end
	if not rank or not remote.ready() then return false end
	if remote.rank ~= rank then
		remote.rank = rank
		local names = (read_file("rank_" .. rank .. ".bin", 4096) or "\n live:\n"):match("\n([^\n]*)\n") or ""
		remote.new = (" " .. names):find(" live:", 1, true) ~= nil
	end
	return remote.new
end

function remote.body(input, rank)
	local user = UserInfo and UserInfo.username or ""
	local players, pins, old = {}, {}, state.view
	for i, p in ipairs(input.players) do
		local dem = {}
		for n = 1, 87 do dem[n] = p.dem and p.dem[n] or 0 end
		players[i] = { hero = p.hero, level = p.level, gold = p.gold, items = p.items, observed = p.observed, shown = p.shown, dem = dem }
	end
	for n, keys in pairs(state.pins or {}) do pins[tostring(n)] = keys end
	local hidden = {}
	for key in pairs(input.hidden or {}) do hidden[#hidden + 1] = key end
	table.sort(hidden)
	return remote.json:encode({
		rank = rank, items = state.items.count, match = remote.match(), user = user,
		input = {
			time = input.time, cash = input.cash, owned = input.owned, hidden = hidden, prefix = input.prefix,
			role = input.role, priority = input.priority, explain = input.explain, players = players,
		},
		memory = { variant = state.variant or 1, taste = state.taste, pins = pins, kit = state.kit, who = state.who,
			previous = old and { rank = old.rank, role = { id = old.role.id }, set = map(old.set, function(e) return { key = e.key } end), plan = old.plan } },
	})
end

function remote.decode(res)
	local text = res.response
	if tonumber(res.code) ~= 200 then return nil, "code " .. tostring(res.code) end
	if type(text) ~= "string" or not text:match("^%s*{.*}%s*$") then return nil, "answer is not JSON" end
	return remote.json:decode(text)
end

function remote.accept(wait, answer)
	local view, memory = answer.view, answer.memory
	if not view or not memory or view.rank ~= wait.rank or not view.set or not view.builds or not view.builds[1] then return false end
	if memory.taste ~= state.taste then state.pins = {} end
	if state.variant == wait.variant then state.variant = memory.variant end
	if not view.builds[state.variant] then state.variant = 1 end
	view.set = view.builds[state.variant]
	state.taste, state.kit, state.who = memory.taste, memory.kit, memory.who
	state.view, state.problem, state.source, remote.problem = view, nil, "server", nil
	state.wait, remote.last = nil, os.clock()
	note("source", "advice from the server")
	return true
end

function remote.fail(wait, why)
	state.wait, remote.retry = nil, os.clock() + remote.REST
	remote.problem = "rb_server_down"
	note("source", "server: " .. why .. ", calculating here")
	state.job = wait.job
end

function remote.ask(input, rank, job)
	if not remote.ready() then return false end
	local wait = { rank = rank, job = job, variant = state.variant, till = os.clock() + remote.WAIT }
	state.wait = wait
	local sent = HTTP.Request("POST", remote.url .. "/advice", {
		headers = { ["Content-Type"] = "application/json" },
		data = remote.body(input, rank), timeout = remote.WAIT,
	}, function(res)
		if state.wait ~= wait then return end
		local answer, why = remote.decode(res)
		if not answer or not remote.accept(wait, answer) then remote.fail(wait, why or "wrong answer") end
	end, "rb_advice")
	if sent == false then remote.fail(wait, "request not sent") end
	return true
end

local update = {
	FIRST = 10, EVERY = 3600, SHOW = 8, WAIT = 40, SCRIPT = "ranked_builder.lua",
	bases = { "https://raw.githubusercontent.com/CroSSer23/ranked-builder/main/" }, source = 1,
}
update.at = os.clock() + update.FIRST
if remote.url then table.insert(update.bases, 1, remote.url .. "/update/current/") end

function update.folder(name)
	return name == update.SCRIPT and "scripts\\" or K.FOLDER
end

function update.sum(body)
	local sum, whole = #body, #body - #body % 8
	for at = 1, whole, 8 do sum = (sum ~ string.unpack("<i8", body, at)) * 1099511628211 end
	for at = whole + 1, #body do sum = (sum ~ body:byte(at)) * 1099511628211 end
	return string.format("%016x", sum)
end

function update.fetch(name, done)
	local ticket = {}
	update.ticket, update.till = ticket, os.clock() + update.WAIT
	local sent = HTTP.Request("GET", update.bases[update.source] .. name .. "?v=" .. (update.version or os.time()), { timeout = update.WAIT }, function(res)
		if update.ticket ~= ticket then return end
		update.ticket = nil
		done(tonumber(res.code) == 200 and type(res.response) == "string" and res.response or nil)
	end, "rb_update")
	if sent == false then update.fail("request not sent") end
end

function update.finish(text)
	if update.manual then ui.update_now:ForceLocalization(L(text)) end
	update.manual, update.source = nil, 1
end

function update.fail(why)
	log("update from " .. update.bases[update.source] .. ": " .. why)
	update.ticket, update.queue, update.version = nil, nil, nil
	update.source = update.source % #update.bases + 1
	update.at = os.clock() + (update.source > 1 and 1 or update.EVERY)
	if update.source == 1 then update.finish("rb_update_failed") end
end

function update.tell(text, release)
	Notification({ duration = update.SHOW, timer = update.SHOW, primary_text = "Ranked Builder", secondary_text = string.format(L(text), release) })
end

function update.allowed()
	return update.manual or ui.update:Get() and not Engine.IsInGame()
end

function update.check()
	update.at = os.clock() + update.EVERY
	local mine = read_file(update.SCRIPT, 64, update.folder(update.SCRIPT)) or ""
	if not mine:find("^local VERSION = " .. VERSION .. "%s") then return update.finish("rb_update_name") end
	update.fetch("latest.txt", function(body)
		local version = tonumber((body or ""):match("^(%d+)\n"))
		if not version then return update.fail("no version") end
		log("update: installed " .. VERSION .. ", published " .. version)
		local queue = {}
		for name, sum, since in body:gmatch("([%w_]+%.%l+)\t(%x+)\t(%d+)\n") do
			if version >= VERSION and (tonumber(since) > VERSION or not read_file(name, 1, update.folder(name))) then queue[#queue + 1] = { name = name, sum = sum } end
		end
		if #queue == 0 then return update.finish("rb_update_latest") end
		if not update.allowed() then
			update.held, update.source = true, 1
			return update.tell(ui.update:Get() and "rb_update_later" or "rb_update_out", body:match("\nrelease\t([%d.]+)\n") or version)
		end
		update.version, update.queue = version, queue
		update.load(1)
	end)
end

function update.load(i)
	local e = update.queue[i]
	if not e then
		update.ready = true
		return
	end
	update.fetch(e.name, function(body)
		if not body or update.sum(body) ~= e.sum then return update.fail(e.name .. (body and " is damaged" or " is missing")) end
		e.body = body
		update.load(i + 1)
	end)
end

function update.write(name, body)
	local dir = Engine.GetCheatDirectory():gsub("[\\/]$", "") .. "\\"
	local file = io.open(dir .. update.folder(name) .. name, "wb")
	if not file then return false end
	file:write(body)
	file:close()
	return read_file(name, nil, update.folder(name)) == body
end

function update.apply()
	update.ready = nil
	table.sort(update.queue, function(a, b) return a.name ~= update.SCRIPT and b.name == update.SCRIPT end)
	for _, e in ipairs(update.queue) do
		local old = read_file(e.name, nil, update.folder(e.name))
		if not update.write(e.name, e.body) then
			if old then update.write(e.name, old) end
			return update.fail("cannot write " .. e.name)
		end
	end
	log("update: version " .. update.version .. " installed, files " .. #update.queue)
	Engine.ReloadScriptSystem()
end

function update.tick()
	if update.held and update.allowed() then update.held, update.at = nil, 0 end
	if update.ready then
		if update.allowed() then update.apply() end
	elseif update.ticket then
		if os.clock() > update.till then update.fail("no answer") end
	elseif os.clock() >= update.at then
		update.check()
	end
end

if db.ranked_builder_release == nil then db.ranked_builder_release = {} end
if (db.ranked_builder_release.build or VERSION) ~= VERSION then update.tell("rb_update_done", RELEASE) end
db.ranked_builder_release.build = VERSION

ui.update_now:SetCallback(function()
	update.manual, update.at = true, 0
	ui.update_now:ForceLocalization(L("rb_update_busy"))
end)

local function glance()
	local me = Players.GetLocal()
	local team = me and Entity.GetTeamNum(me)
	if team ~= 2 and team ~= 3 then return end
	for _, player in ipairs(Players.GetAll()) do
		if Entity.GetTeamNum(player) == 5 - team then
			sighted(Player.GetPlayerID(player), Player.GetAssignedHero(player))
		end
	end
end

local hide = { set = {} }
do
	if db.ranked_builder_hide == nil then db.ranked_builder_hide = {} end
	hide.saved = db.ranked_builder_hide
	for key, on in pairs(hide.saved:to_table()) do
		if type(key) == "string" and on then hide.set[key] = true end
	end
end

function hide.toggle(key)
	hide.set[key] = not hide.set[key] or nil
	hide.saved[key] = hide.set[key]
end

function hide.list(hero)
	local out = {}
	for key in pairs(hide.set) do
		local who, item = key:match("^(%d+)_([%w_]+)$")
		if who and (who == "0" or tonumber(who) == hero) then out[item] = true end
	end
	return out
end

function net.swap(input, core)
	local book, owned = state.answers[state.rank], input.owned
	if not book then return nil end
	local worst
	for key in pairs(owned) do
		local id, reason = state.items.id[key], nil
		for i = 2, 10 do
			local p = input.players[i]
			if i <= 5 and book.A[id] and p.hero > 0 then
				for _, item in ipairs(p.items) do
					if item == id then reason = { hero = p.hero, mate = key } end
				end
			end
			for foe in pairs(i > 5 and p.shown or {}) do
				local less = book.L[state.items.id[foe]]
				if less and less[id] then reason = { hero = p.hero, item = foe, lift = less[id] } end
			end
		end
		if reason and not K.BOOTS[key] and (not worst or state.items.cost[key] < state.items.cost[worst.key]) then
			local into
			for _, e in ipairs(core) do
				if e.name == key or contains(e.name, key) then
					if not e.done then reason = nil end
				elseif not e.done and not into then
					into = e.name
				end
			end
			if reason and into then
				reason.key, reason.into = key, into
				worst = reason
			end
		end
	end
	return worst
end

function net.after(input, core, also)
	local mine, spare = {}, nil
	for _, e in ipairs(core) do
		if not e.done then return nil end
		mine[#mine + 1] = e.name
		if not K.BOOTS[e.name] and not K.WALK[e.name] and (not spare or state.items.cost[e.name] < state.items.cost[spare]) then spare = e.name end
	end
	if #mine < slots_for(input) then return nil end
	local out, times, seen = {}, timing(input.players[1].hero, input.role.id), {}
	for _, id in ipairs(state.items.major) do
		local key = state.items.key[id]
		local share = times[key] and times[key].share or 0
		for _, old in ipairs(mine) do
			if share > 0 and not seen[key] and not has(input.owned, key) and contains(key, old) then
				seen[key] = true
				out[#out + 1] = { key = key, old = old, up = true, share = share }
			end
		end
	end
	table.sort(out, function(a, b)
		if a.share ~= b.share then return a.share > b.share end
		return a.key < b.key
	end)
	for i = #out, 4, -1 do out[i] = nil end
	for _, key in ipairs(spare and also or {}) do
		if #out < 6 and not seen[key] and not has(input.owned, key) then out[#out + 1] = { key = key, old = spare } end
	end
	return out
end

function net.unseen(input)
	if input.time < K.UNSEEN_FROM then return nil end
	local foes = {}
	for i = 1, 5 do
		if input.players[i].sees or K.TRACKS[input.players[i].hero] then return nil end
	end
	for i = 6, 10 do
		local p = input.players[i]
		local sneaks = K.UNSEEN[p.hero]
		for key in pairs(p.shown or {}) do sneaks = sneaks or K.UNSEEN_ITEMS[key] end
		if sneaks then foes[#foes + 1] = { hero = p.hero, gain = 0 } end
	end
	return #foes > 0 and foes or nil
end

function net.ransom()
	local input, me = state.input, Players.GetLocal()
	if not input or not me or (state.time or 0) < (input.role.id >= 4 and K.RANSOM_SUPPORT or K.RANSOM_FROM) then return nil end
	local totals, team = Player.GetTeamPlayer(me), Player.GetTeamData(me)
	local worth = totals and totals.networth or 0
	local last = team and team.last_buyback_time or 0
	local now = GameRules.GetGameTime()
	if worth <= 0 or last > 0 and now - last < K.RANSOM_REST then return nil end
	return math.floor(200 + worth / 13)
end

local function snapshot(rank)
	local me = Players.GetLocal()
	if not me then return nil end
	local team = Entity.GetTeamNum(me)
	if team ~= 2 and team ~= 3 then return nil end
	local playing = GameRules.GetGameState() == Enum.GameState.DOTA_GAMERULES_STATE_GAME_IN_PROGRESS
	local time = playing and math.max(0, math.floor(GameRules.GetDOTATime() or 0)) or 0
	local minute = time // 60
	obs.units = {}
	local my_id, players, ally, foe = Player.GetPlayerID(me), {}, 2, 6
	local flags, owned, mine, golds, sign = 0, {}, 0, {}, {}
	for _, player in ipairs(Players.GetAll()) do
		local side, id = Entity.GetTeamNum(player), Player.GetPlayerID(player)
		local at = nil
		if id == my_id then
			at = 1
		elseif side == team and ally <= 5 then
			at, ally = ally, ally + 1
		elseif side == 5 - team and foe <= K.PLAYERS then
			at, foe = foe, foe + 1
		end
		if at then
			local hero, unit, data = hero_of(player)
			if unit then obs.units[unit] = { id = id, ally = at <= 5 } end
			local row = { id = id, hero = hero, level = 0, gold = 0, items = {} }
			if at <= 5 then
				local totals = Player.GetTeamPlayer(player)
				local gold = totals and totals.totalearned_gold or 0
				local old = past(id, minute, { gold = gold, level = unit and NPC.GetCurrentLevel(unit) or 0 })
				row.gold, row.level = math.min(K.GOLD_CAP, old.gold), old.level
				golds[at] = row.gold
				if unit then
					local have = nil
					row.dem = team_sample(unit, id, time)
					row.items, have = bag_of(unit, false, courier_of(id))
					if at == 1 then owned = have end
					row.sees = (have.dust or have.gem or have.ward_sentry or have.ward_dispenser) ~= nil
				end
				if at == 1 then flags, mine = data.lane_selection_flags or 0, hero end
			else
				row.observed, row.shown = sighted(id, unit)
				state.seen[id] = row.shown
				for key in pairs(row.shown) do sign[#sign + 1] = at .. key end
			end
			players[at] = row
		end
	end
	if mine == 0 then return nil end
	for i = 1, K.PLAYERS do
		players[i] = players[i] or { hero = 0, level = 0, gold = 0, items = {} }
		sign[#sign + 1] = players[i].hero .. ":" .. table.concat(players[i].items, ".")
	end
	combat_features(players, time)
	local hurt = {}
	for i, p in ipairs(players) do
		local d = p.dem
		hurt[i] = table.concat({ d[5] or 0, d[6] or 0, d[7] or 0, d[17] or 0 }, "/")
	end
	local role = ui.role:Get()
	local forced, farm = role ~= 0, 0
	if time >= 300 then
		local place, ties = 1, 0
		for i = 1, 5 do
			local gold = golds[i] or 0
			if gold > players[1].gold then place = place + 1 end
			if gold == players[1].gold then ties = ties + 1 end
		end
		farm = ties == 1 and place or 0
	end
	if not forced then role = K.LANE[flags] or 0 end
	local live = remote.live(rank)
	if role == 0 or not forced and farm > 0 and not live then role = farm end
	for _, id in ipairs(players[1].items) do
		if not obs.bought[id] then
			obs.bought[id] = true
			obs.prefix[#obs.prefix + 1] = id
		end
	end
	local cash = Player.GetTotalGold(me)
	if time == 0 then
		sign[#sign + 1] = "$" .. cash
		for key, n in pairs(owned) do sign[#sign + 1] = key .. "=" .. n end
	end
	local hidden = hide.list(mine)
	for key in pairs(hidden) do sign[#sign + 1] = "-" .. key end
	table.sort(sign)
	return {
		hidden = hidden,
		cash = cash, time = time, owned = owned, players = players,
		priority = live and role or farm,
		role = { id = role, forced = forced },
		prefix = table.move(obs.prefix, 1, #obs.prefix, 1, {}),
		explain = Engine.IsShopOpen(),
		hurt = table.concat(hurt, " "),
		sign = table.concat(sign, " ") .. "|" .. role .. tostring(forced) .. "|" .. minute,
	}
end

local function medal(tier)
	if not tier or tier < 10 or tier >= 80 then return nil end
	return math.floor(tier / 10)
end

local function read_mmr()
	local mmr = Engine.GetMMRV2()
	if mmr and mmr > 0 then state.mmr = mmr end
end

local function player_ranks()
	if not Player.GetRankTier then return nil end
	local total, count, seen = 0, 0, {}
	for _, player in ipairs(Players.GetAll()) do
		local team = Entity.GetTeamNum(player)
		if team == 2 or team == 3 then
			local id, tier = Player.GetPlayerID(player), Player.GetRankTier(player)
			if not tier or tier < 10 or tier > 85 or seen[id] then return nil end
			seen[id], total, count = true, total + tier, count + 1
		end
	end
	return count == K.PLAYERS and medal(total / count) or nil
end

local function lobby_rank()
	if not state.lobby then
		state.lobby = GameRules.GetAverageRankTier and medal(GameRules.GetAverageRankTier()) or player_ranks()
	end
	return state.lobby
end

local function current_rank()
	local manual = ui.rank:Get()
	if manual >= 1 and manual <= 7 then return manual end
	return lobby_rank() or (state.mmr and math.min(7, state.mmr // 770 + 1))
end

local function work(input, rank)
	if not state.model or state.model.rank ~= rank then
		state.model = nil
		if not net.loading or net.loading.model.rank ~= rank then
			local body = read_file("rank_" .. rank .. ".bin")
			local file = body and net.open(body)
			if not file or file.model.rank ~= rank then
				if remote.problem ~= "rb_server_down" then state.view = nil end
				if not state.view then state.problem = remote.problem or "rb_missing" end
				note("model", "no usable model for rank " .. rank)
				return true
			end
			net.loading = file
		end
		local model = net.load()
		if not model then return false end
		state.model = model
		note("model", "model " .. rank .. ", matches " .. model.matches .. ", major top 5 " .. model.quality)
	end
	state.problem = nil
	local view = think(state.model, input)
	if not view then return false end
	state.view, state.source = view, "script"
	return true
end

local function reset()
	obs, state.lobby, state.problem = observations(), nil, nil
	state.view, state.job, state.sign, state.input, state.history, state.seen = nil, nil, nil, nil, {}, {}
	state.first, state.first_key, state.gold, state.kit = nil, nil, 0, nil
	state.next, state.hidden, state.had, state.taste = 0, false, {}, nil
	state.look, state.who, state.wait, state.match = nil, {}, nil, nil
end

local function step()
	if not state.job then return end
	local job = state.job
	state.job = nil
	if not net.resume(job) then state.job = job end
end

local function load_data()
	local body = not state.items and read_file("catalog.txt")
	if not body then return end
	state.items = load_items(body)
	state.roles = load_roles(read_file("roles.txt") or "")
	state.answers = load_answers(read_file("answers.txt") or "")
end

local function tick()
	if not Engine.IsInGame() then
		if state.view or state.job or state.wait then reset() end
		return
	end
	local me = Players.GetLocal()
	state.gold = me and Player.GetTotalGold(me) or 0
	state.time = GameRules.GetDOTATime()
	state.ransom = net.ransom()
	local now = os.clock()
	if state.items and now >= (state.look or 0) then
		state.look = now + K.LOOK
		glance()
	end
	local shopping = Engine.IsShopOpen()
	local watched = ui.hud:Get() and not state.hidden or ui.shop:Get() and shopping
	if watched and not state.watched or shopping and not state.shopping then state.next = 0 end
	state.watched, state.shopping = watched, shopping
	if state.wait and now >= state.wait.till + 1 then remote.fail(state.wait, "no answer") end
	if state.job or state.wait or now < state.next then return end
	state.next = now + K.STEP
	if not state.items then
		load_data()
		if not state.items then
			state.problem = "rb_missing"
			note("catalog", "no catalog.txt")
			return
		end
	end
	local rank = current_rank()
	local input = snapshot(rank)
	if not input then
		state.view, state.sign, state.problem = nil, nil, "rb_pick"
		note("panel", "waiting for the hero pick")
		return
	end
	state.rank, state.hero, state.input = rank, input.players[1].hero, input
	state.had = state.had or {}
	for key, n in pairs(input.owned) do state.had[key] = math.max(n, state.had[key] or 0) end
	if not rank then
		state.view, state.sign, state.problem = nil, nil, "rb_unknown"
		note("panel", "rank unknown")
		return
	end
	note("panel", "rank " .. rank .. ", panel " .. (state.hidden and "hidden by key" or "shown"))
	if state.view and state.view.rank ~= rank then state.view = nil end
	if not watched then return end
	local sign = rank .. "|" .. input.sign
	local calm = input.hurt == state.hurt or now < (state.quiet or 0)
	local told = state.explained or not input.explain
	if sign == state.sign and calm and told and now < state.refresh then return end
	state.explained = input.explain
	state.sign, state.refresh = sign, now + K.REFRESH
	state.hurt, state.quiet = input.hurt, now + K.FIGHT
	local job = { run = function() return work(input, rank) end }
	if not remote.ask(input, rank, job) then state.job = job end
end

local function image(path)
	if state.images[path] == nil then state.images[path] = Render.LoadImage(path) or false end
	return state.images[path]
end

local function hero_title(id)
	local key = "h" .. id
	if not state.titles[key] then
		local unit = Engine.GetHeroNameByID(id)
		state.titles[key] = unit and (Engine.GetDisplayNameByUnitName(unit) or unit:gsub("^npc_dota_hero_", "")) or "?"
	end
	return state.titles[key]
end

local function item_title(key)
	if not state.titles[key] then
		local text = GameLocalizer.FindItem("item_" .. key)
		state.titles[key] = text ~= "" and text or key:gsub("_", " ")
	end
	return state.titles[key]
end

local function names(who, limit)
	local out = {}
	for i = 1, math.min(limit, #who) do out[i] = hero_title(who[i].hero) end
	return table.concat(out, ", ")
end

function net.explanation(row)
	local vs = row.vs
	if vs then
		local hero = hero_title(vs.hero)
		local tip = vs.mate and string.format(L("rb_vs_mate"), hero, item_title(vs.mate))
			or vs.item and string.format(L("rb_vs_item"), hero, item_title(vs.item), vs.lift)
			or string.format(L("rb_vs_hero"), hero, vs.lift)
		return vs.out and tip .. " · " .. string.format(L("rb_vs_out"), item_title(vs.out)) or tip
	end
	local tip = row.reason or #row.who > 0 and L("rb_versus") .. " " .. names(row.who, 3) or L("rb_core")
	if row.reason and #row.who > 0 then tip = tip .. " · " .. names(row.who, 1) end
	if row.deferred then tip = tip .. " · " .. L("rb_defer") .. " " .. item_title(row.deferred) end
	if row.evidence and row.evidence.observed then
		tip = tip .. " · " .. L("rb_samples") .. " " .. math.floor(row.evidence.support)
	end
	return tip
end

function net.odds(name)
	local input, book = state.input, state.odds
	if not (state.rank and input and state.items) then return nil end
	if not book or book.rank ~= state.rank then
		book = { rank = state.rank, body = read_file("odds_" .. state.rank .. ".txt") or "", gear = {} }
		for id in (book.body:match("^G\t([%d,]+)") or ""):gmatch("%d+") do book.gear[tonumber(id)] = true end
		state.odds = book
	end
	local id = state.items.id[name]
	if not book.gear[id] or has(input.owned, name) then return nil end
	local view = state.view
	if book.source ~= input or book.view ~= view or book.set ~= (view and view.set) then
		book.source, book.view, book.set, book.found = input, view, view and view.set, {}
	end
	local found = book.found[name]
	if not found then
		found = { next = {} }
		book.found[name] = found
		local bag, path = {}, {}
		for key in pairs(input.owned) do bag[key] = book.gear[state.items.id[key]] end
		for i, row in ipairs(book.set or {}) do
			if row.key == name then path = table.move(book.set, 1, i - 1, 1, {}) end
		end
		for _, row in ipairs(path) do
			if not row.owned and book.gear[state.items.id[row.key]] then
				for key in pairs(bag) do if contains(row.key, key) then bag[key] = nil end end
				bag[row.key] = true
			end
		end
		local ids = {}
		for key in pairs(bag) do ids[#ids + 1] = state.items.id[key] end
		table.sort(ids)
		local side = input.players[1].hero .. (input.role.id > 3 and ".1." or ".0.")
		for _, key in ipairs({ table.concat(ids, "."), "#" .. #ids }) do
			local _, at = book.body:find("\nS\t" .. side .. key .. "\t", 1, true)
			if at then
				local total, line = book.body:match("^(%d+)\t([^\n]*)", at + 1)
				found.total, found.exact = tonumber(total), key:sub(1, 1) ~= "#"
				for item, n, wins in line:gmatch("(%d+):(%d+):(%d+)") do
					found.next[tonumber(item)] = { games = tonumber(n), wins = tonumber(wins) }
				end
				break
			end
		end
	end
	if not found.total then return nil end
	local e = found.next[id]
	if not e then return L("rb_odds_rare"), { rare = true, games = found.total, exact = found.exact } end
	local share, wins = math.floor(e.games / found.total * 100 + 0.5), math.floor(e.wins / e.games * 100 + 0.5)
	local enough = e.games >= K.ODDS_GAMES
	local out = { share = share, wins = enough and wins or nil, games = e.games, exact = found.exact }
	return enough and string.format(L("rb_odds"), share, wins) or string.format(L("rb_odds_few"), share), out
end

function net.control(input)
	local owned, me, allies = input.owned, input.players[1].hero, 0
	if input.time < K.CONTROL_FROM or input.role.id < 1 or input.role.id > 3 or K.CONTROL[me] or owned.abyssal_blade then return nil end
	for i = 2, 5 do
		local hero = input.players[i].hero
		if hero == 0 then return nil end
		allies = allies + (K.CONTROL[hero] and 1 or 0)
	end
	local times, share = timing(me, input.role.id), 0
	for _, key in ipairs({ "basher", "abyssal_blade" }) do share = math.max(share, times[key] and times[key].share or 0) end
	if allies > K.CONTROL_FEW or share < K.CONTROL_SHARE then return nil end
	return allies, owned.basher and { "abyssal_blade" } or { "basher", "abyssal_blade" }
end

function net.sell(name, core)
	local hero, pick = Heroes.GetLocal(), nil
	if not hero or name == "aghanims_shard" then return nil end
	local costs = state.items.cost
	for slot = 0, 5 do
		local item = NPC.GetItemByIndex(hero, slot)
		local key = item and Ability.GetName(item):match("^item_([%w_]+)$")
		if not key or K.STACK[key] or K.FREE[key] or contains(name, key) then return nil end
		local price = costs[key] or 0
		local spare = not K.WALK[key] and not K.BOOTS[key] and key ~= "boots" and price > 0 and price <= (costs[name] or 0) * K.SELL
		for _, e in ipairs(core) do spare = spare and e.name ~= key and not contains(e.name, key) end
		if spare and (not pick or price < costs[pick]) then pick = key end
	end
	return pick
end

local function inside(box)
	local x, y = Input.GetCursorPos()
	return x >= box.x and x <= box.x + box.w and y >= box.y and y <= box.y + box.h
end

if db.ranked_builder_panels == nil then db.ranked_builder_panels = {} end

local function place_panel(panel, name, x, y, max_x, max_y)
	if not panel.x then
		local saved = db.ranked_builder_panels
		panel.x = saved[name .. "_x"] or Config.ReadInt("ranked_builder", name .. "_x", math.floor(x))
		panel.y = saved[name .. "_y"] or Config.ReadInt("ranked_builder", name .. "_y", math.floor(y))
	end
	x, y = panel.x, panel.y
	if panel.drag then
		local cx, cy = Input.GetCursorPos()
		x, y = cx - panel.drag.x, cy - panel.drag.y
	end
	x, y = math.floor(math.max(0, math.min(max_x, x))), math.floor(math.max(0, math.min(max_y, y)))
	if panel.drag then panel.x, panel.y = x, y end
	return x, y
end

local function drop_panel(panel, name)
	panel.drag = nil
	db.ranked_builder_panels[name .. "_x"] = panel.x
	db.ranked_builder_panels[name .. "_y"] = panel.y
end

local function drag_panel(panel, name, key, event)
	if key ~= Enum.ButtonCode.KEY_MOUSE1 then return true end
	local up, box = event == Enum.EKeyEvent.EKeyEvent_KEY_UP, panel.rect
	if up and panel.drag then
		drop_panel(panel, name)
		return false
	end
	if not box or not inside(box) then return true end
	if not up then
		local x, y = Input.GetCursorPos()
		panel.drag = { x = x - box.x, y = y - box.y }
	end
	return false
end

local shop, hud = {}, { h = 0, buttons = {} }
local draft = {
	ANY = { 1, 2, 3, 4, 5 }, BITS = { 1, 4, 2, 8, 16 },
	SHARE = 0.2, OWN_SHARE = 0.05, SEEN = 0.04, RISK = -0.2,
	SHOW = 4, BANS = 3, RANK = 4, SELECT = 8, FLAG_GAP = 1.5,
	ANSWERS = {
		{ "sil", "manta", "cyclone", "black_king_bar", "lotus_orb" },
		{ "inv" },
		{ "jump", "force_staff", "sphere", "black_king_bar", "cyclone" },
		{ "ill", "mjollnir", "bfury", "radiance", "shivas_guard", "crimson_guard" },
		{ "heal", "spirit_vessel", "skadi", "shivas_guard" },
		{ "ctl", "black_king_bar", "sphere", "lotus_orb", "aeon_disk" },
		{ "esc", "orchid", "bloodthorn", "sheepstick", "abyssal_blade", "rod_of_atos", "gungir" },
		{ "mag", "black_king_bar", "pipe", "glimmer_cape", "mage_slayer", "heart" },
		{ "phys", "assault", "ghost", "heavens_halberd", "butterfly", "crimson_guard", "shivas_guard", "heart", "force_staff" },
		{ "eva", "monkey_king_bar", "bloodthorn" },
		{ "pas", "silver_edge" },
		{ "save", "nullifier" },
		{ "tank", "desolator", "skadi" },
		{ "tgt", "manta", "sphere", "lotus_orb", "aeon_disk", "black_king_bar" },
	},
	ANY = {
		sphere = true, lotus_orb = true, aeon_disk = true, force_staff = true, glimmer_cape = true, pipe = true,
		spirit_vessel = true, nullifier = true, silver_edge = "lesser_crit",
	},
	LANE = 300, usual = {}, banned = {}, rows = {}, stack = {}, marked = {}, scan_at = 0, mark_at = 0,
	buttons = {}, traits = {}, flags = {}, flag_at = 0,
}

do
	local view_state = {
		shop = { buttons = {}, next_find = 0, next_geom = 0, off = false },
		sizes = {}, fits = {}, wraps = {}, points = {}, btn_pool = {}, btn_used = 0, anim = {}, win = {},
		alphas = setmetatable({}, { __mode = "k" }), mixes = setmetatable({}, { __mode = "k" }),
		clock = 0, dt = 0, next_click = 0, next_cache_reset = 0, img_budget = 0, label_budget = 0, abilities = {},
	}
	local G = { ox = 0, oy = 0, s = 1, buttons = nil, alpha = 1 }
	local STYLE = {
		BASE_H = 1080,
		CLICK_GAP = 0.25,
		ANIM = 12,
		CACHE_RESET = 300,
		IMG_BUDGET = 3,
		DRAG_MIN = 6,
		WEAK = { __mode = "k" },
		NONE = {},
		SHOP_BASE_W = 280,
		GUIDE_W = 210,
		HUD_W = 190,
		HUD_ROWS = 5,
		PACE_FROM = 120,
		PACE_NEAR = 0.05,
		GUIDE_PLUS_W = 540,
		SHOP_GROW = 1.33,
		NEUTRAL_SOON = 30,
		SHOP_MIN = 1.15,
		SHOP_FIND = 2.0,
		SHOP_GEOM = 0.25,
		SHOP_SETTLE = 1.5,
		SHOP_WHEEL = 60,
		START_HIDE = 60,
		EARLY_HIDE = 1200,
		EARLY_LATE = 300,
		RC_W = 252,
		CLOSE = "\u{f00d}",
		PART = { pers = true, oblivion_staff = true },
		CROP_MIN = Vec2(0.21875, 0),
		CROP_MAX = Vec2(0.78125, 1),
		UV0 = Vec2(0, 0),
		UV1 = Vec2(1, 1),
		ROLE_ICONS = { "safelane", "midlane", "offlane", "softsupport", "hardsupport" },
		QB_PANELS = { "QuickBuyRows", "StickyItemSlotContainer" },
		QB_FALLBACK = "quickbuy",
	}

	local C = {
		WHITE = Color(255, 255, 255),
		EDGE = Color(255, 226, 180, 30),
		CARD = Color(38, 32, 25),
		SHOP_DONE = Color(255, 255, 255, 120),
		DOT_DARK = Color(26, 21, 15),
		ROLE_DIM = Color(166, 156, 140),
		DRAG_TINT = Color(255, 255, 255, 215),
		TEXT = Color(243, 236, 224),
		MUTED = Color(184, 173, 156),
		DIM = Color(152, 142, 126),
		WIN = Color(95, 214, 180),
		LOSE = Color(255, 138, 128),
		SEG = Color(255, 232, 196, 15),
		SEG_ON = Color(255, 232, 196, 30),
		BADGE = Color(0, 0, 0, 165),
		SHADOW = Color(4, 8, 16, 140),
		SHOP_BG = Color(20, 17, 13, 244),
		TIP = Color(38, 33, 26, 252),
		TITLE = Color(238, 228, 208),
		BG_BOTTOM = Color(232, 195, 122, 0),
		VS = Color(232, 140, 80),
		TALENT_BG = Color(52, 40, 22),
		TAL_ON_OUT = Color(70, 44, 22, 240),
		TAL_ON_IN = Color(156, 96, 40, 240),
		TAL_OFF = Color(40, 34, 27, 235),
		TAL_HOT = Color(60, 50, 38, 235),
		TAL_BOX = Color(14, 12, 9, 230),
		DOT_DARK2 = Color(24, 20, 15),
		LINE_FAINT = Color(255, 236, 200, 12),
		GOLD_HI = Color(245, 216, 154),
		GOLD_LO = Color(184, 137, 59),
		GOLD_TEXT = Color(42, 28, 5),
		PICKED = Color(232, 195, 122, 46),
		ACCENT = Color(232, 195, 122),
		SHOP_TOP = Color(232, 195, 122, 24),
	}

	local fonts = {
		w500 = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.MEDIUM),
		w600 = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.SEMIBOLD),
		w700 = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.BOLD),
		w800 = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.EXTRABOLD),
		d600 = Render.LoadFont("Bahnschrift", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.SEMIBOLD),
		icon = Render.LoadFont("FontAwesomeEx", Enum.FontCreate.FONTFLAG_ANTIALIAS, 400),
	}
		local function load_image(path)
		local handle = state.images[path]
		if handle == nil then
			if view_state.img_budget <= 0 then return nil end
			view_state.img_budget = view_state.img_budget - 1
			return image(path) or nil
		end
		return handle or nil
	end

	local function item_image(name)
		return load_image("panorama/images/items/" .. (name:find("^recipe_") and "recipe" or name) .. "_png.vtex_c")
	end

	local function hero_image(unit)
		return load_image("panorama/images/heroes/" .. unit .. "_png.vtex_c")
	end

	local function item_cost(name)
		return state.items.cost[name] or 0
	end

	local function vec(px, py)
		local col = view_state.points[px]
		if not col then
			col = {}
			view_state.points[px] = col
		end
		local v = col[py]
		if not v then
			v = Vec2(px, py)
			col[py] = v
		end
		return v
	end

	local function P(x, y)
		return vec(math.floor(G.ox + x * G.s + 0.5), math.floor(G.oy + y * G.s + 0.5))
	end

	local function cursor_in(x1, y1, x2, y2)
		local cx, cy = Input.GetCursorPos()
		return cx >= x1 and cx <= x2 and cy >= y1 and cy <= y2
	end

	local function hovered(x, y, w, h)
		local a, b = P(x, y), P(x + w, y + h)
		if G.clip1 and not cursor_in(G.clip1.x, G.clip1.y, G.clip2.x, G.clip2.y) then return false end
		return cursor_in(a.x, a.y, b.x, b.y)
	end

	local function button(kind, x, y, w, h, value)
		local a, b = P(x, y), P(x + w, y + h)
		local y1, y2 = a.y, b.y
		if G.clip1 then
			if y2 <= G.clip1.y or y1 >= G.clip2.y then return end
			y1, y2 = math.max(y1, G.clip1.y), math.min(y2, G.clip2.y)
		end
		local list = G.buttons or view_state.win.buttons
		view_state.btn_used = view_state.btn_used + 1
		local e = view_state.btn_pool[view_state.btn_used]
		if not e then
			e = {}
			view_state.btn_pool[view_state.btn_used] = e
		end
		e.kind, e.x1, e.y1, e.x2, e.y2, e.value = kind, a.x, y1, b.x, y2, value
		list[#list + 1] = e
	end

	local function alpha(c, t)
		local q = math.floor(math.max(0, math.min(1, t)) * 255 + 0.5)
		local slot = view_state.alphas[c]
		if not slot then
			slot = {}
			view_state.alphas[c] = slot
		end
		local out = slot[q]
		if not out then
			out = Color(c.r, c.g, c.b, math.floor(c.a * q / 255 + 0.5))
			slot[q] = out
		end
		return out
	end

	local function A(c)
		if G.alpha >= 1 then return c end
		return alpha(c, G.alpha)
	end

	local function mix(a, b, t)
		local q = math.floor(t * 32 + 0.5)
		if q <= 0 then return a end
		if q >= 32 then return b end
		local slot = view_state.mixes[a]
		if not slot then
			slot = setmetatable({}, STYLE.WEAK)
			view_state.mixes[a] = slot
		end
		local row = slot[b]
		if not row then
			row = {}
			slot[b] = row
		end
		local out = row[q]
		if not out then
			local f = q / 32
			out = Color(math.floor(a.r + (b.r - a.r) * f + 0.5), math.floor(a.g + (b.g - a.g) * f + 0.5),
				math.floor(a.b + (b.b - a.b) * f + 0.5), math.floor(a.a + (b.a - a.a) * f + 0.5))
			row[q] = out
		end
		return out
	end

	local function tween(key, target, speed)
		local v = view_state.anim[key]
		if v == nil then
			view_state.anim[key] = target
			return target
		end
		if v ~= target then
			v = v + (target - v) * (1 - math.exp(-(speed or STYLE.ANIM) * view_state.dt))
			if math.abs(target - v) < 0.002 then v = target end
			view_state.anim[key] = v
		end
		return v
	end

	local function hover_t(key, x, y, w, h)
		return tween(key, hovered(x, y, w, h) and 1 or 0, 16)
	end

	local function rect(x, y, w, h, color, r, corners)
		Render.FilledRect(P(x, y), P(x + w, y + h), A(color), (r or 0) * G.s, corners or r and Enum.DrawFlags.RoundCornersAll or Enum.DrawFlags.None)
	end

	local function frame_line(x, y, w, h, color, r, t, corners)
		Render.Rect(P(x, y), P(x + w, y + h), A(color), (r or 0) * G.s, corners or r and Enum.DrawFlags.RoundCornersAll or Enum.DrawFlags.None, t or 1)
	end

	local function grad(x, y, w, h, tl, tr, bl, br, r, corners)
		Render.Gradient(P(x, y), P(x + w, y + h), A(tl), A(tr), A(bl), A(br), (r or 0) * G.s, corners or r and Enum.DrawFlags.RoundCornersAll or Enum.DrawFlags.None)
	end

	local function shadow(x, y, w, h, r, size)
		Render.Shadow(P(x, y), P(x + w, y + h), A(C.SHADOW), size * G.s, r * G.s)
	end

	local function font_px(size)
		return math.max(1, math.floor(size * G.s + 0.5))
	end

	local function cache_slot(root, a, b, c)
		local t1 = root[a]
		if not t1 then
			t1 = {}
			root[a] = t1
		end
		local t2 = t1[b]
		if not t2 then
			t2 = {}
			t1[b] = t2
		end
		if c == nil then return t2 end
		local t3 = t2[c]
		if not t3 then
			t3 = {}
			t2[c] = t3
		end
		return t3
	end

	local function measure(font, size, str)
		local px = font_px(size)
		local slot = cache_slot(view_state.sizes, font, px)
		local v = slot[str]
		if not v then
			v = Render.TextSize(font, px, str)
			slot[str] = v
		end
		return v.x / G.s, v.y / G.s
	end

	local function fit(font, size, str, max_w)
		local slot = cache_slot(view_state.fits, font, font_px(size), math.floor(max_w * G.s))
		local out = slot[str]
		if out then return out end
		out = str
		if measure(font, size, str) > max_w then
			out = measure(font, size, "…") <= max_w and "…" or ""
			local len = utf8.len(str) or #str
			while len > 1 do
				len = len - 1
				local cut = str:sub(1, (utf8.offset(str, len + 1) or (#str + 1)) - 1) .. "…"
				if measure(font, size, cut) <= max_w then
					out = cut
					break
				end
			end
		end
		slot[str] = out
		return out
	end

	local function wrap(font, size, str, max_w, max_lines)
		local slot = cache_slot(view_state.wraps, font, font_px(size), math.floor(max_w * G.s) * 10 + max_lines)
		local out = slot[str]
		if out then return out end
		out = {}
		local line = ""
		for word in str:gmatch("%S+") do
			local joined = line == "" and word or (line .. " " .. word)
			if line == "" or measure(font, size, joined) <= max_w then
				line = joined
			else
				out[#out + 1] = line
				line = word
			end
		end
		if line ~= "" then out[#out + 1] = line end
		if #out > max_lines then
			local rest = table.concat(out, " ", max_lines)
			for i = #out, max_lines + 1, -1 do out[i] = nil end
			out[max_lines] = rest
		end
		for i, l in ipairs(out) do out[i] = fit(font, size, l, max_w) end
		slot[str] = out
		return out
	end

	local function text(font, size, str, x, y, color, align)
		if align then
			local w = measure(font, size, str)
			x = align == "center" and x - w / 2 or x - w
		end
		Render.Text(font, font_px(size), str, P(x, y), A(color))
	end

	local function picture(handle, x, y, w, h, r, gray, crop, tint)
		if not handle then
			rect(x, y, w, h, C.CARD, r)
			return
		end
		Render.Image(handle, P(x, y), vec(math.floor(w * G.s + 0.5), math.floor(h * G.s + 0.5)), A(tint or C.WHITE), (r or 0) * G.s,
			r and Enum.DrawFlags.RoundCornersAll or Enum.DrawFlags.None, crop and STYLE.CROP_MIN or STYLE.UV0, crop and STYLE.CROP_MAX or STYLE.UV1, gray or 0)
	end

	local function dot(x, y, r, color)
		Render.FilledCircle(P(x, y), r * G.s, A(color))
	end

	local function panel_box(panel)
		if not panel or not panel:IsVisible() then return nil end
		local pos, w, h = panel:GetPositionWithinWindow(), panel:GetLayoutWidth(), panel:GetLayoutHeight()
		if not pos or w <= 10 or h <= 10 then return nil end
		return { x = pos.x, y = pos.y, w = w, h = h }
	end

	local function held(left, right)
		return Input.IsKeyDown(Enum.ButtonCode[left], true) or Input.IsKeyDown(Enum.ButtonCode[right], true)
	end

	local function quick_buy(name, replace)
		Engine.SetQuickBuy(name, replace or false)
		view_state.win.status = string.format(L("rb_status_quick"), item_title(name))
	end

	function shop.buy(name)
		local me, hero = Players.GetLocal(), Heroes.GetLocal()
		if not me or not hero then return end
		local id = state.items.dota[name]
		if not id or id == 0 then return quick_buy(name) end
		local gold = state.gold or 0
		local cost, need = remaining(name, state.input and state.input.owned or STYLE.NONE)
		local list = { name }
		if #need > 0 and (cost > gold or cost < item_cost(name)) then
			table.sort(need, function(a, b) return item_cost(a) > item_cost(b) end)
			list = {}
			for _, part in ipairs(need) do
				if item_cost(part) <= gold and (state.items.dota[part] or 0) > 0 then
					gold = gold - item_cost(part)
					list[#list + 1] = part
				end
			end
			if #list == 0 then list = { need[#need] } end
		end
		for _, key in ipairs(list) do
			local item = state.items.dota[key]
			Player.PrepareUnitOrders(me, Enum.UnitOrder.DOTA_UNIT_ORDER_PURCHASE_ITEM, item,
				Vector(0, 0, 0), item, Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY, hero,
				false, false, false, true, "ranked_builder", false)
			log("buy " .. key .. " for " .. name .. ", gold " .. state.gold .. ", order sent")
		end
		view_state.win.status = string.format(L("rb_status_buy"), item_title(name))
		state.next = os.clock() + 0.6
	end

	function shop.refresh()
		state.sign, state.first, state.first_key, state.taste, state.who, state.next = nil, nil, nil, nil, {}, 0
		state.explained = nil
		if state.view then state.view.plan = nil end
		view_state.shop.busy = view_state.clock + 0.6
	end

	local function number(n)
		return (tostring(n):reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", ""))
	end

	function shop.shop_panels()
		local s = view_state.shop
		local p = s.panels
		if p and p.area:IsValid() and p.flyout:IsValid() then return p end
		if view_state.clock < s.next_find then return nil end
		s.next_find = view_state.clock + STYLE.SHOP_FIND
		local hud = Panorama.GetPanelByName("Hud", false)
		local root = hud and hud:FindChildTraverse("shop") or Panorama.GetPanelByName("shop", false)
		local flyout = root and root:FindChildTraverse("GuideFlyout")
		if not flyout then return nil end
		local area = flyout:FindChildTraverse("ItemsArea") or flyout:FindChildTraverse("GuideFlyoutContainer") or flyout
		s.panels = { flyout = flyout, area = area }
		s.hidden = nil
		return s.panels
	end

	function shop.guide_hidden(p, hide)
		local s = view_state.shop
		if s.hidden == hide or not p or not p.area:IsValid() then return end
		s.hidden = hide
		p.area:SetStyle(hide and "opacity: 0.0;" or "opacity: 1.0;")
		local flag = hide and "false" or "true"
		local js = "(function(){var p=$.GetContextPanel();while(p.GetParent())p=p.GetParent();var f=p.FindChildTraverse('GuideFlyout');"
			.. "if(!f)return;var a=f.FindChildTraverse('ItemsArea')||f;a.hittestchildren=" .. flag .. ";a.hittest=" .. flag .. ";})();"
		local ran = Engine.RunScript(js, p.area)
		log("guide " .. (hide and "hidden" or "shown") .. ", hittest js " .. tostring(ran))
	end

	function shop.title(label, y, bw)
		label = fit(fonts.w800, 11, label, bw - 52)
		local w = measure(fonts.w800, 11, label)
		text(fonts.w800, 11, label, bw / 2, y, C.TITLE, "center")
		rect(bw / 2 - w / 2 - 22, y + 7, 14, 1, alpha(C.ACCENT, 0.6))
		rect(bw / 2 + w / 2 + 8, y + 7, 14, 1, alpha(C.ACCENT, 0.6))
		return y + 19
	end

	local function glow(x, y, w, h, r)
		local pulse = 0.55 + 0.45 * math.sin(view_state.clock * 3.2)
		frame_line(x - 1, y - 1, w + 2, h + 2, C.ACCENT, r, 1.5)
		frame_line(x - 3, y - 3, w + 6, h + 6, alpha(C.ACCENT, 0.35 * pulse), r + 2, 2)
	end

	local function badge(label, x, y)
		rect(x + 2, y - 14, measure(fonts.w700, 10, label) + 6, 12, C.BADGE, 3)
		text(fonts.w700, 10, label, x + 5, y - 14, C.TEXT)
	end

	local function cell(i, y, bw)
		local w = (bw - 49) / 6
		return 12 + (i - 1) % 6 * (w + 5), y + math.floor((i - 1) / 6) * (w * 0.73 + 7), w, w * 0.73
	end

	local function below(count, y, bw)
		local _, bottom = cell(math.ceil(count / 6) * 6 + 1, y, bw)
		return bottom + 6
	end

	function shop.item(name, x, y, w, h, o)
		local hot = hover_t(o.key, x, y, w, h)
		local iy = y - hot * 2
		picture(item_image(name), x, iy, w, h, 5, o.done and 1 or 0, false, o.done and C.SHOP_DONE or nil)
		if o.next then
			glow(x, iy, w, h, 6)
		elseif o.vs then
			frame_line(x, iy, w, h, alpha(C.VS, 0.75 + 0.25 * hot), 5, 1.3)
		elseif hot > 0.01 then
			frame_line(x, iy, w, h, alpha(C.WHITE, 0.5 * hot), 5)
		else
			frame_line(x, iy, w, h, C.EDGE, 5)
		end
		if o.mark or o.minute then badge(o.mark or o.minute .. "'", x, iy + h) end
		if o.done then text(fonts.w800, 11, "✓", x + w - 3, iy + 1, C.WIN, "right") end
		for k, unit in ipairs(o.foes or STYLE.NONE) do
			if k > 2 then break end
			local bx, by = x + w - 10 - (k - 1) * 11, iy + h - 10
			dot(bx + 6, by + 6, 7.5, C.DOT_DARK)
			picture(hero_image(unit), bx, by, 12, 12, 6, 0, true)
		end
		button("item", x, y, w, h, name)
		if hovered(x, y, w, h) then
			local line, odds = o.tip or item_cost(name) > 0 and number(item_cost(name)) or nil, net.odds(name)
			if odds then line = (line and line .. " · " or "") .. odds end
			view_state.shop.tip = { title = item_title(name), line = line, y = y }
		end
	end

	function shop.grid(list, y, bw, key)
		for i, e in ipairs(list) do
			e.key = e.key or key .. i
			local x, top, w, h = cell(i, y, bw)
			shop.item(e.name, x, top, w, h, e)
		end
		return below(#list, y, bw)
	end

	function shop.draw_header(bw, role)
		local hero = Heroes.GetLocal()
		local unit = hero and NPC.GetUnitName(hero)
		local y = 10
		if unit then
			picture(hero_image(unit), 12, y, 42, 42, 8, 0, true)
			frame_line(12, y, 42, 42, C.EDGE, 8)
			if hovered(12, y, 42, 42) and state.rank then
				local line = string.format(L("rb_shop_model"), L("rb_rank_" .. state.rank))
				view_state.shop.tip = { title = hero_title(state.hero or 0), line = line, y = y }
			end
		end
		local current = role and role.id > 0 and role.id or nil
		for pos = 1, 5 do
			local x = 62 + (pos - 1) * 36
			local hot = hover_t("shop_role" .. pos, x, y + 5, 32, 32)
			local t = tween("shop_role_on" .. pos, pos == current and 1 or 0, 14)
			rect(x, y + 5, 32, 32, mix(C.SEG, C.PICKED, math.max(t, hot * 0.5)), 8)
			if t > 0.01 then frame_line(x, y + 5, 32, 32, alpha(C.ACCENT, t), 8, 1.5) end
			local icon = load_image("panorama/images/rank_tier_icons/handicap/" .. STYLE.ROLE_ICONS[pos] .. "icon_psd.vtex_c")
			if icon then
				picture(icon, x + 5, y + 10, 22, 22, nil, 0, false, mix(C.ROLE_DIM, C.WHITE, math.max(t, hot)))
			else
				text(fonts.w800, 14, tostring(pos), x + 16, y + 12, mix(C.MUTED, C.ACCENT, t), "center")
			end
			button("role", x, y + 5, 32, 32, pos)
			if hot > 0.5 then view_state.shop.tip = { title = L("rb_pos_" .. pos), y = y + 5 } end
		end
		local cx = bw - 10 - 24
		local hc = hover_t("shop_collapse", cx, y + 9, 24, 24)
		rect(cx, y + 9, 24, 24, mix(C.SEG, C.SEG_ON, hc), 7)
		text(fonts.w800, 15, "»", cx + 12, y + 11, mix(C.MUTED, C.TEXT, hc), "center")
		button("collapse", cx, y + 9, 24, 24)
		if hc > 0.5 then view_state.shop.tip = { title = L("rb_shop_back"), y = y + 9 } end
		y = y + 52
		local label = L("rb_shop_role_none")
		if current then label = string.format(L(role.forced and "rb_shop_role" or "rb_shop_role_auto"), L("rb_pos_" .. current)) end
		text(fonts.w600, 12, fit(fonts.w600, 12, label, bw - 24), bw / 2, y, C.TEXT, "center")
		return y + 24
	end

	function shop.section(label, list, y, bw, key)
		if #list == 0 then return y end
		return shop.grid(list, shop.title(L(label), y, bw), bw, key)
	end

	function shop.popup_x(bw, width, extra)
		local left, right = (4 - G.ox) / G.s, (Render.ScreenSize().x - G.ox - 4) / G.s
		local a, b = -width - 8 - extra, bw + 8 + extra
		if b + width <= right and (not view_state.shop.geom or view_state.shop.geom.left or a < left) then return b end
		if a >= left then return a end
		return math.max(left, math.min(right - width, bw + 8))
	end

	function shop.draw_tip(bw, bh)
		local tip = view_state.shop.tip
		if not tip then
			view_state.anim.shop_tip = 0
			return
		end
		local t = tween("shop_tip", 1, 18)
		local saved = G.alpha
		G.alpha = saved * t
		local title_lines = wrap(fonts.w700, 12, tip.title or "", 220, 3)
		local lines = tip.line and wrap(fonts.w500, 11, tip.line, 240, 4) or STYLE.NONE
		local tw = 0
		for _, l in ipairs(title_lines) do tw = math.max(tw, measure(fonts.w700, 12, l)) end
		for _, l in ipairs(lines) do tw = math.max(tw, measure(fonts.w500, 11, l)) end
		tw = tw + 20
		local th = 12 + #title_lines * 16 + #lines * 14
		local x, y = shop.popup_x(bw, tw, view_state.shop.recipe_w or 0), math.max(4, math.min(bh - th - 4, tip.y))
		shadow(x, y, tw, th, 8, 16)
		rect(x, y, tw, th, C.TIP, 8)
		frame_line(x, y, tw, th, C.EDGE, 8)
		local ly = y + 6
		for _, l in ipairs(title_lines) do
			text(fonts.w700, 12, l, x + 10, ly, C.TEXT)
			ly = ly + 16
		end
		for _, l in ipairs(lines) do
			text(fonts.w500, 11, l, x + 10, ly, C.ACCENT)
			ly = ly + 14
		end
		G.alpha = saved
	end

	function shop.into(name)
		local items = state.items
		if not items.into then
			items.into = {}
			for result, list in pairs(items.parts) do
				for _, part in ipairs(result:find("^recipe_") and STYLE.NONE or list) do
					local into = items.into[part] or {}
					items.into[part] = into
					if into[#into] ~= result then into[#into + 1] = result end
				end
			end
			for _, list in pairs(items.into) do
				table.sort(list, function(a, b)
					if item_cost(a) == item_cost(b) then return a < b end
					return item_cost(a) < item_cost(b)
				end)
			end
		end
		return items.into[name] or STYLE.NONE
	end

	function shop.draw_recipe(bw, bh)
		local s = view_state.shop
		local r = s.recipe
		s.recipe_rect, s.recipe_w = nil, nil
		if not r then return end
		local name = r.name
		local parts, rname, rcost = {}, nil, item_cost(name)
		for _, part in ipairs(state.items.parts[name] or STYLE.NONE) do
			if not part:find("^recipe_") then
				parts[#parts + 1] = part
				rcost = rcost - item_cost(part)
			end
		end
		if #parts > 0 and rcost > 0 then rname = "recipe_" .. name end
		local into = shop.into(name)
		local w, iw, ih, gap = STYLE.RC_W, 40, 29, 6
		local per = math.floor((w - 24 + gap) / (iw + gap))
		local slots = #parts + (rname and 1 or 0)
		local shown = math.min(#into, per * 2)
		local h = 58 + 18 + (slots > 0 and math.ceil(slots / per) * (ih + gap) or 20) + (shown > 0 and 20 + math.ceil(shown / per) * (ih + gap) or 0) + 24 + 56
		local x = shop.popup_x(bw, w, 0)
		local y = math.max(4, math.min(bh - h - 4, (r.y - G.oy) / G.s - 20))
		local saved = G.alpha
		G.alpha = saved * (1 - (1 - math.min(1, (view_state.clock - r.at) / 0.18)) ^ 3)
		shadow(x, y, w, h, 8, 16)
		rect(x, y, w, h, C.TIP, 8)
		frame_line(x, y, w, h, C.EDGE, 8)
		local a, b = P(x, y), P(x + w, y + h)
		s.recipe_rect, s.recipe_w = { x = a.x, y = a.y, w = b.x - a.x, h = b.y - a.y }, w + 8
		picture(item_image(name), x + 12, y + 12, 46, 34, 5, 0, false)
		text(fonts.w700, 13, fit(fonts.w700, 13, item_title(name), w - 100), x + 68, y + 12, C.TEXT)
		text(fonts.w700, 12, tostring(item_cost(name)), x + 68, y + 31, C.ACCENT)
		local cx, cy = x + w - 22, y + 8
		local hot = hover_t("rc_close", cx, cy, 16, 16)
		local gw, gh = measure(fonts.icon, 10, STYLE.CLOSE)
		text(fonts.icon, 10, STYLE.CLOSE, cx + 8 - gw / 2, cy + 8 - gh / 2, mix(C.MUTED, C.TEXT, hot))
		button("rclose", cx - 2, cy - 2, 20, 20)
		local ly = y + 58
		text(fonts.w600, 11, L("rb_rc_from"), x + 12, ly, C.MUTED)
		ly = ly + 18
		if slots == 0 then
			text(fonts.w500, 11, L("rb_rc_whole"), x + 12, ly, C.DIM)
			ly = ly + 20
		else
			local col = 0
			for i, part in ipairs(parts) do
				shop.item(part, x + 12 + col * (iw + gap), ly, iw, ih, { key = "rcp" .. i .. part })
				col = col + 1
				if col >= per then col, ly = 0, ly + ih + gap end
			end
			if rname then
				local px = x + 12 + col * (iw + gap)
				picture(item_image(rname), px, ly, iw, ih, 5, 0, false)
				frame_line(px, ly, iw, ih, C.EDGE, 5)
				rect(px + 2, ly + ih - 13, iw - 4, 12, C.BADGE, 3)
				text(fonts.w700, 10, tostring(rcost), px + iw / 2, ly + ih - 14, C.ACCENT, "center")
				col = col + 1
			end
			if col > 0 then ly = ly + ih + gap end
		end
		if shown > 0 then
			text(fonts.w600, 11, L("rb_rc_into"), x + 12, ly + 2, C.MUTED)
			ly = ly + 20
			local col = 0
			for i = 1, shown do
				shop.item(into[i], x + 12 + col * (iw + gap), ly, iw, ih, { key = "rci" .. i .. into[i] })
				col = col + 1
				if col >= per then col, ly = 0, ly + ih + gap end
			end
			if col > 0 then ly = ly + ih + gap end
		end
		for i, who in ipairs({ state.hero or 0, 0 }) do
			local by, on = ly + 2 + (i - 1) * 28, hide.set[who .. "_" .. name]
			local lit = hover_t("rc_hide" .. i, x + 12, by, w - 24, 24)
			rect(x + 12, by, w - 24, 24, mix(C.SEG, C.SEG_ON, lit), 6)
			local label = string.format(L(on and "rb_show_on" or "rb_hide_on"), who == 0 and L("rb_hide_all") or hero_title(who))
			text(fonts.w600, 11, fit(fonts.w600, 11, label, w - 40), x + w / 2, by + 5, on and C.ACCENT or C.TEXT, "center")
			button("hide", x + 12, by, w - 24, 24, who .. "_" .. name)
		end
		text(fonts.w500, 10, L("rb_rc_hint"), x + 12, ly + 60, C.DIM)
		G.alpha = saved
	end

	function shop.draw_toast(bw, bh)
		local s = view_state.shop
		local status = view_state.win.status
		if status ~= s.last_status then s.last_status, s.status_at = status, view_state.clock end
		if not status or not s.status_at then return end
		local age = view_state.clock - s.status_at
		if age > 2.6 then return end
		local saved = G.alpha
		G.alpha = saved * math.min(1, age * 6, (2.6 - age) * 3)
		local label = fit(fonts.w600, 11, status, bw - 48)
		local w = measure(fonts.w600, 11, label) + 24
		shadow(bw / 2 - w / 2, bh - 38, w, 26, 13, 14)
		rect(bw / 2 - w / 2, bh - 38, w, 26, C.TIP, 13)
		frame_line(bw / 2 - w / 2, bh - 38, w, 26, alpha(C.ACCENT, 0.5), 13)
		text(fonts.w600, 11, label, bw / 2, bh - 32, C.ACCENT, "center")
		G.alpha = saved
	end

	function shop.draw_pill(bw)
		local x, y, w, h = bw - 12 - 30, 8, 30, 30
		local hot = hover_t("shop_pill", x, y, w, h)
		shadow(x, y, w, h, 8, 12)
		local top = mix(C.GOLD_HI, C.WHITE, hot * 0.3)
		grad(x, y, w, h, top, top, C.GOLD_LO, C.GOLD_LO, 8)
		text(fonts.w800, 15, "«", x + w / 2, y + 6, C.GOLD_TEXT, "center")
		button("expand", x, y, w, h)
		local a, b = P(x, y), P(x + w, y + h)
		view_state.shop.rect = { x = a.x, y = a.y, w = b.x - a.x, h = b.y - a.y }
	end

	function shop.measure(p)
		local s = view_state.shop
		local screen = Render.ScreenSize()
		local key = screen.x .. "x" .. screen.y
		if s.screen ~= key then
			s.screen, s.geom, s.settle = key, nil, view_state.clock + STYLE.SHOP_SETTLE
		end
		if not s.open then
			s.open, s.settle = true, view_state.clock + STYLE.SHOP_SETTLE
		end
		if s.geom and view_state.clock < s.next_geom and view_state.clock >= s.settle then return end
		local f = p.flyout
		local pos = f:GetPositionWithinWindow()
		if not pos then
			s.geom = nil
			return
		end
		local w, h = f:GetLayoutWidth() or 0, f:GetLayoutHeight() or 0
		local plus, q = false, f:GetParent()
		for _ = 1, 4 do
			if not q then break end
			if q:HasClass("PlusGuide") then
				plus = true
				break
			end
			q = q:GetParent()
		end
		local x = math.max(0, math.floor(pos.x + 0.5))
		local y = math.max(0, math.floor(pos.y + 0.5))
		w = math.min(screen.x, math.floor(pos.x + w + 0.5)) - x
		h = math.min(screen.y, math.floor(pos.y + h + 0.5)) - y
		if w < 100 or h < 120 then
			s.geom = nil
			return
		end
		local fit_w = w / (plus and STYLE.GUIDE_PLUS_W or STYLE.GUIDE_W)
		local scale = math.max(fit_w, math.min(screen.y / STYLE.BASE_H, fit_w * 1.3))
		local left = x + w / 2 < screen.x / 2
		local g = { x = x, y = y, w = w, h = h, ui = scale, left = left }
		local old = s.geom
		if old and (math.abs(old.x - g.x) > 1 or math.abs(old.y - g.y) > 1 or math.abs(old.w - g.w) > 1 or math.abs(old.h - g.h) > 1) then
			s.settle = view_state.clock + STYLE.SHOP_SETTLE
		end
		s.geom = g
		s.next_geom = view_state.clock < (s.settle or 0) and view_state.clock or view_state.clock + STYLE.SHOP_GEOM
	end

	function shop.draw_fork(y, bw, view)
		if not view or #view.forks == 0 then return y end
		local busy = view_state.clock < (view_state.shop.busy or 0) or view_state.shop.busy and state.job
		if not busy then view_state.shop.busy = nil end
		local count = #view.forks
		local w = (bw - 24 - 32 - (count - 1) * 6) / count
		for i, name in ipairs(view.forks) do
			local x = 12 + (i - 1) * (w + 6)
			local on = (state.variant or 1) == i
			local hot = hover_t("shop_fork" .. i, x, y, w, 26)
			rect(x, y, w, 26, mix(C.SEG, C.PICKED, math.max(on and 1 or 0, hot * 0.5)), 7)
			if on then frame_line(x, y, w, 26, C.ACCENT, 7, 1.3) end
			picture(item_image(name), x + 4, y + 4, 25, 18, 3, on and 0 or 1, false)
			text(fonts.w700, 10, count > 2 and tostring(i) or fit(fonts.w700, 10, item_title(name), w - 40), x + 34, y + 7, on and C.TEXT or C.MUTED)
			button("vary", x, y, w, 26, i)
			if hot > 0.5 then view_state.shop.tip = { title = string.format(L("rb_shop_vary_n"), i, count), line = item_title(name), y = y } end
		end
		local rx = bw - 12 - 26
		local lit = hover_t("fresh", rx, y, 26, 26)
		rect(rx, y, 26, 26, mix(C.SEG, C.SEG_ON, lit), 7)
		if busy then frame_line(rx, y, 26, 26, C.ACCENT, 7, 1.3) end
		text(fonts.icon, 11, "\u{f021}", rx + 13, y + 7, busy and C.ACCENT or mix(C.MUTED, C.TEXT, lit), "center")
		button("fresh", rx, y, 26, 26)
		if lit > 0.5 then view_state.shop.tip = { title = L("rb_shop_fresh"), line = L("rb_shop_fresh_tip"):gsub("\n", " "), y = y } end
		return y + 32
	end

	function shop.rows(list, make)
		local out = {}
		for i, row in ipairs(list or STYLE.NONE) do out[i] = make(row, i) end
		return out
	end

	local function steady(list, old)
		local fresh, seats, rest, out = {}, {}, {}, {}
		for _, e in ipairs(list) do fresh[e.name] = e end
		for i, e in ipairs(old) do
			seats[i], fresh[e.name] = fresh[e.name] or false, nil
		end
		for _, e in ipairs(list) do
			if fresh[e.name] then rest[#rest + 1] = e end
		end
		for i = 1, #seats + #rest do
			local e = seats[i] or table.remove(rest, 1)
			if e then out[#out + 1] = e end
		end
		return out
	end

	function shop.view()
		local s, v = view_state.shop, state.view
		if not v then
			s.source, s.view = nil, nil
			return nil
		end
		local pick = state.variant or 1
		local foes = state.input and net.unseen(state.input)
		local alarm = foes and table.concat(shop.rows(foes, function(e) return e.hero end), ".") or ""
		if s.source == v and s.alarm == alarm and s.lang == L("rb_wait") and s.pick == pick then
			if state.rank and state.hero then s.view.guide = shop.guide(state.rank, state.hero, v.role.id) end
			return s.view
		end
		local last = s.view
		s.alarm = alarm
		s.source, s.lang, s.view, s.pick = v, L("rb_wait"), nil, pick
		local view = { role = v.role, guide = state.rank and state.hero and shop.guide(state.rank, state.hero, v.role.id) }
		local function faces(who)
			return shop.rows(who, function(e) return Engine.GetHeroNameByID(e.hero) end)
		end
		view.forks = {}
		for i, rows in ipairs(v.builds) do
			local lead
			for _, row in ipairs(rows) do
				local common = row.owned
				for n, other in ipairs(v.builds) do
					for _, e in ipairs(n ~= i and other or STYLE.NONE) do common = common or e.key == row.key end
				end
				lead = lead or not common and row.key
			end
			for _, row in ipairs(rows) do lead = lead or not row.owned and row.key end
			view.forks[i] = lead or rows[1] and rows[1].key or nil
		end
		view.core = shop.rows(v.builds[pick] or v.set, function(row)
			local why = net.explanation(row)
			return {
				name = row.key, why = why, done = row.owned, cost = row.cost, at = row.at, who = row.who, vs = row.vs ~= nil,
				foes = faces(row.who), tip = number(item_cost(row.key)) .. ", " .. why,
			}
		end)
		local up
		for _, e in ipairs(view.core) do up = up or not e.done and e.name end
		view.early = {}
		for _, row in ipairs(v.early or STYLE.NONE) do
			local fits = row.owned or not STYLE.PART[row.key]
			fits = fits or up and contains(up, row.key)
			if fits then view.early[#view.early + 1] = { name = row.key, at = row.at, done = row.owned } end
		end
		view.start = {}
		for _, row in ipairs(v.first or STYLE.NONE) do
			for _ = 1, row.count do view.start[#view.start + 1] = { name = row.key } end
		end
		view.soon = shop.rows(v.next, function(row)
			return { name = row.key, mark = math.floor(row.chance * 100 + 0.5) .. "%" }
		end)
		local shown = {}
		for _, e in ipairs(view.core) do shown[e.name] = true end
		view.also, view.counters = {}, {}
		for _, row in ipairs(v.counters) do
			local why = L(row.text)
			local tip = row.reason or #row.who > 0 and (why .. " · " .. names(row.who, 3)) or why
			view.counters[#view.counters + 1] = { name = row.key, vs = true, foes = faces(row.who), tip = tip }
			shown[row.key] = true
		end
		view.control = {}
		local few, keys = nil, nil
		if s.foes and state.input then few, keys = net.control(state.input) end
		for _, key in ipairs(keys or STYLE.NONE) do
			view.control[#view.control + 1] = { name = key, tip = number(item_cost(key)) .. " · " .. string.format(L("rb_control_tip"), few) }
			shown[key] = true
		end
		for _, key in ipairs(v.also) do
			if not shown[key] then view.also[#view.also + 1] = { name = key } end
		end
		view.swap, view.after, view.unseen, view.hidden = {}, {}, {}, {}
		local hidden = state.input and state.input.hidden or STYLE.NONE
		for _, part in ipairs({ "core", "early", "start", "soon", "also", "counters", "control" }) do
			local list = view[part]
			for i = #list, 1, -1 do
				if hidden[list[i].name] and not list[i].done then table.remove(list, i) end
			end
		end
		for key in pairs(hidden) do view.hidden[#view.hidden + 1] = { name = key, tip = L("rb_hidden_tip") } end
		table.sort(view.hidden, function(a, b) return a.name < b.name end)
		local swap = state.input and s.foes and net.swap(state.input, view.core)
		if swap then
			local hero = hero_title(swap.hero)
			local why
			if swap.mate then
				why = string.format(L("rb_vs_mate"), hero, item_title(swap.mate))
			else
				why = string.format(L("rb_swap_less"), hero, item_title(swap.item), math.floor((1 - swap.lift) * 100 + 0.5))
			end
			local who = faces({ { hero = swap.hero } })
			view.swap[1] = { name = swap.key, done = true, foes = who, tip = string.format(L("rb_swap_out"), item_title(swap.key)) .. " · " .. why }
			view.swap[2] = { name = swap.into, foes = who, tip = string.format(L("rb_swap_in"), item_title(swap.key)) .. " · " .. why }
		end
		local also = shop.rows(view.also, function(e) return e.name end)
		for _, e in ipairs(state.input and net.after(state.input, view.core, also) or STYLE.NONE) do
			if not hidden[e.key] then
				local why = string.format(L(e.up and "rb_after_up" or "rb_swap_in"), item_title(e.old))
				view.after[#view.after + 1] = { name = e.key, tip = number(item_cost(e.key)) .. " · " .. why }
			end
		end
		for _, key in ipairs(foes and { "dust", "ward_sentry", "gem" } or STYLE.NONE) do
			view.unseen[#view.unseen + 1] = { name = key, foes = faces(foes), tip = L("rb_unseen_tip") .. " " .. names(foes, 3) }
		end
		if last then view.also, view.counters = steady(view.also, last.also), steady(view.counters, last.counters) end
		s.view = view
		return view
	end

	function shop.pairs(text)
		local out = {}
		for name, value in (text or ""):gmatch("([%w_]+):(%d+)") do out[#out + 1] = { name = name, value = tonumber(value) } end
		return out
	end

	do
	local cached
	local formats = {}
	local function parse(rank)
		local body = read_file("skill_" .. rank .. ".bin") or ""
		local stop, finish = body:find("\n\n", 1, true)
		local head = stop and body:sub(1, stop - 1) or ""
		local r, count, skills, talents = head:match("^SK1 (%d+) (%d+) ([01]) ([01])")
		local size = tonumber(count)
		if tonumber(r) ~= rank or #body - finish ~= 4 * ((25 + 256 * 4) * 512 + 256 + size * 769) then return nil end
		local model = { rank = rank, skills = skills == "1", talents = talents == "1", rows = {}, body = body, start = finish + 1, size = size }
		for h, name, id, levels in head:gmatch("\n(%d+) ([%w_]+) (%d+) ([%d,]+)") do
			local token, hero = { id = tonumber(id) }, tonumber(h)
			for level in levels:gmatch("%d+") do token[#token + 1] = tonumber(level) end
			if #token ~= 8 or token.id >= size then return nil end
			model.rows[hero] = model.rows[hero] or {}
			model.rows[hero][name] = token
		end
		return model
	end

	local function vector(m, offset, count)
		formats[count] = formats[count] or "<" .. ("f"):rep(count)
		local row = { string.unpack(formats[count], m.body, m.start + offset * 4) }
		row[count + 1] = nil
		return row
	end

	local down = (25 + 256 * 3) * 512
	local spent = down + 256 * 512 + 256
	local function predict(m, roster, rows, levels, point)
		local x = vector(m, point * 512, 512)
		local function add(index, scale)
			local v = vector(m, index, 512)
			for j = 1, 512 do x[j] = x[j] + scale * v[j] end
		end
		for i = 1, 10 do
			add((25 + (i == 1 and 0 or i <= 5 and 256 or 512) + roster[i]) * 512, 1)
		end
		for name, count in pairs(levels) do
			if count > 0 then add(spent + rows[name].id * 512, count) end
		end
		if not m.down then
			m.down = {}
			for i = 1, 256 do m.down[i] = vector(m, down + (i - 1) * 512, 512) end
		end
		for j = 1, 512 do if x[j] < 0 then x[j] = 0 end end
		local y = vector(m, spent - 256, 256)
		for i = 1, 256 do
			local w, sum = m.down[i], y[i]
			for j = 1, 512 do sum = sum + w[j] * x[j] end
			y[i] = math.max(0, sum)
		end
		local scores = {}
		for name, token in pairs(rows) do
			if (token[(levels[name] or 0) + 1] or 99) <= point then
				local w = vector(m, spent + m.size * 512 + token.id * 257, 257)
				local sum = w[257]
				for j = 1, 256 do sum = sum + w[j] * y[j] end
				scores[name] = sum
			end
		end
		return scores
	end

	local function update(rank, hero, guide)
		if not cached or cached.rank ~= rank then cached = parse(rank) or { rank = rank } end
		local m, players = cached, state.input.players
		local rows = m.rows and m.rows[hero]
		if not rows or not players[1] or players[1].hero ~= hero then return guide end
		local unit = Heroes.GetLocal()
		if not unit then return guide end
		local roster, levels, point = {}, {}, 0
		for i = 1, 10 do roster[i] = players[i] and players[i].hero or 0 end
		local key = table.concat(roster, ",")
		for name in pairs(rows) do
			local count = shop.level(unit, name)
			if count > 0 then
				levels[name] = count
				point = point + count
				key = key .. "|" .. name .. "=" .. count
			end
		end
		if point >= 25 then return guide end
		if m.guide == guide and m.key == key then return m.result end
		local scores = predict(m, roster, rows, levels, point)
		local out = { path = {}, talents = {} }
		for k, v in pairs(guide) do if out[k] == nil then out[k] = v end end
		local best, slot
		for i, p in ipairs(guide.path) do
			out.path[i] = p
			local name = p.row.name
			if p.rank == (levels[name] or 0) + 1 then
				slot = slot or i
				if scores[name] and (not best or scores[name] > scores[guide.path[best].row.name]) then best = i end
			end
		end
		if m.skills and best and best ~= slot then
			for i = slot, best do
				local p = guide.path[i == slot and best or i - 1]
				out.path[i] = { row = p.row, rank = p.rank, level = guide.path[i].level }
			end
		end
		for i, pair in ipairs(guide.talents) do
			out.talents[i] = pair
			if m.talents and #pair == 2 then
				local a, b = pair[1].name, pair[2].name
				if scores[a] and scores[b] and not levels[a] and not levels[b] then
					out.talents[i] = { pair[1], pair[2], preferred = scores[a] >= scores[b] and 1 or 2 }
				end
			end
		end
		m.guide, m.key, m.result = guide, key, out
		return out
	end

	function net.skill(rank, hero, guide)
		if not guide or not state.input then return guide end
		return update(rank, hero, guide)
	end
end

	function shop.guide(rank, hero, role)
		local book = state.guide
		if not book or book.rank ~= rank then
			book = { rank = rank, rows = {}, starts = {} }
			state.guide = book
			local body = read_file("skills_" .. rank .. ".txt") or ""
			for second in (body:match("^T\t([%d,]+)") or ""):gmatch("%d+") do book.starts[#book.starts + 1] = tonumber(second) end
			for id, pos, line in body:gmatch("H\t(%d+)\t(%d)\t([^\n]+)") do book.rows[id .. "." .. pos] = line end
			log("skills " .. rank .. ", neutral tiers " .. #book.starts)
		end
		local line = book.rows[hero .. "." .. role] or book.rows[hero .. ".0"]
		if type(line) ~= "string" then return net.skill and net.skill(rank, hero, line) or line end
		local games, path, talents, neutrals = line:match("^(%d+)\t([^\t]*)\t([^\t]*)\t(.*)$")
		local guide = { games = tonumber(games), path = {}, picks = {}, order = {}, talents = {}, neutrals = {}, starts = book.starts }
		local rows = {}
		for _, point in ipairs(shop.pairs(path)) do
			if not point.name:find("^special_bonus") then
				if not rows[point.name] then
					rows[point.name] = { name = point.name, count = 0 }
					guide.order[#guide.order + 1] = rows[point.name]
				end
				local row = rows[point.name]
				row.count = row.count + 1
				guide.path[#guide.path + 1] = { row = row, rank = row.count, level = point.value }
			else
				guide.picks[#guide.picks + 1] = { tier = #guide.picks + 1, level = point.value }
			end
		end
		for part in (talents .. ";"):gmatch("([^;]*);") do guide.talents[#guide.talents + 1] = shop.pairs(part) end
		for items, bonus in (neutrals .. ";"):gmatch("([^;|]*)|([^;]*);") do
			guide.neutrals[#guide.neutrals + 1] = { items = shop.pairs(items), bonus = shop.pairs(bonus) }
		end
		for key, value in pairs(book.rows) do
			if value == line then book.rows[key] = guide end
		end
		return net.skill and net.skill(rank, hero, guide) or guide
	end

	function shop.level(hero, name)
		local ability = hero and NPC.GetAbility(hero, name)
		return ability and Ability.GetLevel(ability) or 0
	end

	function shop.game_text(name)
		local out = GameLocalizer.Find("#DOTA_Tooltip_ability_" .. name)
		if out == "" or out:find("#", 1, true) or out:find("DOTA_", 1, true) then out = GameLocalizer.FindAbility(name) end
		return out ~= "" and out or name:gsub("_", " ")
	end

	function shop.ability_title(name)
		local titles = view_state.abilities
		titles[name] = titles[name] or shop.game_text(name)
		return titles[name]
	end

	function shop.talent_value(hero, name, key)
		if view_state.ability_file == nil then
			view_state.ability_file = read_file("npc_abilities.json", nil, "assets\\data\\") or false
		end
		local raw, found = view_state.ability_file, nil
		if raw then
			found = raw:match('"' .. key:gsub("^bonus_", "") .. '":%s*{[^}]-"' .. name .. '":%s*"([^"]*)"')
			local at = not found and raw:find('"' .. name .. '":%s*{')
			if at then
				local chunk = raw:sub(at, at + 1500)
				found = chunk:match('"' .. key .. '":%s*{%s*"value":%s*"([^"]*)"') or chunk:match('"' .. key .. '":%s*"([^"]*)"')
			end
			if not found then
				for v in raw:gmatch('"' .. name .. '":%s*"([^"]*)"') do
					if found and found ~= v then
						found = nil
						break
					end
					found = v
				end
			end
		end
		local value = found and tonumber(((found:match("^%s*(%S+)") or ""):gsub("^%+", "")))
		if value then return value end
		local ability = hero and NPC.GetAbility(hero, name)
		value = ability and Ability.GetLevelSpecialValueFor(ability, key, 1) or 0
		return value ~= 0 and value or nil
	end

	function shop.talent_title(hero, name)
		local titles = view_state.abilities
		if titles[name] then return titles[name] end
		if view_state.label_budget <= 0 then return "" end
		view_state.label_budget = 0
		local label = shop.game_text(name):gsub("([%+%-]?)(%s*){s:([%w_]+)}", function(sign, space, key)
			local value = shop.talent_value(hero, name, key)
			if not value then return sign end
			if sign ~= "" then value, space = math.abs(value), "" end
			return sign .. space .. (string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", ""))
		end)
		titles[name] = label:gsub("\xE2[\x80\x88][\x92-\x94]%s*%-", "-"):gsub("%%%%", "%%"):gsub("<[^>]->", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
		return titles[name]
	end

	function shop.next_point(guide, hero)
		local level, spare = hero and NPC.GetCurrentLevel(hero) or 0, nil
		local function ready(name)
			local ability = hero and NPC.GetAbility(hero, name)
			return ability and Ability.CanBeUpgraded(ability)
		end
		local wish = state.rank and state.hero and shop.point_odds(state.rank, state.hero, hero)[1]
		if wish and not wish.few and wish.share >= 50 and (ready(wish.name) or Hero.GetAbilityPoints(hero) == 0) then
			for _, point in ipairs(guide.path) do
				if point.row.name == wish.name and point.rank == shop.level(hero, wish.name) + 1 then return point end
			end
			for _, pair in ipairs(guide.talents) do
				for _, row in ipairs(pair) do
					if row.name == wish.name then return { row = row, talent = true } end
				end
			end
		end
		local first, due
		for _, point in ipairs(guide.path) do
			if point.rank == shop.level(hero, point.row.name) + 1 then
				first = first or point
				if ready(point.row.name) then
					if point.level <= level then
						if Ability.IsUltimate(NPC.GetAbility(hero, point.row.name)) then return point end
						due = due or point
					end
					spare = spare or point
				end
			end
		end
		if due then return due end
		for tier, pair in ipairs(guide.talents) do
			if #pair == 2 and level >= 5 + tier * 5 and shop.level(hero, pair[1].name) + shop.level(hero, pair[2].name) == 0 then
				local pick = pair[shop.best_talent(pair)]
				if pick and ready(pick.name) then return { row = pick, talent = true } end
			end
		end
		return spare or first
	end

	function shop.point_odds(rank, id, hero)
		local book = state.points
		if not book or book.rank ~= rank then
			book = { rank = rank, body = read_file("points_" .. rank .. ".txt") or "" }
			state.points = book
		end
		if book.hero ~= id then
			local _, at = book.body:find("\n" .. id .. "\t", 1, true)
			local names, rows = (at and book.body:match("^[^\n]*", at + 1) or ""):match("^([^\t]*)\t(.*)$")
			book.hero, book.names, book.rows, book.out = id, {}, rows or "", nil
			for name in (names or ""):gmatch("[^,]+") do book.names[#book.names + 1] = name end
		end
		local levels = map(book.names, function(name) return shop.level(hero, name) end)
		local key = table.concat(levels)
		if book.out and book.key == key and book.lang == L("rb_odds") then return book.out end
		local _, at = book.rows:find(";" .. key .. " ", 1, true)
		local out = {}
		book.key, book.lang, book.out = key, L("rb_odds"), out
		for n, share, wins in (at and book.rows:match("^[^;]*", at + 1) or ""):gmatch("(%d+):(%d+):(%d+)") do
			local few = tonumber(wins) == 0
			out[#out + 1] = {
				name = book.names[tonumber(n) + 1], share = tonumber(share), few = few,
				line = string.format(L(few and "rb_odds_few" or "rb_odds"), tonumber(share), not few and tonumber(wins) or nil),
			}
		end
		return out
	end

	function shop.skill_button(root, name)
		local bar = root and (root:FindChildTraverse("abilities") or root)
		for i = 0, bar and bar:GetChildCount() - 1 or -1 do
			local slot = bar:GetChild(i)
			local image = slot and slot:IsVisible() and slot:FindChildTraverse("AbilityImage")
			if image and (image:GetImageSrc() or ""):find(name, 1, true) then return panel_box(slot) end
		end
	end

	function shop.hint()
		local s = view_state.shop
		if view_state.clock >= (s.hint_at or 0) then
			s.hint_at, s.hint = view_state.clock + 0.25, nil
			local hero, input = Heroes.GetLocal(), state.input
			if ui.skill:Get() and hero and input and state.rank and not draft.on and Hero.GetAbilityPoints(hero) > 0 then
				local guide = shop.guide(state.rank, input.players[1].hero, input.role.id)
				s.hint = guide and shop.next_point(guide, hero)
				s.odds = s.hint and shop.point_odds(state.rank, input.players[1].hero, hero)
			end
		end
		local up = s.hint
		if not up then return end
		if not s.bar or s.bar.name ~= up.row.name or view_state.clock >= (s.bar_at or 0) then
			s.bar_at = view_state.clock + 1
			local hud = Panorama.GetPanelByName("Hud", false)
			local p = hud and (hud:FindChildTraverse("AbilitiesAndStatBranch") or hud:FindChildTraverse("abilities"))
			local box, screen = panel_box(p), Render.ScreenSize()
			local button = shop.skill_button(p, up.row.name) or box
			s.bar = box and { x = button.x + button.w / 2, y = box.y } or { x = screen.x / 2, y = screen.y * 0.77 }
			s.bar.s, s.bar.name = screen.y / STYLE.BASE_H * ui.scale:Get() / 100, up.row.name
		end
		local hero, line, others = Heroes.GetLocal(), L("rb_level"), {}
		for _, e in ipairs(s.odds) do
			if e.name == up.row.name then
				line = e.line
			elseif #others < 2 and not e.name:find("^special_bonus") then
				others[#others + 1] = e
			end
		end
		local name = up.talent and shop.talent_title(hero, up.row.name) or shop.ability_title(up.row.name)
		local ox, oy, sc, al = G.ox, G.oy, G.s, G.alpha
		G.s, G.alpha = s.bar.s, 1
		local w = 62 + math.max(measure(fonts.w600, 11, line), measure(fonts.w700, 14, name))
		for _, e in ipairs(others) do w = math.max(w, 62 + measure(fonts.w500, 11, e.line)) end
		local h = 48 + #others * 24
		G.ox, G.oy = s.bar.x - w * G.s / 2, s.bar.y - (h - 48) * G.s
		shadow(0, 0, w, h, 8, 16)
		rect(0, 0, w, h, C.SHOP_BG, 8)
		grad(0, 0, w, h, C.SHOP_TOP, C.SHOP_TOP, C.BG_BOTTOM, C.BG_BOTTOM, 8)
		glow(1, 1, w - 2, h - 2, 8)
		if up.talent then
			text(fonts.icon, 20, "\u{f062}", 24, 13, C.ACCENT, "center")
		else
			picture(load_image("panorama/images/spellicons/" .. up.row.name .. "_png.vtex_c"), 6, 6, 36, 36, 5)
		end
		text(fonts.w700, 14, name, 50, 7, C.TEXT)
		text(fonts.w600, 11, line, 50, 27, C.ACCENT)
		for i, e in ipairs(others) do
			local y = 24 + i * 24
			picture(load_image("panorama/images/spellicons/" .. e.name .. "_png.vtex_c"), 14, y, 20, 20, 4)
			text(fonts.w500, 11, e.line, 50, y + 3, C.MUTED)
		end
		G.ox, G.oy, G.s, G.alpha = ox, oy, sc, al
	end

	function shop.best_talent(pair)
		if not pair or #pair < 2 then return nil end
		if pair.preferred then return pair.preferred end
		if pair[1].value + pair[2].value == 0 then return nil end
		return pair[2].value > pair[1].value and 2 or 1
	end

	function shop.draw_skills(guide, y, bw, hero)
		if #guide.path == 0 then return y end
		y = shop.title(L("rb_shop_skills"), y, bw)
		local levels, up = {}, shop.next_point(guide, hero)
		for _, row in ipairs(guide.order) do levels[row] = shop.level(hero, row.name) end
		local per, gap = 9, 3
		local size = (bw - 24 - (per - 1) * gap) / per
		local list = {}
		for i, point in ipairs(guide.path) do list[i] = { point = point, at = point.level + i / 100 } end
		for _, pick in ipairs(guide.picks or STYLE.NONE) do
			if pick.level <= 18 and guide.talents[pick.tier] then list[#list + 1] = { tier = pick.tier, at = pick.level + 0.5 } end
		end
		table.sort(list, function(a, b) return a.at < b.at end)
		local lvl = 0
		for i, e in ipairs(list) do
			local col, row, point = (i - 1) % per, math.floor((i - 1) / per), e.point
			local x, sy = 12 + col * (size + gap), y + row * (size + gap + 2)
			lvl = math.max(lvl + 1, math.floor(e.at))
			local done, now = point ~= nil and point.rank <= levels[point.row], point ~= nil and point == up
			for _, talent in ipairs(e.tier and guide.talents[e.tier] or STYLE.NONE) do
				done = done or shop.level(hero, talent.name) > 0
				now = now or up ~= nil and up.row == talent
			end
			local hot = hover_t("skill" .. lvl, x, sy, size, size)
			local tint = done and alpha(C.WHITE, 0.4) or nil
			if e.tier then
				rect(x, sy, size, size, C.TALENT_BG, 4)
				local icon = load_image("panorama/images/hud/reborn/stat_branch_large_png.vtex_c")
				if icon then
					picture(icon, x + 2, sy + 2, size - 4, size - 4, 3, 0, false, tint)
				else
					text(fonts.w800, 12, "T", x + size / 2, sy + size / 2 - 8, C.ACCENT, "center")
				end
				if hot > 0.5 then
					local best = guide.talents[e.tier][shop.best_talent(guide.talents[e.tier])]
					view_state.shop.tip = { title = best and shop.talent_title(hero, best.name) or tostring(5 + e.tier * 5), y = sy }
				end
			else
				picture(load_image("panorama/images/spellicons/" .. point.row.name .. "_png.vtex_c"), x, sy, size, size, 4, 0, false, tint)
				if hot > 0.5 then view_state.shop.tip = { title = shop.ability_title(point.row.name), y = sy } end
			end
			if now then
				glow(x, sy, size, size, 5)
			else
				frame_line(x, sy, size, size, alpha(C.WHITE, 0.08 + 0.35 * hot), 4)
			end
			rect(x + 1, sy + 1, 13, 10, C.BADGE, 2)
			text(fonts.w700, 9, tostring(lvl), x + 7.5, sy + 1, done and C.MUTED or C.TEXT, "center")
		end
		return y + math.ceil(#list / per) * (size + gap + 2) + 6
	end

	function shop.talent_box(label, x, y, w, h, picked, key, share, left, taken)
		local hot = hover_t(key, x, y, w, h)
		if picked then
			local outer, inner = mix(C.TAL_ON_OUT, C.TAL_ON_IN, hot * 0.3), mix(C.TAL_ON_IN, C.ACCENT, hot * 0.25)
			if left then
				grad(x, y, w, h, outer, inner, outer, inner, 4)
			else
				grad(x, y, w, h, inner, outer, inner, outer, 4)
			end
		else
			rect(x, y, w, h, mix(C.TAL_OFF, C.TAL_HOT, hot), 4)
		end
		local lines = wrap(fonts.w600, 10, label, w - 10, 2)
		local ty = y + h / 2 - #lines * 6
		for _, line in ipairs(lines) do
			text(fonts.w600, 10, line, x + w / 2, ty, taken and C.WIN or picked and C.WHITE or C.MUTED, "center")
			ty = ty + 12
		end
		if hot > 0.5 then view_state.shop.tip = { title = label, line = share and string.format(L("rb_shop_share"), share) or nil, y = y } end
	end

	function shop.draw_talents(guide, y, bw, hero)
		local any = false
		for _, pair in ipairs(guide.talents) do any = any or #pair == 2 end
		if not any then return y end
		y = shop.title(L("rb_shop_talents"), y, bw)
		local row_h, gap, mid = 32, 3, 30
		local box_h = 4 * row_h + 3 * gap + 10
		rect(10, y, bw - 20, box_h, C.TAL_BOX, 8)
		frame_line(10, y, bw - 20, box_h, C.EDGE, 8)
		local cw = (bw - 30 - mid) / 2
		local ry = y + 5
		local up = shop.next_point(guide, hero)
		for pair = 4, 1, -1 do
			local tier = guide.talents[pair]
			for side = 1, tier and #tier == 2 and 2 or 0 do
				local e, known = tier[side], tier[1].value + tier[2].value > 0
				local picked = shop.best_talent(tier) == side
				local x = side == 1 and 15 + cw + mid or 15
				local title, taken = shop.talent_title(hero, e.name), shop.level(hero, e.name) > 0
				shop.talent_box(title, x, ry, cw, row_h, picked, "talent" .. pair .. side, known and e.value or nil, side == 2, taken)
				if up and up.row == e then frame_line(x, ry, cw, row_h, C.ACCENT, 4, 1.3) end
			end
			local cx, cy = 15 + cw + mid / 2, ry + row_h / 2
			dot(cx, cy, 12.5, C.DOT_DARK2)
			Render.Circle(P(cx, cy), 12.5 * G.s, A(alpha(C.ACCENT, 0.75)), 1.3 * G.s)
			text(fonts.w800, 11, tostring(5 + pair * 5), cx, cy - 7, C.ACCENT, "center")
			if pair > 1 then rect(15, ry + row_h + gap / 2, bw - 30, 1, C.LINE_FAINT) end
			ry = ry + row_h + gap
		end
		return y + box_h + 8
	end

	function shop.draw_neutrals(guide, y, bw)
		local tier = 1
		for i, second in ipairs(guide.starts) do
			if (state.time or 0) >= second - STYLE.NEUTRAL_SOON then tier = i end
		end
		local pick = guide.neutrals[tier]
		if not pick or #pick.items == 0 then return y end
		y = shop.title(string.format(L("rb_shop_neutrals"), tier), y, bw)
		local list = table.move(pick.items, 1, #pick.items, 1, {})
		table.move(pick.bonus, 1, #pick.bonus, #list + 1, list)
		table.sort(list, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.name < b.name
		end)
		for i, e in ipairs(list) do
			local x, top, w, h = cell(i, y, bw)
			local hot = hover_t("neut" .. i, x, top, w, h)
			picture(item_image(e.name), x, top, w, h, 5)
			frame_line(x, top, w, h, hot > 0.01 and alpha(C.WHITE, 0.5 * hot) or C.EDGE, 5)
			badge(e.value .. "%", x, top + h)
			if hot > 0.5 then
				view_state.shop.tip = { title = item_title(e.name), line = string.format(L("rb_shop_share"), e.value), y = top }
			end
		end
		return below(#list, y, bw)
	end

	function shop.progress(view)
		local owned, had, count, want = state.input and state.input.owned or {}, state.had or {}, {}, nil
		local time, gold = state.time or 0, state.gold or 0
		for _, e in ipairs(view.start) do
			count[e.name] = (count[e.name] or 0) + 1
			e.done = (had[e.name] or 0) >= count[e.name] or count[e.name] == 1 and has(owned, e.name)
			if not want and not e.done and time <= 0 and gold >= item_cost(e.name) then want = e end
		end
		for _, e in ipairs(view.early) do
			e.done = had[e.name] ~= nil or has(owned, e.name)
			if not want and not e.done and time < e.at + STYLE.EARLY_LATE then want = e end
		end
		for _, e in ipairs(view.core) do
			if not want and not e.done then want = e end
		end
		for _, list in ipairs({ view.start, view.early, view.core }) do
			for _, e in ipairs(list) do
				e.next = e == want
				e.minute = not e.done and e.at and math.floor(e.at / 60 + 0.5) or nil
			end
		end
		view.want = want
		if want then
			want.cost, want.need = remaining(want.name, owned)
			want.sell = net.sell(want.name, view.core)
		end
	end

	function shop.draw_next(y, bw, view)
		local step = view and view.want
		if not step then return y end
		local s = view_state.shop
		local gold = state.gold or 0
		local cost = step.cost
		local can = gold >= cost
		local x, w, h = 12, bw - 24, 46
		rect(x, y, w, h, C.SEG, 8)
		frame_line(x, y, w, h, can and alpha(C.ACCENT, 0.7) or C.EDGE, 8)
		local o = s.next_o
		if not o then
			o = { key = "shop_next" }
			s.next_o = o
		end
		o.tip = step.tip
		button("item", x, y, w, h, step.name)
		shop.item(step.name, x + 6, y + 7, 44, 32, o)
		local tx = x + 58
		local tw = x + w - 8 - tx
		if step.sell then
			local sx = x + w - 40
			local hot = hover_t("shop_sell", sx, y + 4, 34, 38)
			picture(item_image(step.sell), sx + 2, y + 6, 30, 21, 3, 0, false)
			frame_line(sx, y + 4, 34, 25, C.LOSE, 5, 1.3)
			text(fonts.w700, 9, L("rb_sell"), sx + 17, y + 31, C.LOSE, "center")
			if hot > 0.5 then s.tip = { title = string.format(L("rb_sell_line"), item_title(step.sell)), y = y } end
			tw = tw - 42
		end
		text(fonts.w700, 12, fit(fonts.w700, 12, item_title(step.name), tw), tx, y + 5, C.TEXT)
		local share = cost > 0 and math.min(1, gold / cost) or 1
		rect(tx, y + 24, tw, 3, C.SEG_ON, 1.5)
		if share > 0.005 then rect(tx, y + 24, tw * share, 3, C.ACCENT, 1.5) end
		local need = can and 0 or math.floor(cost - gold + 0.5)
		local line, odds = can and L(step.sell and "rb_full" or "rb_enough") or string.format(L("rb_need"), number(need)), net.odds(step.name)
		local full = odds and line .. " · " .. odds
		if full and measure(fonts.w500, 10, full) <= tw then line = full end
		text(fonts.w500, 10, fit(fonts.w500, 10, line, tw), tx, y + 30, can and C.ACCENT or C.MUTED)
		return y + h + 8
	end

	function shop.draw_ransom(y, bw, view)
		local cost = view and state.ransom
		if not cost then return y end
		local gold, step = state.gold or 0, view.want
		local left = step and step.cost and gold >= step.cost and gold - step.cost or gold
		local line = left >= cost and string.format(L("rb_ransom_ok"), number(cost))
			or string.format(L(left < gold and "rb_ransom_after" or "rb_ransom_low"), number(cost), number(cost - left))
		text(fonts.w500, 10, fit(fonts.w500, 10, line, bw - 24), 12, y - 3, left >= cost and C.MUTED or C.LOSE)
		return y + 14
	end

	function shop.sections(y, bw, view)
		if not view then
			text(fonts.w500, 12, L(state.problem or "rb_wait"), 12, y, C.MUTED)
			return y + 24
		end
		y = shop.section("rb_unseen", view.unseen, y, bw, "unseen")
		y = shop.section("rb_swap", view.swap, y, bw, "swap")
		if (state.time or 0) < STYLE.START_HIDE then y = shop.section("rb_shop_start", view.start, y, bw, "start") end
		if (state.time or 0) < STYLE.EARLY_HIDE then y = shop.section("rb_shop_early", view.early, y, bw, "early") end
		y = shop.section("rb_shop_core", view.core, y, bw, "core")
		y = shop.section("rb_after", view.after, y, bw, "after")
		y = shop.section("rb_foes", view.counters, y, bw, "counter")
		y = shop.section("rb_control", view.control, y, bw, "control")
		y = shop.section("rb_shop_soon", view.soon, y, bw, "soon")
		y = shop.section("rb_shop_sit", view.also, y, bw, "pop")
		y = shop.section("rb_hidden", view.hidden, y, bw, "hidden")
		if view.guide then
			local hero = Heroes.GetLocal()
			y = shop.draw_neutrals(view.guide, y, bw)
			y = shop.draw_skills(view.guide, y, bw, hero)
			y = shop.draw_talents(view.guide, y, bw, hero)
		end
		return y
	end

	function shop.wheel(dir)
		local s = view_state.shop
		s.scroll_to = math.max(0, math.min(s.scroll_max or 0, (s.scroll_to or 0) - dir * STYLE.SHOP_WHEEL))
	end

	function shop.body(bw, bh)
		local s = view_state.shop
		local server = remote.status()
		if server then
			bh = bh - 22
			text(fonts.w500, 11, server, 12, bh + 4, C.MUTED)
		end
		local view = shop.view()
		local role = view and view.role
		if view then shop.progress(view) end
		local top = shop.draw_ransom(shop.draw_next(shop.draw_fork(shop.draw_header(bw, role), bw, view), bw, view), bw, view)
		local max = math.max(0, (s.content_h or 0) + 8 - bh)
		s.scroll_max = max
		s.scroll_to = math.max(0, math.min(max, s.scroll_to or 0))
		local sc = math.min(max, tween("shop_scroll", s.scroll_to, 14))
		if max > 0 and shop.hit() and view_state.clock - (s.wheel_at or -10) > 0.2 then
			if Input.IsKeyDownOnce(Enum.ButtonCode.KEY_MWHEELUP, true) then
				shop.wheel(1)
			elseif Input.IsKeyDownOnce(Enum.ButtonCode.KEY_MWHEELDOWN, true) then
				shop.wheel(-1)
			end
		end
		local pinned = s.tip
		local oy = G.oy
		local c1, c2 = P(0, top), P(bw, bh)
		local _, cy = Input.GetCursorPos()
		Render.PushClip(c1, c2, true)
		G.clip1, G.clip2 = c1, c2
		G.oy = oy - sc * G.s
		local y = shop.sections(top, bw, view)
		G.oy = oy
		G.clip1, G.clip2 = nil, nil
		Render.PopClip()
		if s.tip ~= pinned then
			if cy < c1.y or cy > c2.y then
				s.tip = pinned
			else
				s.tip.y = s.tip.y - sc
			end
		end
		s.content_h = y
		if max > 0 then
			local track = bh - top - 8
			local th = math.min(track, math.max(18, track * (bh - top) / math.max(1, y + 8 - top)))
			rect(bw - 5, top + 4 + (track - th) * (sc / max), 3, th, alpha(C.WHITE, 0.28), 1.5)
		end
		shop.draw_toast(bw, bh)
	end

	function shop.draw()
		local s = view_state.shop
		local list = s.buttons
		for i = #list, 1, -1 do list[i] = nil end
		s.rect, s.tip = nil, nil
		if not Engine.IsShopOpen() then
			view_state.anim.shop = 0
			s.press, s.open, s.recipe, s.recipe_rect = nil, false, nil, nil
			return
		end
		local p = shop.shop_panels()
		if not p then return note("shop", "shop overlay: guide panel not found") end
		if not ui.shop:Get() then
			shop.guide_hidden(p, false)
			return note("shop", "shop overlay: turned off in settings")
		end
		shop.measure(p)
		local g = s.geom
		shop.guide_hidden(p, g ~= nil and not s.off)
		if not g then return note("shop", "shop overlay: guide has no position") end
		note("shop", "shop overlay: shown")
		G.buttons = s.buttons
		local base = g.ui * STYLE.GUIDE_W / STYLE.SHOP_BASE_W
		if s.off then
			G.ox, G.oy, G.s, G.alpha = g.x, g.y, base, 1
			shop.draw_pill(STYLE.SHOP_BASE_W)
			return
		end
		local want = s.content_h and (g.h - 6) / (s.content_h + 14) or base
		local scale = tween("shop_scale", math.max(base * STYLE.SHOP_MIN, math.min(base * STYLE.SHOP_GROW, want)), 8)
		local pw = STYLE.SHOP_BASE_W * scale
		local px = g.left and g.x or math.max(4, g.x + g.w - pw)
		local t = tween("shop", 1, 10)
		G.ox, G.oy, G.s, G.alpha = px - (1 - t) * 14 * scale, g.y, scale, t
		s.rect = { x = px, y = g.y, w = pw, h = g.h }
		local bw, bh = STYLE.SHOP_BASE_W, g.h / scale
		local outer = g.left and Enum.DrawFlags.RoundCornersRight or Enum.DrawFlags.RoundCornersLeft
		rect(0, 0, bw, bh, C.SHOP_BG, 10, outer)
		grad(0, 0, bw, 160, C.SHOP_TOP, C.SHOP_TOP, C.BG_BOTTOM, C.BG_BOTTOM, 10, outer)
		frame_line(0, 0, bw, bh, C.EDGE, 10, 1, outer)
		rect(12, 0, bw - 24, 1.5, C.ACCENT)
		Render.PushClip(P(0, 0), P(bw, bh), true)
		shop.body(bw, bh)
		Render.PopClip()
		if s.press and s.press.drag then s.tip = nil end
		shop.draw_recipe(bw, bh)
		shop.draw_tip(bw, bh)
		shop.draw_drag()
		G.alpha = 1
	end

	function shop.drop_zones()
		local s = view_state.shop
		if s.zones and view_state.clock < (s.zones_at or 0) then return s.zones end
		s.zones_at = view_state.clock + STYLE.SHOP_GEOM
		local hud = Panorama.GetPanelByName("Hud", false)
		local zones = {}
		for _, id in ipairs(STYLE.QB_PANELS) do zones[#zones + 1] = panel_box(hud and hud:FindChildTraverse(id)) end
		if #zones == 0 then zones[1] = panel_box(hud and hud:FindChildTraverse(STYLE.QB_FALLBACK)) end
		s.zones = zones
		return zones
	end

	function shop.over_zone()
		for _, z in ipairs(shop.drop_zones()) do
			if inside(z) then return true end
		end
		return false
	end

	function shop.release()
		local s = view_state.shop
		local press = s.press
		s.press = nil
		if not press then return false end
		if press.drag then
			if shop.over_zone() then quick_buy(press.name) end
		elseif shop.hit() then
			if s.recipe and s.recipe.name == press.name then
				s.recipe = nil
			else
				s.recipe = { name = press.name, y = s.recipe and s.recipe.y or press.y, at = view_state.clock }
			end
		end
		return true
	end

	function shop.draw_drag()
		local s = view_state.shop
		local press = s.press
		if not press then return end
		local cx, cy = Input.GetCursorPos()
		if not press.drag and math.abs(cx - press.x) + math.abs(cy - press.y) > STYLE.DRAG_MIN then press.drag = true end
		if not Input.IsKeyDown(Enum.ButtonCode.KEY_MOUSE1, true) then
			shop.release()
			return
		end
		if not press.drag then return end
		local ox, oy, sc, al = G.ox, G.oy, G.s, G.alpha
		G.ox, G.oy, G.s, G.alpha = 0, 0, 1, 1
		local over = false
		for _, z in ipairs(shop.drop_zones()) do
			local hot = inside(z)
			over = over or hot
			rect(z.x - 3, z.y - 3, z.w + 6, z.h + 6, alpha(C.ACCENT, hot and 0.22 or 0.08), 6)
			frame_line(z.x - 3, z.y - 3, z.w + 6, z.h + 6, alpha(C.ACCENT, hot and 0.95 or 0.45), 6, 1.5)
		end
		local w, h = 52, 38
		picture(item_image(press.name), cx - w / 2, cy - h / 2, w, h, 5, 0, false, C.DRAG_TINT)
		frame_line(cx - w / 2, cy - h / 2, w, h, over and C.ACCENT or C.EDGE, 5, 1.5)
		G.ox, G.oy, G.s, G.alpha = ox, oy, sc, al
	end

	function shop.hit()
		local s = view_state.shop
		return s.recipe_rect ~= nil and inside(s.recipe_rect) or s.rect ~= nil and inside(s.rect)
	end

	function shop.click(key)
		local s = view_state.shop
		if view_state.clock < view_state.next_click then return end
		local left = key == Enum.ButtonCode.KEY_MOUSE1
		for i = #s.buttons, 1, -1 do
			local b = s.buttons[i]
			if cursor_in(b.x1, b.y1, b.x2, b.y2) then
				view_state.next_click = view_state.clock + STYLE.CLICK_GAP
				log("click " .. (left and "left " or "right ") .. b.kind .. " " .. tostring(b.value))
				if b.kind == "role" and left then
					ui.role:Set(ui.role:Get() == b.value and 0 or b.value)
					state.next = 0
				elseif b.kind == "vary" and left and state.view then
					local n = b.value
					state.variant = n
					if n > 1 and not state.pins[n] then
						state.pins[n] = {}
						for _, row in ipairs(state.view.builds[n]) do state.pins[n][row.key] = true end
					end
					state.view.set = state.view.builds[n]
				elseif b.kind == "fresh" and left then
					shop.refresh()
				elseif b.kind == "hide" and left then
					hide.toggle(b.value)
					if not hide.set[b.value] then state.view = nil end
					s.recipe, s.source, state.sign, state.next = nil, nil, nil, 0
				elseif b.kind == "rclose" and left then
					s.recipe = nil
				elseif b.kind == "collapse" and left then
					s.off = true
				elseif b.kind == "expand" and left then
					s.off = false
					view_state.anim.shop = 0
				elseif b.kind == "item" then
					if held("KEY_LSHIFT", "KEY_RSHIFT") then
						quick_buy(b.value, not held("KEY_LCONTROL", "KEY_RCONTROL"))
					elseif not left then
						shop.buy(b.value)
					else
						local cx, cy = Input.GetCursorPos()
						s.press = { name = b.value, x = cx, y = cy }
					end
				end
				return
			end
		end
	end

	function draft.load()
		if draft.book then return draft.book end
		local body = read_file("draft.txt")
		if not body then return nil end
		local book = { base = {}, share = {}, versus = {}, pair = {}, spot = {}, picks = {}, heroes = {} }
		local function row(text)
			local out = {}
			for id, value in text:gmatch("(%d+):(%-?%d+)") do out[tonumber(id)] = tonumber(value) / 1000 end
			return out
		end
		for kind, id, text in body:gmatch("([ABPQVS])\t(%d+)\t([^\n]+)") do
			id = tonumber(id)
			if kind == "B" then
				book.base[id] = row(text)
			elseif kind == "V" then
				book.versus[id] = row(text)
				book.heroes[#book.heroes + 1] = id
			elseif kind == "S" then
				book.pair[id] = row(text)
			elseif kind == "A" then
				book.picks = row(text)
			elseif kind == "Q" then
				book.spot[id] = row(text)
			else
				local list = row(text)
				for pos = 1, 5 do
					if (list[pos] or 0) > (list[list.main] or 0) then list.main = pos end
				end
				book.share[id] = list
			end
		end
		draft.book = book
		log("draft model, heroes " .. #book.heroes)
		return book
	end

	function draft.phase()
		local at = GameRules.GetGameState()
		if at == Enum.GameState.DOTA_GAMERULES_STATE_HERO_SELECTION or at == Enum.GameState.DOTA_GAMERULES_STATE_STRATEGY_TIME then return true end
		if at == Enum.GameState.DOTA_GAMERULES_STATE_PRE_GAME or at == Enum.GameState.DOTA_GAMERULES_STATE_GAME_IN_PROGRESS then return false end
		local pre = Panorama.GetPanelByName("PreGame", false)
		return pre ~= nil and pre:IsVisible()
	end

	function draft.positions(me, ours, book)
		local forced = ui.role:Get()
		if forced > 0 then return { forced }, true end
		if me.pos then return { me.pos }, true end
		local used, open = {}, {}
		for _, e in ipairs(ours) do
			local share = e ~= me and book.share[e.id]
			local pos = e ~= me and (e.pos or share and share.main)
			if pos then used[pos] = true end
		end
		for pos, bit in ipairs(draft.BITS) do
			if (me.flags == 0 or me.flags & bit ~= 0) and not used[pos] then open[#open + 1] = pos end
		end
		return #open > 0 and open or { 1, 2, 3, 4, 5 }, false
	end

	function draft.spot(id, places, book)
		local value, share, total, sum = book.spot[id], book.share[id], 0, 0
		if not value or not share then return 0 end
		for _, pos in ipairs(places) do
			local w = #places == 1 and 1 or share[pos] or 0
			total, sum = total + w, sum + w * (value[pos] or 0)
		end
		return total > 0 and sum / total or 0
	end

	function draft.guess(list, book)
		local open, waiting = { true, true, true, true, true }, {}
		for _, e in ipairs(list) do
			e.guess = e.pos
			if e.pos then open[e.pos] = false elseif e.id > 0 and book.share[e.id] then waiting[#waiting + 1] = e end
		end
		while #waiting > 0 do
			local best, at, place = -1, nil, nil
			for i, e in ipairs(waiting) do
				for pos = 1, 5 do
					local share = book.share[e.id][pos] or 0
					if open[pos] and share > best then best, at, place = share, i, pos end
				end
			end
			if not place then break end
			waiting[at].guess, open[place] = place, false
			table.remove(waiting, at)
		end
		return open
	end

	function draft.fits(id, pos, book)
		local share = book.share[id]
		return share and (share.main == pos or (share[pos] or 0) >= draft.SHARE)
	end

	function draft.risk(id, open, taken, book)
		local worst, value = nil, draft.RISK
		for foe, x in pairs(book.versus[id] or STYLE.NONE) do
			if x < value and foe ~= id and not taken[foe] then
				for pos = 1, 5 do
					if open[pos] and draft.fits(foe, pos, book) then worst, value = foe, x end
				end
			end
		end
		return worst
	end

	function draft.bans(rank, own, book)
		local list = {}
		for _, id in ipairs(book.heroes) do
			local spot = 0
			for pos = 1, 5 do
				if draft.fits(id, pos, book) then spot = math.max(spot, book.spot[id] and book.spot[id][pos] or 0) end
			end
			local x, n = (book.base[rank][id] or 0) + spot, 0
			local against, worst = 0, nil
			for mine in pairs(own) do
				local v = (book.versus[id] or STYLE.NONE)[mine] or 0
				n, against = n + 1, against + v
				if v >= draft.SEEN and (not worst or v > book.versus[id][worst]) then worst = mine end
			end
			if n > 0 then x = x + against / n end
			local often = book.picks[id] or 0
			if x > 0 and often > 0 and not own[id] then
				local why = { string.format(L("rb_draft_often"), often * 100) }
				if worst then why[2] = string.format(L("rb_draft_vs"), hero_title(worst)) end
				list[#list + 1] = { id = id, gain = 25 * x, x = x * often, why = why }
			end
		end
		table.sort(list, function(a, b)
			if a.x == b.x then return a.id < b.id end
			return a.x > b.x
		end)
		for i = #list, draft.BANS + 1, -1 do list[i] = nil end
		return list
	end

	function draft.effects(id, ours, theirs, book)
		local foes, mates, total = {}, {}, 0
		for _, e in ipairs(theirs) do
			if e.id > 0 then foes[#foes + 1] = { id = e.id, value = (book.versus[id] or STYLE.NONE)[e.id] or 0 } end
		end
		for _, e in ipairs(ours) do
			if e.id > 0 and e.id ~= id then mates[#mates + 1] = { id = e.id, value = (book.pair[id] or STYLE.NONE)[e.id] or 0 } end
		end
		for _, list in ipairs({ foes, mates }) do
			table.sort(list, function(a, b)
				if a.value == b.value then return a.id < b.id end
				return a.value > b.value
			end)
			for _, e in ipairs(list) do total = total + e.value end
		end
		return foes, mates, total
	end

	function draft.think(ours, theirs, me, bans, rank, book, own)
		local base = book.base[rank]
		local view, score, taken = {}, 0, {}
		view.positions, view.known = draft.positions(me, ours, book)
		draft.guess(ours, book)
		local open = draft.guess(theirs, book)
		for side, list in ipairs({ ours, theirs }) do
			for i, e in ipairs(list) do
				if e.id > 0 then
					taken[e.id] = true
					local places = e == me and view.positions or e.guess and { e.guess } or draft.ANY
					score = score + (side == 1 and 1 or -1) * ((base[e.id] or 0) + draft.spot(e.id, places, book))
					for j = i + 1, #list do
						score = score + (side == 1 and 1 or -1) * ((book.pair[e.id] or STYLE.NONE)[list[j].id] or 0)
					end
					if side == 1 then
						for _, foe in ipairs(theirs) do score = score + ((book.versus[e.id] or STYLE.NONE)[foe.id] or 0) end
					end
				end
			end
		end
		for _, id in ipairs(bans) do taken[id] = true end
		local function chance(x) return 100 / (1 + math.exp(-x)) end
		view.ours, view.theirs, view.me, view.rank, view.best = ours, theirs, me, rank, {}
		view.chance = next(taken) and chance(score) or nil
		view.bans = not next(taken) and #bans == 0 and draft.bans(rank, own, book) or {}
		view.duels, view.help = draft.duels(ours, theirs, book), {}
		local function rate(id, places)
			local foes, mates, total = draft.effects(id, ours, theirs, book)
			local x = (base[id] or 0) + draft.spot(id, places, book) + total
			local lane = #places == 1 and draft.lane(id, places[1], ours, theirs)
			return { id = id, lane = lane, mine = own[id], x = x, gain = chance(score + x) - chance(score), foes = foes, mates = mates }
		end
		local function best_first(a, b)
			if a.x == b.x then return a.id < b.id end
			return a.x > b.x
		end
		local function helped()
			if not next(taken) then return view end
			for _, b in ipairs(view.best) do taken[b.id] = true end
			for _, seat in ipairs(draft.seats(ours, me, view.positions)) do
				local list = {}
				for _, id in ipairs(book.heroes) do
					if not taken[id] and draft.fits(id, seat.pos, book) then list[#list + 1] = rate(id, { seat.pos }) end
				end
				table.sort(list, best_first)
				seat.best = table.move(list, 1, math.min(3, #list), 1, {})
				for _, b in ipairs(seat.best) do
					b.why, taken[b.id] = draft.why(b), true
				end
				if #list > 0 then view.help[#view.help + 1] = seat end
			end
			return view
		end
		if me.id > 0 then
			view.foes, view.mates = draft.effects(me.id, ours, theirs, book)
			view.lane = #view.positions == 1 and draft.lane(me.id, view.positions[1], ours, theirs) or nil
			for _, e in ipairs(view.foes) do
				e.items, e.about = draft.items(e.id, me.id, view.positions[1], rank), draft.about(e.id)
			end
			return helped()
		end
		for _, id in ipairs(book.heroes) do
			local share, fits = book.share[id], false
			for _, pos in ipairs(view.positions) do
				fits = fits or share and (share.main == pos or (share[pos] or 0) >= (own[id] and draft.OWN_SHARE or draft.SHARE))
			end
			if fits and not taken[id] then view.best[#view.best + 1] = rate(id, view.positions) end
		end
		table.sort(view.best, best_first)
		local mine, rest = {}, {}
		for _, b in ipairs(view.best) do
			if b.mine and #mine < 3 then
				mine[#mine + 1] = b
			elseif not b.mine then
				rest[#rest + 1] = b
			end
		end
		view.mine, view.empty = #mine, next(own) ~= nil and #mine == 0
		for i = 1, math.min(#rest, #mine > 0 and 2 or draft.SHOW) do mine[#mine + 1] = rest[i] end
		view.best = mine
		for _, b in ipairs(view.best) do
			b.why = draft.why(b)
			b.risk = #theirs > 0 and draft.risk(b.id, open, taken, book)
			if b.risk then b.why[#b.why + 1] = string.format(L("rb_draft_risk"), hero_title(b.risk)) end
		end
		return helped()
	end

	function draft.why(b)
		local parts, foe, mate, weak = {}, b.foes[1], b.mates[1], b.foes[#b.foes]
		if foe and foe.value >= draft.SEEN then parts[1] = string.format(L("rb_draft_vs"), hero_title(foe.id)) end
		if mate and mate.value >= draft.SEEN then parts[#parts + 1] = string.format(L("rb_draft_with"), hero_title(mate.id)) end
		if weak and weak.value <= -draft.SEEN then parts[#parts + 1] = string.format(L("rb_draft_weak"), hero_title(weak.id)) end
		if #parts == 0 then parts[1] = L("rb_draft_meta") end
		if b.lane and math.abs(b.lane.gold) >= draft.LANE then
			table.insert(parts, 1, string.format(L(b.lane.gold > 0 and "rb_draft_easy" or "rb_draft_hard"), b.lane.gold))
		end
		return parts
	end

	function draft.read(rank)
		draft.on = ui.draft:Get() and draft.phase()
		if not draft.on then
			draft.view, draft.sign = nil, nil
			if next(draft.banned) then draft.banned = {} end
			return
		end
		load_data()
		local book, player = draft.load(), Players.GetLocal()
		local team = player and Entity.GetTeamNum(player)
		if not book or team ~= 2 and team ~= 3 then
			draft.view, draft.sign = nil, nil
			return
		end
		local ours, theirs, bans, me, sign = {}, {}, {}, nil, { rank or 0, ui.role:Get(), L("rb_draft") }
		for _, p in ipairs(Players.GetAll()) do
			local side = Entity.GetTeamNum(p)
			if side == 2 or side == 3 then
				local id, _, info = hero_of(p)
				local flags = info.lane_selection_flags or 0
				local e = { id = id, flags = flags, slot = Player.GetPlayerTeamSlot(p) }
				for pos, bit in ipairs(draft.BITS) do
					if flags == bit then e.pos = pos end
				end
				if Player.GetPlayerID(p) == Player.GetPlayerID(player) then me = e end
				local list = side == team and ours or theirs
				list[#list + 1] = e
			end
		end
		if not me then return end
		for _, id in pairs(GameRules.GetBannedHeroes() or STYLE.NONE) do bans[#bans + 1] = id end
		for id in pairs(draft.banned) do bans[#bans + 1] = id end
		table.sort(bans)
		for _, list in ipairs({ ours, theirs }) do
			table.sort(list, function(a, b) return a.slot < b.slot end)
			for _, e in ipairs(list) do sign[#sign + 1] = e.id .. "." .. e.flags end
			sign[#sign + 1] = "|"
		end
		local own = {}
		for _, name in ipairs(ui.pool and ui.pool:ListEnabled() or STYLE.NONE) do
			if pool.ids[name] then
				own[pool.ids[name]] = true
				sign[#sign + 1] = name
			end
		end
		sign = table.concat(sign, " ") .. table.concat(bans, ",")
		if sign ~= draft.sign then
			draft.sign, draft.view = sign, draft.think(ours, theirs, me, bans, rank or draft.RANK, book, own)
		end
	end

	function draft.scan()
		local s = draft
		if view_state.clock >= s.scan_at and #s.stack == 0 then
			s.scan_at = view_state.clock + 4
			local root = Panorama.GetPanelByName("HeroGrid", false)
			if root then s.stack[1], s.fresh, s.root = root, {}, root end
		end
		for _ = 1, 12 do
			local panel = table.remove(s.stack)
			if not panel then break end
			if panel:IsValid() then draft.scan_panel(panel) end
		end
		if #s.stack == 0 and s.fresh then s.cards, s.fresh = s.fresh, nil end
	end

	function draft.scan_panel(panel)
		if not panel:HasClass("HeroCard") then
			for i = panel:GetChildCount() - 1, 0, -1 do draft.stack[#draft.stack + 1] = panel:GetChild(i) end
			return
		end
		local img = panel:FindChildTraverse("HeroImage")
		local name = img and (img:GetImageSrc() or ""):match("npc_dota_hero_([%w_]+)")
		if not name then return end
		local cards = draft.fresh[name] or {}
		draft.fresh[name] = cards
		cards[#cards + 1] = panel
	end

	function draft.visible(card)
		for _ = 1, 40 do
			if not card or not card:IsValid() or not card:IsVisible() then return false end
			if card == draft.root then return true end
			card = card:GetParent()
		end
		return false
	end

	function draft.marks(view)
		local s = draft
		if view_state.clock >= s.mark_at then
			s.mark_at, s.marked = view_state.clock + 0.3, {}
			local area = s.root and s.root:IsValid() and panel_box(s.root)
			for i = 1, view.mine > 0 and #view.best or math.min(3, #view.best) do
				local unit = Engine.GetHeroNameByID(view.best[i].id) or ""
				for _, card in ipairs(s.cards and s.cards[unit:gsub("^npc_dota_hero_", "")] or STYLE.NONE) do
					local box = draft.visible(card) and panel_box(card)
					if box and (not area or box.x + box.w / 2 <= area.x + area.w and box.y + box.h / 2 <= area.y + area.h and box.y + box.h / 2 >= area.y) then
						box.gain, box.place = view.best[i].gain, i
						s.marked[#s.marked + 1] = box
						break
					end
				end
			end
		end
		G.ox, G.oy, G.s = 0, 0, 1
		local pulse = 0.5 + 0.5 * math.sin(view_state.clock * 3)
		for _, box in ipairs(s.marked) do
			local lead = box.place == 1
			frame_line(box.x - 2, box.y - 2, box.w + 4, box.h + 4, alpha(lead and C.ACCENT or C.TEXT, (lead and 0.6 or 0.3) + 0.4 * pulse), 6, lead and 2.5 or 1.5)
			local label = string.format("%+.1f%%", box.gain)
			local lw = measure(fonts.d600, 13, label) + 12
			rect(box.x + box.w / 2 - lw / 2, box.y + box.h - 10, lw, 20, C.BADGE, 6)
			text(fonts.d600, 13, label, box.x + box.w / 2, box.y + box.h - 8, box.gain >= 0 and C.WIN or C.LOSE, "center")
		end
	end

		for tag, names in pairs({
		sil = "bloodseeker silencer death_prophet skywrath_mage doom_bringer drow_ranger disruptor earth_spirit grimstroke riki night_stalker puck",
		inv = "bounty_hunter riki weaver clinkz mirana nyx_assassin templar_assassin invoker treant hoodwink sand_king",
		heal = "largo abaddon alchemist bloodseeker broodmother chen dawnbreaker dazzle death_prophet dragon_knight enchantress huskar juggernaut life_stealer legion_commander lycan marci monkey_king morphling necrolyte omniknight oracle phoenix pudge slark skeleton_king undying ursa warlock witch_doctor wisp muerta razor tidehunter treant troll_warlord winter_wyvern",
		ill = "beastmaster broodmother chaos_knight chen dark_seer enigma furion lycan meepo naga_siren phantom_lancer terrorblade spectre arc_warden visage lone_druid venomancer invoker enchantress",
		esc = "antimage batrider ember_spirit faceless_void furion hoodwink mirana morphling pangolier phantom_assassin puck queenofpain slark storm_spirit void_spirit weaver windrunner monkey_king kez earth_spirit broodmother",
		ctl = "alchemist bane batrider beastmaster bex chaos_knight crystal_maiden dark_willow dark_seer disruptor doom_bringer dragon_knight earth_spirit earthshaker elder_titan enigma faceless_void grimstroke jakiro kunkka legion_commander lich lion magnataur marci mars nyx_assassin ogre_magi primal_beast pudge rattletrap ringmaster rubick sand_king shadow_demon shadow_shaman slardar snapfire spirit_breaker sven techies tidehunter tiny treant tusk abyssal_underlord vengefulspirit void_spirit warlock winter_wyvern witch_doctor skeleton_king axe centaur ancient_apparition naga_siren keeper_of_the_light brewmaster pangolier muerta batrider",
		mag = "ancient_apparition crystal_maiden earthshaker ember_spirit gyrocopter invoker jakiro keeper_of_the_light leshrac lich lina lion luna necrolyte nyx_assassin obsidian_destroyer ogre_magi phoenix puck pugna queenofpain sand_king shadow_demon skywrath_mage snapfire storm_spirit techies tinker venomancer viper void_spirit zuus shredder nevermore oracle arc_warden grimstroke rubick",
		phys = "antimage meepo phantom_lancer spectre clinkz drow_ranger gyrocopter juggernaut kez kunkka luna medusa monkey_king muerta nevermore phantom_assassin slardar slark sniper sven templar_assassin terrorblade tiny troll_warlord ursa windrunner legion_commander life_stealer weaver lone_druid visage",
		save = "abaddon dazzle largo omniknight oracle shadow_demon wisp winter_wyvern pugna",
		eva = "brewmaster phantom_assassin arc_warden windrunner",
		pas = "bristleback huskar spectre phantom_assassin viper antimage dragon_knight tidehunter centaur mars razor",
		tank = "axe bristleback centaur primal_beast shredder tidehunter abyssal_underlord pudge undying mars medusa largo",
		tgt = "axe bane batrider beastmaster bloodseeker bounty_hunter chaos_knight dark_willow doom_bringer enigma grimstroke huskar juggernaut legion_commander lich life_stealer lina lion naga_siren necrolyte night_stalker ogre_magi primal_beast pudge pugna rubick shadow_demon shadow_shaman skeleton_king skywrath_mage sniper spirit_breaker sven terrorblade tiny tusk vengefulspirit viper windrunner winter_wyvern",
		jump = "axe magnataur slardar tiny centaur spirit_breaker tusk night_stalker storm_spirit",
	}) do
		for name in names:gmatch("%S+") do
			draft.traits[name] = draft.traits[name] or {}
			draft.traits[name][tag] = true
		end
	end

	function draft.common(pos)
		if not draft.usual[pos] then
			local sum, count = {}, 0
			for id, line in pairs(state.roles.T) do
				if id // 1000 == pos then
					count = count + 1
					for item, share in line:gmatch("(%d+):%d+/(%d+)") do
						local key = state.items.key[tonumber(item)]
						sum[key] = (sum[key] or 0) + tonumber(share)
					end
				end
			end
			for key, total in pairs(sum) do sum[key] = total / count end
			draft.usual[pos] = sum
		end
		return draft.usual[pos]
	end

	function draft.items(foe, me, pos, rank)
		local items, found, out = state.items, {}, {}
		if not items then return out end
		local times, usual = timing(me, pos), draft.common(pos)
		local function share(key)
			local row, need = times[key], draft.ANY[key]
			if row and row.share > 0 then return row.share end
			if need and (usual[key] or 0) >= 1 and (need == true or times[need] and times[need].share > 0) then return 0.5 end
			return 0
		end
		local function add(key)
			if not found[key] and #out < 3 and share(key) > 0 then
				found[key] = true
				out[#out + 1] = key
			end
		end
		local traits = draft.traits[(Engine.GetHeroNameByID(foe) or ""):sub(15)] or STYLE.NONE
		if traits.inv then out[1] = "dust" end
		local book = state.answers[rank]
		for _, id in ipairs(sorted(book and book.H[foe] or STYLE.NONE)) do
			if not K.SKIP[items.key[id]] and not K.WALK[items.key[id]] and items.key[id] ~= "berserkers_sabatons" then add(items.key[id]) end
		end
		for _ = 1, 3 do
			for _, rule in ipairs(draft.ANSWERS) do
				local best, top = nil, 0
				for n = 2, traits[rule[1]] and #rule or 0 do
					local x = share(rule[n])
					if x > top and not found[rule[n]] then best, top = rule[n], x end
				end
				if best then add(best) end
			end
		end
		return out
	end

	function draft.lanes()
		if not draft.gold then
			draft.gold = {}
			for name, hero, text in (read_file("lanes.txt") or ""):gmatch("[HV]\t(%d+)\t(%d+)\t([^\n]+)") do
				local row = {}
				for id, value in text:gmatch("(%d+):(%-?%d+)") do row[tonumber(id)] = tonumber(value) end
				draft.gold[name] = draft.gold[name] or {}
				draft.gold[name][tonumber(hero)] = row
			end
		end
		return draft.gold
	end

	function draft.lane(id, pos, ours, theirs)
		local mine, foes, book = { [pos] = id }, {}, draft.lanes()
		if not next(book) then return nil end
		for _, e in ipairs(ours) do
			if e.id > 0 and e.id ~= id and e.guess and not mine[e.guess] then mine[e.guess] = e.id end
		end
		for _, e in ipairs(theirs) do
			if e.id > 0 and e.guess then foes[e.guess] = e.id end
		end
		local function at(name, hero, other)
			local row = hero and other and (book[name] or STYLE.NONE)[hero]
			return row and row[other] or 0
		end
		local lane, x = pos == 2 and { foes[2] } or {}, 0
		if pos == 2 then
			x = at("2", 0, id) - at("2", 0, foes[2]) + at("22", id, foes[2])
		else
			local home = pos == 1 or pos == 5
			local safe, off = home and mine or foes, home and foes or mine
			for _, p in ipairs({ 1, 5 }) do
				x = x + at(tostring(p), 0, safe[p])
				for _, q in ipairs({ 3, 4 }) do x = x + at(p .. q, safe[p], off[q]) end
			end
			for _, q in ipairs({ 3, 4 }) do x = x - at(tostring(q), 0, off[q]) end
			x = x + at("15", safe[1], safe[5]) + at("34", off[3], off[4])
			if not home then x = -x end
			for _, p in ipairs(home and { 3, 4 } or { 1, 5 }) do lane[#lane + 1] = foes[p] end
		end
		if #lane == 0 then return nil end
		return { foes = lane, gold = math.floor(x / 50 + 0.5) * 50 }
	end

	function draft.lane_line(lane, y, w)
		local names = map(lane.foes, function(id) return hero_title(id) end)
		local color = lane.gold >= draft.LANE and C.WIN or lane.gold <= -draft.LANE and C.LOSE or C.TEXT
		local value = string.format(L("rb_draft_gold"), lane.gold)
		text(fonts.w600, 13, value, w - 16, y, color, "right")
		text(fonts.w500, 13, fit(fonts.w500, 13, string.format(L("rb_draft_lane"), table.concat(names, ", ")), w - 44 - measure(fonts.w600, 13, value)), 16, y, C.MUTED)
		return y + 26
	end

	function draft.about(foe)
		local traits, out = draft.traits[(Engine.GetHeroNameByID(foe) or ""):sub(15)] or STYLE.NONE, {}
		for _, rule in ipairs(draft.ANSWERS) do
			if traits[rule[1]] and #out < 2 then out[#out + 1] = L("rb_foe_" .. rule[1]) end
		end
		return table.concat(out, " · ")
	end

	function draft.seats(ours, me, places)
		local used, seats = {}, {}
		if #places == 1 then used[places[1]] = true end
		for _, e in ipairs(ours) do
			if e.id > 0 and e.guess then used[e.guess] = true end
		end
		for pass = 1, 3 do
			for _, e in ipairs(ours) do
				for pos, bit in ipairs(draft.BITS) do
					local fits = pass == 1 and e.pos == pos or pass == 2 and e.flags & bit ~= 0 or pass == 3
					if e ~= me and e.id == 0 and not seats[e] and not used[pos] and fits then
						seats[e], used[pos] = pos, true
						seats[#seats + 1] = { pos = pos, known = pass == 1 }
					end
				end
			end
		end
		table.sort(seats, function(a, b) return a.pos < b.pos end)
		return seats
	end

	function draft.duels(ours, theirs, book)
		local rows = {}
		for _, e in ipairs(ours) do
			if e.id > 0 then
				local row = { id = e.id, cells = {}, total = 0 }
				for i, foe in ipairs(theirs) do
					local x = foe.id > 0 and ((book.versus[e.id] or STYLE.NONE)[foe.id] or 0) * 25
					row.cells[i] = x
					row.total = row.total + (x or 0)
				end
				rows[#rows + 1] = row
			end
		end
		table.sort(rows, function(a, b)
			if a.total == b.total then return a.id < b.id end
			return a.total > b.total
		end)
		return rows
	end

	function draft.flagged(id)
		return draft.flags[1] == id or draft.flags[2] == id
	end

	function draft.act(b)
		local unit = b.value and Engine.GetHeroNameByID(b.value)
		if b.kind == "size" then
			draft.big = not draft.big
			db.ranked_builder_panels.draft_big = draft.big
		elseif b.kind == "hero" then
			if draft.sel and draft.sel.id == b.value then
				draft.sel = nil
				return
			end
			draft.sel = { id = b.value, till = view_state.clock + draft.SELECT }
			log("draft show " .. unit)
			Engine.ExecuteCommand("possible_hero " .. unit)
		elseif b.kind == "pick" then
			draft.sel = nil
			log("draft pick " .. unit)
			Engine.ExecuteCommand("dota_select_hero " .. unit)
		elseif b.kind == "suggest" and not draft.flagged(b.value) and view_state.clock >= draft.flag_at then
			draft.flag_at = view_state.clock + draft.FLAG_GAP
			draft.flags = { b.value, draft.flags[1] }
			log("draft suggest " .. unit)
			Engine.ExecuteCommand("suggest_hero_pick " .. unit:sub(15) .. " 0")
		end
	end

	function draft.event(key, event)
		if key == Enum.ButtonCode.KEY_MOUSE1 and event ~= Enum.EKeyEvent.EKeyEvent_KEY_UP then
			for i = #draft.buttons, 1, -1 do
				local b = draft.buttons[i]
				if cursor_in(b.x1, b.y1, b.x2, b.y2) then
					if view_state.clock >= view_state.next_click then
						view_state.next_click = view_state.clock + STYLE.CLICK_GAP
						draft.act(b)
					end
					return false
				end
			end
		end
		return drag_panel(draft, "draft", key, event)
	end

	function draft.team(list, y, w, color, me)
		local sw = (w - 32 - 4 * 5) / 5
		local sh = math.floor(sw * 0.5625 + 0.5)
		for i = 1, 5 do
			local e, px = list[i], 16 + (i - 1) * (sw + 5)
			local unit = e and e.id > 0 and Engine.GetHeroNameByID(e.id)
			rect(px, y, sw, sh, C.SEG, 6)
			if unit then picture(hero_image(unit), px, y, sw, sh, 6) end
			rect(px + 5, y + sh - 2, sw - 10, 2, e and e == me and C.ACCENT or color, 1)
		end
		return y + sh + 5
	end

	function draft.row(b, y, w, leader, pickable)
		local pw = (leader and 40 or 32) * 1.78
		local lines, room = {}, w - 62 - pw
		local on = pickable and draft.sel and draft.sel.id == b.id
		local label = L("rb_draft_take")
		local bw = measure(fonts.w700, 13, label) + 24
		if on then room = room - bw end
		for _, part in ipairs(b.why) do
			local joined = #lines > 0 and lines[#lines] .. " · " .. part
			if joined and measure(fonts.w500, 13, joined) <= room then
				lines[#lines] = joined
			elseif #lines < (draft.big and 4 or 2) then
				lines[#lines + 1] = fit(fonts.w500, 13, part, room)
			end
		end
		local ch = (leader and 62 or 50) + (#lines - 1) * 16
		local c = draft.rows[b.id]
		if not c then
			c = { y = y + 30, a = 0, g = b.gain }
			draft.rows[b.id] = c
		end
		local k = 1 - math.exp(-12 * view_state.dt)
		c.live, c.y, c.a, c.g = true, c.y + (y - c.y) * k, c.a + (1 - c.a) * k, c.g + (b.gain - c.g) * k
		if math.abs(y - c.y) < 0.3 then c.y = y end
		if c.a > 0.995 then c.a = 1 end
		if math.abs(b.gain - c.g) < 0.01 then c.g = b.gain end
		local saved, cx, cy, cw = G.alpha, 16, c.y, w - 32
		G.alpha = saved * c.a
		local hot = hover_t("draft" .. b.id, cx, cy, cw, ch)
		if hot > 0.01 then rect(cx, cy, cw, ch, alpha(C.SEG, hot), 10) end
		if on then
			rect(cx, cy, cw, ch, C.PICKED, 10)
			frame_line(cx, cy, cw, ch, C.ACCENT, 10, 1.5)
		end
		if pickable then button("hero", cx, cy, cw, ch, b.id) end
		local ph = leader and 40 or 32
		local py = cy + (ch - ph) / 2
		local unit = Engine.GetHeroNameByID(b.id)
		if unit then picture(hero_image(unit), cx + 8, py, pw, ph, 6) end
		if leader then frame_line(cx + 5, py - 3, pw + 6, ph + 6, alpha(C.ACCENT, 0.7 + 0.3 * math.sin(view_state.clock * 2.4)), 9, 2) end
		local tx, size = cx + 18 + pw, leader and 18 or 15
		if on then
			local bx, bh = cx + cw - bw - 8, math.min(40, ch - 14)
			local by = cy + (ch - bh) / 2
			rect(bx, by, bw, bh, mix(C.ACCENT, C.WHITE, hover_t("draft_take", bx, by, bw, bh) * 0.25), 8)
			text(fonts.w700, 13, label, bx + bw / 2, by + bh / 2 - 8, C.GOLD_TEXT, "center")
			button("pick", bx, by, bw, bh, b.id)
			room = room - 8
		else
			text(fonts.d600, size, string.format("%+.1f%%", c.g), cx + cw - 10, cy + 6, b.gain >= 0 and C.WIN or C.LOSE, "right")
			room = cw - 38 - pw - measure(fonts.d600, size, "+00.0%")
		end
		if leader then
			local tw = measure(fonts.w700, 11, L("rb_draft_top")) + 12
			rect(tx, cy + 9, tw, 17, C.ACCENT, 5)
			text(fonts.w700, 11, L("rb_draft_top"), tx + tw / 2, cy + 11, C.GOLD_TEXT, "center")
			text(fonts.w600, 15, fit(fonts.w600, 15, hero_title(b.id), room - tw - 6), tx + tw + 6, cy + 8, C.TEXT)
		else
			text(fonts.w600, 14, fit(fonts.w600, 14, hero_title(b.id), room), tx, cy + 6, C.TEXT)
		end
		for i, line in ipairs(lines) do text(fonts.w500, 13, line, tx, cy + ch - 22 - (#lines - i) * 16, C.MUTED) end
		G.alpha = saved
		return y + ch + 4
	end

	function draft.title(label, y, w)
		text(fonts.w600, 14, fit(fonts.w600, 14, label, w - 32), 16, y, C.TEXT)
		return y + 26
	end

	function draft.foe(e, y, w, last)
		local unit = Engine.GetHeroNameByID(e.id)
		local shown = math.min(#e.items, draft.big and 3 or 2)
		local tx, room = 84, w - 108 - shown * 38
		if unit then picture(hero_image(unit), 16, y + 6, 57, 32, 6) end
		local value = string.format("%+.1f%%", e.value * 25)
		local vw = measure(fonts.d600, 13, value)
		local name, line, px = fit(fonts.w600, 14, hero_title(e.id), room - vw - 8), e.about, w - 16 - shown * 38 + 4
		text(fonts.w600, 14, name, tx, y + 4, C.TEXT)
		text(fonts.d600, 13, value, tx + measure(fonts.w600, 14, name) + 8, y + 5, e.value >= 0 and C.WIN or C.LOSE)
		for i = 1, shown do
			picture(item_image(e.items[i]), px, y + 10, 34, 25, 5)
			if hovered(px, y + 10, 34, 25) then line = item_title(e.items[i]) end
			px = px + 38
		end
		text(fonts.w500, 13, fit(fonts.w500, 13, line, room), tx, y + 24, C.MUTED)
		if not last then rect(16, y + 47, w - 32, 1, C.LINE_FAINT) end
		return y + 51
	end

	function draft.team_help(list, y, w)
		if #list == 0 then return y end
		rect(16, y + 6, w - 32, 1, C.EDGE)
		y = draft.title(L("rb_draft_team"), y + 16, w)
		local tip = nil
		for _, seat in ipairs(list) do
			rect(16, y + 5, 22, 22, C.SEG, 6)
			text(fonts.d600, 13, tostring(seat.pos), 27, y + 8, C.TEXT, "center")
			local px = w - 16 - #seat.best * 48 + 4
			text(fonts.w600, 13, fit(fonts.w600, 13, L("rb_role_" .. seat.pos), px - 54), 46, y + 1, C.TEXT)
			text(fonts.w500, 12, fit(fonts.w500, 12, L(seat.known and "rb_draft_seat" or "rb_draft_free"), px - 54), 46, y + 18, C.MUTED)
			for _, b in ipairs(seat.best) do
				local unit = Engine.GetHeroNameByID(b.id)
				local hot = hover_t("draft_mate" .. b.id, px, y + 4, 44, 25)
				if unit then picture(hero_image(unit), px, y + 4, 44, 25, 5) end
				if draft.flagged(b.id) then
					frame_line(px, y + 4, 44, 25, C.ACCENT, 5, 1.5)
				elseif hot > 0.01 then
					frame_line(px, y + 4, 44, 25, alpha(C.TEXT, 0.6 * hot), 5)
				end
				if hot > 0.5 then tip = b end
				button("suggest", px, y + 4, 44, 25, b.id)
				px = px + 48
			end
			y = y + 38
		end
		local line = L("rb_draft_team_tip")
		if tip then line = string.format("%s %+.1f%% · %s", hero_title(tip.id), tip.gain, table.concat(tip.why, " · ")) end
		text(fonts.w500, 12, fit(fonts.w500, 12, line, w - 32), 16, y, C.MUTED)
		return y + 20
	end

	function draft.table_of(view, y, w)
		rect(16, y, w - 32, 1, C.EDGE)
		y = y + 12
		text(fonts.w500, 12, L("rb_draft_duels_unit"), w - 16, y + 2, C.MUTED, "right")
		y = draft.title(L("rb_draft_duels"), y, w - 90)
		local col = (w - 32 - 34 - 46) / 5
		for i, foe in ipairs(view.theirs) do
			local unit = foe.id > 0 and Engine.GetHeroNameByID(foe.id)
			if unit then picture(hero_image(unit), 50 + (i - 0.5) * col - 13, y, 26, 26, 13, 0, true) end
		end
		y = y + 32
		for _, row in ipairs(view.duels) do
			local unit = Engine.GetHeroNameByID(row.id)
			if unit then picture(hero_image(unit), 16, y + 3, 26, 26, 13, 0, true) end
			if row.id == view.me.id then frame_line(14, y + 1, 30, 30, C.ACCENT, 15, 1.5) end
			for i, x in ipairs(row.cells) do
				if x then
					local color = x > 0.05 and C.WIN or x < -0.05 and C.LOSE or C.MUTED
					text(fonts.d600, 13, string.format("%+.1f", x), 50 + (i - 0.5) * col, y + 8, color, "center")
				end
			end
			text(fonts.d600, 15, string.format("%+.1f", row.total), w - 16, y + 7, row.total >= 0 and C.WIN or C.LOSE, "right")
			y = y + 33
			rect(16, y - 1, w - 32, 1, C.LINE_FAINT)
		end
		return y + 4
	end

	function draft.advice(view, y, w)
		if view.me.id > 0 then
			if view.lane then y = draft.lane_line(view.lane, y, w) end
			y = draft.title(L("rb_draft_fear"), y, w)
			for i = #view.foes, 1, -1 do y = draft.foe(view.foes[i], y, w, i == 1) end
			if #view.foes == 0 then
				text(fonts.w500, 13, L("rb_draft_empty"), 16, y, C.MUTED)
				y = y + 20
			end
			return draft.team_help(view.help, y, w)
		end
		if #view.bans > 0 then
			y = draft.title(L("rb_draft_ban"), y, w)
			for _, b in ipairs(view.bans) do y = draft.row(b, y, w) end
		end
		local label = L("rb_draft_any")
		if #view.positions == 1 then label = string.format(L("rb_draft_pick"), L("rb_pos_" .. view.positions[1])) end
		if view.mine > 0 then label = string.format(L("rb_draft_own"), label) end
		y = draft.title(label, y, w)
		if view.empty then
			text(fonts.w500, 13, fit(fonts.w500, 13, L("rb_draft_none"), w - 32), 16, y, C.MUTED)
			y = y + 20
		end
		local pickable = not GameRules.IsInBanPhase()
		for i, b in ipairs(view.best) do
			if view.mine > 0 and i == view.mine + 1 then y = draft.title(L("rb_draft_rest"), y + 8, w) end
			y = draft.row(b, y, w, i == 1, pickable)
		end
		return draft.team_help(view.help, y, w)
	end

	function draft.header(view, full)
		local w = 340
		local gw, gh = measure(fonts.icon, 16, "\u{f0c0}")
		text(fonts.icon, 16, "\u{f0c0}", 24 - gw / 2, 23 - gh / 2, C.ACCENT)
		text(fonts.d600, 16, L("rb_draft"), 42, 13, C.TEXT)
		text(fonts.w500, 12, L("rb_rank_" .. view.rank), full - 48, 16, C.MUTED, "right")
		local icon = draft.big and "\u{f066}" or "\u{f065}"
		gw, gh = measure(fonts.icon, 13, icon)
		local hot = hover_t("draft_size", full - 40, 8, 30, 30)
		rect(full - 40, 8, 30, 30, alpha(C.SEG_ON, hot), 8)
		text(fonts.icon, 13, icon, full - 25 - gw / 2, 23 - gh / 2, mix(C.MUTED, C.TEXT, hot))
		button("size", full - 40, 8, 30, 30)
		rect(0, 45, full, 1, C.EDGE)
		text(fonts.w500, 13, L("rb_draft_chance"), 16, 58, C.MUTED)
		if view.chance then
			if view_state.anim.draft_chance == nil then view_state.anim.draft_chance = 50 end
			local shown = tween("draft_chance", view.chance, 5)
			text(fonts.d600, 20, math.floor(shown + 0.5) .. "%", w - 16, 54, C.TEXT, "right")
			local split = (w - 32) * shown / 100
			rect(16, 84, split, 4, C.WIN, 2)
			rect(16 + split, 84, w - 32 - split, 4, C.LOSE, 2)
			rect(w / 2, 80, 1, 12, C.MUTED)
		else
			rect(16, 84, w - 32, 4, C.SEG_ON, 2)
		end
		local y = draft.team(view.ours, 100, w, C.WIN, view.me)
		return draft.team(view.theirs, y, w, C.LOSE) + 10
	end

	function draft.draw()
		local view = draft.view
		draft.rect = nil
		for i = #draft.buttons, 1, -1 do draft.buttons[i] = nil end
		if not draft.on or not view then
			view_state.anim.draft, view_state.anim.draft_h, draft.rows = 0, nil, {}
			draft.sel, draft.flags = nil, {}
			return
		end
		if draft.big == nil then draft.big = db.ranked_builder_panels.draft_big == true end
		if draft.sel and view_state.clock > draft.sel.till then draft.sel = nil end
		draft.scan()
		local screen, w = Render.ScreenSize(), draft.big and 740 or 340
		local h = tween("draft_h", draft.h or 300, 12)
		local s = math.min(math.max(0.5, screen.y / STYLE.BASE_H) * ui.scale:Get() / 100, (screen.y - 16) / h)
		local x, y = place_panel(draft, "draft", screen.x - (w + 16) * s, 92 * s, screen.x - w * s, screen.y - math.min(h * s, screen.y - 8))
		G.alpha = tween("draft", 1, 10)
		if #view.best > 0 then draft.marks(view) end
		G.ox, G.oy, G.s, G.buttons = x, y, s, draft.buttons
		draft.rect = { x = x, y = y, w = w * s, h = h * s }
		shadow(0, 0, w, h, 16, 22)
		rect(0, 0, w, h, C.SHOP_BG, 16)
		grad(0, 0, w, 46, C.SHOP_TOP, C.SHOP_TOP, C.BG_BOTTOM, C.BG_BOTTOM, 16)
		frame_line(0, 0, w, h, C.EDGE, 16)
		for _, c in pairs(draft.rows) do c.live = false end
		y = draft.header(view, w)
		if draft.big then
			if #view.duels > 0 then y = draft.table_of(view, y + 4, 340) end
			rect(340, 58, 1, h - 74, C.EDGE)
			G.ox = G.ox + 340 * s
			y = math.max(y, draft.advice(view, 58, 400))
		else
			y = draft.advice(view, y, w)
		end
		for id, c in pairs(draft.rows) do
			if not c.live then draft.rows[id] = nil end
		end
		draft.h = y + 8
		G.alpha, G.buttons = 1, nil
	end


	function shop.showing()
		return ui.shop:Get() and Engine.IsShopOpen() and view_state.shop.geom ~= nil
	end

	function shop.close()
		if view_state.shop.hidden then shop.guide_hidden(view_state.shop.panels, false) end
	end

	function shop.frame()
		view_state.dt = math.min(0.2, math.max(0, GlobalVars.GetAbsFrameTime() or 0))
		view_state.clock = view_state.clock + view_state.dt
		view_state.btn_used, view_state.img_budget, view_state.label_budget = 0, STYLE.IMG_BUDGET, 1
		if view_state.clock >= view_state.next_cache_reset then
			view_state.next_cache_reset = view_state.clock + STYLE.CACHE_RESET
			view_state.sizes, view_state.fits, view_state.wraps, view_state.points = {}, {}, {}, {}
		end
		if Engine.IsInGame() then
			shop.draw()
			shop.hint()
			G.buttons = nil
		end
		draft.draw()
	end

	function shop.event(key, event)
		local s = view_state.shop
		if (key == Enum.ButtonCode.KEY_MWHEELUP or key == Enum.ButtonCode.KEY_MWHEELDOWN) and (s.scroll_max or 0) > 0 and shop.hit() then
			if event ~= Enum.EKeyEvent.EKeyEvent_KEY_UP then
				s.wheel_at = view_state.clock
				shop.wheel(key == Enum.ButtonCode.KEY_MWHEELUP and 1 or -1)
			end
			return false
		end
		if key ~= Enum.ButtonCode.KEY_MOUSE1 and key ~= Enum.ButtonCode.KEY_MOUSE2 then return true end
		if event == Enum.EKeyEvent.EKeyEvent_KEY_UP then
			if s.press and key == Enum.ButtonCode.KEY_MOUSE1 then
				shop.release()
				return false
			end
			return not shop.hit()
		end
		if event ~= Enum.EKeyEvent.EKeyEvent_KEY_DOWN or not shop.hit() then return true end
		shop.click(key)
		return false
	end

	function hud.usual(input, rank, time)
		local curve = state.roles.G[(rank * 10 + input.role.id) * 1000 + input.players[1].hero] or ""
		local left, last = time / 180, 0
		for value in curve:gmatch("%d+") do
			local gold = tonumber(value) * 10
			if left <= 1 then return last + (gold - last) * left end
			left, last = left - 1, gold
		end
	end

	function hud.points(guide, hero)
		local level, up = NPC.GetCurrentLevel(hero), shop.next_point(guide, hero)
		local spare = Hero.GetAbilityPoints(hero) > 0
		for _, pick in ipairs(not spare and guide.picks or STYLE.NONE) do
			local pair = guide.talents[pick.tier] or STYLE.NONE
			local best = pair[shop.best_talent(pair)]
			if best and pick.level == level + 1 and shop.level(hero, pair[1].name) + shop.level(hero, pair[2].name) == 0 then
				up = { row = best, talent = true }
			end
		end
		return up, not spare and level + 1 or nil
	end

	function hud.plan()
		if hud.source == state.view and view_state.clock < (hud.at or 0) then return hud.list end
		local list = { rest = {} }
		hud.source, hud.at, hud.list = state.view, view_state.clock + 0.5, list
		local view, input, me, hero, time = shop.view(), state.input, Players.GetLocal(), Heroes.GetLocal(), state.time or 0
		if not view or not input or not me or not hero then return list end
		shop.progress(view)
		list.view = view
		for _, e in ipairs(view.core) do
			if not e.done and e ~= view.want and #list.rest < STYLE.HUD_ROWS then list.rest[#list.rest + 1] = e end
		end
		local totals = Player.GetTeamPlayer(me)
		if totals and time >= STYLE.PACE_FROM then
			list.earned, list.rate = totals.totalearned_gold, totals.totalearned_gold * 60 / time
			list.usual = hud.usual(input, state.rank, time)
			list.usual_rate = list.usual and list.usual * 60 / time
		end
		if view.guide then
			list.skill, list.level = hud.points(view.guide, hero)
			for _, e in ipairs(list.skill and shop.point_odds(state.rank, input.players[1].hero, hero) or STYLE.NONE) do
				if e.name == list.skill.row.name then list.odds = e.line end
			end
		end
		return list
	end

	function hud.offer(name)
		local gold = state.gold or 0
		local cost, need = remaining(name, state.input and state.input.owned or STYLE.NONE)
		if gold >= cost then return "rb_buy" end
		for _, part in ipairs(need) do
			if item_cost(part) <= gold then return "rb_buy_part" end
		end
		return "rb_buy_quick"
	end

	function hud.draw_pace(list, y, bw)
		if not list.usual then return y end
		local gap = list.earned - list.usual
		local near = math.abs(gap) < list.usual * STYLE.PACE_NEAR
		local color = (near or gap > 0) and C.WIN or C.LOSE
		local line = string.format(L("rb_gpm"), math.floor(list.rate + 0.5), math.floor(list.usual_rate + 0.5))
		text(fonts.w500, 10, line, 8, y, C.MUTED)
		text(fonts.w700, 10, (gap < 0 and "-" or "+") .. number(math.floor(math.abs(gap))), bw - 8, y, color, "right")
		if hovered(8, y, bw - 16, 14) then view_state.shop.tip = { title = line, line = L("rb_gpm_tip"), y = y } end
		return y + 18
	end

	function hud.draw_want(list, y, bw)
		local want = list.view.want
		if not want then return y end
		local gold, w = state.gold or 0, bw - 12
		local short = math.max(0, math.floor(want.cost - gold + 0.5))
		local hot = hover_t("hud_want", 6, y, w, 36)
		rect(6, y, w, 36, mix(C.SEG, C.SEG_ON, hot), 7)
		frame_line(6, y, w, 36, short == 0 and alpha(C.ACCENT, 0.7) or C.EDGE, 7)
		button("item", 6, y, w, 36, want.name)
		shop.item(want.name, 10, y + 5, 36, 26, { key = "hud_next" })
		local top, room = mix(C.GOLD_HI, C.WHITE, hot * 0.3), bw - 90
		grad(bw - 34, y + 6, 24, 24, top, top, C.GOLD_LO, C.GOLD_LO, 6)
		text(fonts.icon, 11, "\u{f07a}", bw - 22, y + 12, C.GOLD_TEXT, "center")
		text(fonts.w700, 11, fit(fonts.w700, 11, item_title(want.name), room), 52, y + 3, C.TEXT)
		rect(52, y + 18, room, 2, C.SEG_ON, 1)
		if want.cost > 0 and gold > 0 then rect(52, y + 18, room * math.min(1, gold / want.cost), 2, C.ACCENT, 1) end
		local line = want.sell and string.format(L("rb_sell_line"), item_title(want.sell)) or L("rb_enough")
		if short > 0 then
			local rate = list.rate or 0
			line = rate > 0 and string.format(L("rb_wait_min"), number(short), math.ceil(short / rate)) or string.format(L("rb_need"), number(short))
		end
		text(fonts.w500, 9, fit(fonts.w500, 9, line, room), 52, y + 22, short == 0 and C.ACCENT or C.MUTED)
		if hovered(6, y, w, 36) then
			local tip = L(hud.offer(want.name)) .. " · " .. L("rb_buy_tip")
			view_state.shop.tip = { title = item_title(want.name), line = (net.odds(want.name) or want.why or line) .. " · " .. tip, y = y }
		end
		return y + 41
	end

	function hud.draw_skill(list, y, bw)
		local up = list.skill
		if not up then return y end
		local icon = up.talent and "hud/reborn/stat_branch_large" or "spellicons/" .. up.row.name
		picture(load_image("panorama/images/" .. icon .. "_png.vtex_c"), 8, y, 22, 22, 4)
		if not list.level then frame_line(8, y, 22, 22, C.ACCENT, 4, 1.5) end
		local when = list.level and string.format(L("rb_skill_at"), list.level) or L("rb_level")
		local name = up.talent and shop.talent_title(Heroes.GetLocal(), up.row.name) or shop.ability_title(up.row.name)
		text(fonts.w600, 10, fit(fonts.w600, 10, name, bw - 50 - measure(fonts.w500, 9, when)), 36, y + 5, C.TEXT)
		text(fonts.w500, 9, when, bw - 8, y + 6, list.level and C.MUTED or C.ACCENT, "right")
		if hovered(8, y, bw - 16, 22) then view_state.shop.tip = { title = name, line = list.odds, y = y } end
		return y + 27
	end

	function hud.draw_rest(list, y, bw)
		local counters, cells = list.view.counters, {}
		local extra = math.min(2, #counters)
		table.move(list.rest, 1, STYLE.HUD_ROWS - extra, 1, cells)
		table.move(counters, 1, extra, #cells + 1, cells)
		if #cells == 0 then return y end
		local w = (bw - 16 - (STYLE.HUD_ROWS - 1) * 4) / STYLE.HUD_ROWS
		for i, e in ipairs(cells) do
			e.key = e.key or "hud_rest" .. e.name
			shop.item(e.name, 8 + (i - 1) * (w + 4), y, w, w * 0.73, e)
		end
		return y + w * 0.73 + 6
	end

	function hud.body(bw)
		local list = hud.plan()
		local view, y = list.view, 8
		if state.problem or not view then
			for _, line in ipairs(wrap(fonts.w500, 11, L(state.problem or "rb_wait"), bw - 16, 3)) do
				text(fonts.w500, 11, line, 8, y, C.MUTED)
				y = y + 15
			end
			return y + 5
		end
		y = hud.draw_pace(list, y, bw)
		if (state.time or 0) < STYLE.START_HIDE then y = shop.section("rb_shop_start", view.start, y, bw, "start") end
		y = hud.draw_want(list, y, bw)
		y = shop.draw_ransom(y, bw, view)
		y = shop.section("rb_unseen", view.unseen, y, bw, "unseen")
		y = shop.section("rb_swap", view.swap, y, bw, "swap")
		y = hud.draw_skill(list, y, bw)
		y = hud.draw_rest(list, y, bw)
		local trouble = remote.problem and remote.status()
		if not trouble then return y end
		text(fonts.w500, 9, fit(fonts.w500, 9, trouble, bw - 16), 8, y, C.DIM)
		return y + 16
	end

	function hud.draw()
		hud.rect, hud.buttons = nil, {}
		if state.hidden or not ui.hud:Get() or not Engine.IsInGame() or draft.on or shop.showing() or not (state.view or state.job or state.wait or state.problem) then
			if hud.drag then drop_panel(hud, "hud") end
			return
		end
		local screen, w, h = Render.ScreenSize(), STYLE.HUD_W, math.max(30, hud.h)
		local s = math.min(screen.y / STYLE.BASE_H * ui.scale:Get() / 100, (screen.y - 16) / h)
		G.ox, G.oy = place_panel(hud, "hud", screen.x - w * s - 8, 130, screen.x - w * s, screen.y - h * s)
		G.s, G.alpha, G.buttons = s, 1, hud.buttons
		hud.rect = { x = G.ox, y = G.oy, w = w * s, h = h * s }
		shadow(0, 0, w, h, 10, 16)
		rect(0, 0, w, h, C.SHOP_BG, 10)
		grad(0, 0, w, math.min(h, 160), C.SHOP_TOP, C.SHOP_TOP, C.BG_BOTTOM, C.BG_BOTTOM, 10)
		frame_line(0, 0, w, h, C.EDGE, 10)
		rect(8, 0, w - 16, 1.5, C.ACCENT)
		hud.h = hud.body(w)
		shop.draw_toast(w, h)
		shop.draw_tip(w, h)
		G.buttons = nil
	end

	function hud.event(key, event)
		local x, y = Input.GetCursorPos()
		local from = hud.drag and event == Enum.EKeyEvent.EKeyEvent_KEY_UP and hud.from
		local still = from and math.abs(x - from.x) + math.abs(y - from.y) <= STYLE.DRAG_MIN
		if still then hud.x, hud.y = from.left, from.top end
		if drag_panel(hud, "hud", key, event) then return true end
		if hud.drag then hud.from = { x = x, y = y, left = hud.x, top = hud.y } end
		for i = still and #hud.buttons or 0, 1, -1 do
			local b = hud.buttons[i]
			if cursor_in(b.x1, b.y1, b.x2, b.y2) then
				local shift = held("KEY_LSHIFT", "KEY_RSHIFT")
				local quick = shift or hud.offer(b.value) == "rb_buy_quick"
				log("panel click " .. b.value .. (quick and ", quick buy" or ", buy"))
				if quick then quick_buy(b.value, shift and not held("KEY_LCONTROL", "KEY_RCONTROL")) else shop.buy(b.value) end
				break
			end
		end
		return false
	end
end

local script = {}

function script.OnGameThreadInit()
	read_mmr()
end

function script.OnGCMessage()
	if not state.mmr then read_mmr() end
	return true
end

function script.OnEntityHurt(data)
	if ui.enable:Get() then record_hurt(data) end
end

function script.OnUpdate()
	if ui.enable:Get() then tick() end
end

function script.OnKeyEvent(data)
	if not ui.enable:Get() then return true end
	return draft.event(data.key, data.event) and hud.event(data.key, data.event) and shop.event(data.key, data.event)
end

function script.OnFrame()
	if not ui.enable:Get() then
		shop.close()
		return
	end
	if not Engine.IsInGame() then
		state.hidden = false
	elseif ui.key:IsPressed() and not Input.IsInputCaptured() then
		state.hidden = not state.hidden
	end
	if os.clock() >= (draft.next or 0) then
		draft.next = os.clock() + 1
		draft.read(current_rank())
	end
	update.tick()
	step()
	shop.frame()
	hud.draw()
end

function script.OnChatEvent(data)
	if not draft.on or data.type ~= Enum.DotaChatMessage.CHAT_MESSAGE_HERO_BANNED then return end
	if data.value > 0 then draft.banned[data.value] = true end
end

function script.OnGameEnd()
	shop.close()
	state.model, state.mmr = nil, nil
	reset()
end

local function percent(x) return math.floor(x * 1000 + 0.5) / 10 end

local function advice_items(view)
	local function against(who)
		return map(who, function(e) return { hero = hero_title(e.hero), item = e.item, gain = e.gain and percent(e.gain) / 100 } end)
	end
	return {
		model_rank = view.rank, role = view.role.id, role_forced = view.role.forced,
		buy_next = map(view.next, function(e) return { item = e.key, percent = percent(e.chance) } end),
		start = map(view.start, function(e) return { item = e.key, count = e.count } end),
		early = map(view.early, function(e) return { item = e.key, minute = math.floor(e.at / 60 + 0.5), owned = e.owned } end),
		build = map(view.set, function(e)
			return {
				item = e.key, minute = e.at and math.floor(e.at / 60 + 0.5), owned = e.owned, cost_left = e.cost,
				because_of = against(e.who), reason = net.explanation(e), deferred = e.deferred, evidence = e.evidence,
				odds = select(2, net.odds(e.key)),
			}
		end),
		variant = state.variant, variants = map(view.builds, function(rows) return map(rows, function(e) return e.key end) end),
		also = view.also,
		counters = map(view.counters, function(e) return { item = e.key, reason = L(e.text), against = against(e.who) } end),
	}
end

local function advice_skills(guide, hero)
	local function shares(list) return map(list, function(e) return { name = e.name, percent = e.value } end) end
	local out = { games = guide.games, talents = map(guide.talents, shares), order = {} }
	for i, point in ipairs(guide.path) do
		out.order[i] = { level = point.level, ability = point.row.name }
	end
	local up = shop.next_point(guide, hero)
	out.next = up and up.row.name
	for tier, second in ipairs(guide.starts) do
		local pick = guide.neutrals[tier]
		if (state.time or 0) >= second and pick then out.neutrals = { tier = tier, items = shares(pick.items), bonus = shares(pick.bonus) } end
	end
	return out
end

local function advice_draft(view)
	local function titles(list) return map(list, function(e) return hero_title(e.id) end) end
	local function effects(list)
		return map(list, function(e) return { hero = hero_title(e.id), value = percent(e.value) / 100 } end)
	end
	return {
		rank = view.rank, positions = view.positions, win_percent = view.chance and percent(view.chance / 100),
		ours = titles(view.ours), theirs = titles(view.theirs), against = effects(view.foes), with = effects(view.mates),
		best = map(view.best, function(e)
			return { hero = hero_title(e.id), mine = e.mine, gain = percent(e.gain / 100), why = e.why, against = effects(e.foes), with = effects(e.mates) }
		end),
	}
end

local function advice()
	local input, view, model = state.input, state.view, state.model
	local out = {
		enabled = ui.enable:Get(), hidden = state.hidden, in_game = Engine.IsInGame(), rank = state.rank, time = state.time, gold = state.gold,
		calculating = (state.job or state.wait) ~= nil, source = state.source, problem = state.problem and L(state.problem),
		model = model and { rank = model.rank, matches = model.matches, quality = model.quality },
	}
	if input then
		out.players = {}
		for i, p in ipairs(input.players) do
			local items = {}
			for key in pairs(i == 1 and input.owned or p.shown or {}) do items[#items + 1] = key end
			table.sort(items)
			out.players[i] = {
				side = i == 1 and "me" or i <= 5 and "ally" or "enemy",
				hero = p.hero > 0 and hero_title(p.hero) or "",
				level = p.level, gold = p.gold, items = items,
			}
		end
	end
	if view then
		out.items = advice_items(view)
		local guide = state.rank and state.hero and shop.guide(state.rank, state.hero, view.role.id)
		if guide then out.skills = advice_skills(guide, Heroes.GetLocal()) end
	end
	if draft.view then out.draft = advice_draft(draft.view) end
	return out
end

function script.OnScriptsLoaded()
	local bridge = ai_bridge
	if not bridge then return end
	bridge.tool("ranked_builder_advice",
		"Returns what Ranked Builder advises right now and why: next purchase, item build with the enemies behind each item, counters, skill order, neutral items, draft picks, plus the match data the model used.",
		{}, advice)
end

note("panel", "loaded")

return script
