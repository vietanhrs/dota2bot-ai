-- Run from the repository root: lua tests/watcher_interaction_test.lua
-- Engine orders are recorded, not assumed to succeed. Tests exercise the
-- rejected/stuck orders as well as a simulated successful engine channel.
local realDofile = dofile
local scene
local J = { Utils = {} }
local passed = 0

BOT_MODE_DESIRE_NONE, BOT_MODE_DESIRE_HIGH = 0, 0.7
BOT_ACTION_DESIRE_NONE = 0
BOT_ACTION_DESIRE_VERYLOW, BOT_ACTION_DESIRE_HIGH = 0.1, 0.7
BOT_MODE_NONE, BOT_MODE_FARM, BOT_MODE_OUTPOST = 0, 17, 26
local WATCHER_MODE = 28 -- Current engine enum; BOT_MODE_WATCHER is not exported in all builds.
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
function GetTower() if not scene.tier2Down then return {} end end
function GetHeroLastSeenInfo() return {} end
function GetTeamPlayers() return scene.playerIDs end
function GetTeamMember(index) return scene.allies[index] end
function GetUnitToUnitDistance(a, b) return math.abs(a.location.x - b.location.x) end
function RemapValClamped(value, low, high, from, to)
    local fraction = math.max(0, math.min(1, (value - low) / (high - low)))
    return from + fraction * (to - from)
end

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
    function b:GetCurrentVisionRange() return 1200 end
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
function J.Utils.IsBotThinkingMeaningfulAction() return false end
function J.GetEnemiesAroundAncient() return scene.baseEnemies or 0 end
function J.GetProperTarget() return nil end
function J.GetNumOfAliveHeroes() return 5 end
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
    package.loaded['bots/FunLib/aba_watcher'] = nil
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


