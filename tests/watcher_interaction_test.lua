-- Run from the repository root: lua tests/watcher_interaction_test.lua
-- Engine orders are recorded, not assumed to succeed. Tests exercise the
-- fallback/timeout paths as well as a simulated successful engine channel.
local realDofile = dofile
local scene
local J = { Utils = {} }
local passed = 0

BOT_MODE_DESIRE_NONE, BOT_MODE_DESIRE_HIGH = 0, 0.7
BOT_ACTION_DESIRE_NONE = 0
BOT_MODE_NONE, BOT_MODE_FARM, BOT_MODE_OUTPOST = 0, 17, 23
BOT_MODE_ATTACK, BOT_MODE_ROAM, BOT_MODE_TEAM_ROAM = 2, 3, 16
BOT_MODE_RUNE, BOT_MODE_WARD, BOT_MODE_SECRET_SHOP, BOT_MODE_DEFEND_ALLY = 7, 22, 5, 18
UNIT_LIST_ALL = 0
TOWER_TOP_2, TOWER_MID_2, TOWER_BOT_2 = 3, 4, 5

function GetScriptDirectory() return 'bots' end
function DotaTime() return scene.time end
function GetTeam() return 2 end
function GetOpposingTeam() return 3 end
function GetBot() return scene.bot end
function GetUnitList() return scene.units end
function GetTower() return {} end -- All tier-2 towers are still standing.
function GetTeamPlayers() return scene.playerIDs end
function GetTeamMember(index) return scene.allies[index] end
function GetUnitToUnitDistance(a, b) return math.abs(a.location.x - b.location.x) end

local function unit(name, distance, modifiers, team)
    local u = {
        name = name or 'npc_dota_lantern', location = { x = distance or 100 },
        modifiers = modifiers or { modifier_lamp_ready = true }, team = team or 5,
        alive = true, visible = true, null = false,
    }
    function u:IsNull() return self.null end
    function u:CanBeSeen() return self.visible end
    function u:IsAlive() return self.alive end
    function u:GetUnitName() return self.name end
    function u:GetLocation() return self.location end
    function u:GetTeam() return self.team end
    function u:HasModifier(name) return self.modifiers[name] == true end
    function u:IsInvulnerable() return true end
    function u:IsBuilding() return true end
    return u
end

local function ability()
    local a = { castable = true, range = 200 }
    function a:GetName() return 'ability_lamp_use' end
    function a:GetCastRange() return self.range end
    function a:IsFullyCastable() return self.castable end
    function a:IsHidden() return true end
    return a
end

