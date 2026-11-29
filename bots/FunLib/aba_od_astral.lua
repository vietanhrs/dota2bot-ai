local X = {}
local J = require(GetScriptDirectory()..'/FunLib/jmz_func')
local PRISON_MODIFIER = 'modifier_obsidian_destroyer_astral_imprisonment_prison'

function X.OnCast(bot, target, ability)
    if target == nil or target:IsNull() or not target:IsHero()
        or target:GetTeam() == bot:GetTeam()
    then
        return
    end
    local location = target:GetLocation()
    local duration = ability:GetSpecialValueFloat('prison_duration')
    if location == nil or duration <= 0 then return end
    bot.odAstral = {
        target = target,
        location = location,
        expires = DotaTime() + ability:GetCastPoint() + duration,
        castGrace = DotaTime() + ability:GetCastPoint() + 0.25,
    }
end

local function GetPrison(bot)
    local prison = bot.odAstral
    if prison == nil then return nil end
    local target = prison.target
    if not bot:IsAlive() or target:IsNull() or not target:IsAlive() then
        bot.odAstral = nil
        return nil
    end
    -- Astral can hide the unit from Bot API queries. Keep the cast location and
    -- runtime duration as a bounded fallback; do not chase a hidden unit handle.
    if target:CanBeSeen() then
        if target:HasModifier(PRISON_MODIFIER) then
            local location = target:GetLocation()
            if location ~= nil then prison.location = location end
            local remaining = J.GetModifierTime(target, PRISON_MODIFIER)
            if remaining > 0 then prison.expires = DotaTime() + remaining end
        elseif DotaTime() >= prison.castGrace then
            bot.odAstral = nil -- Includes blocked casts and early releases.
            return nil
        end
    end
    if DotaTime() >= prison.expires then
        bot.odAstral = nil
        return nil
    end
    if DotaTime() < prison.castGrace then return nil end
    return prison
end

local function IsSafePosition(bot, location)
    if not IsLocationPassable(location) then return false end
    for _, tower in pairs(bot:GetNearbyTowers(1600, true)) do
        if tower ~= nil and not tower:IsNull() and tower:IsAlive()
            and GetUnitToLocationDistance(tower, location) < tower:GetAttackRange() + 100
        then
            return false
        end
    end
    return true
end

function X.Consider(bot)
    local prison = GetPrison(bot)
    if prison == nil or J.CanNotUseAction(bot) then return nil end
    if J.IsRetreating(bot) then return nil end -- Preserve the retreat mode's order.

    local location = bot:GetLocation()
    local enemies = J.GetEnemiesNearLoc(location, 1200)
    local allies = J.GetAlliesNearLoc(location, 1200)
    local enemyCount, allyCount = 0, 1
    local countedPrisoner = false
    for _, enemy in pairs(enemies) do
        if not J.IsSuspiciousIllusion(enemy) then
            enemyCount = enemyCount + 1
            if enemy == prison.target then countedPrisoner = true end
        end
    end
    -- The prisoner may be absent from nearby-hero queries. Count the danger
    -- when it returns, rather than mistaking a 1v2 for a safe 1v1.
    if not countedPrisoner and GetLocationToLocationDistance(location, prison.location) <= 1200 then
        enemyCount = enemyCount + 1
    end
    for _, ally in pairs(allies) do
        if ally ~= bot and not J.IsSuspiciousIllusion(ally) then allyCount = allyCount + 1 end
    end
    if J.GetHP(bot) < 0.4 or (enemyCount >= 2 and enemyCount > allyCount)
        or (J.GetHP(bot) < 0.6 and bot:WasRecentlyDamagedByAnyHero(2))
        or bot:WasRecentlyDamagedByTower(2)
    then
        return 'retreat', J.GetEscapeLoc()
    end

    local mode = bot:GetActiveMode()
    local combatMode = mode == BOT_MODE_ATTACK or mode == BOT_MODE_ROAM or mode == BOT_MODE_TEAM_ROAM
    if not combatMode and mode ~= BOT_MODE_LANING then return nil end

    local currentTarget = bot:GetTarget()
    local attackTarget = bot:GetAttackTarget()
    -- Do not replace useful actions against another hero, building or creep.
    if (currentTarget ~= prison.target and J.CanBeAttacked(currentTarget))
        or (attackTarget ~= prison.target and J.CanBeAttacked(attackTarget))
    then
        return nil
    end

    local attackRange = bot:GetAttackRange()
    if J.IsInLaningPhase() then
        for _, creep in pairs(bot:GetNearbyLaneCreeps(attackRange, true)) do
            if J.IsValid(creep) and J.CanBeAttacked(creep)
                and GetUnitToUnitDistance(bot, creep) <= attackRange
                and J.WillKillTarget(creep, bot:GetAttackDamage(), DAMAGE_TYPE_PHYSICAL,
                    J.GetAttackProDelayTime(bot, creep))
            then
                return 'last_hit', creep
            end
        end
    end

    local chasingPrisoner = currentTarget == prison.target or attackTarget == prison.target
    if not chasingPrisoner and mode ~= BOT_MODE_ATTACK then return nil end
    local distance = GetLocationToLocationDistance(location, prison.location)
    local desiredRange = math.max(attackRange - 75, attackRange * 0.75)
    local moveLocation = nil
    if distance < desiredRange - 60 then
        if distance < 1 then
            moveLocation = J.VectorTowards(location, J.GetEscapeLoc(), desiredRange)
        else
            moveLocation = J.VectorAway(location, prison.location, desiredRange - distance)
        end
    elseif distance > attackRange and combatMode and not J.IsInLaningPhase()
        and distance <= attackRange + 300
    then
        moveLocation = J.VectorTowards(location, prison.location, distance - desiredRange)
    end
    if moveLocation ~= nil and IsSafePosition(bot, moveLocation) then return 'space', moveLocation end

    -- Release only the stale chase. Do not queue a wait or force a mode desire:
    -- laning, farming, other attacks and objectives can make the next decision.
    if chasingPrisoner or (mode == BOT_MODE_ATTACK
        and bot:GetCurrentActionType() == BOT_ACTION_TYPE_MOVE_TO)
    then
        return 'release', nil
    end
    return nil
end

function X.Execute(bot, action, target)
    if action == nil then return false end
    local prison = bot.odAstral
    if prison ~= nil and bot:GetTarget() == prison.target then bot:SetTarget(nil) end
    if action == 'last_hit' then
        bot:SetTarget(target)
        bot:Action_AttackUnit(target, true)
    elseif action == 'retreat' or action == 'space' then
        bot:Action_MoveToLocation(target)
    elseif action == 'release' then
        bot:Action_ClearActions(true)
    end
    return true
end

return X
