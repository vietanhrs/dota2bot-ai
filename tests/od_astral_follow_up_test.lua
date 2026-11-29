-- Run from the repository root: lua tests/od_astral_follow_up_test.lua
local scene
local passed = 0
local J = {}
local PRISON = 'modifier_obsidian_destroyer_astral_imprisonment_prison'
BOT_MODE_NONE, BOT_MODE_ATTACK, BOT_MODE_ROAM, BOT_MODE_TEAM_ROAM = 0, 2, 3, 16
BOT_MODE_LANING, BOT_MODE_FARM, BOT_MODE_RETREAT, BOT_MODE_RUNE = 1, 17, 4, 7
BOT_ACTION_TYPE_MOVE_TO, DAMAGE_TYPE_PHYSICAL = 1, 1

local function distance(a, b)
    return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2)
end
function DotaTime() return scene.time end
function GetScriptDirectory() return 'bots' end
function GetLocationToLocationDistance(a, b) return distance(a, b) end
function GetUnitToLocationDistance(a, b) return distance(a.location, b) end
function GetUnitToUnitDistance(a, b) return distance(a.location, b.location) end
function IsLocationPassable() return not scene.blocked end

local function unit(x, team, hero)
    local u = {location = {x=x, y=0}, team=team, hero=hero, visible=true, alive=true, null=false}
    function u:IsNull() return self.null end
    function u:IsAlive() return self.alive end
    function u:IsHero() return self.hero end
    function u:GetTeam() return self.team end
    function u:CanBeSeen() return self.visible end
    function u:GetLocation()
        assert(self.visible, 'hidden unit location was queried')
        return self.location
    end
    function u:HasModifier(name) return name == PRISON and self.imprisoned end
    function u:GetAttackRange() return self.range or 450 end
    return u
end

function J.CanNotUseAction(b) return b.busy or b.stunned or not b.alive end
function J.CanNotUseAbility(b) return J.CanNotUseAction(b) or b.silenced end
function J.IsRetreating(b) return b.mode == BOT_MODE_RETREAT end
function J.GetHP() return scene.hp end
function J.GetEnemiesNearLoc() return scene.enemies end
function J.GetAlliesNearLoc() return scene.allies end
function J.IsSuspiciousIllusion(u) return u.illusion == true end
function J.GetEscapeLoc() return {x=-5000, y=0} end
function J.IsInLaningPhase() return scene.laning end
function J.GetModifierTime() return math.max(0, scene.prisonEnd - scene.time) end
function J.IsValid(u) return u ~= nil and not u.null and u.alive and u.visible end
function J.CanBeAttacked(u) return J.IsValid(u) and not u.imprisoned end
function J.WillKillTarget(u) return u.killable == true end
function J.GetAttackProDelayTime() return 0.4 end
function J.VectorTowards(a,b,n)
    local d = distance(a,b)
    return {x=a.x+(b.x-a.x)*n/d, y=a.y+(b.y-a.y)*n/d}
end
function J.VectorAway(a,b,n) return J.VectorTowards(a,b,-n) end
package.loaded['bots/FunLib/jmz_func'] = J

