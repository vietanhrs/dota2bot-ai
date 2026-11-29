local X = {}
local J = require(GetScriptDirectory()..'/FunLib/jmz_func')

-- Watchers are invulnerable buildings, not combat targets or Outposts.
-- GetTeam() can stay neutral even while a Watcher is active: use its modifiers
-- and never disable an active Watcher whose owner cannot be identified.
local SEARCH_RANGE = 600
local APPROACH_TIMEOUT = 6
local ORDER_GRACE = 0.75
local INTERACTION_TIMEOUT = 3
local RETRY_DELAY = 45
local DESIRE = BOT_MODE_DESIRE_HIGH

local target = nil
local startedAt = nil
local orderedAt = nil
local fallbackAt = nil
local sawChannel = false
local ownsOrder = false
local nextScanAt = -math.huge
local ignoredUntil = {}

local function IsWatcher(unit)
    return unit ~= nil and not unit:IsNull()
        and unit:CanBeSeen() and unit:IsAlive()
        and unit:GetUnitName() == 'npc_dota_lantern'
end

local function CanInteract(bot, unit)
    if not IsWatcher(unit) or unit:HasModifier('modifier_lamp_off') then return false end
    if unit:GetTeam() == bot:GetTeam() then return false end
    if unit:HasModifier('modifier_lamp_on') then
        return unit:GetTeam() == GetOpposingTeam()
    end
    return unit:HasModifier('modifier_lamp_ready')
end

local function IsWatcherChannel(bot)
    local ability = bot:GetCurrentActiveAbility()
    return bot:IsChanneling() and ability ~= nil
        and ability:GetName() == 'ability_lamp_use'
end

local function Release(bot, delay)
    if target ~= nil then ignoredUntil[target] = DotaTime() + delay end
    bot.watcherTarget = nil
    bot.watcherTargetUntil = nil
    target = nil
    startedAt = nil
    orderedAt = nil
    fallbackAt = nil
    sawChannel = false
end

local function ClearOwnOrder(bot)
    if ownsOrder and not bot:IsChanneling()
        and not bot:IsCastingAbility() and not bot:IsUsingAbility()
    then
        -- Stop the ineffective current order as well as clearing queued work.
        bot:Action_ClearActions(true)
    end
    ownsOrder = false
end

local function IsSafe(bot)
    if not bot:IsAlive() or bot:IsIllusion() or bot:IsInvulnerable()
        or DotaTime() < 0 or J.GetHP(bot) < 0.55
        or bot:WasRecentlyDamagedByAnyHero(5)
        or J.IsRetreating(bot) or J.IsGoingOnSomeone(bot)
        or J.IsPushing(bot) or J.IsDefending(bot)
        or J.IsDoingRoshan(bot) or J.IsDoingTormentor(bot)
        or J.Utils.IsTeamPushingSecondTierOrHighGround(bot)
        or J.GetEnemiesAroundAncient(bot, 3200) > 0
    then
        return false
    end

    local mode = bot:GetActiveMode()
    return mode ~= BOT_MODE_RUNE and mode ~= BOT_MODE_WARD
        and mode ~= BOT_MODE_SECRET_SHOP and mode ~= BOT_MODE_DEFEND_ALLY
        and #J.GetEnemiesNearLoc(bot:GetLocation(), 1200) == 0
end

local function IsClaimed(bot, unit)
    for i = 1, #GetTeamPlayers(bot:GetTeam()) do
        local ally = GetTeamMember(i)
        if ally ~= nil and not ally:IsNull() and ally ~= bot and ally:IsAlive()
            and ally.watcherTarget == unit
            and (ally.watcherTargetUntil or 0) > DotaTime()
        then
            return true
        end
    end
    return false
end

local function IsSafeTarget(unit)
    return #J.GetEnemiesNearLoc(unit:GetLocation(), 1200) == 0
        and #J.GetLastSeenEnemiesNearLoc(unit:GetLocation(), 1200) == 0
end

