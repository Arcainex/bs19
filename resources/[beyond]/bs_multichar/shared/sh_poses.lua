-- bs_multichar - survivor poses, resolved from the bs_emotes catalogue (loaded into this resource by the manifest).
-- Shared: the client plays them, the server validates a saved id against the same list.

MulticharPoses = { list = {}, byId = {} }

local function findEmote(id)
    -- Emotes is the global bs_emotes' config defines; the manifest loads that file into this resource.
    local E = _ENV['Emotes']
    if type(E) ~= 'table' or type(E.List) ~= 'table' then return nil end
    for _, group in ipairs(E.List) do
        for _, item in ipairs(type(group.items) == 'table' and group.items or {}) do
            if item.id == id then return item end
        end
    end
    return nil
end

-- Built on every config load. Anything that is not a plain clip (prop, scenario, no dict) is dropped with one
-- console line, so a catalogue edit can never put an unplayable pose on the screen.
function MulticharPoses.Build()
    local cfg = Multichar.Poses or {}
    local list, byId = {}, {}
    for _, p in ipairs(type(cfg.list) == 'table' and cfg.list or {}) do
        if type(p) == 'table' and type(p.id) == 'string' and not byId[p.id] then
            local e = findEmote(p.emote)
            if e and type(e.dict) == 'string' and type(e.clip) == 'string' and not e.scenario and not e.prop then
                local pose = { id = p.id, emote = p.emote, group = p.group or 'stance', dict = e.dict, clip = e.clip,
                               upper = e.upper == true, label = e.label or p.id }
                list[#list + 1] = pose
                byId[p.id] = pose
            else
                print(('^3[BeyondSurvival]^7 (multichar) pose "%s" skipped: bs_emotes "%s" is not a plain clip')
                    :format(tostring(p.id), tostring(p.emote)))
            end
        end
    end
    MulticharPoses.list, MulticharPoses.byId = list, byId
end

function MulticharPoses.Enabled()
    return (Multichar.Poses or {}).enabled ~= false and #MulticharPoses.list > 0
end

function MulticharPoses.DefaultId()
    local id = (Multichar.Poses or {}).default
    if id and MulticharPoses.byId[id] then return id end
    return MulticharPoses.list[1] and MulticharPoses.list[1].id or nil
end

-- A saved id that is no longer in the list falls back to the default.
function MulticharPoses.Resolve(id)
    return (id and MulticharPoses.byId[id]) or MulticharPoses.byId[MulticharPoses.DefaultId() or ''] or nil
end

function MulticharPoses.Valid(id)
    return type(id) == 'string' and MulticharPoses.byId[id] ~= nil
end

-- The list the NUI needs: ids, groups and an English fallback label (the page translates pose.<id>).
function MulticharPoses.ForUi()
    local out = {}
    for _, p in ipairs(MulticharPoses.list) do out[#out + 1] = { id = p.id, group = p.group, label = p.label } end
    return out
end

MulticharPoses.Build()
if AddEventHandler then
    AddEventHandler('bs_config:changed:bs_multichar', function() MulticharPoses.Build() end)
end