local function reset()
    scene = {time=0, prisonEnd=4.3, hp=1, enemies={}, allies={}, creeps={}, towers={}, laning=false}
    local b, enemy = unit(0,2,true), unit(100,3,true)
    b.mode, b.target, b.attackTarget, b.orders = BOT_MODE_ATTACK, enemy, enemy, {}
    function b:GetTarget() return self.target end
    function b:SetTarget(target) self.target = target end
    function b:GetAttackTarget() return self.attackTarget end
    function b:GetActiveMode() return self.mode end
    function b:GetCurrentActionType() return BOT_ACTION_TYPE_MOVE_TO end
    function b:GetNearbyLaneCreeps() return scene.creeps end
    function b:GetNearbyTowers() return scene.towers end
    function b:GetAttackDamage() return 70 end
    function b:WasRecentlyDamagedByAnyHero() return scene.damaged end
    function b:WasRecentlyDamagedByTower() return scene.towerDamage end
    function b:Action_MoveToLocation(location) self.orders[#self.orders+1] = {kind='move', location=location} end
    function b:Action_AttackUnit(target) self.orders[#self.orders+1] = {kind='attack', target=target} end
    function b:Action_ClearActions(stop) self.orders[#self.orders+1] = {kind='clear', stop=stop} end
    function b:Action_UseAbility(ability) self.orders[#self.orders+1] = {kind='ability', ability=ability} end
    function b:Action_UseAbilityOnLocation() error('offensive spell took priority over escape') end
    function b:Action_UseAbilityOnEntity() error('unexpected offensive unit cast') end
    function b:GetLevel() return 10 end
    scene.allies = {b}
    local ability = {GetSpecialValueFloat=function() return 4 end, GetCastPoint=function() return 0.3 end}
    local follow = dofile('bots/FunLib/aba_od_astral.lua')
    follow.OnCast(b,enemy,ability)
    enemy.imprisoned, scene.time = true, 1
    return follow,b,enemy,ability
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ': ' .. tostring(err), 0) end
    passed = passed+1
    print('PASS: '..name)
end

test('close OD backs up to the outer attack range', function()
    local f,b,e = reset()
    local action,location = f.Consider(b)
    assert(action=='space' and math.abs(distance(location,e.location)-375)<0.01)
    f.Execute(b,action,location)
    assert(b.orders[1].kind=='move' and b.target==nil)
end)

test('already spaced OD releases the stale chase without moving closer', function()
    local f,b,e = reset()
    e.location.x=375
    local action = f.Consider(b)
    assert(action=='release')
    f.Execute(b,action)
    assert(b.orders[1].kind=='clear' and b.orders[1].stop and b.target==nil)
    -- Native attack movement may expose neither target handle while banished.
    b.attackTarget=nil
    assert(f.Consider(b)=='release')
end)

test('safe combat approach stops within attack range instead of at the prison', function()
    local f,b,e = reset()
    e.location.x=650
    local action,location = f.Consider(b)
    assert(action=='space' and math.abs(distance(location,e.location)-375)<0.01)
    assert(location.x~=e.location.x)
end)

test('low health and outnumbered OD escape before positioning or farming', function()
    for _, danger in ipairs({'lowhp','numbers','damage','tower'}) do
        local f,b = reset()
        if danger=='lowhp' then scene.hp=0.3 end
        if danger=='numbers' then scene.enemies={unit(500,3,true)} end
        if danger=='damage' then scene.hp,scene.damaged=0.5,true end
        if danger=='tower' then scene.towerDamage=true end
        local action,location=f.Consider(b)
        assert(action=='retreat' and location.x<0)
    end
end)

test('existing retreat mode keeps its own escape order', function()
    local f,b = reset()
    b.mode,scene.hp=BOT_MODE_RETREAT,0.2
    assert(f.Consider(b)==nil and #b.orders==0)
end)

test('lane last-hit takes precedence over waiting beside the prisoner', function()
    local f,b = reset()
    local creep=unit(300,3,false)
    creep.killable,scene.laning=true,true
    scene.creeps={creep}
    local action,target=f.Consider(b)
    assert(action=='last_hit' and target==creep)
    f.Execute(b,action,target)
    assert(b.orders[1].kind=='attack' and b.orders[1].target==creep and b.target==creep)
end)

test('lane follow-up does not chase the prison or an out-of-range last-hit', function()
    local f,b,e = reset()
    e.location.x,scene.laning=650,true
    local creep=unit(700,3,false)
    creep.killable=true
    scene.creeps={creep}
    assert(f.Consider(b)=='release')
end)

test('other attack targets and objective modes are preserved', function()
    local f,b = reset()
    b.target,b.attackTarget=unit(200,3,true),nil
    assert(f.Consider(b)==nil)
    b.target=unit(200,3,false)
    assert(f.Consider(b)==nil)
    for _, mode in ipairs({BOT_MODE_FARM,BOT_MODE_RUNE,8,11,23}) do
        f,b=reset()
        b.mode=mode
        assert(f.Consider(b)==nil)
    end
end)

test('hidden prison uses cached location and ends on its runtime deadline', function()
    local f,b,e = reset()
    e.visible=false
    assert(f.Consider(b)=='space')
    scene.time=4.4
    assert(f.Consider(b)==nil and b.odAstral==nil)
end)

test('blocked cast early release death and null handles clear the follow-up', function()
    for _, reason in ipairs({'blocked','released','dead','null'}) do
        local f,b,e = reset()
        if reason=='blocked' or reason=='released' then e.imprisoned=false end
        if reason=='dead' then e.alive=false end
        if reason=='null' then e.null=true end
        assert(f.Consider(b)==nil and b.odAstral==nil)
    end
end)

test('allied saves create no enemy-following context', function()
    local f,b,e,a = reset()
    b.odAstral=nil
    e.team=2
    f.OnCast(b,e,a)
    assert(b.odAstral==nil and f.Consider(b)==nil)
end)

test('spacing avoids impassable terrain and enemy tower range', function()
    local f,b = reset()
    scene.blocked=true
    assert(f.Consider(b)=='release')
    scene.blocked=false
    local tower=unit(-250,3,false)
    tower.range=700
    scene.towers={tower}
    assert(f.Consider(b)=='release')
end)

test('zero-distance prison has a defined escape direction', function()
    local f,b,e = reset()
    e.location.x=0
    local action,location=f.Consider(b)
    assert(action=='space' and location.x<0 and location.x==location.x)
end)

test('casting channeling and stun orders are not interrupted', function()
    local f,b = reset()
    b.busy=true
    assert(f.Consider(b)==nil)
    b.busy,b.stunned=false,true
    assert(f.Consider(b)==nil)
end)

test('actual hero ability callback escapes while silenced and preserves its barrier', function()
    local f,b=reset()
    scene.hp,b.silenced=0.3,true
    local file=assert(io.open('bots/BotLib/hero_obsidian_destroyer.lua','r'))
    local source=file:read('*a')
    file:close()
    local start=assert(source:find('function X.SkillsComplement()',1,true))
    local finish=assert(source:find('\nfunction X.ConsiderArcaneOrb',start,true))
    local compile=loadstring or load
    local X={ConsiderObjurgation=function() return scene.barrier and 1 or 0 end}
    local arcane={IsTrained=function() return false end}
    local shield={}
    local callback=assert(compile('local X,bot,J,AstralFollowUp,ArcaneOrb,Objurgation=...\n'
        ..source:sub(start,finish-1)..'\nreturn X.SkillsComplement'))(X,b,J,f,arcane,shield)
    callback()
    assert(b.orders[1].kind=='move')
    b.orders,b.silenced,scene.barrier={},false,true
    callback()
    assert(b.orders[1].kind=='ability' and b.orders[1].ability==shield)
end)

print(string.format('%d OD Astral follow-up tests passed',passed))
