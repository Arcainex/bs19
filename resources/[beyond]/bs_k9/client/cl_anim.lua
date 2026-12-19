-- bs_k9 - dog animations and voice. Only pairs from K9.AnimSets are ever played (all checked against the dump);
-- a dict that does not load is skipped, never played, so a bad pair costs the gesture and not a broken pose.
BSK9Anim = {}
local A = BSK9Anim

local function load(dict)
    if HasAnimDictLoaded(dict) then return true end
    if not DoesAnimDictExist(dict) then return false end
    RequestAnimDict(dict)
    local untilAt = GetGameTimer() + 1500
    while not HasAnimDictLoaded(dict) and GetGameTimer() < untilAt do Wait(10) end
    return HasAnimDictLoaded(dict)
end

local function set(model)
    local entry = K9.ModelEntry(model)
    return K9.AnimSets[entry.anims] or K9.AnimSets.rottweiler
end

-- Plays one named clip of the dog's set. loop = hold it until something else tasks the dog.
function A.Play(ped, model, name, loop, ms)
    local pair = set(model)[name]
    if not pair or not ped or not DoesEntityExist(ped) or not load(pair.dict) then return false end
    TaskPlayAnim(ped, pair.dict, pair.clip, 4.0, -4.0, loop and -1 or (ms or -1), loop and 1 or 0, 0.0, false, false, false)
    return true
end

function A.Bark(ped, model)
    if not ped or not DoesEntityExist(ped) then return end
    local t = K9.Vocal.types[model] or K9.Vocal.default
    PlayAnimalVocalization(ped, t, K9.Vocal.speech)
end

-- For /k9probe: which dicts load on this build, and whether each model is in the game files.
function A.Probe()
    local out = {}
    for setName, pairs_ in pairs(K9.AnimSets) do
        for name, pair in pairs(pairs_) do
            out[#out + 1] = ('%-10s %-10s %-52s %-14s exists=%s loaded=%s'):format(setName, name, pair.dict, pair.clip,
                tostring(DoesAnimDictExist(pair.dict)), tostring(load(pair.dict)))
        end
    end
    table.sort(out)
    for _, m in ipairs(K9.Models) do
        out[#out + 1] = ('model %-16s inCdimage=%s isValid=%s'):format(m.model, tostring(IsModelInCdimage(joaat(m.model))),
            tostring(IsModelValid(joaat(m.model))))
    end
    return out
end
