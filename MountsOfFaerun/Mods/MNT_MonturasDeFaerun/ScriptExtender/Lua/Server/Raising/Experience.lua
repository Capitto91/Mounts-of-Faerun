-- Mounts of Faerûn, server: how a mount gains experience and goes up a level. Level 1: from petting (10, once every long
-- rest) and from food it likes (5). Level 2 or more: petting 5, food 2, enemy defeated while riding 5. When it levels up:
-- a status with text overhead and the game's effect.
MNTExperience = {}

local MOUNTS = MNTRaisingData.Mounts
local XP_THRESHOLDS = MNTRaisingData.XpThresholds
local Log = MNTCommon.Logger("Raising")
local GuidOf, ReadProperty = MNTCommon.GuidOf, MNTCommon.ReadProperty

local XP_GAIN = { [1] = { pet = 10, food = 5 }, [2] = { pet = 5, food = 2, enemy = 5 } }   -- enemies: only from level 2
-- Food it likes: words of the stats name (lower case)
local HERBIVORE_FOOD = { "vegetable", "fruit", "berry", "berries", "bread", "walnut", "nut", "horseradish", "honey", "apple",
                    "carrot", "potato", "zucchini", "cabbage", "melon", "pear", "grape", "corn", "mushroom", "fung",
                    "shroom", "cheese", "onion", "garlic", "lettuce", "pepper", "tomato", "pumpkin", "kiwi", "lemon",
                    "orange", "banana", "goodberry", "mint", "porridge", "pastry", "tart", "cookie", "scone", "bagel",
                    "baguette", "bun", "loaf", "salad", "fries", "soup_vegetable", "soup_pumpkin", "soup_tomato",
                    "soup_onion", "soup_peas", "soup_mushroom" }
local CARNIVORE_FOOD = { "meat", "chicken", "beef", "hamster", "cormorant", "haggis", "pudding", "neogi", "egg", "salmon",
                    "fish", "ham", "sausage", "boar", "rat", "bacon", "steak", "crab", "jerky", "pork", "pig", "turkey",
                    "seafood", "shrimp", "beholder", "roast", "goat", "dinner", "stew", "paella", "ration" }
local LIKED_FOOD = { herbivore = HERBIVORE_FOOD, carnivore = CARNIVORE_FOOD, omnivore = {} }
for _, word in ipairs(HERBIVORE_FOOD) do table.insert(LIKED_FOOD.omnivore, word) end
for _, word in ipairs(CARNIVORE_FOOD) do table.insert(LIKED_FOOD.omnivore, word) end
-- texts for the player: keys of MNTText (Shared/Text.lua, herramientas/textos_lua.py)
local DISLIKED_TEXT_KEYS = { herbivore = "eats_herbivore", carnivore = "eats_carnivore", omnivore = "eats_omnivore" }

