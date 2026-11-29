-- Run from the repository root: lua tests/vietnamese_localization_test.lua
local config
local passed = 0
local compile = loadstring or load

function GetScriptDirectory() return 'bots' end
function RandomInt(first) return first end

local function loadLocale(locale, enabled)
    config = { Enable = enabled ~= false, Localization = locale,
        Allow_Trash_Talk = true, Trash_Talk_Level = 2 }
    package.loaded['bots.FunLib.custom_loader'] = config
    package.loaded['bots/FunLib/custom_loader'] = config
    local localization = dofile('bots/FunLib/localization.lua')
    package.loaded['bots/FunLib/localization'] = localization
    return localization
end

local function catalog(localization)
    for index = 1, 20 do
        local name, value = debug.getupvalue(localization.Get, index)
        if name == 'Localization' then return value end
        if name == nil then break end
    end
    error('localization catalog not found')
end

local function readFunction(path, name)
    local file = assert(io.open(path, 'r'))
    local source = file:read('*a')
    file:close()
    local start = assert(source:find('function ' .. name .. '(', 1, true))
    local finish = assert(source:find('\nend', start, true))
    return source:sub(start, finish + 3)
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ': ' .. tostring(err), 0) end
    passed = passed + 1
    print('PASS: ' .. name)
end

test('fork defaults to Vietnamese and loads it at startup', function()
    local defaults = dofile('bots/Customize/general.lua')
    assert(defaults.Enable and defaults.Localization == 'vi')
    local localization = loadLocale(defaults.Localization)
    assert(localization.Supported('vi') and localization.GetLocale() == 'vi')
    assert(localization.Get('say_assemble')[1] == 'Mình đang tới!')
end)

