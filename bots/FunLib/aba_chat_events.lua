-- Observes outcomes; never issues movement, attack, cast or purchase orders.
local X = {}
local Customize = require(GetScriptDirectory() .. '/FunLib/custom_loader')
local Localization = require(GetScriptDirectory() .. '/FunLib/localization')
local Dialogue = require(GetScriptDirectory() .. '/FunLib/aba_chat_dialogue')
local Chat = require(GetScriptDirectory() .. '/FunLib/aba_chat')
local Scenarios = require(GetScriptDirectory() .. '/FunLib/aba_chat_scenarios')

local priorities = { reply = 10, death = 9, multikill = 8, kill = 7,
    healed = 6, buffed = 6, heal_ally = 5, buff_ally = 5,
    assist = 4, rune = 4, item = 3, respawn = 2,
    greet = 10, low_health = 8, survived = 6, human_kill = 5, human_death = 7,
    tower_down = 4, tower_lost = 6, level_up = 3, roshan_down = 6, match_start = 1 }

local function IsReply(event)
    return event == 'reply' or event == 'greet'
end

-- Only active, attributable support effects. No passive auras, lifesteal,
-- fountain regeneration, self-casts or guesses based on health alone.
local support = {
    warlock_shadow_word = { kind = 'heal', modifier = 'modifier_warlock_shadow_word' },
    treant_living_armor = { kind = 'heal', modifier = 'modifier_treant_living_armor', global = true },
    legion_commander_press_the_attack = { kind = 'heal', modifier = 'modifier_legion_commander_press_the_attack' },
    ogre_magi_bloodlust = { kind = 'buff', modifier = 'modifier_ogre_magi_bloodlust' },
    magnataur_empower = { kind = 'buff', modifier = 'modifier_magnataur_empower' },
    lich_frost_shield = { kind = 'buff', modifier = 'modifier_lich_frost_shield' },
    invoker_alacrity = { kind = 'buff', modifier = 'modifier_invoker_alacrity' },
    item_glimmer_cape = { kind = 'buff', modifier = 'modifier_item_glimmer_cape' },
    abaddon_aphotic_shield = { kind = 'buff', modifier = 'modifier_abaddon_aphotic_shield' },
    dazzle_shallow_grave = { kind = 'buff', modifier = 'modifier_dazzle_shallow_grave' },
    oracle_false_promise = { kind = 'buff', modifier = 'modifier_oracle_false_promise_timer' },
    omniknight_purification = { kind = 'heal', instant = true },
    dazzle_shadow_wave = { kind = 'heal', instant = true, radius = 1200 },
    item_mekansm = { kind = 'heal', instant = true, radius = 1200 },
    item_guardian_greaves = { kind = 'heal', instant = true, radius = 1200 },
}

local function Settings()
    return Customize.Event_Chat or {}
end

local function Number(name, fallback, minimum)
    local value = tonumber(Settings()[name]) or fallback
    return math.max(minimum, value)
end

function X.IsEnabled()
    return Settings().Enable ~= false
end

local function RealHero(unit)
    return unit ~= nil and not unit:IsNull() and unit:IsHero()
        and not unit:IsIllusion()
        and not unit:HasModifier('modifier_arc_warden_tempest_double')
end

local function State(bot)
    if bot.ohaEventChat == nil or DotaTime() < bot.ohaEventChat.started then
        bot.ohaEventChat = { started = DotaTime(), nextPoll = -math.huge,
            nextSpeech = -math.huge, events = {}, recent = {}, items = {} }
    end
    return bot.ohaEventChat
end

local function IsEscapeFollowUp(bot, state, event)
    return event == 'survived' and state.lastSpokenEvent == 'low_health'
        and DotaTime() - (bot.ohaEventLastSpeech or -math.huge) <= 20
end

local function HeroName(unit)
    local entry = Chat.tHeroNameList[unit:GetUnitName()]
    return entry and (Localization.GetLocale() == 'zh' and entry.sCnName or entry.sEnName)
        or unit:GetUnitName():gsub('npc_dota_hero_', ''):gsub('_', ' ')
end

local function ItemName(name)
    for _, item in ipairs(Chat.tItemNameList) do
        if item.sRawName == name then
            return Localization.GetLocale() == 'zh' and item.sCnName or item.sEnName
        end
    end
    return name:gsub('item_', ''):gsub('_', ' ')
end

