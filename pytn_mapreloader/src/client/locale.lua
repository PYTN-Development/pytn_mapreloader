local function readLocale(code)
    if type(code) == 'string' and code:match('^[%a][%w_%-]*$') then
        local raw = LoadResourceFile(GetCurrentResourceName(), 'locales/' .. code .. '.json')
        if raw then
            local ok, values = pcall(json.decode, raw)
            if ok and type(values) == 'table' then return values end
        end
    end
    print(('^1[%s] Cannot load locale %s. Check the language code and JSON file.^7')
        :format(GetCurrentResourceName(), tostring(code)))
    return {}
end

local english = readLocale('en')
local selected = Config.Locale == 'en' and english or readLocale(Config.Locale)

for key, value in pairs(english) do
    if type(selected[key]) ~= 'string' then
        print(('[%s] Missing translation %s in %s, using English.')
            :format(GetCurrentResourceName(), key, tostring(Config.Locale)))
        selected[key] = value
    end
end

function GetTranslations()
    return selected
end

function Translate(key, map, seconds, detail)
    local message = selected[key] or key
    return (message:gsub('{(%w+)}', { command = Config.Command, map = map, seconds = seconds, detail = detail }))
end
