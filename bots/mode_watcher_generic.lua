-- Watchers have their own engine mode (DOTA_BOT_MODE_WATCHER), independent
-- of Outposts. Defining these callbacks also suppresses the native fallback
-- when the Bot API cannot expose a safe, usable Watcher interaction.
-- Keep callbacks defined even when loaded before a live hero is available.
local Watcher = nil

local function Controller()
    if Watcher == nil then
        Watcher = dofile(GetScriptDirectory() .. '/FunLib/aba_watcher')
    end
    return Watcher
end

function GetDesire()
    local bot = GetBot()
    if bot == nil or bot:IsNull() or not bot:IsHero() or not bot:IsAlive() or bot:IsIllusion() then
        return BOT_MODE_DESIRE_NONE
    end
    return Controller().GetDesire(bot)
end

function OnStart()
end

function Think()
    local bot = GetBot()
    if bot ~= nil and not bot:IsNull() and bot:IsHero() and bot:IsAlive() and not bot:IsIllusion() then
        Controller().Think(bot)
    end
end

function OnEnd()
    local bot = GetBot()
    if Watcher ~= nil and bot ~= nil and not bot:IsNull() then
        Watcher.OnEnd(bot)
    end
end
