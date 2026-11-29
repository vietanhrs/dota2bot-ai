-- Run from the repository root: lua tests/chat_events_test.lua
local passed = 0
local now, members, enemies, messages, stats, runeStatus, gameState, locale, settings, towers, roshanTime
local Events, Dialogue
function GetScriptDirectory() return 'bots' end
function DotaTime() return now end
function RandomInt(first) return first end
function RandomFloat(first) return first end
function GetTeam() return 2 end
function GetOpposingTeam() return 3 end
function GetTower(team, index) return towers[tostring(team) .. ':' .. index] end
function GetRoshanKillTime() return roshanTime end
function GetTeamPlayers() local ids = {}; for _, unit in ipairs(members) do ids[#ids + 1] = unit.id end; return ids end
function GetTeamMember(index) return members[index] end
function GetGameState() return gameState end
function GetHeroKills(id) return stats[id].kills end
function GetHeroDeaths(id) return stats[id].deaths end
function GetHeroAssists(id) return stats[id].assists end
function IsPlayerBot(id) for _, unit in ipairs(members) do if unit.id == id then return not unit.human end end; return false end
function GetRuneStatus() return runeStatus end
function GetRuneSpawnLocation() return { x = 0, y = 0 } end
function GetUnitToLocationDistance(unit, loc) return math.abs(unit.x - loc.x) end
function GetUnitToUnitDistance(a, b) return math.abs(a.x - b.x) end
local costs = { item_blink = 2250, item_black_king_bar = 4050, item_branches = 50, item_demon_edge = 2200 }
function GetItemCost(name) return costs[name] or 0 end
function GetItemComponents(name) return name == 'item_black_king_bar' and { { 'item_ogre_axe', 'item_mithril_hammer' } } or {} end
GAME_STATE_PRE_GAME, GAME_STATE_GAME_IN_PROGRESS = 1, 2
RUNE_STATUS_AVAILABLE, RUNE_STATUS_MISSING = 1, 2
BOT_MODE_NONE = 0
BOT_MODE_ROSHAN = 20

local function unit(id, name)
    stats[id] = { kills = 0, deaths = 0, assists = 0 }
    local u = { id = id, name = name or 'npc_dota_hero_axe', x = 0, health = 500, maxHealth = 1000,
        alive = true, visible = true, modifiers = {}, abilities = {}, items = {} }
    function u:IsNull() return self.null or false end
    function u:IsHero() return self.hero ~= false end
    function u:IsIllusion() return self.illusion or false end
    function u:GetUnitName() return self.name end
    function u:GetPlayerID() return self.id end
    function u:GetTeam() return 2 end
    function u:IsAlive() return self.alive end
    function u:CanBeSeen() return self.visible end
    function u:HasModifier(name) return self.modifiers[name] or false end
    function u:GetAbilityInSlot(slot) return self.abilities[slot] end
    function u:GetItemInSlot(slot) return self.items[slot] end
    function u:GetHealth() return self.health end
    function u:GetMaxHealth() return self.maxHealth end
    function u:GetLocation() assert(self.visible, 'read hidden hero location'); return { x = self.x } end
    function u:GetLevel() return self.level or 1 end
    function u:GetActiveMode() return self.mode or BOT_MODE_NONE end
    function u:GetAttackTarget() return self.attackTarget end
    function u:WasRecentlyDamagedByAnyHero() return self.damaged or false end
    function u:DistanceFromFountain() return self.fountain and 0 or 5000 end
    function u:GetNearbyHeroes(radius, enemy)
        local list = {}; for _, hero in ipairs(enemy and enemies or members) do
            if hero ~= self and math.abs(self.x - hero.x) <= radius then list[#list + 1] = hero end
        end; return list
    end
    function u:ActionImmediate_Chat(message, allChat)
        messages[#messages + 1] = { text = message, allChat = allChat, id = self.id, time = now }
    end
    return u
end
local function ability(name, cooldown)
    local a = { name = name, cooldown = cooldown or 0 }
    function a:IsNull() return false end
    function a:GetName() return self.name end
    function a:GetCooldownTimeRemaining() return self.cooldown end
    function a:GetCastRange() return 800 end
    return a
end
local function setup()
    now, members, enemies, messages, stats, runeStatus, gameState, locale = 100, {}, {}, {}, {}, RUNE_STATUS_AVAILABLE, GAME_STATE_GAME_IN_PROGRESS, 'vi'
    towers, roshanTime = {}, 0
    settings = { Enable = true, Chance = 100, BotCooldown = 24, TeamCooldown = 7, EventCooldown = 45 }
    package.loaded['bots/FunLib/custom_loader'] = { Event_Chat = settings, Allow_Trash_Talk = false }
    package.loaded['bots/FunLib/localization'] = { GetLocale = function() return locale end }
    package.loaded['bots/FunLib/aba_chat'] = { tHeroNameList = {
        npc_dota_hero_axe = { sEnName = 'Axe' }, npc_dota_hero_omniknight = { sEnName = 'Omniknight' },
        npc_dota_hero_ogre_magi = { sEnName = 'Ogre Magi' },
    }, tItemNameList = { { sRawName = 'item_black_king_bar', sEnName = 'Black King Bar' } } }
    Dialogue = dofile('bots/FunLib/aba_chat_dialogue.lua')
    package.loaded['bots/FunLib/aba_chat_dialogue'] = Dialogue
    Events = dofile('bots/FunLib/aba_chat_events.lua')
    local bot = unit(0); members[1] = bot
    return bot
end
local function advance(seconds, bot)
    now = now + seconds
    Events.Think(bot or members[1])
end
local function test(name, run)
    setup()
    local ok, err = pcall(run)
    if not ok then error(name .. ': ' .. tostring(err), 0) end
    passed = passed + 1; print('PASS: ' .. name)
end
local function pending(bot, event) assert(bot.ohaEventChat.pending and bot.ohaEventChat.pending.event == event, 'expected ' .. event) end

test('catalog has 2200 unique complete variants in each language and English fallback', function()
    for _, language in ipairs({ 'vi', 'en' }) do
        local total, seen = 0, {}
        for _, event in ipairs(Dialogue.Events()) do
            assert(Dialogue.Count(event, language) == 100)
            for index = 1, Dialogue.Count(event, language) do
                local text = Dialogue.Render(event, language, index, { item = 'Black King Bar', ally = 'Axe', level = 12 })
                assert(#text > 15 and #text < 255 and not text:find('[{}]'), event .. ': invalid rendered message')
                assert(not seen[text], event .. ': duplicate variant')
                seen[text] = true; total = total + 1
            end
        end
        assert(total == 2200 and #Dialogue.Events() == 22)
    end
    for _, language in ipairs({ 'zh', 'ja', 'ru', 'unknown' }) do
        assert(Dialogue.Render('kill', language, 1) == Dialogue.Render('kill', 'en', 1))
    end
    assert(Dialogue.Render('item', 'en', 1, { item = '100% value' }):find('100%% value'))
    for _, language in ipairs({ 'vi', 'en' }) do
        for _, event in ipairs(Dialogue.Events()) do
            for index = 1, Dialogue.Count(event, language) do
                assert(#Dialogue.Render(event, language, index, {
                    item = "Eul's Scepter of Divinity", ally = 'Keeper of the Light',
                }) <= 240)
            end
        end
    end
end)

test('startup baselines scores and inventory without announcing old events', function()
    local bot = members[1]
    stats[0].kills, stats[0].deaths, stats[0].assists = 5, 3, 8
    bot.items[0] = ability('item_black_king_bar')
    Events.Think(bot); advance(2)
    assert(#messages == 0 and bot.ohaEventChat.pending == nil)
end)

test('kills react without any gold heuristic and use team Vietnamese by default', function()
    local bot = members[1]; Events.Think(bot)
    stats[0].kills = 1; advance(0.5); pending(bot, 'kill')
    assert(#messages == 0)
    advance(1); assert(#messages == 1 and messages[1].text:find('Hạ được một', 1, true))
    assert(messages[1].allChat == false)
    advance(5); assert(#messages == 1)
end)

test('quick multi-kills upgrade a pending kill; combat outranks shopping', function()
    local bot = members[1]; Events.Think(bot)
    bot.items[0] = ability('item_black_king_bar')
    stats[0].kills = 1; advance(0.5); pending(bot, 'kill')
    stats[0].kills = 2; advance(0.5); pending(bot, 'multikill')
    advance(1); assert(#messages == 1 and messages[1].text:find('Thêm một mạng', 1, true))
end)

test('death cancels a stale kill reaction and respawn can react later', function()
    local bot = members[1]; Events.Think(bot)
    stats[0].kills = 1; advance(0.5)
    bot.alive = false; stats[0].deaths = 1; advance(0.5); pending(bot, 'death')
    advance(1); assert(#messages == 1 and messages[1].text:find('Mình bước', 1, true))
    bot.alive = true; advance(30); pending(bot, 'respawn'); advance(1)
    assert(#messages == 2 and messages[2].text:find('sống lại', 1, true))
end)

test('buyback drops a death speech that would be obsolete', function()
    local bot = members[1]; Events.Think(bot)
    bot.alive = false; stats[0].deaths = 1; advance(0.5)
    bot.alive = true; advance(1)
    -- A respawn reaction may replace the pending death only after it expires;
    -- in either case never send the obsolete death line.
    assert(#messages == 0 or not messages[1].text:find('Mình bước', 1, true))
end)

test('assist increases have their own team reaction', function()
    local bot = members[1]; Events.Think(bot)
    stats[0].assists = 1; advance(0.5); pending(bot, 'assist'); advance(1)
    assert(#messages == 1)
end)

test('new completed items and Blink announce; movement and recovered items do not', function()
    local bot = members[1]; Events.Think(bot)
    bot.items[9] = ability('item_black_king_bar'); advance(0.5); pending(bot, 'item'); advance(1)
    assert(messages[1].text:find('Black King Bar', 1, true))
    bot.items[0], bot.items[9] = bot.items[9], nil; advance(50)
    assert(bot.ohaEventChat.pending == nil)
    local saved = bot.items[0]; bot.items[0] = nil; advance(0.5)
    bot.items[0] = saved; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    bot.items[1], bot.items[2] = ability('item_branches'), ability('item_demon_edge'); advance(0.5)
    assert(bot.ohaEventChat.pending == nil)
    bot.items[3] = ability('item_blink'); advance(0.5); pending(bot, 'item')
end)

test('uncontested close rune attempt reacts only after disappearance', function()
    local bot = members[1]; Events.Think(bot)
    Events.TrackRuneAttempt(bot, 1); advance(0.5)
    assert(bot.ohaEventChat.pending == nil)
    runeStatus = RUNE_STATUS_MISSING; advance(0.5); pending(bot, 'rune'); advance(1)
    assert(#messages == 1)
end)

test('missing, contested, cancelled or distant rune attempts cannot boast', function()
    local bot = members[1]; Events.Think(bot)
    runeStatus = RUNE_STATUS_MISSING; Events.TrackRuneAttempt(bot, 1)
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
    runeStatus = RUNE_STATUS_AVAILABLE; bot.x = 500; Events.TrackRuneAttempt(bot, 1)
    runeStatus = RUNE_STATUS_MISSING; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    bot.x = 0; runeStatus = RUNE_STATUS_AVAILABLE
    enemies[1] = unit(5); Events.TrackRuneAttempt(bot, 1)
    enemies = {}; runeStatus = RUNE_STATUS_MISSING; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    runeStatus = RUNE_STATUS_AVAILABLE; Events.TrackRuneAttempt(bot, 1); advance(4)
    runeStatus = RUNE_STATUS_MISSING; advance(0.5); assert(bot.ohaEventChat.pending == nil)
end)

test('instant allied heal needs cooldown consumption and a real health gain', function()
    local bot = members[1]; local ally = unit(1, 'npc_dota_hero_omniknight'); members[2] = ally
    local heal = ability('omniknight_purification'); ally.abilities[0] = heal
    Events.Think(bot)
    bot.health = 700; advance(0.5); assert(bot.ohaEventChat.pending == nil, 'regen alone counted as heal')
    heal.cooldown = 10; advance(0.5); assert(bot.ohaEventChat.pending == nil, 'cast without effect counted')
    heal.cooldown = 0; advance(0.5)
    heal.cooldown = 10; bot.health = 900; advance(0.5); pending(bot, 'healed'); advance(1)
    assert(messages[1].text:find('Omniknight', 1, true))
end)

test('bots react when healing an ally, including human players', function()
    local bot = members[1]; local human = unit(1); human.human = true; members[2] = human
    local heal = ability('omniknight_purification'); bot.abilities[0] = heal
    Events.Think(bot)
    heal.cooldown = 10; human.health = 700; advance(0.5); pending(bot, 'heal_ally')
    assert(bot.ohaEventChat.helpedHuman.id == 1)
    advance(1); assert(messages[1].text:find('Axe', 1, true))
end)

test('modifier buffs work for both giver and recipient, including human casts', function()
    for _, giving in ipairs({ true, false }) do
        local bot = setup(); local ally = unit(1, 'npc_dota_hero_ogre_magi'); members[2] = ally
        ally.human = not giving
        local caster, target = giving and bot or ally, giving and ally or bot
        local buff = ability('ogre_magi_bloodlust'); caster.abilities[0] = buff
        Events.Think(bot)
        buff.cooldown = 20; target.modifiers.modifier_ogre_magi_bloodlust = true
        advance(0.5); pending(bot, giving and 'buff_ally' or 'buffed')
        advance(1); assert(#messages == 1)
    end
end)

test('ongoing heals and saves react once, not once per heal tick', function()
    local bot = members[1]; local ally = unit(1); members[2] = ally
    local spell = ability('warlock_shadow_word'); bot.abilities[0] = spell
    Events.Think(bot)
    spell.cooldown = 10; ally.modifiers.modifier_warlock_shadow_word = true
    advance(0.5); pending(bot, 'heal_ally'); advance(1)
    for index = 1, 10 do ally.health = ally.health + 15; advance(0.5) end
    assert(#messages == 1 and bot.ohaEventChat.pending == nil)
end)

test('self-buffs, passive gains, fountain heals and max-health changes do not trigger', function()
    local bot = members[1]; local ally = unit(1); members[2] = ally
    local spell = ability('ogre_magi_bloodlust'); bot.abilities[0] = spell
    local heal = ability('omniknight_purification'); ally.abilities[0] = heal
    Events.Think(bot)
    spell.cooldown = 10; bot.modifiers.modifier_ogre_magi_bloodlust = true
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
    heal.cooldown = 10; bot.maxHealth, bot.health = 1200, 700
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
    heal.cooldown = 0; advance(0.5)
    heal.cooldown = 10; bot.fountain, bot.health = true, 1000
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
end)

test('ambiguous heal attribution and out-of-range effects are skipped', function()
    local bot = members[1]; local a, b = unit(1), unit(2); members[2], members[3] = a, b
    a.abilities[0], b.abilities[0] = ability('omniknight_purification'), ability('omniknight_purification')
    Events.Think(bot)
    a.abilities[0].cooldown, b.abilities[0].cooldown = 10, 10
    bot.health = 700; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    a.abilities[0].cooldown = 0; advance(0.5)
    a.x, a.abilities[0].cooldown, bot.health = 5000, 10, 900
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
end)

test('old snapshots and new hero handles do not fabricate support actions', function()
    local bot = members[1]; local ally = unit(1); members[2] = ally
    ally.abilities[0] = ability('ogre_magi_bloodlust'); Events.Think(bot)
    ally.abilities[0].cooldown = 10; bot.modifiers.modifier_ogre_magi_bloodlust = true
    advance(3); assert(bot.ohaEventChat.pending == nil)
    members[2] = unit(1); members[2].abilities[0] = ability('ogre_magi_bloodlust', 10)
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
end)

test('team cooldown coordinates independent speakers; stale events expire', function()
    local bot = members[1]; local ally = unit(1); members[2] = ally
    Events.Think(bot); Events.Think(ally)
    stats[0].kills, stats[1].kills = 1, 1
    advance(0.5); Events.Think(ally)
    advance(1); Events.Think(ally)
    assert(#messages == 1 and messages[1].id == 0)
    advance(7, ally); assert(#messages == 2 and messages[2].id == 1)
    settings.BotCooldown, settings.EventCooldown = 1, 0
    Events.Queue(bot, 'assist', {}, true)
    bot.ohaEventChat.pending = { event = 'assist', due = now, expires = now - 1, context = {} }
    advance(1); assert(bot.ohaEventChat.pending == nil and #messages == 2)
end)

test('per-bot and per-event cooldowns and chance prevent spam without a backlog', function()
    local bot = members[1]; Events.Think(bot)
    assert(Events.Queue(bot, 'kill', {}, true)); advance(1)
    assert(not Events.Queue(bot, 'assist', {}, true))
    advance(25); assert(not Events.Queue(bot, 'kill', {}, true))
    settings.Chance = 0; assert(not Events.Queue(bot, 'item'))
    advance(25); assert(Events.Queue(bot, 'kill', {}, true))
end)

test('recent variants are not repeated even when RNG always returns the same index', function()
    local bot = members[1]; Events.Think(bot)
    settings.BotCooldown, settings.TeamCooldown, settings.EventCooldown = 1, 0, 0
    for index = 1, 9 do advance(1); assert(Events.Queue(bot, 'kill', {}, true)); advance(1) end
    local seen = {}; for _, message in ipairs(messages) do assert(not seen[message.text]); seen[message.text] = true end
    assert(#messages == 9)
end)

test('locale switches affect queued dialogue and public chat is opt-in', function()
    local bot = members[1]; Events.Think(bot)
    Events.Queue(bot, 'kill', {}, true); locale, settings.AllChat = 'en', true; advance(1)
    assert(messages[1].text:find('One down', 1, true) and messages[1].allChat)
end)

test('disable drops pending speech and re-enable baselines events that happened while muted', function()
    local bot = members[1]; Events.Think(bot)
    Events.Queue(bot, 'kill', {}, true); settings.Enable = false; advance(1)
    stats[0].kills = 20; settings.Enable = true; advance(1)
    assert(#messages == 0 and bot.ohaEventChat.pending == nil)
end)

test('illusions, Tempest Doubles and non-primary clones cannot speak', function()
    local bot = members[1]; bot.illusion = true; Events.Think(bot); assert(bot.ohaEventChat == nil)
    bot.illusion = false; bot.modifiers.modifier_arc_warden_tempest_double = true
    Events.Think(bot); assert(bot.ohaEventChat == nil)
    local clone = unit(0, 'npc_dota_hero_meepo'); Events.Think(clone); assert(clone.ohaEventChat == nil)
end)

test('human thanks reaches the recent helper and can answer soon after a reaction', function()
    local bot = members[1]; local human = unit(1); human.human = true; members[2] = human
    bot.abilities[0] = ability('omniknight_purification'); Events.Think(bot)
    bot.abilities[0].cooldown = 10; human.health = 700; advance(0.5); advance(1)
    assert(#messages == 1)
    now = now + 1; assert(Events.OnHumanChat({ player_id = 1, string = 'cảm ơn!' }))
    advance(6); assert(#messages == 2 and messages[2].text:find('Không có gì', 1, true))
    assert(not Events.OnHumanChat({ player_id = 1, string = 'thanks' }))
    assert(not Events.OnHumanChat({ player_id = 0, string = 'thanks' }))
end)

test('unrelated and late thanks leave the existing human chat handler available', function()
    local bot = members[1]; local human = unit(1); human.human = true; members[2] = human
    Events.Think(bot); bot.ohaEventChat.helpedHuman = { id = 1, time = now - 21 }
    assert(not Events.OnHumanChat({ player_id = 1, string = 'thanks' }))
    bot.ohaEventChat.helpedHuman.time = now
    assert(not Events.OnHumanChat({ player_id = 1, string = 'can we defend?' }))
end)

local function tower(x)
    local object = { alive = true }
    function object:IsNull() return false end
    function object:IsAlive() return self.alive end
    function object:GetLocation() return { x = x } end
    return object
end

test('nearby human kills get one shared compliment from independent bot observers', function()
    local bot = members[1]; local other, human = unit(1), unit(2)
    human.human = true; members[2], members[3] = other, human
    Events.Think(bot); Events.Think(other)
    stats[2].kills = 1; advance(0.5); Events.Think(other)
    pending(bot, 'human_kill'); assert(other.ohaEventChat.pending == nil)
    advance(1); Events.Think(other)
    assert(#messages == 1 and messages[1].text:find('Axe', 1, true))
end)

test('human death encouragement uses a recent visible location, not a dead or hidden hero query', function()
    local bot = members[1]; local human = unit(1); human.human = true; members[2] = human
    Events.Think(bot)
    human.alive, human.visible, stats[1].deaths = false, false, 1
    advance(0.5); pending(bot, 'human_death'); advance(1)
    assert(#messages == 1 and messages[1].text:find('khó thật', 1, true))
end)

test('distant or unobserved human actions do not get local reactions', function()
    local bot = members[1]; local human = unit(1); human.human, human.x = true, 5000; members[2] = human
    Events.Think(bot)
    stats[1].kills = 1; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    human.visible = false; advance(0.5)
    human.alive, stats[1].deaths = false, 1; advance(0.5)
    assert(bot.ohaEventChat.pending == nil)
end)

test('old human scores and replacement handles are baselined', function()
    local bot = members[1]; local human = unit(1); human.human = true; members[2] = human
    stats[1].kills = 8; Events.Think(bot); assert(bot.ohaEventChat.pending == nil)
    members[2] = unit(1); members[2].human = true; stats[1].kills = 10
    advance(0.5); assert(bot.ohaEventChat.pending == nil)
    stats[1].kills = 11; advance(3); assert(bot.ohaEventChat.pending == nil)
end)

test('enemy and allied tower falls have different dialogue and no personal kill claim', function()
    for _, team in ipairs({ 2, 3 }) do
        local bot = setup(); local key = tostring(team) .. ':0'
        towers[key] = tower(1000); Events.Think(bot)
        towers[key] = nil; advance(2)
        pending(bot, team == 2 and 'tower_lost' or 'tower_down')
        advance(1); assert(#messages == 1)
        advance(2); assert(#messages == 1 and bot.ohaEventChat.pending == nil)
    end
end)

test('tower reactions are deduplicated across the team and require local recent observation', function()
    local bot = members[1]; local other = unit(1); members[2] = other
    towers['3:0'] = tower(1000); towers['3:1'] = tower(6000)
    Events.Think(bot); Events.Think(other)
    towers['3:0'] = nil; advance(2); Events.Think(other)
    pending(bot, 'tower_down'); assert(other.ohaEventChat.pending == nil)
    advance(1); towers['3:1'] = nil; advance(50)
    assert(bot.ohaEventChat.pending == nil and #messages == 1)
end)

test('tower state changes while dead or during a pause in observation do not announce on return', function()
    local bot = members[1]; towers['3:0'] = tower(1000); Events.Think(bot)
    bot.alive = false; advance(0.5)
    towers['3:0'] = nil; bot.alive = true; advance(2)
    assert(bot.ohaEventChat.pending.event ~= 'tower_down')
    bot.ohaEventChat.pending = nil
    towers['3:1'] = tower(1000); advance(2)
    towers['3:1'] = nil; advance(5)
    assert(bot.ohaEventChat.pending == nil)
end)

test('low-health warning and a real escape form a rate-limited follow-up', function()
    local bot = members[1]; bot.health, bot.damaged = 200, true
    Events.Think(bot); pending(bot, 'low_health'); advance(1)
    assert(#messages == 1)
    bot.damaged = false; advance(4); pending(bot, 'survived')
    advance(1); assert(#messages == 1, 'escape follow-up ignored its seven-second minimum')
    advance(2); assert(#messages == 2 and messages[2].text:find('Vẫn sống', 1, true))
    advance(1); assert(#messages == 2)
end)

test('old health warnings and unsafe escape claims are dropped before sending', function()
    local bot = members[1]; bot.health, bot.damaged = 200, true
    Events.Think(bot); bot.health = 800; advance(1)
    assert(#messages == 0 and bot.ohaEventChat.pending == nil)
    bot.damaged = false; advance(4); pending(bot, 'survived')
    enemies[1] = unit(5); advance(1)
    assert(#messages == 0 and bot.ohaEventChat.pending == nil)
end)

test('self-regen and fountain damage do not create danger stories; death cancels an escape episode', function()
    local bot = members[1]; bot.health = 200
    Events.Think(bot); assert(bot.ohaEventChat.pending == nil)
    bot.damaged, bot.fountain = true, true; advance(0.5)
    assert(bot.ohaEventChat.pending == nil)
    bot.fountain = false; advance(0.5); pending(bot, 'low_health')
    bot.alive, stats[0].deaths = false, 1; advance(0.5); pending(bot, 'death')
    bot.ohaEventChat.pending = nil
    bot.alive, bot.damaged = true, false; advance(30)
    assert(bot.ohaEventChat.pending == nil or bot.ohaEventChat.pending.event ~= 'survived')
end)

test('level milestones use actual level changes without assuming an ultimate is available', function()
    local bot = members[1]; bot.level = 5; Events.Think(bot)
    bot.level = 6; advance(0.5); pending(bot, 'level_up')
    assert(bot.ohaEventChat.pending.context.level == 6)
    advance(1); assert(messages[1].text:find('6', 1, true))
    bot.level = 7; advance(25); assert(bot.ohaEventChat.pending == nil)
    bot.level = 26; advance(25); pending(bot, 'level_up')
    assert(bot.ohaEventChat.pending.context.level == 25, 'announce only the highest crossed milestone')
end)

test('loading or respawning at a high level does not announce historical milestones', function()
    local bot = members[1]; bot.level = 25; Events.Think(bot); assert(bot.ohaEventChat.pending == nil)
    bot.alive = false; advance(0.5); bot.alive, bot.level = true, 26; advance(0.5)
    assert(bot.ohaEventChat.pending == nil or bot.ohaEventChat.pending.event ~= 'level_up')
end)

test('Roshan death reacts only to a new timer after recent participation, once per team', function()
    local bot = members[1]; local other = unit(1); members[2] = other
    bot.mode, other.mode = BOT_MODE_ROSHAN, BOT_MODE_ROSHAN
    bot.attackTarget = unit(9, 'npc_dota_roshan'); other.attackTarget = bot.attackTarget
    roshanTime = 20; Events.Think(bot); Events.Think(other)
    assert(bot.ohaEventChat.pending == nil)
    bot.mode = 0; roshanTime = 100; advance(0.5); Events.Think(other)
    pending(bot, 'roshan_down'); assert(other.ohaEventChat.pending == nil)
    advance(1); assert(#messages == 1 and messages[1].text:find('Roshan', 1, true))
end)

test('remote Roshan deaths and stale participation cannot fabricate a pit story', function()
    local bot = members[1]; Events.Think(bot)
    roshanTime = 100; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    bot.mode, bot.attackTarget = BOT_MODE_ROSHAN, unit(9, 'npc_dota_roshan'); advance(0.5)
    bot.mode = 0; advance(6); roshanTime = 110; advance(0.5)
    assert(bot.ohaEventChat.pending == nil)
end)

test('Roshan mode while travelling and old death-timer samples do not imply participation', function()
    local bot = members[1]; bot.mode = BOT_MODE_ROSHAN; Events.Think(bot)
    roshanTime = 100; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    bot.attackTarget = unit(9, 'npc_dota_roshan'); bot.attackTarget.x = 5000
    roshanTime = 101; advance(0.5); assert(bot.ohaEventChat.pending == nil)
    bot.attackTarget.x = 0; advance(0.5)
    roshanTime = 102; advance(3); assert(bot.ohaEventChat.pending == nil)
end)

test('the opening horn gets one team greeting without retroactive match-start chatter', function()
    local bot = members[1]; local other = unit(1); members[2] = other
    now, gameState = -1, GAME_STATE_PRE_GAME
    Events.Think(bot); Events.Think(other)
    gameState = GAME_STATE_GAME_IN_PROGRESS; advance(1); Events.Think(other)
    pending(bot, 'match_start'); assert(other.ohaEventChat.pending == nil)
    advance(1); assert(#messages == 1)
    local late = setup(); now = 40; Events.Think(late)
    assert(late.ohaEventChat.pending == nil)
end)

test('human greetings get a friendly local answer even with spontaneous chat muted', function()
    local bot = members[1]; local human, other = unit(1), unit(2)
    human.human = true; members[2], members[3] = human, other
    settings.Chance = 0; Events.Think(bot)
    assert(Events.OnHumanChat({ player_id = 1, string = 'xin chào!' })); pending(bot, 'greet')
    assert(not Events.OnHumanChat({ player_id = 1, string = 'hello' }), 'other bots bypassed the shared human cooldown')
    assert(not Events.OnHumanChat({ player_id = 5, string = 'hi' }), 'enemy human was answered')
    assert(not Events.OnHumanChat({ player_id = 0, string = 'hi' }), 'bot chat was answered')
    advance(1); assert(#messages == 1 and messages[1].text:find('Chào bạn', 1, true))
end)

test('greetings still respect mute, team spacing, and living primary hero selection', function()
    local bot = members[1]; local human, other = unit(1), unit(2)
    human.human = true; members[2], members[3] = human, other
    Events.Think(bot); bot.alive = false
    assert(Events.OnHumanChat({ player_id = 1, string = 'glhf' })); pending(other, 'greet')
    other.ohaEventLastSpeech = now
    advance(1, other); assert(#messages == 0)
    advance(6, other); assert(#messages == 1 and messages[1].id == 2)
    settings.Enable = false; assert(not Events.OnHumanChat({ player_id = 1, string = 'hi' }))
end)

local function readFunction(path, name)
    local file = assert(io.open(path, 'r')); local source = file:read('*a'); file:close()
    local start = assert(source:find('function ' .. name .. '(', 1, true))
    local finish = assert(source:find('\nend', start, true))
    return source:sub(start, finish + 3)
end

test('actual courier callback invokes the observer even while the primary bot is dead', function()
    local bot = members[1]; bot.alive = false
    local calls, couriers = 0, 0
    local source = 'local bot, EventChat, RefreshBotHandle, CourierUsageComplement = ...\n'
        .. readFunction('bots/ability_item_usage_generic.lua', 'CourierUsageThink') .. '\nreturn CourierUsageThink'
    local callback = assert((loadstring or load)(source))(bot, { Think = function(u) assert(u == bot); calls = calls + 1 end },
        function() return false end, function() couriers = couriers + 1 end)
    callback(); assert(calls == 0) -- initial frame throttled by existing callback
    now = now + 0.5; callback(); assert(calls == 1 and couriers == 1)
end)

test('actual human callback dispatches thanks while preserving language commands', function()
    local human = unit(1); human.human = true; members[2] = human
    local role = { IsAllyMemberID = function(id) return id == 1 end }
    local handled = 0
    local localization = { ParseLanguageCommand = function(text) return text == '!sp vi', 'vi' end,
        SetLocale = function() return true end, GetLocale = function() return 'vi' end,
        Get = function() return 'selected: %s' end }
    local observer = { OnHumanChat = function() handled = handled + 1; return true end }
    local source = 'local Localization, J, EventChat = ...; local X = {}\n'
        .. readFunction('bots/ability_item_usage_generic.lua', 'X.SetReplyHumanTime') .. '\nreturn X.SetReplyHumanTime'
    local callback = assert((loadstring or load)(source))(localization, { Role = role }, observer)
    callback({ player_id = 1, string = 'thanks' }); assert(handled == 1)
    callback({ player_id = 1, string = '!sp vi' }); assert(handled == 1)
end)

test('actual legacy taunts are suppressed while event chat is enabled and restored when disabled', function()
    local bot = members[1]; bot.gold = 1000
    function bot:GetGold() return self.gold end
    local J = { Customize = { Allow_Trash_Talk = true, Trash_Talk_Level = 2 },
        Role = { GetReplyMemberID = function() return 99 end },
        GetNumOfTeamTotalKills = function(enemy) return enemy and 0 or 1 end }
    local source = [[local bot, J, EventChat, Localization = ...; local X = {}
local nLastKillCount, nLastGold, nLastDeathCount, nContinueKillCount = 0, 0, 0, 0
local nReplyHumanCount, nMaxReplyCount, nJiDiCount, nDeathReplyTime, nTalkDelay = 0, 5, 14, -999, 2
local RandomInt = function(_, last) return last end
local GAMEMODE_TURBO = 23; local GetGameMode = function() return 1 end
]] .. readFunction('bots/ability_item_usage_generic.lua', 'X.SetTalkMessage') .. '\nreturn X.SetTalkMessage'
    local callback = assert((loadstring or load)(source))(bot, J, Events, { Get = function() return { 'legacy taunt' } end })
    stats[0].kills = 1; callback(); assert(#messages == 0)
    settings.Enable, stats[0].kills, bot.gold = false, 2, 2000
    callback(); assert(#messages > 0 and messages[1].text == 'legacy taunt')
end)

print(string.format('%d event chat tests passed', passed))
