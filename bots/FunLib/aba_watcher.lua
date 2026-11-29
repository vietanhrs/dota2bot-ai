local X = {}
local J = require(GetScriptDirectory()..'/FunLib/jmz_func')

-- A hidden ability handle does not prove that the engine accepts bot orders.
local SEARCH_RANGE = 600
local APPROACH_TIMEOUT = 4
local START_TIMEOUT = 1.5
local INTERACTION_TIMEOUT = 3
local DESIRE = BOT_MODE_DESIRE_HIGH
local target = nil
local targetWasActive = false
local startedAt = nil
local orderedAt = nil
local sawChannel = false
local ownsOrder = false
local stopFailedOrder = false
local nextScanAt = -math.huge

local function ActiveAbilityName(bot)
    local ability = bot:GetCurrentActiveAbility()
    return ability ~= nil and ability:GetName() or nil
end

local function IsWatcherChannel(bot)
    return bot:IsChanneling() and ActiveAbilityName(bot) == 'ability_lamp_use'
end

local function IsWatcher(unit)
    return unit ~= nil and not unit:IsNull()
        and unit:CanBeSeen() and unit:IsAlive()
        and unit:GetUnitName() == 'npc_dota_lantern'
end

local function CanInteract(bot, unit)
    if not IsWatcher(unit) or unit:HasModifier('modifier_lamp_off') then return false end
    if unit:GetTeam() == bot:GetTeam() then return false end
    -- Current builds expose modifier_watcher_state instead of lamp_ready/on/off.
    -- Its presence alone says neither "ready" nor who controls the Watcher.
    -- Do not guess its state or cast repeatedly at an unavailable objective.
    if unit:HasModifier('modifier_watcher_state') then return false end
    -- GetTeam() can stay neutral on active Watchers. Never sabotage an unknown owner.
    if unit:HasModifier('modifier_lamp_on') then
        return unit:GetTeam() == GetOpposingTeam()
    end
    return unit:HasModifier('modifier_lamp_ready')
end

local function TeamHasFlag(bot, flag)
    if bot[flag] then return true end
    for i = 1, #GetTeamPlayers(bot:GetTeam()) do
        local ally = GetTeamMember(i)
        if ally ~= nil and not ally:IsNull() and ally[flag] then
            bot[flag] = true
            return true
        end
    end
    return false
end

local function Release(bot)
    bot.watcherTarget = nil
    bot.watcherTargetUntil = nil
    target = nil
    startedAt = nil
    orderedAt = nil
    sawChannel = false
end

local function Fail(bot)
    -- No per-bot/handle retry loop: a failed route stays off for this team for
    -- the match. A new match can test the engine again.
    bot.watcherCaptureDisabled = true
    stopFailedOrder = true
    Release(bot)
end

local function ClearOwnOrder(bot)
    if ownsOrder then
        local activeName = ActiveAbilityName(bot)
        local busy = bot:IsChanneling() or bot:IsCastingAbility() or bot:IsUsingAbility()
        local unrelatedSpell = busy and activeName ~= nil and activeName ~= 'ability_lamp_use'
        if not unrelatedSpell and (not busy or stopFailedOrder) then
            bot:Action_ClearActions(true)
            bot.watcherInteractionDeadline = nil
        end
    end
    ownsOrder = false
    stopFailedOrder = false
end

-- Called by the shared idle check even after the objective mode has ended.
-- Only interrupt the Watcher ability, never a long hero/item channel.
function X.RecoverStalledInteraction(bot)
    if not bot:IsAlive() then
        bot.watcherInteractionDeadline = nil
        return false
    end
    local busy = bot:IsChanneling() or bot:IsCastingAbility() or bot:IsUsingAbility()
    if not busy or ActiveAbilityName(bot) ~= 'ability_lamp_use' then
        bot.watcherInteractionDeadline = nil
        return false
    end
    if bot.watcherInteractionDeadline == nil then
        bot.watcherInteractionDeadline = DotaTime() + INTERACTION_TIMEOUT
    end
    if DotaTime() >= bot.watcherInteractionDeadline then
        bot.watcherCaptureDisabled = true
        bot.watcherInteractionDeadline = nil
        bot.watcherTarget = nil
        bot.watcherTargetUntil = nil
        bot:Action_ClearActions(true)
        return true
    end
    return false
end

local function UpdateAttempt(bot)
    if orderedAt == nil then return false end
    if IsWatcherChannel(bot) then sawChannel = true end
    local succeeded = sawChannel and IsWatcher(target)
        and target:HasModifier(targetWasActive and 'modifier_lamp_off' or 'modifier_lamp_on')
    if succeeded then
        bot.watcherCaptureVerified = true
        Release(bot)
        return true
    end
    local elapsed = DotaTime() - orderedAt
    if elapsed >= INTERACTION_TIMEOUT or (not sawChannel and elapsed >= START_TIMEOUT) then
        Fail(bot)
        return true
    end
    return false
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