function X.Queue(bot, event, context, guaranteed)
    if not X.IsEnabled() or priorities[event] == nil then return false end
    local state, now = State(bot), DotaTime()
    if now < state.nextSpeech and not IsReply(event) and not IsEscapeFollowUp(bot, state, event) then return false end
    if now < (state.events[event] or -math.huge) + Number('EventCooldown', 45, 0) then return false end
    if not guaranteed and RandomInt(1, 100) > Number('Chance', 60, 0) then return false end
    if state.pending ~= nil and state.pending.expires >= now
        and priorities[state.pending.event] > priorities[event] then return false end
    state.events[event] = now
    state.pending = { event = event, context = context or {},
        due = now + RandomFloat(0.8, 2.0), expires = now + 9 }
    return true
end

local function QueueShared(bot, event, context, key)
    if key ~= nil then
        for index = 1, #GetTeamPlayers(bot:GetTeam()) do
            local ally = GetTeamMember(index)
            local state = ally ~= nil and not ally:IsNull() and ally.ohaEventChat
            for _, signal in ipairs(state and state.shared or {}) do
                if signal.key == key and DotaTime() - signal.time <= 30 then return false end
            end
        end
    end
    local queued = X.Queue(bot, event, context)
    if queued and key ~= nil then
        local state = State(bot)
        state.shared = state.shared or {}
        state.shared[#state.shared + 1] = { key = key, time = DotaTime() }
        if #state.shared > 16 then table.remove(state.shared, 1) end
    end
    return queued
end

-- Called before the existing rune pickup order. Missing runes alone do not
-- prove ownership: require a close pickup attempt with no competing hero.
local function RuneContested(bot, location)
    for _, enemies in ipairs({ false, true }) do
        for _, hero in pairs(bot:GetNearbyHeroes(500, enemies, BOT_MODE_NONE)) do
            if hero ~= bot and not hero:IsNull() and GetUnitToLocationDistance(hero, location) < 250 then
                return true
            end
        end
    end
    return false
end

function X.TrackRuneAttempt(bot, rune)
    if not X.IsEnabled() or GetRuneStatus(rune) ~= RUNE_STATUS_AVAILABLE then return end
    local state = State(bot)
    if state.rune ~= nil and state.rune.id == rune then return end
    local location = GetRuneSpawnLocation(rune)
    if GetUnitToLocationDistance(bot, location) <= 80 and not RuneContested(bot, location) then
        state.rune = { id = rune, location = location, time = DotaTime() }
    end
end

local function ObserveRune(bot, state, now)
    local rune = state.rune
    if rune == nil then return end
    if now - rune.time > 3 or not bot:IsAlive() then state.rune = nil; return end
    if RuneContested(bot, rune.location) then state.rune = nil; return end
    if GetRuneStatus(rune.id) ~= RUNE_STATUS_MISSING then return end
    state.rune = nil
    if GetUnitToLocationDistance(bot, rune.location) > 150 then return end
    X.Queue(bot, 'rune')
end

local function Inventory(bot)
    local items = {}
    for slot = 0, 14 do
        local item = bot:GetItemInSlot(slot)
        if item ~= nil and not item:IsNull() then
            local name = item:GetName()
            items[name] = (items[name] or 0) + 1
        end
    end
    return items
end

local function ObserveItems(bot, state)
    local items = Inventory(bot)
    for name, count in pairs(items) do
        -- A lifetime high-water mark avoids delivery, backpack swaps and
        -- dropping/recovering the same item generating purchase speeches.
        if count > (state.items[name] or 0) then
            if state.initialized and DotaTime() > 0 and GetItemCost(name) >= 1400 then
                local recipes = GetItemComponents(name)
                if name == 'item_blink' or (recipes ~= nil and recipes[1] ~= nil and #recipes[1] > 0) then
                    X.Queue(bot, 'item', { item = ItemName(name) })
                end
            end
            state.items[name] = count
        end
    end
end

local function Snapshot(unit)
    local snapshot = { unit = unit, alive = unit:IsAlive(), health = unit:GetHealth(),
        maxHealth = unit:GetMaxHealth(), visible = unit:CanBeSeen(), modifiers = {}, abilities = {} }
    if not snapshot.alive or not unit:CanBeSeen() then return snapshot end
    for _, effect in pairs(support) do
        if effect.modifier ~= nil then
            snapshot.modifiers[effect.modifier] = unit:HasModifier(effect.modifier)
        end
    end
    -- Slot reads also work for stolen spells and Ability Draft; no hero-name assumptions.
    for slot = 0, 23 do
        local ability = unit:GetAbilityInSlot(slot)
        if ability ~= nil and not ability:IsNull() and support[ability:GetName()] ~= nil then
            snapshot.abilities[ability:GetName()] = { handle = ability, cooldown = ability:GetCooldownTimeRemaining() }
        end
    end
    for slot = 0, 5 do
        local item = unit:GetItemInSlot(slot)
        if item ~= nil and not item:IsNull() and support[item:GetName()] ~= nil then
            snapshot.abilities[item:GetName()] = { handle = item, cooldown = item:GetCooldownTimeRemaining() }
        end
    end
    return snapshot
end

local function ObserveSupport(bot, state, now)
    local snapshots = {}
    for index = 1, #GetTeamPlayers(bot:GetTeam()) do
        local unit = GetTeamMember(index)
        if RealHero(unit) then snapshots[unit:GetPlayerID()] = Snapshot(unit) end
    end
    local previous = state.team
    state.team = snapshots
    if previous == nil or now - (state.teamTime or now) > 1.5 then state.teamTime = now; return end
    state.teamTime = now
    local candidates = {}
    for id, source in pairs(snapshots) do
        local old = previous[id]
        if old ~= nil and old.unit == source.unit and old.alive and source.alive and old.visible and source.visible then
            for name, ability in pairs(source.abilities) do
                local prior, effect = old.abilities[name], support[name]
                if prior ~= nil and prior.handle == ability.handle and prior.cooldown <= 0.1 and ability.cooldown > 0.5 then
                    for targetID, target in pairs(snapshots) do
                        local before = previous[targetID]
                        if targetID ~= id and before ~= nil and before.unit == target.unit
                            and before.alive and target.alive and before.visible and target.visible
                            and target.unit:DistanceFromFountain() > 1400
                        then
                            local applied = effect.modifier ~= nil and target.modifiers[effect.modifier]
                                and not before.modifiers[effect.modifier]
                            local healed = effect.instant and target.maxHealth == before.maxHealth
                                and target.health - before.health >= 60
                            local range = math.max(ability.handle:GetCastRange(), effect.radius or 0) + 250
                            if (applied or healed) and (effect.global or GetUnitToUnitDistance(source.unit, target.unit) <= range) then
                                local key = tostring(targetID) .. effect.kind
                                if candidates[key] == nil then
                                    candidates[key] = { source = source.unit, target = target.unit, kind = effect.kind }
                                else
                                    candidates[key].ambiguous = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    for _, event in pairs(candidates) do
        if not event.ambiguous then
            if event.source == bot then
                X.Queue(bot, event.kind == 'heal' and 'heal_ally' or 'buff_ally', { ally = HeroName(event.target) })
                if not IsPlayerBot(event.target:GetPlayerID()) then
                    state.helpedHuman = { id = event.target:GetPlayerID(), time = now }
                end
            elseif event.target == bot then
                X.Queue(bot, event.kind == 'heal' and 'healed' or 'buffed', { ally = HeroName(event.source) })
            end
        end
    end
end

local function Speak(bot, state, now)
    local pending = state.pending
    if pending == nil then return end
    if pending.expires < now then state.pending = nil; return end
    if pending.event ~= 'death' and not bot:IsAlive() then state.pending = nil; return end
    if pending.event == 'death' and bot:IsAlive() then state.pending = nil; return end
    if not Scenarios.IsCurrent(bot, pending.event) then state.pending = nil; return end
    if now < pending.due then return end
    if IsReply(pending.event) then
        if now < (bot.ohaEventLastSpeech or -math.huge) + 3 then return end
    elseif IsEscapeFollowUp(bot, state, pending.event) then
        if now < (bot.ohaEventLastSpeech or -math.huge) + 7 then return end
    elseif now < state.nextSpeech then return end
    local teamLastSpeech = -math.huge
    for index = 1, #GetTeamPlayers(bot:GetTeam()) do
        local ally = GetTeamMember(index)
        if ally ~= nil and not ally:IsNull() then
            teamLastSpeech = math.max(teamLastSpeech, ally.ohaEventLastSpeech or -math.huge)
        end
    end
    if now < teamLastSpeech + Number('TeamCooldown', 7, 0) then return end
    local locale, event = Localization.GetLocale(), pending.event
    local count = Dialogue.Count(event, locale)
    local choice = RandomInt(1, count)
    local key = (locale == 'vi' and 'vi' or 'en') .. ':' .. event
    -- Avoid the last eight variants, even with a deterministic/randomly unlucky RNG.
    local recent = state.recent[key] or {}
    for _ = 1, count do
        local repeated = false
        for _, index in ipairs(recent) do if choice == index then repeated = true end end
        if not repeated then break end
        choice = choice % count + 1
    end
    local message = Dialogue.Render(event, locale, choice, pending.context)
    bot:ActionImmediate_Chat(message, Settings().AllChat == true)
    recent[#recent + 1] = choice
    if #recent > 8 then table.remove(recent, 1) end
    state.recent[key], state.pending = recent, nil
    state.nextSpeech = now + Number('BotCooldown', 24, 1)
    state.lastSpokenEvent = event
    bot.ohaEventLastSpeech = now
end

function X.Think(bot)
    if not RealHero(bot) then return end
    -- One speaker per player: Meepo clones and replacement hero handles must
    -- not duplicate score-based events. TeamMember is the primary hero handle.
    local primary = false
    for index = 1, #GetTeamPlayers(bot:GetTeam()) do
        if GetTeamMember(index) == bot then primary = true; break end
    end
    if not primary then return end
    local state, now = State(bot), DotaTime()
    if not X.IsEnabled() then
        state.pending, state.initialized, state.team, state.rune = nil, false, nil, nil
        state.scenarios = nil
        return
    end
    if GetGameState() ~= GAME_STATE_GAME_IN_PROGRESS and GetGameState() ~= GAME_STATE_PRE_GAME then return end
    if now < state.nextPoll then return end
    state.nextPoll = now + 0.5
    local id, alive = bot:GetPlayerID(), bot:IsAlive()
    local kills, deaths, assists = GetHeroKills(id), GetHeroDeaths(id), GetHeroAssists(id)
    if state.initialized then
        if deaths > state.deaths then
            state.killChain = 0
            state.pending = nil
            X.Queue(bot, 'death')
        elseif kills > state.kills then
            state.killChain = now - (state.lastKill or -math.huge) <= 12 and (state.killChain or 0) or 0
            state.killChain = state.killChain + kills - state.kills
            state.lastKill = now
            X.Queue(bot, state.killChain > 1 and 'multikill' or 'kill')
        elseif assists > state.assists then
            X.Queue(bot, 'assist')
        elseif alive and not state.alive then
            X.Queue(bot, 'respawn')
        end
    end
    ObserveItems(bot, state)
    ObserveRune(bot, state, now)
    if alive then ObserveSupport(bot, state, now) else state.team = nil end
    Scenarios.Think(bot, state, function(event, context, key)
        return QueueShared(bot, event, context, key)
    end, HeroName)
    state.kills, state.deaths, state.assists, state.alive = kills, deaths, assists, alive
    state.initialized = true
    Speak(bot, state, now)
end

-- The existing single chat callback dispatches thanks to the bot that actually
-- helped that human recently. Unrelated chat keeps its existing reply path.
function X.OnHumanChat(chat)
    if not X.IsEnabled() or IsPlayerBot(chat.player_id) then return false end
    local thanks = { ['ty'] = true, ['thanks'] = true, ['thank you'] = true,
        ['cam on'] = true, ['cảm ơn'] = true, ['cảm ơn bạn'] = true }
    local message = string.lower(chat.string or ''):gsub('^%s+', ''):gsub('[!%.%s]+$', '')
    local greetings = { ['hello'] = true, ['hi'] = true, ['hey'] = true,
        ['glhf'] = true, ['xin chào'] = true, ['chào'] = true, ['chao'] = true }
    if not thanks[message] and not greetings[message] then return false end
    local best, last = nil, -math.huge
    local human = nil
    for index = 1, #GetTeamPlayers(GetTeam()) do
        local ally = GetTeamMember(index)
        if ally ~= nil and not ally:IsNull() and ally:GetPlayerID() == chat.player_id then human = ally end
        if RealHero(ally) and IsPlayerBot(ally:GetPlayerID()) then
            local helped = State(ally).helpedHuman
            if helped ~= nil and helped.id == chat.player_id and DotaTime() - helped.time <= 20 and helped.time > last then
                best, last = ally, helped.time
            end
        end
    end
    if human == nil then return false end
    if greetings[message] then
        local oldest = math.huge
        best = nil
        for index = 1, #GetTeamPlayers(GetTeam()) do
            local ally = GetTeamMember(index)
            if RealHero(ally) and IsPlayerBot(ally:GetPlayerID()) then
                local state = State(ally)
                if DotaTime() - (state.greetings and state.greetings[chat.player_id] or -math.huge)
                    < math.max(10, Number('EventCooldown', 45, 0)) then return false end
                if ally:IsAlive() and (ally.ohaEventLastSpeech or -math.huge) < oldest then
                    best, oldest = ally, ally.ohaEventLastSpeech or -math.huge
                end
            end
        end
        if best == nil then return false end
        local queued = X.Queue(best, 'greet', { ally = HeroName(human) }, true)
        if queued then
            local state = State(best)
            state.greetings = state.greetings or {}
            state.greetings[chat.player_id] = DotaTime()
        end
        return queued
    end
    if best == nil then return false end
    local queued = X.Queue(best, 'reply', {}, true)
    if queued then State(best).helpedHuman = nil end
    return queued
end

return X
