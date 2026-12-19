-- Glove drawables include a sleeve mesh. Select the ungloved form of that
-- sleeve using the source collection's local index so later DLCs and addon
-- clothing cannot be mistaken for an older stock glove.
local maleSleeves = {0, 1, 2, 4, 5, 6, 8, 11, 12, 14, 15}
local femaleSleeves = {0, 1, 2, 3, 4, 5, 6, 7, 9, 11, 12, 14, 15}

local function bareSleeve(ped, female)
    local collection = GetPedDrawableVariationCollectionName(ped, 3)
    if not collection then return end
    collection = collection:lower()
    local index = GetPedDrawableVariationCollectionLocalIndex(ped, 3)
    if index < 0 then return end

    local sleeves = female and femaleSleeves or maleSleeves
    local sex = female and 'female' or 'male'
    local prefix = female and 'mp_f_' or 'mp_m_'
    local short = female and 3 or 4
    if collection == sex .. '_heist' then
        if index < #sleeves * 7 then return sleeves[index % #sleeves + 1] end
        if index == #sleeves * 7 then return short end
    elseif collection == prefix .. 'january2016' then
        return sleeves[index + 1]
    elseif collection == sex .. '_freemode_pilot' or collection == prefix .. 'htb_01'
        or collection == prefix .. 'xmas_03' then
        if index == 0 then return short end
    elseif collection == sex .. '_freemode_mplts' or collection == prefix .. 'stunt_01' then
        if index < 2 then return short end
    elseif collection == prefix .. 'christmas2018' then
        if index >= 1 and index <= 3 then return short end
    elseif collection == 'female_freemode_valentines' and index == 0 then
        return 11
    elseif collection == prefix .. 'bikerdlc_01' and index >= 3 and index <= 23 then
        return GetPedDrawableGlobalIndexFromCollection(ped, 3, collection, math.floor((index - 3) / 7))
    elseif collection == 'mp_f_importexport_01' and index < 16 and index % 8 ~= 0 then
        return GetPedDrawableGlobalIndexFromCollection(ped, 3, collection, index < 8 and 0 or 8)
    elseif collection == prefix .. 'gunrunning_01' then
        if index < 2 then return 15 end
        local groupSize = female and 16 or 13
        if female and (index == 34 or index == 35) then
            return GetPedDrawableGlobalIndexFromCollection(ped, 3, 'mp_f_importexport_01', 8)
        end
        if index >= 2 + groupSize * 2 then return end
        local variant = (index - 2) % groupSize
        if variant < #sleeves - 1 then return sleeves[variant + 1] end
        local biker = variant - (#sleeves - 1)
        if biker < 3 then
            return GetPedDrawableGlobalIndexFromCollection(ped, 3, prefix .. 'bikerdlc_01', biker)
        end
        return GetPedDrawableGlobalIndexFromCollection(ped, 3, 'mp_f_importexport_01', 0)
    end
end

-- The wheel owns snapshots and restoration. Return a complete validated plan
-- before it changes any component, including the arms shared by gloves and tops.
function BS.WardrobeOffComponents(itemId, ped)
    local model = GetEntityModel(ped)
    local female = model == joaat('mp_f_freemode_01')
    if not female and model ~= joaat('mp_m_freemode_01') then return end
    local pieces
    if itemId == 'coat' then
        if GetPedDrawableVariation(ped, 11) == 15 then return end
        -- BS19's core and trader use the same bare upper-body set.
        pieces = {
            {slot = 11, drawable = 15}, {slot = 8, drawable = 15},
            {slot = 3, drawable = 15}, {slot = 10, drawable = 0},
        }
    elseif itemId == 'gloves' then
        local bare = bareSleeve(ped, female)
        if not bare or bare < 0 then return end
        pieces = {{slot = 3, drawable = bare}}
    else
        return
    end
    for _, piece in ipairs(pieces) do
        piece.texture, piece.palette = 0, 0
        if not IsPedComponentVariationValid(ped, piece.slot, piece.drawable, piece.texture) then return end
    end
    return pieces
end