local function GetCaptureAbility(bot)
    local ability = bot:GetAbilityByName('ability_lamp_use')
    if ability == nil or not ability:IsFullyCastable() or ability:GetCastRange() <= 25 then return nil end
    return ability
end

function X.GetDesire(bot)
    if X.RecoverStalledInteraction(bot) then
        ownsOrder = false -- The watchdog already stopped the failed order.
        Release(bot)
        return BOT_MODE_DESIRE_NONE
    end
    if UpdateAttempt(bot) then return BOT_MODE_DESIRE_NONE end
    if TeamHasFlag(bot, 'watcherCaptureDisabled') then
        Release(bot)
        return BOT_MODE_DESIRE_NONE
    end
    if target ~= nil and orderedAt ~= nil and IsWatcherChannel(bot) then return DESIRE end
    if not IsSafe(bot) then
        Release(bot)
        return BOT_MODE_DESIRE_NONE
    end
    if target ~= nil then
        if orderedAt ~= nil then return DESIRE end
        if not CanInteract(bot, target) or GetUnitToUnitDistance(bot, target) > SEARCH_RANGE
            or IsClaimed(bot, target) or not IsSafeTarget(target)
        then
            Release(bot)
            return BOT_MODE_DESIRE_NONE
        end
        if startedAt ~= nil and DotaTime() - startedAt >= APPROACH_TIMEOUT then
            Fail(bot)
            return BOT_MODE_DESIRE_NONE
        end
        return DESIRE
    end
    if J.CanNotUseAction(bot) or DotaTime() < nextScanAt then return BOT_MODE_DESIRE_NONE end
    nextScanAt = DotaTime() + 1
    local ability = GetCaptureAbility(bot)
    if ability == nil then return BOT_MODE_DESIRE_NONE end

    -- An unverified route is only tested on an already-in-range Watcher.
    -- Do not walk over just to test an unsupported interaction.
    local closestDistance = TeamHasFlag(bot, 'watcherCaptureVerified') and SEARCH_RANGE
        or math.min(SEARCH_RANGE, ability:GetCastRange() - 25)
    for _, unit in pairs(GetUnitList(UNIT_LIST_ALL)) do
        if CanInteract(bot, unit) then
            local distance = GetUnitToUnitDistance(bot, unit)
            if distance <= closestDistance and not IsClaimed(bot, unit) and IsSafeTarget(unit) then
                target = unit
                targetWasActive = unit:HasModifier('modifier_lamp_on')
                closestDistance = distance
            end
        end
    end
    return target ~= nil and DESIRE or BOT_MODE_DESIRE_NONE
end

function X.Think(bot)
    if X.RecoverStalledInteraction(bot) then
        ownsOrder = false
        Release(bot)
        return
    end
    if UpdateAttempt(bot) then ClearOwnOrder(bot); return end
    if TeamHasFlag(bot, 'watcherCaptureDisabled') then Release(bot); ClearOwnOrder(bot); return end
    if target == nil then ClearOwnOrder(bot); return end
    if startedAt ~= nil and orderedAt == nil and DotaTime() - startedAt >= APPROACH_TIMEOUT then
        Fail(bot)
        ClearOwnOrder(bot)
        return
    end
    if J.CanNotUseAction(bot) then return end
    if orderedAt ~= nil then return end
    if not CanInteract(bot, target) or IsClaimed(bot, target)
        or not IsSafe(bot) or not IsSafeTarget(target)
    then
        Release(bot)
        ClearOwnOrder(bot)
        return
    end
    local ability = GetCaptureAbility(bot)
    if ability == nil then Release(bot); ClearOwnOrder(bot); return end
    if startedAt == nil then startedAt = DotaTime() end
    bot.watcherTarget = target
    bot.watcherTargetUntil = DotaTime() + APPROACH_TIMEOUT + INTERACTION_TIMEOUT
    if GetUnitToUnitDistance(bot, target) > ability:GetCastRange() - 25 then
        if not TeamHasFlag(bot, 'watcherCaptureVerified') then
            Release(bot)
            ClearOwnOrder(bot)
            return
        end
        bot:Action_MoveToLocation(target:GetLocation())
    else
        orderedAt = DotaTime()
        bot.watcherInteractionDeadline = orderedAt + INTERACTION_TIMEOUT
        bot:Action_UseAbilityOnEntity(ability, target)
    end
    ownsOrder = true
end

function X.OnEnd(bot)
    -- Retain a running Watcher's deadline for the independent watchdog.
    if orderedAt ~= nil and not IsWatcherChannel(bot) then Fail(bot) else Release(bot) end
    ClearOwnOrder(bot)
end

return X