--- Gives experience to a raised mount and, when it reaches another level, everything that comes with it.
---@param mountKey MNT.MountKey
---@param amount integer
---@param reason string for the log
---@return integer gained less than amount when it reaches the top
function MNTExperience.GainXp(mountKey, amount, reason)
    local savedMount = MNTRaising.savedMounts[mountKey]
    if savedMount == nil or amount <= 0 then return 0 end
    local before = savedMount.xp
    savedMount.xp = math.min(savedMount.xp + amount, XP_THRESHOLDS[#XP_THRESHOLDS])
    local level = MNTRaising.GetLevelForXp(savedMount.xp)
    Log("%s (%s): +%d experience for %s → %d (level %d)", tostring(savedMount.guid), mountKey, savedMount.xp - before, reason, savedMount.xp, level)
    if level ~= savedMount.nivel then
        savedMount.nivel = level
        if savedMount.guid then
            MNTRaising.ApplyLevel(savedMount.guid, savedMount)
            -- while it is ridden the creature is off stage: the text and the effect go over the rider (who is the
            -- mount the player sees); otherwise levelling up while riding would show nothing
            local target = savedMount.montado or savedMount.guid
            Osi.ApplyStatus(target, MNTRaisingData.LevelUpStatus, 6.0, 1, target)
            Osi.PlayEffect(target, MNTRaisingData.LevelUpEffect, "Dummy_Root", 1.0)
            Log("%s (%s) REACHES LEVEL %d (effect over %s)", savedMount.guid, mountKey, level,
                savedMount.montado and ("the rider " .. tostring(savedMount.montado)) or "the mount")
        end
        if savedMount.montado then MNTRiderAbilities.GrantAbilities(savedMount.montado, mountKey, savedMount) end
    end
    MNTRaising.Save()
    MNTRaising.BroadcastState()
    return savedMount.xp - before
end

--- Menu option "Pet": experience once every long rest.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
function MNTRaising.menuOptions.pet(character, mountKey, savedMount)
    MNTRaisingAnimations.GoAndPlay(character, savedMount.guid, savedMount.nivel <= 1 and "petCub" or "pet", function()
        if savedMount.acariciado then
            Log("%s pets %s again: no experience until the next long rest", character, mountKey)
            return
        end
        savedMount.acariciado = true
        MNTExperience.GainXp(mountKey, XP_GAIN[math.min(savedMount.nivel, 2)].pet, "petting")
    end)
end

--- Menu option "Feed": the first food it likes that the character carries.
---@param character GUIDSTRING
---@param mountKey MNT.MountKey
---@param savedMount MNT.SavedMount
function MNTRaising.menuOptions.feed(character, mountKey, savedMount)
    local diet = MOUNTS[mountKey].diet
    local hasFood = false
    local uuid, stats = MNTInventory.FindItemIn(character, function(itemUuid, itemStats)
        if not itemStats then return false end
        local category = tostring(ReadProperty(Ext.Stats.Get(itemStats), "ObjectCategory") or "")
        local lowerName = string.lower(itemStats)
        -- the game's meat is "RawMeat" (without "Food") and part of the food has no category at all
        -- (OBJ_FOOD_Ham inherits from OBJ_RawFoodIngredient): "food" in the stats name also counts
        local isFood = category:find("Food") or category:find("RawMeat") or lowerName:find("food", 1, true)
        if not isFood or category:find("Rotten") or lowerName:find("rotten", 1, true) or lowerName:find("spoiled", 1, true) then return false end
        hasFood = true
        for _, word in ipairs(LIKED_FOOD[diet]) do
            if lowerName:find(word, 1, true) then return true end
        end
        return false
    end)
    if uuid == nil then
        Log("%s carries no food that %s likes (%s; %s)", character, mountKey, diet, hasFood and "other food" or "no food at all")
        MNTRaising.ShowMessage(character, MNTText.Get(hasFood and DISLIKED_TEXT_KEYS[diet] or "no_food"))
        return
    end
    MNTRaisingAnimations.GoAndPlay(character, savedMount.guid, "feed", function()
        local template = Osi.GetTemplate(uuid)
        if template == nil then
            Log("%s gives %s (%s) to %s: the food is no longer there; nothing happens", character, stats, uuid, mountKey)
            return
        end
        Osi.TemplateRemoveFrom(template, Osi.GetInventoryOwner(uuid) or character, 1)
        Log("%s gives %s (%s) to %s: removed", character, stats, uuid, mountKey)
        MNTExperience.GainXp(mountKey, XP_GAIN[math.min(savedMount.nivel, 2)].food, "food " .. tostring(stats))
    end)
end

-- Enemy defeated by whoever rides it (level 2 or more)
Ext.Osiris.RegisterListener("KilledBy", 4, "after", function(victim, attackOwner, attacker, _)
    for mountKey, savedMount in pairs(MNTRaising.savedMounts) do
        if savedMount.montado and (GuidOf(attacker) == savedMount.montado or GuidOf(attackOwner) == savedMount.montado) and savedMount.nivel >= 2 then
            if victim ~= nil and Osi.IsPartyMember(victim, 1) == 1 then return end
            MNTExperience.GainXp(mountKey, XP_GAIN[2].enemy, "enemy defeated (" .. tostring(victim) .. ")")
            return
        end
    end
end)