function X.GetDesire(bot)
    -- Keep our channel selected; generic action guards also preserve it in Think.
    if target ~= nil and IsWatcherChannel(bot) then
        sawChannel = true
        return DESIRE
    end

    if not IsSafe(bot) then
        Release(bot, 5)
        return BOT_MODE_DESIRE_NONE
    end

    if target ~= nil then
        if sawChannel or not CanInteract(bot, target)
            or GetUnitToUnitDistance(bot, target) > SEARCH_RANGE
            or IsClaimed(bot, target) or not IsSafeTarget(target)
        then
            Release(bot, 5)
            return BOT_MODE_DESIRE_NONE
        end

        local timedOut = orderedAt ~= nil and DotaTime() - orderedAt >= INTERACTION_TIMEOUT
            or orderedAt == nil and startedAt ~= nil and DotaTime() - startedAt >= APPROACH_TIMEOUT
        if timedOut then
            Release(bot, RETRY_DELAY)
            return BOT_MODE_DESIRE_NONE
        end
        return DESIRE
    end

    if J.CanNotUseAction(bot) or DotaTime() < nextScanAt then return BOT_MODE_DESIRE_NONE end
    nextScanAt = DotaTime() + 1

    local closestDistance = SEARCH_RANGE
    for _, unit in pairs(GetUnitList(UNIT_LIST_ALL)) do
        -- Do not use J.IsValid/J.CanBeAttacked: they exclude these buildings.
        if CanInteract(bot, unit) and (ignoredUntil[unit] or -math.huge) <= DotaTime() then
            local distance = GetUnitToUnitDistance(bot, unit)
            if distance <= closestDistance and not IsClaimed(bot, unit) and IsSafeTarget(unit) then
                target = unit
                closestDistance = distance
            end
        end
    end

    return target ~= nil and DESIRE or BOT_MODE_DESIRE_NONE
end

function X.Think(bot)
    if target == nil then
        ClearOwnOrder(bot)
        return
    end
    if J.CanNotUseAction(bot) then return end

    -- Desires may be evaluated without this mode running. Start deadlines and
    -- claim the objective only once this bot actually takes an action for it.
    if startedAt == nil then startedAt = DotaTime() end
    bot.watcherTarget = target
    bot.watcherTargetUntil = DotaTime() + APPROACH_TIMEOUT + INTERACTION_TIMEOUT

    if not CanInteract(bot, target) or not IsSafe(bot) or not IsSafeTarget(target) then
        Release(bot, 5)
        ClearOwnOrder(bot)
        return
    end

    if orderedAt ~= nil then
        if DotaTime() - orderedAt >= INTERACTION_TIMEOUT then
            Release(bot, RETRY_DELAY)
            ClearOwnOrder(bot)
        elseif fallbackAt == nil and DotaTime() - orderedAt >= ORDER_GRACE then
            -- An attack order is the engine's right-click interaction route.
            -- Try it once if the hidden ability order did not start a channel.
            bot:Action_AttackUnit(target, false)
            fallbackAt = DotaTime()
            ownsOrder = true
        end
        return
    end

    if DotaTime() - startedAt >= APPROACH_TIMEOUT then
        Release(bot, RETRY_DELAY)
        ClearOwnOrder(bot)
        return
    end

    -- Re-resolve the hidden ability rather than caching a missing handle at load.
    local ability = bot:GetAbilityByName('ability_lamp_use')
    local castRange = ability ~= nil and ability:GetCastRange() or 200
    if castRange <= 0 then castRange = 200 end -- Current engine interaction range.
    if GetUnitToUnitDistance(bot, target) > castRange - 25 then
        bot:Action_MoveToLocation(target:GetLocation())
        ownsOrder = true
        return
    end

    orderedAt = DotaTime()
    if ability ~= nil and ability:IsFullyCastable() then
        -- IsHidden() is expected for this engine-provided interaction ability.
        bot:Action_UseAbilityOnEntity(ability, target)
    else
        bot:Action_AttackUnit(target, false)
        fallbackAt = DotaTime()
    end
    ownsOrder = true
end

function X.OnEnd(bot)
    Release(bot, 5)
    ClearOwnOrder(bot)
end

return X