local function hero(id)
    local b = unit('npc_dota_hero_axe', 0, {}, 2)
    b.ability, b.orders = ability(), {}
    b.id, b.mode = id or 0, BOT_MODE_FARM
    function b:IsInvulnerable() return false end
    function b:IsIllusion() return false end
    function b:IsHero() return true end
    function b:GetPlayerID() return self.id end
    function b:GetActiveMode() return self.mode end
    function b:IsChanneling() return self.channel == true end
    function b:IsCastingAbility() return self.casting == true end
    function b:IsUsingAbility() return self.using == true end
    function b:GetCurrentActiveAbility() return self.activeAbility end
    function b:WasRecentlyDamagedByAnyHero() return scene.damaged == true end
    function b:GetAbilityByName(name)
        if name == 'ability_capture' then return nil end
        assert(name == 'ability_lamp_use', 'incorrect interaction ability')
        return self.ability
    end
    function b:Action_UseAbilityOnEntity(a, target)
        self.orders[#self.orders + 1] = { kind = 'ability', ability = a, target = target }
    end
    function b:Action_AttackUnit(target)
        self.orders[#self.orders + 1] = { kind = 'attack', target = target }
    end
    function b:Action_MoveToLocation(location)
        self.orders[#self.orders + 1] = { kind = 'move', location = location }
    end
    function b:Action_ClearActions(stop)
        self.orders[#self.orders + 1] = { kind = 'clear', stop = stop }
    end
    return b
end

function J.GetHP() return scene.hp end
function J.IsRetreating() return scene.retreat == true end
function J.IsGoingOnSomeone(b)
    return b.mode == BOT_MODE_ATTACK or b.mode == BOT_MODE_ROAM
        or b.mode == BOT_MODE_TEAM_ROAM or b.mode == BOT_MODE_DEFEND_ALLY
end
function J.IsPushing() return scene.push == true end
function J.IsDefending() return scene.defend == true end
function J.IsDoingRoshan() return scene.roshan == true end
function J.IsDoingTormentor() return scene.tormentor == true end
function J.Utils.IsTeamPushingSecondTierOrHighGround() return scene.teamPush == true end
function J.GetEnemiesAroundAncient() return scene.baseEnemies or 0 end
function J.GetEnemiesNearLoc() return scene.enemies or {} end
function J.GetLastSeenEnemiesNearLoc() return scene.lastSeenEnemies or {} end
function J.CanNotUseAction(b)
    return not b.alive or b.channel or b.casting or b.using or b.stunned or b.queued
end
function J.IsValid() error('combat validity must not filter Watchers') end
function J.CanBeAttacked() error('invulnerable Watchers must not be attack-filtered') end
package.loaded['bots/FunLib/jmz_func'] = J
package.loaded['bots/Customize/general'] = {}

local function reset()
    scene = { time = 30, hp = 1, playerIDs = { 0 } }
    scene.bot, scene.watcher = hero(), unit()
    scene.units, scene.allies = { scene.watcher }, { scene.bot }
    return realDofile('bots/FunLib/aba_watcher.lua'), scene.bot, scene.watcher
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ': ' .. tostring(err), 0) end
    passed = passed + 1
    print('PASS: ' .. name)
end

test('invulnerable ready Watcher receives its hidden interaction ability', function()
    local controller, bot, watcher = reset()
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(#bot.orders == 1 and bot.orders[1].kind == 'ability')
    assert(bot.orders[1].target == watcher)
    assert(bot.watcherTarget == watcher)
end)

test('active, disabled, allied, unknown-state and invalid Watchers are skipped', function()
    local cases = {
        function(w) w.modifiers = { modifier_lamp_on = true } end,
        function(w) w.modifiers = { modifier_lamp_off = true } end,
        function(w) w.modifiers = {} end,
        function(w) w.team = 2 end,
        function(w) w.visible = false end,
        function(w) w.alive = false end,
        function(w) w.null = true end,
        function(w) w.name = '#DOTA_OutpostName_North' end,
        function(w) w.name = 'npc_dota_observer_wards' end,
        function(w) w.location.x = 601 end,
    }
    for _, modify in ipairs(cases) do
        local controller, bot, watcher = reset()
        modify(watcher)
        assert(controller.GetDesire(bot) == 0)
        assert(#bot.orders == 0)
    end
end)

test('known enemy active Watcher can be disabled', function()
    local controller, bot, watcher = reset()
    watcher.team, watcher.modifiers = 3, { modifier_lamp_on = true }
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(bot.orders[1].target == watcher)
end)

test('silence and disarm do not block a Watcher interaction', function()
    local controller, bot = reset()
    bot.silenced, bot.disarmed = true, true
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(bot.orders[1].kind == 'ability')
end)

test('missing or uncastable ability gets one bounded interaction order', function()
    for _, missing in ipairs({ true, false }) do
        local controller, bot = reset()
        if missing then bot.ability = nil else bot.ability.castable = false end
        assert(controller.GetDesire(bot) > 0)
        controller.Think(bot)
        assert(#bot.orders == 1 and bot.orders[1].kind == 'attack')
        scene.time = 31
        controller.Think(bot)
        assert(#bot.orders == 1, 'interaction order was spammed')
        scene.time = 33.1
        assert(controller.GetDesire(bot) == 0)
        controller.OnEnd(bot)
        assert(bot.orders[2].kind == 'clear')
        assert(bot.orders[2].stop == true, 'failed current order was not stopped')
        assert(bot.watcherTarget == nil)
        scene.time = 60
        assert(controller.GetDesire(bot) == 0, 'failed target retried before cooldown')
        scene.time = 79
        assert(controller.GetDesire(bot) > 0, 'failed target never became eligible again')
    end
end)

test('failed hidden ability falls back once and then releases desire', function()
    local controller, bot = reset()
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    scene.time = 30.5
    controller.Think(bot)
    assert(#bot.orders == 1)
    scene.time = 30.8
    controller.Think(bot)
    assert(#bot.orders == 2 and bot.orders[2].kind == 'attack')
    scene.time = 32
    controller.Think(bot)
    assert(#bot.orders == 2)
    scene.time = 33.1
    controller.Think(bot)
    assert(bot.orders[3].kind == 'clear')
    assert(controller.GetDesire(bot) == 0)
end)

test('an exposed ability is resolved when acting rather than cached at load', function()
    local controller, bot = reset()
    bot.ability = nil
    assert(controller.GetDesire(bot) > 0)
    bot.ability = ability()
    controller.Think(bot)
    assert(bot.orders[1].kind == 'ability')
end)

test('real channel is preserved and captured Watcher is not selected again', function()
    local controller, bot, watcher = reset()
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    bot.channel, bot.activeAbility = true, bot.ability
    scene.time = 30.2
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(#bot.orders == 1, 'channel was interrupted')
    bot.channel, bot.activeAbility = false, nil
    watcher.modifiers = { modifier_lamp_on = true }
    scene.time = 31.3
    assert(controller.GetDesire(bot) == 0)
    controller.OnEnd(bot)
    scene.time = 90
    assert(controller.GetDesire(bot) == 0, 'active neutral-team Watcher was recaptured')
end)

test('mode interruption preserves channels and unrelated spells', function()
    for _, state in ipairs({ 'channel', 'casting', 'using' }) do
        local controller, bot = reset()
        assert(controller.GetDesire(bot) > 0)
        controller.Think(bot)
        bot[state] = true
        controller.OnEnd(bot)
        assert(#bot.orders == 1, 'active spell was cleared')
        assert(bot.watcherTarget == nil)
    end
end)

test('interrupted Watcher channel is released rather than immediately recast', function()
    local controller, bot = reset()
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    bot.channel, bot.activeAbility = true, bot.ability
    assert(controller.GetDesire(bot) > 0)
    bot.channel, bot.activeAbility = false, nil
    scene.time = 30.5
    assert(controller.GetDesire(bot) == 0)
    controller.OnEnd(bot)
    scene.time = 31.6
    assert(controller.GetDesire(bot) == 0)
end)

test('approach uses Watcher range and gives up on an unreachable target', function()
    local controller, bot, watcher = reset()
    watcher.location.x = 250 -- Inside Outpost range, outside Watcher range.
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(bot.orders[1].kind == 'move')
    scene.time = 36.1
    assert(controller.GetDesire(bot) == 0)
    controller.OnEnd(bot)
    assert(bot.orders[2].kind == 'clear')
    scene.time = 50
    assert(controller.GetDesire(bot) == 0)
end)

test('runtime ability range is used for approach', function()
    local controller, bot, watcher = reset()
    bot.ability.range = 350
    watcher.location.x = 300
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(bot.orders[1].kind == 'ability')
end)

test('desire evaluation starts neither the approach timer nor a team claim', function()
    local controller, bot = reset()
    assert(controller.GetDesire(bot) > 0)
    scene.time = 100
    assert(controller.GetDesire(bot) > 0)
    assert(bot.watcherTarget == nil)
    controller.Think(bot)
    assert(bot.orders[1].kind == 'ability')
end)

test('unsafe and important behaviors keep priority over Watchers', function()
    local flags = { 'damaged', 'retreat', 'push', 'defend', 'roshan', 'tormentor', 'teamPush' }
    for _, flag in ipairs(flags) do
        local controller, bot = reset()
        scene[flag] = true
        assert(controller.GetDesire(bot) == 0, flag .. ' was interrupted')
    end
    for _, mode in ipairs({ BOT_MODE_ATTACK, BOT_MODE_ROAM, BOT_MODE_TEAM_ROAM,
        BOT_MODE_RUNE, BOT_MODE_WARD, BOT_MODE_SECRET_SHOP, BOT_MODE_DEFEND_ALLY }) do
        local controller, bot = reset()
        bot.mode = mode
        assert(controller.GetDesire(bot) == 0)
    end
    local cases = {
        function() scene.hp = 0.5 end,
        function() scene.baseEnemies = 1 end,
        function() scene.enemies = { {} } end,
        function() scene.lastSeenEnemies = { 7 } end,
        function() scene.time = -1 end,
        function() scene.bot.alive = false end,
        function() scene.bot.stunned = true end,
        function() scene.bot.queued = true end,
    }
    for _, modify in ipairs(cases) do
        local controller, bot = reset()
        modify()
        assert(controller.GetDesire(bot) == 0)
    end
end)

test('another bot respects an active Watcher claim', function()
    local first, bot, watcher = reset()
    local second = realDofile('bots/FunLib/aba_watcher.lua')
    local other = hero(1)
    scene.allies, scene.playerIDs = { bot, other }, { 0, 1 }
    assert(first.GetDesire(bot) > 0)
    first.Think(bot)
    assert(bot.watcherTarget == watcher)
    assert(second.GetDesire(other) == 0)
    first.OnEnd(bot)
    scene.time = 31.1
    assert(second.GetDesire(other) > 0)
end)

test('target is checked again before issuing an order', function()
    local controller, bot, watcher = reset()
    assert(controller.GetDesire(bot) > 0)
    watcher.null = true
    controller.Think(bot)
    assert(#bot.orders == 0)
end)

test('actual objective mode captures Watchers before any tier-2 falls', function()
    local _, bot = reset()
    -- Dota's dofile resolves extensionless script paths; stock Lua needs .lua.
    dofile = function(path) return realDofile(path .. '.lua') end
    realDofile('bots/mode_outpost_generic.lua')
    assert(GetDesire() > 0, 'Watcher was blocked by Outpost tier-2 prerequisite')
    bot.mode = BOT_MODE_OUTPOST
    Think()
    assert(bot.orders[1].kind == 'ability')
    OnEnd()
    assert(bot.orders[2].kind == 'clear')
    assert(bot.watcherTarget == nil)
    dofile = realDofile
end)

print(string.format('%d Watcher interaction tests passed', passed))