test('every English message has a Vietnamese translation with matching structure', function()
    local localization = loadLocale('vi')
    local translations = catalog(localization)
    local count = 0
    local function check(english, vietnamese, key)
        assert(type(english) == type(vietnamese), key .. ': missing or wrong type')
        if type(english) == 'table' then
            assert(#vietnamese > 0, key .. ': empty message list')
            if key == 'fretbots_wel_msgs' then
                assert(#english == #vietnamese, 'missing colored welcome message')
                for i, pair in ipairs(vietnamese) do
                    assert(pair[1] == english[i][1], 'welcome color changed')
                    assert(type(pair[2]) == 'string' and #pair[2] > 0)
                end
            else
                for _, message in ipairs(vietnamese) do
                    assert(type(message) == 'string' and #message > 0, key .. ': invalid message')
                end
            end
        else
            assert(#vietnamese > 0, key .. ': empty translation')
            local function formats(message)
                local result = {}
                for placeholder in message:gmatch('%%[ds]') do
                    result[#result + 1] = placeholder
                end
                return table.concat(result)
            end
            assert(formats(english) == formats(vietnamese), key .. ': format placeholders changed')
        end
    end
    for key, english in pairs(translations.en) do
        check(english, translations.vi[key], key)
        assert(localization.Get(key) == translations.vi[key], key .. ': fell back to English')
        count = count + 1
    end
    assert(count > 50, 'catalog coverage unexpectedly incomplete')
    print('Checked ' .. count .. ' translated message keys')
end)

test('all original languages still work and new messages fall back to English', function()
    for _, locale in ipairs({ 'en', 'zh', 'ru', 'ja' }) do
        local localization = loadLocale(locale)
        assert(localization.GetLocale() == locale and localization.Supported(locale))
        assert(type(localization.Get('say_assemble')[1]) == 'string')
        assert(localization.Get('welcome_msgs')[5]:find('!sp vi', 1, true))
        assert(string.format(localization.Get('locale_selected'), 'vi'):find('vi', 1, true))
    end
    assert(loadLocale('unsupported').GetLocale() == 'en')
    assert(loadLocale('vi', false).GetLocale() == 'en')
end)

test('locale selection normalizes case and rejects missing or unsupported codes', function()
    local localization = loadLocale('en')
    assert(localization.SetLocale(' VI '))
    assert(localization.GetLocale() == 'vi' and config.Localization == 'vi')
    for _, value in ipairs({ '', ' ', 'vn', 'unsupported', 'vi extra', '!sp vi' }) do
        assert(not localization.SetLocale(value))
        assert(localization.GetLocale() == 'vi')
    end
    assert(not localization.SetLocale(nil) and not localization.SetLocale(42))
    assert(localization.SetLocale('en') and localization.GetLocale() == 'en')
end)

test('language command matching is exact and malformed commands are safe', function()
    local localization = loadLocale('en')
    for _, text in ipairs({ '!sp vi', ' !SP VI ', '!speak vi', '!speak\tvi' }) do
        local handled, locale = localization.ParseLanguageCommand(text)
        assert(handled and localization.SetLocale(locale))
        assert(localization.GetLocale() == 'vi')
    end
    for _, text in ipairs({ '!sp', '!speak', '!sp ', '!sp unsupported', '!sp vi extra' }) do
        local handled, locale = localization.ParseLanguageCommand(text)
        assert(handled and not localization.SetLocale(locale))
    end
    for _, text in ipairs({ 'try !sp vi', '!spam vi', '!speakvi', 'chào bạn', '' }) do
        assert(not localization.ParseLanguageCommand(text))
    end
    assert(not localization.ParseLanguageCommand(nil))
end)

test('actual chat replies and stop messages use Vietnamese and respect chat settings', function()
    loadLocale('vi')
    local chat = dofile('bots/FunLib/aba_chat.lua')
    assert(chat.GetReplyString('xin chào', false) == 'Gì thế bạn?')
    assert(chat.GetStopReplyString() == 'Mình đang bận, lát nói tiếp nhé!')
    config.Allow_Trash_Talk = false
    assert(chat.GetReplyString('xin chào', false) == nil)
end)

test('actual in-game callback accepts allied language commands without nil errors', function()
    local localization = loadLocale('en')
    local J = { Role = {} }
    function J.Role.IsAllyMemberID(id) return id == 0 end
    function IsPlayerBot(id) return id == 2 end
    local source = readFunction('bots/ability_item_usage_generic.lua', 'X.SetReplyHumanTime')
    local callback = assert(compile('local Localization, J = ...; local X = {}\n'
        .. source .. '\nreturn X.SetReplyHumanTime'))(localization, J)
    callback({ string = '!sp vi', player_id = 0 })
    assert(localization.GetLocale() == 'vi')
    callback({ string = '!sp', player_id = 0 })
    callback({ string = '!sp unsupported', player_id = 0 })
    callback({ string = '!sp en', player_id = 1 })
    callback({ string = '!sp en', player_id = 2 })
    assert(localization.GetLocale() == 'vi', 'enemy or bot changed ally language')
    callback({ string = '!speak en', player_id = 0 })
    assert(localization.GetLocale() == 'en')
end)

test('hero-selection language setter uses validation and Vietnamese confirmation', function()
    local localization = loadLocale('en')
    local source = readFunction('bots/hero_selection.lua', 'HandleLocaleSetting')
    local handler = assert(compile('local Localization = ...\n' .. source
        .. '\nreturn HandleLocaleSetting'))(localization)
    handler('vi')
    assert(localization.GetLocale() == 'vi')
    handler(nil)
    handler('unsupported')
    assert(localization.GetLocale() == 'vi')
end)

test('FretBots language commands preserve difficulty and use translated messages', function()
    local localization = loadLocale('en')
    local prints, casterUpdates = {}, 0
    local utilities = {}
    function utilities:Print(message) prints[#prints + 1] = message end
    function utilities:UpdateCasterLocale() casterUpdates = casterUpdates + 1 end
    -- Any accidental difficulty reset fails this test.
    DynamicDifficulty = { Reset = function() error('language command reset difficulty') end }
    local path = 'bots/FretBots/Settings.lua'
    local source = 'local Localization, Utilities = ...; local Settings = {}; local selectLocale\n'
        .. readFunction(path, 'Settings:ApplyLocale') .. '\n'
        .. readFunction(path, 'Settings:DoLocale') .. '\nreturn Settings'
    local settings = assert(compile(source))(localization, utilities)
    settings:DoLocale({ 'sp', 'vi' })
    assert(localization.GetLocale() == 'vi')
    assert(prints[1] == 'Đã chọn ngôn ngữ: vi' and casterUpdates == 1)
    settings:DoLocale({ 'sp' })
    settings:DoLocale({ 'sp', 'unsupported' })
    assert(localization.GetLocale() == 'vi' and casterUpdates == 1)
end)

print(string.format('%d Vietnamese localization tests passed', passed))