local function begin()
    local controller, bot, watcher = reset()
    assert(controller.GetDesire(bot) > 0)
    controller.Think(bot)
    assert(#bot.orders == 1 and bot.orders[1].kind == 'ability')
    return controller, bot, watcher
end

local function loadMode(path)
    local env = setmetatable({ dofile = function(module) return realDofile(module .. '.lua') end }, { __index = _G })
    local chunk
    if setfenv ~= nil then
        chunk = assert(loadfile(path))
        setfenv(chunk, env)
    else
        chunk = assert(loadfile(path, 't', env))
    end
    chunk()
    return env
end

test('in-range Watcher receives one real ability order', function()
    local _, bot, watcher = begin()
    assert(bot.orders[1].target == watcher and bot.watcherTarget == watcher)
end)

test('missing or uncastable ability issues no walk or attack', function()
    for _, kind in ipairs({ 'missing', 'uncastable', 'zero-range' }) do
        local c, b = reset()
        if kind == 'missing' then b.ability = nil end
        if kind == 'uncastable' then b.ability.castable = false end
        if kind == 'zero-range' then b.ability.range = 0 end
        for _, time in ipairs({30, 40, 100, 500}) do
            scene.time = time
            assert(c.GetDesire(b) == 0)
            c.Think(b)
            assert(#b.orders == 0)
        end
    end
end)

test('unverified capture never sends a bot over to a Watcher', function()
    local c, b, w = reset()
    w.location.x = 250
    assert(c.GetDesire(b) == 0)
    c.Think(b)
    assert(#b.orders == 0)
end)

test('rejected order disables captures across time and fresh handles', function()
    local c, b = begin()
    scene.time = 30.8
    c.Think(b)
    assert(#b.orders == 1, 'attack fallback was reintroduced')
    scene.time = 31.6
    assert(c.GetDesire(b) == 0)
    c.OnEnd(b)
    assert(b.orders[2].kind == 'clear' and b.orders[2].stop and b.watcherCaptureDisabled)
    for _, time in ipairs({32, 80, 500}) do
        scene.time = time
        c = realDofile('bots/FunLib/aba_watcher.lua')
        scene.units = {unit()}
        assert(c.GetDesire(b) == 0)
        c.Think(b)
        assert(#b.orders == 2)
    end
end)

test('failure is shared with other bots and other Watchers', function()
    local c, b = begin()
    local other = hero(1)
    scene.allies, scene.playerIDs = {b, other}, {0, 1}
    scene.time = 31.6
    assert(c.GetDesire(b) == 0)
    c.OnEnd(b)
    b.alive = false
    local second = realDofile('bots/FunLib/aba_watcher.lua')
    scene.units = {unit(nil, 150)}
    assert(second.GetDesire(other) == 0 and other.watcherCaptureDisabled)
    assert(#other.orders == 0)
end)

test('Watcher channel cannot keep desire indefinitely', function()
    local c, b = begin()
    b.channel, b.activeAbility = true, b.ability
    scene.time = 30.2
    assert(c.GetDesire(b) > 0)
    c.Think(b)
    assert(#b.orders == 1, 'normal channel interrupted')
    scene.time = 33.1
    assert(c.GetDesire(b) == 0)
    assert(b.orders[2].kind == 'clear' and b.orders[2].stop and b.watcherCaptureDisabled)
end)

test('cast and using flags cannot bypass failure cleanup', function()
    for _, state in ipairs({'casting', 'using'}) do
        local c, b = begin()
        b[state], b.activeAbility = true, b.ability
        scene.time = 31.6
        c.Think(b)
        assert(b.orders[2].kind == 'clear' and b.orders[2].stop and b.watcherCaptureDisabled)
    end
end)

test('watchdog survives mode end and controller reload', function()
    local c, b = begin()
    b.channel, b.activeAbility = true, b.ability
    scene.time = 30.2
    assert(c.GetDesire(b) > 0)
    c.OnEnd(b)
    assert(#b.orders == 1)
    local watchdog = realDofile('bots/FunLib/aba_watcher.lua')
    scene.time = 33.1
    assert(watchdog.RecoverStalledInteraction(b))
    assert(b.orders[2].kind == 'clear' and b.watcherCaptureDisabled)
end)

test('watchdog handles Watcher casts started outside this controller', function()
    local c, b = reset()
    b.channel, b.activeAbility = true, b.ability
    assert(not c.RecoverStalledInteraction(b))
    scene.time = 33.1
    assert(c.RecoverStalledInteraction(b))
    assert(b.orders[1].kind == 'clear' and b.watcherCaptureDisabled)
end)

test('long hero and item channels are preserved', function()
    for _, name in ipairs({'enigma_black_hole', 'item_tpscroll'}) do
        local c, b = reset()
        b.channel = true
        b.activeAbility = {GetName = function() return name end}
        for _, time in ipairs({30, 40, 100}) do
            scene.time = time
            assert(not c.RecoverStalledInteraction(b) and #b.orders == 0)
        end
    end
end)

test('only successful channel and state change enable approaches', function()
    local c, b, w = begin()
    b.channel, b.activeAbility = true, b.ability
    scene.time = 30.2
    assert(c.GetDesire(b) > 0)
    b.channel, b.activeAbility = false, nil
    w.modifiers = {modifier_lamp_on = true}
    scene.time = 31.2
    assert(c.GetDesire(b) == 0 and b.watcherCaptureVerified and not b.watcherCaptureDisabled)
    c.OnEnd(b)
    scene.units, scene.time = {unit(nil, 450)}, 32.3
    assert(c.GetDesire(b) > 0)
    c.Think(b)
    assert(b.orders[#b.orders].kind == 'move')
end)

test('channel without capture result is treated as failure', function()
    local c, b = begin()
    b.channel, b.activeAbility = true, b.ability
    scene.time = 30.2
    assert(c.GetDesire(b) > 0)
    b.channel, b.activeAbility = false, nil
    scene.time = 31.2
    assert(c.GetDesire(b) > 0 and not b.watcherCaptureVerified)
    scene.time = 33.1
    assert(c.GetDesire(b) == 0 and b.watcherCaptureDisabled)
    c.OnEnd(b)
end)

test('unreachable verified objective has a hard approach timeout', function()
    local c, b, w = reset()
    b.watcherCaptureVerified, w.location.x = true, 450
    assert(c.GetDesire(b) > 0)
    c.Think(b)
    assert(b.orders[1].kind == 'move')
    b.stunned, scene.time = true, 34.1
    c.Think(b)
    assert(b.orders[2].kind == 'clear' and b.watcherCaptureDisabled)
end)

test('concurrent selections respect the first active claim', function()
    local c, b = reset()
    local second, other = realDofile('bots/FunLib/aba_watcher.lua'), hero(1)
    scene.allies, scene.playerIDs = {b, other}, {0, 1}
    assert(c.GetDesire(b) > 0 and second.GetDesire(other) > 0)
    c.Think(b)
    second.Think(other)
    assert(#b.orders == 1 and #other.orders == 0)
end)

test('active disabled allied unknown and invalid objectives are skipped', function()
    local cases = {
        function(w) w.modifiers = {modifier_lamp_on = true} end,
        function(w) w.modifiers = {modifier_lamp_off = true} end,
        function(w) w.modifiers = {} end,
        function(w) w.team = 2 end,
        function(w) w.visible = false end,
        function(w) w.alive = false end,
        function(w) w.null = true end,
        function(w) w.name = '#DOTA_OutpostName_North' end,
        function(w) w.name = 'npc_dota_observer_wards' end,
    }
    for _, modify in ipairs(cases) do
        local c, b, w = reset()
        modify(w)
        assert(c.GetDesire(b) == 0 and #b.orders == 0)
    end
end)

test('known enemy capture verifies only after Watcher switches off', function()
    local c, b, w = reset()
    w.team, w.modifiers = 3, {modifier_lamp_on = true}
    assert(c.GetDesire(b) > 0)
    c.Think(b)
    b.channel, b.activeAbility, scene.time = true, b.ability, 30.2
    assert(c.GetDesire(b) > 0)
    w.modifiers = {modifier_lamp_off = true}
    b.channel, b.activeAbility, scene.time = false, nil, 31.2
    assert(c.GetDesire(b) == 0 and b.watcherCaptureVerified)
end)

test('unrelated spell replacing Watcher order is preserved', function()
    local c, b = begin()
    b.channel = true
    b.activeAbility = {GetName = function() return 'item_tpscroll' end}
    c.OnEnd(b)
    assert(#b.orders == 1)
end)

test('desire evaluation starts neither timers nor claims', function()
    local c, b = reset()
    assert(c.GetDesire(b) > 0)
    scene.time = 100
    assert(c.GetDesire(b) > 0 and b.watcherTarget == nil and b.watcherInteractionDeadline == nil)
    c.Think(b)
    assert(b.orders[1].kind == 'ability')
end)

test('unsafe and important behaviors keep priority', function()
    for _, flag in ipairs({'damaged', 'retreat', 'push', 'defend', 'roshan', 'tormentor', 'teamPush'}) do
        local c, b = reset()
        scene[flag] = true
        assert(c.GetDesire(b) == 0)
    end
    for _, mode in ipairs({BOT_MODE_ATTACK, BOT_MODE_ROAM, BOT_MODE_TEAM_ROAM,
        BOT_MODE_RUNE, BOT_MODE_WARD, BOT_MODE_SECRET_SHOP, BOT_MODE_DEFEND_ALLY}) do
        local c, b = reset()
        b.mode = mode
        assert(c.GetDesire(b) == 0)
    end
end)

test('actual Watcher mode releases failure before tier-2 falls', function()
    local _, b = reset()
    local mode = loadMode('bots/mode_watcher_generic.lua')
    assert(mode.GetDesire() > 0)
    b.mode = WATCHER_MODE
    mode.Think()
    assert(b.orders[1].kind == 'ability')
    scene.time = 31.6
    assert(mode.GetDesire() == 0)
    mode.OnEnd()
    assert(b.orders[2].kind == 'clear')
    scene.time = 100
    assert(mode.GetDesire() == 0 and #b.orders == 2)
end)

test('Outpost override alone leaves the native Watcher mode free to jitter indefinitely', function()
    local c, b, w = reset()
    b.ability = nil
    w.modifiers = { modifier_watcher_state = true }
    local outpost = loadMode('bots/mode_outpost_generic.lua')
    assert(outpost.GetDesire() == 0)
    -- Reproduce the missing-override path: the native mode selects itself and
    -- issues small moves, with no ability/channel for the old watchdog to see.
    for tick = 1, 100 do
        scene.time = 30 + tick
        b.mode, b.location = WATCHER_MODE, { x = tick % 2 * 10 }
        b:Action_MoveToLocation(w:GetLocation())
        assert(not c.RecoverStalledInteraction(b))
    end
    assert(#b.orders == 100 and not b.watcherCaptureDisabled)
end)

test('native mode selection uses the new zero-desire override instead of its Watcher fallback', function()
    local _, b, w = reset()
    b.ability = nil
    w.modifiers = { modifier_watcher_state = true }
    local watcher = loadMode('bots/mode_watcher_generic.lua')
    local outpost = loadMode('bots/mode_outpost_generic.lua')
    local nativeCalls, farmCalls = 0, 0
    -- Match mode-script dispatch: missing callbacks use native behavior;
    -- explicitly returning zero opts the mode out of selection.
    local function choose(watcherOverride)
        local desire = 0.8
        if watcherOverride ~= nil and rawget(watcherOverride, 'GetDesire') ~= nil then
            desire = watcherOverride.GetDesire()
        end
        assert(outpost.GetDesire() == 0)
        if desire > 0.25 then
            nativeCalls = nativeCalls + 1
            b:Action_MoveToLocation(w:GetLocation())
        else
            b.mode = BOT_MODE_FARM
            farmCalls = farmCalls + 1
        end
    end
    for tick = 1, 100 do scene.time = 30 + tick; choose(watcher) end
    assert(nativeCalls == 0 and farmCalls == 100 and #b.orders == 0)
    choose(nil)
    assert(nativeCalls == 1, 'reproduction must detect a missing mode override')
end)

test('Watcher mode callbacks survive loading before a hero is available or alive', function()
    local _, b = reset()
    scene.bot = nil
    local mode = loadMode('bots/mode_watcher_generic.lua')
    assert(rawget(mode, 'GetDesire') ~= nil and rawget(mode, 'Think') ~= nil and rawget(mode, 'OnEnd') ~= nil)
    assert(mode.GetDesire() == 0)
    mode.Think(); mode.OnEnd()
    scene.bot = b; b.alive = false
    assert(mode.GetDesire() == 0)
    b.alive = true
    assert(mode.GetDesire() > 0)
end)

test('current unified Watcher state cannot be mistaken for a capturable or enemy-owned Watcher', function()
    local c, b, w = reset()
    for _, flags in ipairs({
        { modifier_watcher_state = true },
        { modifier_watcher_state = true, modifier_lamp_ready = true },
        { modifier_watcher_state = true, modifier_lamp_on = true },
    }) do
        w.modifiers, w.team = flags, 3
        scene.time = scene.time + 1
        assert(c.GetDesire(b) == 0)
        c.Think(b)
        assert(#b.orders == 0)
    end
end)

test('Outpost mode no longer runs a second competing Watcher controller', function()
    local _, b = reset()
    local outpost = loadMode('bots/mode_outpost_generic.lua')
    assert(outpost.GetDesire() == 0) -- tier-2 standing, even with a usable lamp ability.
    outpost.OnStart(); outpost.Think(); outpost.OnEnd()
    assert(#b.orders == 0)
end)

test('actual Outpost capture remains available after an enemy tier-2 falls', function()
    local _, b = reset()
    local outpost = unit('#DOTA_OutpostName_North', 100, {}, 3)
    function outpost:IsInvulnerable() return false end
    scene.tier2Down, scene.units = true, { outpost }
    local capture = { GetName = function() return 'ability_capture' end }
    function b:GetAbilityByName(name) if name == 'ability_capture' then return capture end end
    local mode = loadMode('bots/mode_outpost_generic.lua')
    assert(mode.GetDesire() > 0)
    mode.Think()
    assert(#b.orders == 1 and b.orders[1].kind == 'ability'
        and b.orders[1].ability == capture and b.orders[1].target == outpost)
end)

test('shared idle check recovers a busy Watcher from another mode', function()
    local _, b = reset()
    local file = assert(io.open('bots/FunLib/jmz_func.lua', 'r'))
    local source = file:read('*a')
    file:close()
    local start = assert(source:find('local botIdelStateTimeThreshold =', 1, true))
    local finish = assert(source:find('\nfunction J.AreTreesBetween', start, true))
    local compile = loadstring or load
    local check = assert(compile('local J = ...\n' .. source:sub(start, finish - 1)
        .. '\nreturn J.CheckBotIdleState'))(J)
    b.channel, b.activeAbility = true, b.ability
    assert(not check())
    scene.time = 33.1
    assert(check())
    assert(b.orders[1].kind == 'clear' and b.watcherCaptureDisabled)
end)

print(string.format('%d Watcher interaction tests passed', passed))
