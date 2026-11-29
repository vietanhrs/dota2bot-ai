-- Additional observed match situations. All speech goes through the existing
-- event queue; this module never gives gameplay orders.
local X = {}

local function Live(unit)
    return unit ~= nil and not unit:IsNull() and unit:IsAlive()
end

function X.IsCurrent(bot, event)
    if event == 'low_health' then
        return bot:GetHealth() / math.max(1, bot:GetMaxHealth()) < 0.4
            and bot:WasRecentlyDamagedByAnyHero(6)
    elseif event == 'survived' then
        return not bot:WasRecentlyDamagedByAnyHero(3)
            and #bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) == 0
    end
    return true
end

local function ObserveHumans(bot, scene, now, emit, name)
    local humans = {}
    for index = 1, #GetTeamPlayers(bot:GetTeam()) do
        local ally = GetTeamMember(index)
        if ally ~= nil and not ally:IsNull() and ally:IsHero() and not ally:IsIllusion()
            and not IsPlayerBot(ally:GetPlayerID())
        then
            local id = ally:GetPlayerID()
            local current = { unit = ally, kills = GetHeroKills(id), deaths = GetHeroDeaths(id) }
            if ally:IsAlive() and ally:CanBeSeen() then current.location = ally:GetLocation() end
            local before = scene.humans and scene.humans[id]
            if before ~= nil and before.unit == ally and now - scene.humanTime <= 1.5 then
                if current.deaths > before.deaths and before.location ~= nil
                    and GetUnitToLocationDistance(bot, before.location) <= 1600
                then
                    emit('human_death', { ally = name(ally) }, 'human-death:' .. id .. ':' .. current.deaths)
                elseif current.kills > before.kills and current.location ~= nil
                    and GetUnitToLocationDistance(bot, current.location) <= 1600
                then
                    emit('human_kill', { ally = name(ally) }, 'human-kill:' .. id .. ':' .. current.kills)
                end
            end
            humans[id] = current
        end
    end
    scene.humans, scene.humanTime = humans, now
end

local function ObserveTowers(bot, scene, now, emit)
    if now < (scene.nextTowers or -math.huge) then return end
    scene.nextTowers = now + 2
    local towers = {}
    for _, team in ipairs({ bot:GetTeam(), GetOpposingTeam() }) do
        -- The Bot API's documented tower indices are 0 through 10.
        for index = 0, 10 do
            local key = tostring(team) .. ':' .. index
            local tower = GetTower(team, index)
            local current = { alive = Live(tower) }
            if current.alive then current.location = tower:GetLocation() end
            local before = scene.towers and scene.towers[key]
            if before ~= nil and before.alive and not current.alive
                and before.location ~= nil and now - scene.towerTime <= 3
                and GetUnitToLocationDistance(bot, before.location) <= 2200
            then
                emit(team == bot:GetTeam() and 'tower_lost' or 'tower_down', {}, 'tower:' .. key)
            end
            towers[key] = current
        end
    end
    scene.towers, scene.towerTime = towers, now
end

local function ObserveDanger(bot, scene, now, emit)
    local damaged = bot:WasRecentlyDamagedByAnyHero(3)
    local low = bot:GetHealth() / math.max(1, bot:GetMaxHealth()) < 0.28
    if low and damaged and bot:DistanceFromFountain() > 1400 then
        if scene.dangerSince == nil then
            scene.dangerSince = now
            emit('low_health')
        end
        scene.lastDanger = now
    end
    if scene.dangerSince ~= nil then
        if damaged then scene.lastDanger = now end
        if now - scene.dangerSince > 25 then
            scene.dangerSince, scene.lastDanger = nil, nil
        elseif now - scene.lastDanger >= 4 and not damaged
            and #bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE) == 0
        then
            emit('survived')
            scene.dangerSince, scene.lastDanger = nil, nil
        end
    end
end

function X.Think(bot, state, emit, name)
    local now = DotaTime()
    local scene = state.scenarios or {}
    state.scenarios = scene
    local gameState = GetGameState()
    if scene.gameState == GAME_STATE_PRE_GAME and gameState == GAME_STATE_GAME_IN_PROGRESS
        and now >= 0 and now <= 20 and bot:IsAlive()
    then
        emit('match_start', {}, 'match-start')
    end
    scene.gameState = gameState
    if not bot:IsAlive() then
        -- No "survived" after dying or buying back, and no delayed objective
        -- speeches for events that happened during the respawn countdown.
        scene.dangerSince, scene.lastDanger, scene.humans, scene.towers = nil, nil, nil, nil
        scene.level, scene.roshanTime, scene.roshanVisit, scene.roshanObserved = nil, nil, nil, nil
        scene.nextTowers = nil
        return
    end
    ObserveHumans(bot, scene, now, emit, name)
    ObserveTowers(bot, scene, now, emit)
    ObserveDanger(bot, scene, now, emit)

    local level = bot:GetLevel()
    if scene.level ~= nil and level > scene.level then
        local reached
        for _, milestone in ipairs({ 6, 12, 18, 25 }) do
            if scene.level < milestone and level >= milestone then reached = milestone end
        end
        if reached ~= nil then emit('level_up', { level = reached }) end
    end
    scene.level = level

    -- The public Roshan timer reports a death, not the killer/team. Only bots
    -- observed attacking a nearby, visible Roshan react, without claiming loot.
    if bot:GetActiveMode() == BOT_MODE_ROSHAN then
        local target = bot:GetAttackTarget()
        if Live(target) and target:CanBeSeen() and target:GetUnitName() == 'npc_dota_roshan'
            and GetUnitToUnitDistance(bot, target) <= 1600
        then
            scene.roshanVisit = now
        end
    end
    local roshan = GetRoshanKillTime()
    if scene.roshanTime ~= nil and roshan > scene.roshanTime and roshan > 0
        and now - (scene.roshanObserved or -math.huge) <= 1.5
        and now - (scene.roshanVisit or -math.huge) <= 5
    then
        emit('roshan_down', {}, 'roshan:' .. tostring(roshan))
    end
    scene.roshanTime, scene.roshanObserved = roshan, now
end

return X
