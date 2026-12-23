-- Tonga-Loadout: Offline Company backend for TONGA local servers.
-- Companion bot plugin: MarneBF/Tonga-Bots (https://github.com/MarneBF/Tonga-Bots).
-- Tonga-Bots creator and lead developer: xOnlyFadi. Contributor: dm_tomhe (DmTomHL).
-- Platform: MARNE Project / TONGA. See the repository README for credits.
-- Features:
--   1. Per-faction/kit persistent weapon, optic/sight, weapon skin, character & per-slot clothing presets (data/preset.txt)
--   2. Hot-reload of data/preset.txt (ready for external Offline Company GUI panel)
--   3. Runtime catalog export (data/company_catalog.json) with all loaded kits, weapons, characters, MeshSlot clothing & sights
--   4. Persistent human weapon kill / headshot / mastery tracker (data/mastery.txt)
-- Does not touch Tonga-Bots or official EA servers. Remove "Tonga-Loadout" from plugins\modlist.txt to disable.

local Catalog = require("Catalog")

local PRESET_FILE = "preset.txt"
local SYNC_TRIGGER_FILE = "sync_trigger.txt"
local SYNC_LOG_FILE = "sync_log.txt"
local MASTERY_FILE = "mastery.txt"
local DAMAGE_RULES_FILE = "damage_rules.txt"
local DAMAGE_LOG_FILE = "damage_log.txt"
local CATALOG_EXPORT_FILE = "company_catalog.json"
local STATUS_FILE = "status.txt"
local VEH_DEPLOY_FILE = "veh_deploy.txt"
local DUMP_FILE = "dump.txt"
local SIGHTS_FILE = "sights.txt"
local OUTFITS_FILE = "outfits.txt"

-- Look up only the crew role being requested. Keep the faction fallback
-- order stable when the level exposes more than one crew kit.
local CREW_NATIONS = { "GER", "UK", "JPN", "USPacific" }

local function selectCrewKit(player, bundle)
    local role = bundle:lower():find("airplane", 1, true) and "Pilot" or "Tanker"
    for _, nation in ipairs(CREW_NATIONS) do
        local path = "Gameplay/Kits/" .. nation .. role
        local ok, accepted = pcall(function()
            local asset = ResourceManager:SearchForDataContainer(path)
            if not asset then return false end
            local kit = VeniceSoldierCustomizationAsset(asset)
            -- Some TONGA builds return nil on success. Only false rejects a kit.
            return player:SelectUnlockAssets(kit, {}, {}) ~= false
        end)
        if ok and accepted then return true end
    end
    return false
end

local SLOT_ENUM = {
    [0] = WeaponSlot.WeaponSlot_0,
    [1] = WeaponSlot.WeaponSlot_1,
    [2] = WeaponSlot.WeaponSlot_2,
    [3] = WeaponSlot.WeaponSlot_3,
    [4] = WeaponSlot.WeaponSlot_4,
    [5] = WeaponSlot.WeaponSlot_5,
    [6] = WeaponSlot.WeaponSlot_6,
    [7] = WeaponSlot.WeaponSlot_7,
}

local SIGHT_ALIASES = {
    ["6x"] = { "longscope", "zf39" },
    ["3x"] = { "mediumscope", "zf4", "zf41" },
    ["1x"] = { "reflex", "nydar", "lense", "lens", "lattey" },
    ["dot"] = { "reflex", "nydar", "lense", "lens" },
    ["red"] = { "reflex", "nydar", "lense", "lens" },
    ["iron"] = { "rearsight", "frontsight" },
    ["aa"] = { "aperture", "diopter", "aa_sight" },
}

-- Catalog order is visible to the desktop client. Each role family
-- has two base kits, one Dakar kit and two secondary combat roles.
local function buildCatalogPaths()
    local paths = {}
    local function addFamily(stem, pacific)
        local base = "Gameplay/Kits/CombatRoles/" .. stem .. "_Base"
        local secondary = base .. "_CombatRole2"
        paths[#paths + 1] = base
        paths[#paths + 1] = base .. pacific
        paths[#paths + 1] = base .. "_Dakar"
        paths[#paths + 1] = secondary
        paths[#paths + 1] = secondary .. pacific
    end
    addFamily("AlliedAssault", "_US")
    addFamily("AlliedMedic", "_US")
    addFamily("AlliedSupport", "_US")
    addFamily("AlliedRecon", "_US")
    addFamily("AxisAssault", "_JPN")
    addFamily("AxisMedic", "_JPN")
    addFamily("AxisSupport", "_JPN")
    addFamily("AxisRecon", "_JPN")
    return paths
end

local catalogPaths = buildCatalogPaths()

-- presets[playerName][kitKey] = { weapons = { [slot] = assetName }, sight = rel, skin = skinKey, char = idx, outfits = { [meshSlotIdx] = itemIdx } }
local presets = {}
-- vehiclePresets[playerName][vehId] = { "tok1", "tok2", ... }
local vehiclePresets = {}
-- pendingVehDeploy[playerName] = { player, spawner, bundle, tokens, waited, vehId }
local pendingVehDeploy = {}
-- mastery[playerName][weaponName] = { kills = n, headshots = n }
local mastery = {}

local lastSoldierRef = {}
local wasAlive = {}
local pendingSpawnApply = {}
local appliedVisualKey = {}
local syncLogLines = {}
local spawnApplyCount = 0
local recentKills = {}
local checkTimer = 0.0
local pollTimer = 0.0
local statusTimer = 0.0
local simClock = 0.0
local lastPresetRaw = ""
local lastDamageRulesRaw = ""
local lastStatusRaw = ""
local syncCount = 0
local levelExported = false
local humanTeamId = 0
local damageLogLines = {}
local damageLogDirty = false
local damageLogTimer = 0.0
local damageRules = {
    enabled = false,
    scope = "human",
    globalMult = 1.0,
    incomingMult = 1.0,
    cats = {},
    weps = {},
    wepCatMap = {},
}

local function reply(player, msg)
    if player then
        pcall(function()
            player:SendMessage("[离线连队] " .. tostring(msg))
        end)
    end
end

local function logSync(msg)
    local line = string.format("[t=%.1f] %s", simClock or 0, tostring(msg))
    table.insert(syncLogLines, line)
    if #syncLogLines > 80 then
        table.remove(syncLogLines, 1)
    end
    pcall(function()
        File:Write(SYNC_LOG_FILE, table.concat(syncLogLines, "\n") .. "\n")
    end)
end

local function shortName(full)
    if not full then
        return "?"
    end
    local s = tostring(full)
    return s:match("[^/]+$") or s
end

local function safeGet(obj, key)
    if obj == nil then
        return nil
    end
    local ok, val = pcall(function()
        return obj[key]
    end)
    return ok and val or nil
end

local function safeType(obj)
    local ti = safeGet(obj, "typeInfo")
    local name = safeGet(ti, "name")
    return name and tostring(name) or type(obj)
end

local function castAsset(obj)
    if not obj then
        return nil
    end
    local tname = safeType(obj)
    if tname and _G[tname] then
        local ok, casted = pcall(function()
            return _G[tname](obj)
        end)
        if ok and casted then
            return casted
        end
    end
    for _, fallback in ipairs({
        "VisualUnlockAsset",
        "VisualUnlockSkinAsset",
        "VisualUnlockRootAsset",
        "BFUnlockAsset",
        "UnlockAsset",
        "UnlockAssetBase",
        "SoldierWeaponUnlockAsset",
        "CharacterCustomizationAsset",
        "Asset",
    }) do
        local ok, matched = pcall(function()
            return obj:Is(fallback)
        end)
        if ok and matched and _G[fallback] then
            local ok2, casted = pcall(function()
                return _G[fallback](obj)
            end)
            if ok2 and casted then
                return casted
            end
        end
    end
    return obj
end

local function assetName(obj)
    if not obj then
        return ""
    end
    local direct = safeGet(obj, "Name")
    if direct and tostring(direct) ~= "" then
        return tostring(direct)
    end
    local casted = castAsset(obj)
    local cname = safeGet(casted, "Name")
    if cname and tostring(cname) ~= "" then
        return tostring(cname)
    end
    return ""
end

local function isHuman(player)
    if not player then
        return false
    end
    local oid = safeGet(player, "onlineId")
    return oid ~= nil and oid ~= 0
end

local function getKit(player)
    local raw = safeGet(player, "selectedKit")
    if not raw then
        return nil, nil
    end
    local ok, isKit = pcall(function()
        return raw:Is("VeniceSoldierCustomizationAsset")
    end)
    if ok and isKit then
        local kit = VeniceSoldierCustomizationAsset(raw)
        return kit, tostring(safeGet(kit, "Name") or "")
    end
    return nil, nil
end

local function kitShortKey(kitName)
    if not kitName or kitName == "" then
        return "*"
    end
    return shortName(kitName)
end

local function isUsableWeaponName(name)
    if not name or name == "" then
        return false
    end
    if name:find("Z_Obsolete", 1, true) or name:find("/BF1_", 1, true) then
        return false
    end
    return not shortName(name):find("^No")
end

local function getSlotWeapons(kit, slot)
    local out = {}
    local parts = safeGet(safeGet(kit, "WeaponTable"), "UnlockParts")
    local unlocks = safeGet(parts and parts[slot + 1], "SelectableUnlocks")
    if not unlocks then
        return out
    end
    pcall(function()
        for _, unlock in ipairs(unlocks) do
            local isW = false
            pcall(function()
                isW = unlock:Is("SoldierWeaponUnlockAsset")
            end)
            if isW then
                local w = SoldierWeaponUnlockAsset(unlock)
                local wname = tostring(safeGet(w, "Name") or "")
                if isUsableWeaponName(wname) then
                    table.insert(out, { index = #out + 1, name = wname, asset = w })
                end
            end
        end
    end)
    return out
end

local function weaponCatalogInfo(weaponName)
    if not weaponName then
        return nil, nil, nil
    end
    local folder = tostring(weaponName):match("^(.*)/[^/]+$")
    if not folder then
        return nil, nil, nil
    end
    local low = folder:lower()
    local cat, wep = low:match("^gameplay/weapons/([^/]+)/([^/]+)$")
    if not cat or not wep then
        return nil, folder, nil
    end
    local key = cat .. "/" .. wep
    return key, folder, Catalog[key]
end

local function resolveUnlock(folder, relPath)
    if not relPath or relPath == "" then
        return nil, "empty"
    end
    local candidates = {}
    if folder then
        table.insert(candidates, folder .. "/" .. relPath)
        table.insert(candidates, (folder .. "/" .. relPath):lower())
    else
        table.insert(candidates, relPath)
        table.insert(candidates, relPath:lower())
    end

    for _, full in ipairs(candidates) do
        local obj = nil
        local ok = pcall(function()
            obj = ResourceManager:SearchForDataContainer(full)
        end)
        if ok and obj then
            return castAsset(obj), full .. " [" .. safeType(obj) .. "]"
        end
    end

    local compartments = {}
    if ResourceCompartment then
        if ResourceCompartment.ResourceCompartment_Game then
            table.insert(compartments, { "Game", ResourceCompartment.ResourceCompartment_Game })
        end
        if ResourceCompartment.ResourceCompartment_Static then
            table.insert(compartments, { "Static", ResourceCompartment.ResourceCompartment_Static })
        end
        if ResourceCompartment.ResourceCompartment_Frontend then
            table.insert(compartments, { "Frontend", ResourceCompartment.ResourceCompartment_Frontend })
        end
    end
    for _, comp in ipairs(compartments) do
        for _, full in ipairs(candidates) do
            local obj = nil
            local ok = pcall(function()
                obj = ResourceManager:LookupDataContainer(comp[2], full)
            end)
            if ok and obj then
                return castAsset(obj), "lookup(" .. comp[1] .. "):" .. full .. " [" .. safeType(obj) .. "]"
            end
        end
    end
    return nil, "MISS:" .. (candidates[1] or relPath)
end

-- Inspect all MeshSlots on a character asset: returns list of { slotIndex, label, slotType, items = { { index, unlock, name, meshName, type } } }
local function inspectCharacterSlots(ch)
    local result = {}
    if not ch then
        return result
    end
    local meshSlotIdx = 0
    pcall(function()
        for rawIdx, slot in ipairs(ch.Slots or {}) do
            local stype = safeType(slot)
            if stype == "MeshSlot" then
                meshSlotIdx = meshSlotIdx + 1
                local ms = MeshSlot(slot)
                local label = tostring(
                    safeGet(ms, "Name")
                    or safeGet(ms, "SlotName")
                    or safeGet(ms, "CategoryName")
                    or ("MeshSlot_" .. meshSlotIdx)
                )
                local items = {}
                for _, mesh in ipairs(ms.Meshes or {}) do
                    local mname = assetName(mesh)
                    local unlocks = safeGet(mesh, "UnlockAssets")
                    if unlocks and unlocks[1] then
                        local u = unlocks[1]
                        local uname = assetName(u)
                        if uname == "" then
                            uname = mname
                        end
                        if uname == "" then
                            uname = "item_" .. (#items + 1)
                        end
                        table.insert(items, {
                            index = #items + 1,
                            unlock = u,
                            name = uname,
                            meshName = mname,
                            utype = safeType(u),
                        })
                    end
                end
                table.insert(result, {
                    slotIndex = meshSlotIdx,
                    rawIndex = rawIdx,
                    label = label,
                    slotType = stype,
                    items = items,
                })
            end
        end
    end)
    return result
end

local function getCharacterByIndex(kit, charIndex)
    local items = safeGet(safeGet(kit, "CharacterList"), "Characters")
    if not items then
        return nil, nil, 0
    end
    local idx = charIndex or 1
    if not items[idx] then
        idx = 1
    end
    local ch = items[idx] and safeGet(items[idx], "Character") or nil
    if not ch then
        for i, entry in ipairs(items) do
            local candidate = safeGet(entry, "Character")
            if candidate then
                ch = candidate
                idx = i
                break
            end
        end
    end
    if not ch then
        return nil, nil, 0
    end
    return ch, assetName(ch), idx
end

local function buildVisualForPreset(kit, charIndex, outfitMap)
    local ch, cname, actualIdx = getCharacterByIndex(kit, charIndex)
    if not ch then
        return nil, nil, nil
    end
    local unlockData = safeGet(ch, "UnlockData")
    if not unlockData then
        return nil, nil, nil
    end
    local visual = { unlockData }
    local chosenDesc = {}
    local slots = inspectCharacterSlots(ch)
    for _, sInfo in ipairs(slots) do
        local wantIdx = outfitMap and outfitMap[sInfo.slotIndex] or 1
        local picked = sInfo.items[wantIdx] or sInfo.items[1]
        if picked and picked.unlock then
            table.insert(visual, picked.unlock)
            table.insert(chosenDesc, string.format("S%d=%s", sInfo.slotIndex, shortName(picked.name)))
        end
    end
    return visual, cname ~= "" and cname or ("#" .. actualIdx), table.concat(chosenDesc, ", ")
end

-- Preset helpers (per player + kitKey)
local function ensurePreset(playerName, kitKey)
    presets[playerName] = presets[playerName] or {}
    if not presets[playerName][kitKey] then
        presets[playerName][kitKey] = { weapons = {}, sight = nil, skin = nil, partSkins = {}, specs = {}, char = nil, outfits = {} }
    end
    local p = presets[playerName][kitKey]
    p.weapons = p.weapons or {}
    p.partSkins = p.partSkins or {}
    p.specs = p.specs or {}
    p.outfits = p.outfits or {}
    return p
end

local function getPresetFor(playerName, kitKey)
    local pm = presets[playerName]
    if not pm then
        return nil
    end
    return pm[kitKey] or pm["*"]
end

local function serializePresets()
    local lines = {}
    local pnames = {}
    for pname in pairs(presets) do
        table.insert(pnames, pname)
    end
    table.sort(pnames)
    for _, pname in ipairs(pnames) do
        local kmap = presets[pname]
        local kkeys = {}
        for kkey in pairs(kmap) do
            table.insert(kkeys, kkey)
        end
        table.sort(kkeys)
        for _, kkey in ipairs(kkeys) do
            local p = kmap[kkey]
            for slot = 0, 7 do
                if p.weapons and p.weapons[slot] then
                    table.insert(lines, string.format("WK\t%s\t%s\t%d\t%s", pname, kkey, slot, p.weapons[slot]))
                end
            end
            if p.sight then
                table.insert(lines, string.format("SK\t%s\t%s\t%s", pname, kkey, p.sight))
            end
            if p.skin then
                table.insert(lines, string.format("KK\t%s\t%s\t%s", pname, kkey, p.skin))
            end
            if p.partSkins then
                local pslots = {}
                for ps in pairs(p.partSkins) do
                    table.insert(pslots, ps)
                end
                table.sort(pslots)
                for _, ps in ipairs(pslots) do
                    if p.partSkins[ps] and p.partSkins[ps] ~= "" then
                        table.insert(lines, string.format("PK\t%s\t%s\t%s\t%s", pname, kkey, ps, p.partSkins[ps]))
                    end
                end
            end
            if p.specs and #p.specs > 0 then
                table.insert(lines, string.format("SPK\t%s\t%s\t%s", pname, kkey, table.concat(p.specs, ",")))
            end
            if p.char then
                table.insert(lines, string.format("CK\t%s\t%s\t%d", pname, kkey, p.char))
            end
            if p.outfits then
                local oslots = {}
                for sIdx in pairs(p.outfits) do
                    table.insert(oslots, sIdx)
                end
                table.sort(oslots)
                for _, sIdx in ipairs(oslots) do
                    table.insert(lines, string.format("OK\t%s\t%s\t%d\t%d", pname, kkey, sIdx, p.outfits[sIdx]))
                end
            end
        end
    end
    local vpNames = {}
    for pname in pairs(vehiclePresets) do
        table.insert(vpNames, pname)
    end
    table.sort(vpNames)
    for _, pname in ipairs(vpNames) do
        local vmap = vehiclePresets[pname]
        local vids = {}
        for vid in pairs(vmap) do
            table.insert(vids, vid)
        end
        table.sort(vids)
        for _, vid in ipairs(vids) do
            local toks = vmap[vid]
            if toks and #toks > 0 then
                table.insert(lines, string.format("VP\t%s\t%s\t%s", pname, vid, table.concat(toks, ",")))
            end
        end
    end
    if #lines == 0 then
        return ""
    end
    return table.concat(lines, "\n") .. "\n"
end

local function savePresets()
    local content = serializePresets()
    lastPresetRaw = content
    pcall(function()
        if content == "" then
            File:Delete(PRESET_FILE)
        else
            File:Write(PRESET_FILE, content)
        end
    end)
end

local function parsePresetsText(text)
    local parsed = {}
    local parsedVeh = {}
    local function getOrCreate(pname, kkey)
        parsed[pname] = parsed[pname] or {}
        parsed[pname][kkey] = parsed[pname][kkey] or { weapons = {}, partSkins = {}, specs = {}, outfits = {} }
        return parsed[pname][kkey]
    end
    for line in (text or ""):gmatch("[^\r\n]+") do
        local kind, rest = line:match("^(%a+)\t(.+)$")
        if kind == "WK" then
            local pname, kkey, slot, wname = rest:match("^([^\t]+)\t([^\t]+)\t(%d+)\t(.+)$")
            slot = tonumber(slot)
            if pname and kkey and slot and wname then
                getOrCreate(pname, kkey).weapons[slot] = wname
            end
        elseif kind == "SK" then
            local pname, kkey, val = rest:match("^([^\t]+)\t([^\t]+)\t(.+)$")
            if pname and kkey and val then
                getOrCreate(pname, kkey).sight = val
            end
        elseif kind == "KK" then
            local pname, kkey, val = rest:match("^([^\t]+)\t([^\t]+)\t(.+)$")
            if pname and kkey and val then
                getOrCreate(pname, kkey).skin = val
            end
        elseif kind == "PK" then
            local pname, kkey, pslot, rel = rest:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t(.+)$")
            if pname and kkey and pslot and rel then
                getOrCreate(pname, kkey).partSkins[pslot] = rel
            end
        elseif kind == "SPK" then
            local pname, kkey, csv = rest:match("^([^\t]+)\t([^\t]+)\t(.+)$")
            if pname and kkey and csv then
                local glist = {}
                for g in csv:gmatch("[^,]+") do
                    local gt = g:match("^%s*(.-)%s*$")
                    if gt and gt ~= "" then
                        table.insert(glist, gt)
                    end
                end
                getOrCreate(pname, kkey).specs = glist
            end
        elseif kind == "CK" then
            local pname, kkey, val = rest:match("^([^\t]+)\t([^\t]+)\t(%d+)$")
            if pname and kkey and val then
                getOrCreate(pname, kkey).char = tonumber(val)
            end
        elseif kind == "OK" then
            local pname, kkey, sIdx, iIdx = rest:match("^([^\t]+)\t([^\t]+)\t(%d+)\t(%d+)$")
            if pname and kkey and sIdx and iIdx then
                getOrCreate(pname, kkey).outfits[tonumber(sIdx)] = tonumber(iIdx)
            end
        elseif kind == "VP" then
            local pname, vid, csv = rest:match("^([^\t]+)\t([^\t]+)\t(.+)$")
            if pname and vid and csv then
                local toks = {}
                for tok in csv:gmatch("[^,]+") do
                    local trimmed = tok:match("^%s*(.-)%s*$")
                    if trimmed and trimmed ~= "" then
                        table.insert(toks, trimmed)
                    end
                end
                if #toks > 0 then
                    parsedVeh[pname] = parsedVeh[pname] or {}
                    parsedVeh[pname][vid] = toks
                end
            end
        -- Backward compatibility with v0.2.0 format
        elseif kind == "W" then
            local pname, slot, wname = rest:match("^([^\t]+)\t(%d+)\t(.+)$")
            slot = tonumber(slot)
            if pname and slot and wname then
                getOrCreate(pname, "*").weapons[slot] = wname
            end
        elseif kind == "S" then
            local pname, val = rest:match("^([^\t]+)\t(.+)$")
            if pname and val then
                getOrCreate(pname, "*").sight = val
            end
        elseif kind == "K" then
            local pname, val = rest:match("^([^\t]+)\t(.+)$")
            if pname and val then
                getOrCreate(pname, "*").skin = val
            end
        elseif kind == "C" then
            local pname, val = rest:match("^([^\t]+)\t(%d+)$")
            if pname and val then
                getOrCreate(pname, "*").char = tonumber(val)
            end
        end
    end
    return parsed, parsedVeh
end

local function loadPresets()
    local ok, text = pcall(function()
        return File:Read(PRESET_FILE)
    end)
    if not ok or not text then
        lastPresetRaw = ""
        logSync("loadPresets FAIL ok=" .. tostring(ok) .. " err=" .. tostring(text))
        return false
    end
    lastPresetRaw = text
    presets, vehiclePresets = parsePresetsText(text)
    local kitCount = 0
    for _, km in pairs(presets) do
        for _ in pairs(km) do
            kitCount = kitCount + 1
        end
    end
    logSync(string.format("loadPresets OK bytes=%d kits=%d", #text, kitCount))
    return true
end

-- Mastery persistence (BFV native rank curves: Primary 0-10, Euro Vehicle 0-4, Pacific/7.0 Vehicle 0-6, Dogtag tiers)
local PRIMARY_RANK_THRESHOLDS = { 5, 12, 22, 35, 50, 70, 95, 125, 160, 200 }
local VEH_EURO_THRESHOLDS = { 5, 15, 30, 50 }
local VEH_PAC_THRESHOLDS = { 5, 12, 22, 35, 55, 80 }
local DOGTAG_THRESHOLDS = { 10, 35, 100 }
local DOGTAG_NAMES = { "铜牌", "银牌", "金牌" }

local function isSixTierVehicle(wnLow)
    for _, key in ipairs({ "lvt", "sherman", "chinu", "chi_nu", "chiha", "kami", "ka_mi", "zero", "corsair", "p51", "p70", "a20", "greyhound", "puma" }) do
        if wnLow:find(key, 1, true) then
            return true
        end
    end
    return false
end

local function isDogtagOnlyWeapon(wn)
    local low = tostring(wn or ""):lower()
    if low == "melee" or low == "roadkill" or low:find("stationary", 1, true) then
        return true
    end
    for _, kw in ipairs({
        "grenade", "stick", "frag", "smoke", "incendiary", "dynamite", "mine", "bazooka",
        "panzerfaust", "piat", "flieger", "lunge", "flare", "shapedcharge", "rmn50",
        "pistol", "m1911", "walther", "p38", "ppk", "ruby", "luger", "p08", "revolver",
        "mkvi", "model27", "welrod", "liber", "type94", "repeter", "frommer", "kolibri",
        "bayonet", "knife", "club", "shovel", "axe", "katana", "dagger", "kukri",
    }) do
        if low:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function masteryLevel(kills, wn)
    local k = tonumber(kills) or 0
    local low = tostring(wn or ""):lower()
    local thresholds = PRIMARY_RANK_THRESHOLDS
    local kind = "primary"
    if low:find("^veh_") and not low:find("stationary", 1, true) then
        kind = "vehicle"
        thresholds = isSixTierVehicle(low) and VEH_PAC_THRESHOLDS or VEH_EURO_THRESHOLDS
    elseif isDogtagOnlyWeapon(low) then
        kind = "dogtag"
        thresholds = DOGTAG_THRESHOLDS
    end
    local lv = 0
    for i, th in ipairs(thresholds) do
        if k >= th then
            lv = i
        else
            break
        end
    end
    return lv, #thresholds, kind
end

local function saveMastery()
    local lines = {}
    for pname, wmap in pairs(mastery) do
        local wnames = {}
        for wn in pairs(wmap) do
            table.insert(wnames, wn)
        end
        table.sort(wnames)
        for _, wn in ipairs(wnames) do
            local rec = wmap[wn]
            table.insert(lines, string.format("M\t%s\t%s\t%d\t%d", pname, wn, rec.kills or 0, rec.headshots or 0))
        end
    end
    pcall(function()
        if #lines > 0 then
            File:Write(MASTERY_FILE, table.concat(lines, "\n") .. "\n")
        end
    end)
end

local function loadMastery()
    local ok, text = pcall(function()
        return File:Read(MASTERY_FILE)
    end)
    if not ok or not text or text == "" then
        return
    end
    for line in text:gmatch("[^\r\n]+") do
        local pname, wn, kills, hs = line:match("^M\t([^\t]+)\t([^\t]+)\t(%d+)\t(%d+)$")
        if pname and wn then
            mastery[pname] = mastery[pname] or {}
            mastery[pname][wn] = { kills = tonumber(kills) or 0, headshots = tonumber(hs) or 0 }
        end
    end
end

local function getTargetPrimaryAsset(player)
    local kit, kname = getKit(player)
    if not kit then
        return nil, nil, nil, nil
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = getPresetFor(pname, kkey)
    local list = getSlotWeapons(kit, 0)
    if p and p.weapons[0] then
        for _, item in ipairs(list) do
            if item.name == p.weapons[0] then
                return item.asset, item.name, kit, kkey
            end
        end
    end
    if list[1] then
        return list[1].asset, list[1].name, kit, kkey
    end
    return nil, nil, kit, kkey
end

local function applyVisualPreset(player, verbose)
    local kit, kname = getKit(player)
    if not kit then
        if verbose then
            reply(player, "未读取到当前兵种 kit（请先选好兵种或部署一次）")
        end
        return false
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = getPresetFor(pname, kkey)
    if not p or (not p.char and not next(p.outfits or {})) then
        return false
    end
    local visual, cname, desc = buildVisualForPreset(kit, p.char or 1, p.outfits)
    if not visual then
        if verbose then
            reply(player, "无法构建人物/衣物组合")
        end
        return false
    end
    local ok, accepted = pcall(function()
        return player:SelectUnlockAssets(kit, visual, {})
    end)
    appliedVisualKey[pname] = kkey .. ":" .. tostring(p.char or 1) .. ":" .. tostring(desc)
    logSync(string.format("applyVisual [%s] %s char=#%d(%s) ok=%s acc=%s items=%d [%s]", pname, kkey, p.char or 1, shortName(cname), tostring(ok), tostring(accepted), #visual, desc))
    if ok and accepted ~= false then
        if verbose then
            reply(player, string.format("已应用外观(下次部署生效): %s [%s]", shortName(cname), desc))
        end
        return true
    else
        if verbose then
            reply(player, "SelectUnlockAssets 未接受该外观 (ok=" .. tostring(ok) .. ", ret=" .. tostring(accepted) .. ")")
        end
        return false
    end
end

local function opticFamilyOf(rel)
    local base = shortName(rel):lower()
    for _, fam in ipairs({
        "longscope", "mediumscope", "zf39", "zf41", "zf4", "zfg42", "m84", "pu",
        "aperture", "diopter", "aa_sight", "aasight", "aa",
        "reflex", "relflex", "nydar", "lense", "lens", "lattey", "buckhorn", "rearsight", "ironsight",
    }) do
        if base:find(fam, 1, true) then
            return fam
        end
    end
    return "optic"
end

local function applyWeaponPreset(player, verbose)
    local soldier = safeGet(player, "soldier")
    if not soldier or not safeGet(soldier, "isValid") or not safeGet(soldier, "isAlive") then
        if verbose then
            reply(player, "请先部署出生后再应用武器/瞄具/枪皮")
        end
        return false
    end
    local kit, kname = getKit(player)
    if not kit then
        if verbose then
            reply(player, "读取不到当前兵种 kit")
        end
        return false
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = getPresetFor(pname, kkey)
    if not p then
        return false
    end

    local customization = CustomizeSoldierData()
    customization.activeSlot = WeaponSlot.WeaponSlot_0

    local appliedSlots = 0
    local appliedUnlocks = 0
    local specsOk = 0
    local missInfo = {}

    for slot = 0, 7 do
        local list = getSlotWeapons(kit, slot)
        local targetName = p.weapons and p.weapons[slot]
        local hasPartSkins = (p.partSkins ~= nil and next(p.partSkins) ~= nil)
        local hasSpecs = (p.specs ~= nil and #p.specs > 0)
        local needPrimaryExtras = (slot == 0) and (p.sight ~= nil or p.skin ~= nil or hasPartSkins or hasSpecs)
        if #list > 0 and (targetName or needPrimaryExtras) then
            local wItem = nil
            if targetName then
                local tLow = targetName:lower()
                for _, item in ipairs(list) do
                    if item.name == targetName or item.name:lower() == tLow then
                        wItem = item
                        break
                    end
                end
            end
            if not wItem and needPrimaryExtras then
                wItem = list[1]
            end
            if wItem then
                local entry = UnlockWeaponAndSlot()
                entry.slot = SLOT_ENUM[slot]
                entry.weapon = wItem.asset
                if slot == 0 then
                    local _, folder, info = weaponCatalogInfo(wItem.name)
                    if info and (p.sight ~= nil or p.skin ~= nil or hasPartSkins or hasSpecs) then
                        -- BFV weapons are modular: whenever unlockAssets is non-empty, ALL body parts
                        -- (receiver/stock/handguard/barrel/magazine/muzzle/frontsight...) must be supplied,
                        -- otherwise Frostbite drops default body meshes and the gun turns invisible.
                        local resolvedBySlot = {}

                        -- 1. Fill every body part slot from weapon defaults first
                        if info.defaults then
                            for partSlot, cands in pairs(info.defaults) do
                                local found = nil
                                local lastTrace = nil
                                for _, cand in ipairs(cands) do
                                    local uAsset, trace = resolveUnlock(folder, cand)
                                    if uAsset then
                                        found = uAsset
                                        break
                                    end
                                    lastTrace = trace
                                end
                                if found then
                                    resolvedBySlot[partSlot] = found
                                elseif lastTrace then
                                    table.insert(missInfo, "def:" .. partSlot .. "=" .. lastTrace)
                                end
                            end
                        end

                        -- 2. Overlay whole-gun skin body parts (missing parts keep default fallback)
                        if p.skin and info.skins and info.skins[p.skin] then
                            for partSlot, spath in pairs(info.skins[p.skin]) do
                                local uAsset, trace = resolveUnlock(folder, spath)
                                if uAsset then
                                    resolvedBySlot[partSlot] = uAsset
                                else
                                    table.insert(missInfo, trace)
                                end
                            end
                        end

                        -- 2b. Overlay per-slot custom mixed part skins (e.g. gold receiver + damascus stock)
                        if hasPartSkins then
                            for partSlot, spath in pairs(p.partSkins) do
                                local uAsset, trace = resolveUnlock(folder, spath)
                                if uAsset then
                                    resolvedBySlot[partSlot] = uAsset
                                else
                                    table.insert(missInfo, "part:" .. partSlot .. "=" .. trace)
                                end
                            end
                        end

                        -- 3. Add all resolved body parts
                        for _, uAsset in pairs(resolvedBySlot) do
                            local okAdd, errAdd = pcall(function()
                                entry.unlockAssets:add(uAsset)
                            end)
                            if okAdd then
                                appliedUnlocks = appliedUnlocks + 1
                            else
                                table.insert(missInfo, "addPartErr=" .. tostring(errAdd))
                            end
                        end

                        -- 4. Resolve optic (prefer matching skin optic if available, else chosen sight, else default iron/rearsight)
                        local opticAsset = nil
                        local opticTrace = nil
                        if p.sight then
                            local fam = opticFamilyOf(p.sight)
                            if p.skin and info.skinOptics and info.skinOptics[p.skin] and info.skinOptics[p.skin][fam] then
                                opticAsset, opticTrace = resolveUnlock(folder, info.skinOptics[p.skin][fam])
                            end
                            if not opticAsset then
                                opticAsset, opticTrace = resolveUnlock(folder, p.sight)
                            end
                            if not opticAsset and opticTrace then
                                table.insert(missInfo, opticTrace)
                            end
                        else
                            if p.skin and info.skinOptics and info.skinOptics[p.skin] and info.skinOptics[p.skin]["rearsight"] then
                                opticAsset = resolveUnlock(folder, info.skinOptics[p.skin]["rearsight"])
                            end
                            if not opticAsset and info.sights then
                                for _, rel in ipairs(info.sights) do
                                    local low = rel:lower()
                                    if low:find("rearsight", 1, true) or low:find("ironsight", 1, true) or low:find("buckhorn", 1, true) then
                                        opticAsset = resolveUnlock(folder, rel)
                                        if opticAsset then
                                            break
                                        end
                                    end
                                end
                            end
                        end
                        if opticAsset then
                            local okAdd, errAdd = pcall(function()
                                entry.unlockAssets:add(opticAsset)
                            end)
                            if okAdd then
                                appliedUnlocks = appliedUnlocks + 1
                            else
                                table.insert(missInfo, "addSightErr=" .. tostring(errAdd))
                            end
                        end

                        -- 5. Apply 4-tier weapon specialization unlocks (path via SearchForDataContainer + GUID fallback)
                        if hasSpecs then
                            for _, specTok in ipairs(p.specs) do
                                local gPart, pPart = specTok:match("^([^|]+)|(.+)$")
                                if not gPart then
                                    if specTok:find("/", 1, true) then
                                        pPart = specTok
                                    else
                                        gPart = specTok
                                    end
                                end
                                local specObj = nil
                                local specTrace = nil
                                if pPart and pPart ~= "" then
                                    specObj, specTrace = resolveUnlock(nil, pPart)
                                end
                                if not specObj and gPart and gPart ~= "" and Guid then
                                    pcall(function()
                                        specObj = ResourceManager:FindInstanceByGuid(Guid(gPart))
                                    end)
                                end
                                if specObj then
                                    local casted = castAsset(specObj)
                                    local okAdd, errAdd = pcall(function()
                                        entry.unlockAssets:add(casted)
                                    end)
                                    if okAdd then
                                        appliedUnlocks = appliedUnlocks + 1
                                        specsOk = specsOk + 1
                                    else
                                        table.insert(missInfo, "specAddErr=" .. tostring(errAdd))
                                    end
                                else
                                    table.insert(missInfo, "specMiss=" .. shortName(pPart or gPart or specTok))
                                end
                            end
                        end
                    end
                end
                customization.weapons:add(entry)
                appliedSlots = appliedSlots + 1
            end
        end
    end

    if appliedSlots == 0 then
        logSync(string.format("applyWeapon [%s] %s SKIP appliedSlots=0", pname, kkey))
        if verbose then
            reply(player, "当前兵种没有可应用的武器预设")
        end
        return false
    end

    local ok, err = pcall(function()
        soldier:ApplyCustomization(customization)
    end)
    if not ok then
        logSync(string.format("applyWeapon [%s] %s FAIL err=%s", pname, kkey, tostring(err)))
        if verbose then
            reply(player, "ApplyCustomization 失败: " .. tostring(err))
        end
        return false
    end

    spawnApplyCount = spawnApplyCount + 1
    local missStr = (#missInfo > 0) and table.concat(missInfo, ";") or "none"
    logSync(string.format("applyWeapon [%s] %s OK slots=%d unlocks=%d specs=%d w0=%s sight=%s skin=%s miss=%s",
        pname, kkey, appliedSlots, appliedUnlocks, specsOk,
        shortName(p.weapons and p.weapons[0] or "default"),
        shortName(p.sight or "default"),
        tostring(p.skin or "default"),
        missStr))

    if verbose then
        local extra = (#missInfo > 0) and (" | 未加载:" .. #missInfo .. " (" .. shortName(missInfo[1]) .. ")") or ""
        reply(player, string.format("已应用 %d 个武器槽位, %d 个瞄具/皮肤配件%s", appliedSlots, appliedUnlocks, extra))
    end
    return true
end

-- Minimal safe JSON encoder for runtime catalog export
local function jsonEscape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function exportCompanyCatalog(triggerPlayer)
    local kitChunks = {}
    local weaponExtraCache = {}
    local charDefsJson = {}
    local charSeen = {}
    local totalKits = 0
    local totalChars = 0
    local totalOutfits = 0

    for _, fullKitName in ipairs(catalogPaths) do
        local container = nil
        pcall(function()
            container = ResourceManager:SearchForDataContainer(fullKitName)
        end)
        if container then
            local okCast, kit = pcall(function()
                return VeniceSoldierCustomizationAsset(container)
            end)
            if okCast and kit then
                totalKits = totalKits + 1
                local kkey = shortName(fullKitName)

                -- Weapons per slot (0..7 incl. Slot 7 Melee)
                local slotParts = {}
                for slot = 0, 7 do
                    local wlist = getSlotWeapons(kit, slot)
                    if #wlist > 0 then
                        local wstrs = {}
                        for _, wi in ipairs(wlist) do
                            local extra = ""
                            if slot == 0 then
                                if weaponExtraCache[wi.name] == nil then
                                    local _, folder, info = weaponCatalogInfo(wi.name)
                                    local sightsOk, sightsTotal = 0, 0
                                    local sightArr = {}
                                    if info and info.sights then
                                        sightsTotal = #info.sights
                                        for _, rel in ipairs(info.sights) do
                                            local u = resolveUnlock(folder, rel)
                                            if u then
                                                sightsOk = sightsOk + 1
                                            end
                                            table.insert(sightArr, '{"rel":' .. jsonEscape(rel) .. ',"loaded":' .. (u and "true" or "false") .. "}")
                                        end
                                    end
                                    local skinNames = {}
                                    if info and info.skins then
                                        for sk in pairs(info.skins) do
                                            table.insert(skinNames, sk)
                                        end
                                        table.sort(skinNames)
                                    end
                                    local skEsc = {}
                                    for _, sk in ipairs(skinNames) do
                                        table.insert(skEsc, jsonEscape(sk))
                                    end
                                    weaponExtraCache[wi.name] = string.format(
                                        ',"sightsLoaded":%d,"sightsTotal":%d,"sights":[%s],"skins":[%s]',
                                        sightsOk, sightsTotal, table.concat(sightArr, ","), table.concat(skEsc, ",")
                                    )
                                end
                                extra = weaponExtraCache[wi.name]
                            end
                            table.insert(wstrs, '{"id":' .. wi.index .. ',"name":' .. jsonEscape(wi.name) .. extra .. "}")
                        end
                        table.insert(slotParts, '"' .. slot .. '":[' .. table.concat(wstrs, ",") .. "]")
                    end
                end

                -- Characters & deduplicated MeshSlot outfits
                local charRefs = {}
                local citems = safeGet(safeGet(kit, "CharacterList"), "Characters") or {}
                for cIdx, entry in ipairs(citems) do
                    local ch = safeGet(entry, "Character")
                    if ch then
                        local cname = assetName(ch)
                        table.insert(charRefs, '{"id":' .. cIdx .. ',"name":' .. jsonEscape(cname) .. "}")
                        if cname ~= "" and not charSeen[cname] then
                            charSeen[cname] = true
                            totalChars = totalChars + 1
                            local cslots = inspectCharacterSlots(ch)
                            local sParts = {}
                            for _, sInfo in ipairs(cslots) do
                                local iParts = {}
                                for _, it in ipairs(sInfo.items) do
                                    totalOutfits = totalOutfits + 1
                                    table.insert(iParts, '{"id":' .. it.index .. ',"name":' .. jsonEscape(it.name) .. "}")
                                end
                                table.insert(
                                    sParts,
                                    '{"slot":' .. sInfo.slotIndex .. ',"label":' .. jsonEscape(sInfo.label) .. ',"items":[' .. table.concat(iParts, ",") .. "]}"
                                )
                            end
                            table.insert(charDefsJson, jsonEscape(cname) .. ':{"slots":[' .. table.concat(sParts, ",") .. "]}")
                        end
                    end
                end

                table.insert(
                    kitChunks,
                    '{"key":' .. jsonEscape(kkey)
                    .. ',"fullName":' .. jsonEscape(fullKitName)
                    .. ',"weapons":{' .. table.concat(slotParts, ",") .. "}"
                    .. ',"characters":[' .. table.concat(charRefs, ",") .. "]}"
                )
            end
        end
    end

    local mapName = ""
    pcall(function()
        mapName = tostring(Game:GetMapName() or "")
    end)

    -- Scan available VehicleSpawnerEntity bundles per team on this map
    local teamVehs = { [1] = {}, [2] = {} }
    local teamVehSeen = { [1] = {}, [2] = {} }
    pcall(function()
        local it = EntityManager:GetIterator("ServerBFSoldierSpawnEntity")
        local ent = it:Next()
        while ent do
            local sp = VehicleSpawnerEntity(ent)
            if sp and sp.offersVehicles then
                for _, tId in ipairs({ 1, 2 }) do
                    local okB, bundles = pcall(function()
                        return sp:GetVehicleBundles(tId)
                    end)
                    if okB and bundles then
                        for _, b in ipairs(bundles) do
                            local bs = tostring(b)
                            if not teamVehSeen[tId][bs] then
                                teamVehSeen[tId][bs] = true
                                table.insert(teamVehs[tId], jsonEscape(bs))
                            end
                        end
                    end
                end
            end
            ent = it:Next()
        end
    end)

    local json = '{"version":"0.4.0","map":' .. jsonEscape(mapName)
        .. ',"vehicles":{"1":[' .. table.concat(teamVehs[1], ",") .. '],"2":[' .. table.concat(teamVehs[2], ",") .. ']}'
        .. ',"characters":{' .. table.concat(charDefsJson, ",") .. "}"
        .. ',"kits":[' .. table.concat(kitChunks, ",") .. "]}\n"
    local okW, errW = pcall(function()
        File:Write(CATALOG_EXPORT_FILE, json)
    end)
    if triggerPlayer then
        if okW then
            reply(triggerPlayer, string.format("已导出 data\\%s: %d 兵种, %d 角色, %d 件衣物 (%d KB)", CATALOG_EXPORT_FILE, totalKits, totalChars, totalOutfits, math.floor(#json / 1024)))
        else
            reply(triggerPlayer, "导出失败: " .. tostring(errW))
        end
    end
    return okW
end

local commands = {}

function commands.help(player)
    reply(player, "!gun list [槽位] | set <槽位> <序号/词> | sights | sight <6x/3x/1x/序号> | skins | skin <词> | chars | char <序号/词> | outfits | outfit <槽位> <序号/词> | stats | export | dump | clear")
end

function commands.list(player, args)
    local kit = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local slotStr, pageStr = args:match("^(%d*)%s*(%d*)$")
    local slot = tonumber(slotStr) or 0
    local page = tonumber(pageStr) or 1
    local list = getSlotWeapons(kit, slot)
    if #list == 0 then
        reply(player, "槽位 " .. slot .. " 没有可选武器")
        return
    end
    local perPage = 8
    local sIdx = (page - 1) * perPage + 1
    local eIdx = math.min(#list, sIdx + perPage - 1)
    reply(player, string.format("槽位 %d 共 %d 把 (第 %d 页):", slot, #list, page))
    for i = sIdx, eIdx do
        reply(player, string.format("  %d: %s", list[i].index, shortName(list[i].name)))
    end
end

function commands.set(player, args)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local slotStr, query = args:match("^(%d+)%s+(.+)$")
    local slot = tonumber(slotStr)
    if not slot or not SLOT_ENUM[slot] or not query then
        reply(player, "用法: !gun set <槽位 0-6> <序号或关键词>")
        return
    end
    local list = getSlotWeapons(kit, slot)
    local chosen = nil
    local asNum = tonumber(query)
    if asNum and list[asNum] then
        chosen = list[asNum]
    else
        local q = query:lower()
        for _, item in ipairs(list) do
            if item.name:lower():find(q, 1, true) then
                chosen = item
                break
            end
        end
    end
    if not chosen then
        reply(player, "未找到武器: " .. query)
        return
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = ensurePreset(pname, kkey)
    p.weapons[slot] = chosen.name
    if slot == 0 then
        p.sight = nil
        p.skin = nil
    end
    savePresets()
    reply(player, string.format("[%s] 槽位 %d 已选: %s", kkey, slot, shortName(chosen.name)))
    applyWeaponPreset(player, true)
end

function commands.sights(player)
    local wAsset, wName = getTargetPrimaryAsset(player)
    if not wAsset then
        reply(player, "请先部署出生或 !gun set 0 <武器>")
        return
    end
    local wkey, folder, info = weaponCatalogInfo(wName)
    if not info or not info.sights or #info.sights == 0 then
        reply(player, "Catalog 未收录该武器瞄具: " .. tostring(wkey))
        return
    end
    local lines = { "weapon=" .. tostring(wName), "catalog_key=" .. tostring(wkey) }
    reply(player, shortName(wName) .. " 可选瞄具 (" .. #info.sights .. "):")
    for i, rel in ipairs(info.sights) do
        local uAsset, trace = resolveUnlock(folder, rel)
        local status = uAsset and "OK" or "MISS"
        local msg = string.format("  %d: [%s] %s", i, status, shortName(rel))
        table.insert(lines, string.format("%d: [%s] %s -> %s", i, status, rel, trace))
        if i <= 8 then
            reply(player, msg)
        end
    end
    pcall(function()
        File:Write(SIGHTS_FILE, table.concat(lines, "\n") .. "\n")
    end)
    reply(player, "完整结果已写入 data\\" .. SIGHTS_FILE .. " | 用法: !gun sight <序号|6x|3x|1x|关键词>")
end

function commands.sight(player, args)
    local wAsset, wName, _, kkey = getTargetPrimaryAsset(player)
    if not wAsset then
        reply(player, "请先部署出生")
        return
    end
    local wkey, folder, info = weaponCatalogInfo(wName)
    if not info or not info.sights or #info.sights == 0 then
        reply(player, "Catalog 未收录该武器瞄具: " .. tostring(wkey))
        return
    end
    local chosen = nil
    local asNum = tonumber(args)
    if asNum and info.sights[asNum] then
        chosen = info.sights[asNum]
    else
        local q = (args or ""):lower()
        local kws = SIGHT_ALIASES[q] or { q }
        for _, kw in ipairs(kws) do
            for _, rel in ipairs(info.sights) do
                if rel:lower():find(kw, 1, true) then
                    chosen = rel
                    break
                end
            end
            if chosen then
                break
            end
        end
    end
    if not chosen then
        reply(player, "未找到匹配瞄具: " .. tostring(args) .. "（先发 !gun sights 看列表）")
        return
    end
    local uAsset, trace = resolveUnlock(folder, chosen)
    local pname = tostring(player.name or player.id)
    local p = ensurePreset(pname, kkey)
    p.weapons[0] = p.weapons[0] or wName
    p.sight = chosen
    savePresets()
    if uAsset then
        reply(player, "已选瞄具: " .. shortName(chosen) .. " [" .. safeType(uAsset) .. "]")
    else
        reply(player, "警告: 地图未加载 " .. shortName(chosen) .. " (" .. trace .. ")，已写入预设")
    end
    applyWeaponPreset(player, true)
end

function commands.skins(player)
    local wAsset, wName = getTargetPrimaryAsset(player)
    if not wAsset then
        reply(player, "请先部署出生")
        return
    end
    local wkey, _, info = weaponCatalogInfo(wName)
    if not info or not info.skins or not next(info.skins) then
        reply(player, "Catalog 未收录该武器皮肤: " .. tostring(wkey))
        return
    end
    local keys = {}
    for k in pairs(info.skins) do
        table.insert(keys, k)
    end
    table.sort(keys)
    reply(player, shortName(wName) .. " 皮肤共 " .. #keys .. " 套: " .. table.concat(keys, ", "):sub(1, 180))
    pcall(function()
        File:Write("skins.txt", "weapon=" .. tostring(wName) .. "\n" .. table.concat(keys, "\n") .. "\n")
    end)
end

function commands.skin(player, args)
    local wAsset, wName, _, kkey = getTargetPrimaryAsset(player)
    if not wAsset then
        reply(player, "请先部署出生")
        return
    end
    local _, _, info = weaponCatalogInfo(wName)
    if not info or not info.skins then
        reply(player, "该武器无皮肤表")
        return
    end
    local pname = tostring(player.name or player.id)
    local q = (args or ""):lower()
    if q == "none" or q == "off" or q == "default" then
        local p = ensurePreset(pname, kkey)
        p.skin = nil
        savePresets()
        reply(player, "已恢复默认枪皮")
        applyWeaponPreset(player, true)
        return
    end
    local chosen = nil
    for k in pairs(info.skins) do
        if k:lower() == q or k:lower():find(q, 1, true) then
            chosen = k
            break
        end
    end
    if not chosen then
        reply(player, "未找到皮肤: " .. tostring(args) .. "（先发 !gun skins 看列表）")
        return
    end
    local p = ensurePreset(pname, kkey)
    p.weapons[0] = p.weapons[0] or wName
    p.skin = chosen
    savePresets()
    reply(player, "已选枪皮: " .. chosen)
    applyWeaponPreset(player, true)
end

function commands.chars(player)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local items = safeGet(safeGet(kit, "CharacterList"), "Characters") or {}
    local lines = { "kit=" .. tostring(kname) }
    local preview = {}
    for i, entry in ipairs(items) do
        local ch = safeGet(entry, "Character")
        if ch then
            local cn = shortName(assetName(ch))
            local slots = inspectCharacterSlots(ch)
            table.insert(lines, string.format("%d: %s (%d 个衣物槽位)", i, cn, #slots))
            if #preview < 8 then
                table.insert(preview, i .. ":" .. cn)
            end
        end
    end
    reply(player, "人物共 " .. (#lines - 1) .. " 个（已写 data\\chars.txt），如: " .. table.concat(preview, ", "))
    pcall(function()
        File:Write("chars.txt", table.concat(lines, "\n") .. "\n")
    end)
end

function commands.char(player, args)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local items = safeGet(safeGet(kit, "CharacterList"), "Characters") or {}
    local chosenIdx = tonumber(args)
    if not chosenIdx then
        local q = (args or ""):lower()
        for i, entry in ipairs(items) do
            local ch = safeGet(entry, "Character")
            local cname = assetName(ch):lower()
            if ch and cname:find(q, 1, true) then
                chosenIdx = i
                break
            end
        end
    end
    if not chosenIdx or not items[chosenIdx] then
        reply(player, "未找到人物: " .. tostring(args) .. "（先发 !gun chars 看序号）")
        return
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = ensurePreset(pname, kkey)
    p.char = chosenIdx
    p.outfits = {}
    savePresets()
    applyVisualPreset(player, true)
end

function commands.outfits(player, args)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = getPresetFor(pname, kkey)
    local charIdx = tonumber(args) or (p and p.char) or 1
    local ch, cname, actualIdx = getCharacterByIndex(kit, charIdx)
    if not ch then
        reply(player, "未读取到角色数据")
        return
    end
    local slots = inspectCharacterSlots(ch)
    local lines = {
        "kit=" .. tostring(kname),
        "character=" .. tostring(actualIdx) .. ":" .. tostring(cname),
        "meshSlots=" .. tostring(#slots),
    }
    reply(player, string.format("角色 #%d (%s) 共 %d 个衣物槽位（完整列表已写 data\\%s）:", actualIdx, shortName(cname), #slots, OUTFITS_FILE))
    for _, sInfo in ipairs(slots) do
        table.insert(lines, string.format("\n[SLOT %d] %s (%d items)", sInfo.slotIndex, sInfo.label, #sInfo.items))
        local sample = {}
        for _, it in ipairs(sInfo.items) do
            table.insert(lines, string.format("  %d: %s [%s]", it.index, it.name, it.utype))
            if #sample < 3 then
                table.insert(sample, it.index .. ":" .. shortName(it.name))
            end
        end
        reply(player, string.format("  槽%d (%s): %d 件 | 如 %s", sInfo.slotIndex, shortName(sInfo.label), #sInfo.items, table.concat(sample, ", ")))
    end
    pcall(function()
        File:Write(OUTFITS_FILE, table.concat(lines, "\n") .. "\n")
    end)
    reply(player, "换衣服用法: !gun outfit <槽位号> <序号或关键词>")
end

function commands.outfit(player, args)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local slotStr, query = (args or ""):match("^(%d+)%s+(.+)$")
    local sIdx = tonumber(slotStr)
    if not sIdx or not query then
        reply(player, "用法: !gun outfit <衣物槽位号> <序号或关键词>（先发 !gun outfits 查看）")
        return
    end
    local pname = tostring(player.name or player.id)
    local kkey = kitShortKey(kname)
    local p = ensurePreset(pname, kkey)
    local ch, cname, actualIdx = getCharacterByIndex(kit, p.char or 1)
    if not ch then
        reply(player, "未找到角色数据")
        return
    end
    local slots = inspectCharacterSlots(ch)
    local targetSlot = slots[sIdx]
    if not targetSlot then
        reply(player, "衣物槽位不存在: " .. tostring(sIdx) .. "（共 " .. #slots .. " 个槽位）")
        return
    end
    local chosen = nil
    local asNum = tonumber(query)
    if asNum and targetSlot.items[asNum] then
        chosen = targetSlot.items[asNum]
    else
        local q = query:lower()
        for _, it in ipairs(targetSlot.items) do
            if it.name:lower():find(q, 1, true) then
                chosen = it
                break
            end
        end
    end
    if not chosen then
        reply(player, "槽位 " .. sIdx .. " 未找到衣物: " .. tostring(query))
        return
    end
    p.char = actualIdx
    p.outfits[sIdx] = chosen.index
    savePresets()
    reply(player, string.format("槽位 %d 已选衣物: #%d %s", sIdx, chosen.index, shortName(chosen.name)))
    applyVisualPreset(player, true)
end

function commands.stats(player, args)
    local pname = tostring(player.name or player.id)
    local wmap = mastery[pname]
    if not wmap or not next(wmap) then
        reply(player, "本地精通度暂无记录（击杀敌人会自动持久化到 data\\" .. MASTERY_FILE .. "）")
        return
    end
    local q = (args or ""):lower()
    local rows = {}
    local totalK, totalH = 0, 0
    for wn, rec in pairs(wmap) do
        totalK = totalK + (rec.kills or 0)
        totalH = totalH + (rec.headshots or 0)
        if q == "" or wn:lower():find(q, 1, true) then
            table.insert(rows, { name = wn, kills = rec.kills or 0, hs = rec.headshots or 0 })
        end
    end
    table.sort(rows, function(a, b)
        return a.kills > b.kills
    end)
    reply(player, string.format("本地精通统计 (累计 %d 杀 / %d 爆头，共 %d 种武器):", totalK, totalH, #rows))
    for i = 1, math.min(8, #rows) do
        local r = rows[i]
        local lv, maxLv, kind = masteryLevel(r.kills, r.name)
        local badge = (kind == "dogtag") and (DOGTAG_NAMES[lv] or "未授勋") or string.format("Rank %d/%d", lv, maxLv)
        reply(player, string.format("  %s: %s (%d 杀 / %d 爆头)", shortName(r.name), badge, r.kills, r.hs))
    end
end

function commands.export(player)
    exportCompanyCatalog(player)
end

function commands.dump(player)
    local kit, kname = getKit(player)
    if not kit then
        reply(player, "请先部署出生")
        return
    end
    local wAsset, wName = getTargetPrimaryAsset(player)
    local wkey, folder, info = weaponCatalogInfo(wName)
    local lines = {
        "version=0.4.0",
        "player=" .. tostring(player.name) .. " team=" .. tostring(safeGet(player, "teamId")) .. " onlineId=" .. tostring(safeGet(player, "onlineId")),
        "kit=" .. tostring(kname),
        "primary=" .. tostring(wName),
        "catalog_key=" .. tostring(wkey),
        "catalog_hit=" .. tostring(info ~= nil),
    }

    if info and info.defaults then
        table.insert(lines, "\n[CATALOG DEFAULTS RESOLVE CHECK]")
        for pslot, cands in pairs(info.defaults) do
            local hit = nil
            local lastT = nil
            for _, rel in ipairs(cands) do
                local u, trace = resolveUnlock(folder, rel)
                if u then
                    hit = trace
                    break
                end
                lastT = trace
            end
            table.insert(lines, string.format("  %s: %s -> %s", pslot, hit and "OK" or "MISS", hit or tostring(lastT)))
        end
    end

    if info and info.sights then
        table.insert(lines, "\n[CATALOG SIGHTS RESOLVE CHECK]")
        for i, rel in ipairs(info.sights) do
            local u, trace = resolveUnlock(folder, rel)
            table.insert(lines, string.format("  %d: %s -> %s", i, u and "OK" or "MISS", trace))
        end
    end

    if info and info.skins then
        local sk = {}
        for k in pairs(info.skins) do
            table.insert(sk, k)
        end
        table.sort(sk)
        table.insert(lines, "\n[CATALOG SKINS] count=" .. #sk .. " -> " .. table.concat(sk, ", "))
        if sk[1] then
            table.insert(lines, "Sample resolve for skin '" .. sk[1] .. "':")
            for pslot, rel in pairs(info.skins[sk[1]]) do
                local u, trace = resolveUnlock(folder, rel)
                table.insert(lines, "  " .. pslot .. ": " .. (u and "OK" or "MISS") .. " -> " .. trace)
            end
        end
    end

    -- Dump character & MeshSlot outfits
    local ch, cname, actualIdx = getCharacterByIndex(kit, 1)
    if ch then
        local slots = inspectCharacterSlots(ch)
        table.insert(lines, string.format("\n[CHARACTER #1 OUTFIT SLOTS] %s (%d MeshSlots)", tostring(cname), #slots))
        for _, sInfo in ipairs(slots) do
            table.insert(lines, string.format("  Slot %d (%s): %d items", sInfo.slotIndex, sInfo.label, #sInfo.items))
            for j = 1, math.min(5, #sInfo.items) do
                local it = sInfo.items[j]
                table.insert(lines, string.format("    %d: %s [%s]", it.index, it.name, it.utype))
            end
        end
    end

    pcall(function()
        File:Write(DUMP_FILE, table.concat(lines, "\n") .. "\n")
    end)
    reply(player, "已导出完整诊断 data\\" .. DUMP_FILE .. " (" .. #lines .. " 行)")
end

function commands.reapply(player)
    applyVisualPreset(player, true)
    applyWeaponPreset(player, true)
end

function commands.clear(player)
    local pname = tostring(player.name or player.id)
    local _, kname = getKit(player)
    local kkey = kitShortKey(kname)
    if presets[pname] then
        presets[pname][kkey] = nil
        presets[pname]["*"] = nil
    end
    savePresets()
    reply(player, "已清空当前兵种 [" .. kkey .. "] 预设（不影响精通度）")
end

loadPresets()
loadMastery()

-- ==================== REAL-TIME DAMAGE TUNER (Soldier:Damage Hook) ====================
local function classifyWeaponUnlock(wepLow, info)
    if wepLow == "" then
        if info and safeGet(info, "isExplosionDamage") then
            return "gadget"
        end
        return nil
    end
    if damageRules.wepCatMap[wepLow] then
        return damageRules.wepCatMap[wepLow]
    end
    if wepLow:find("^veh_") then
        return "vehicle"
    end
    if wepLow == "melee" or wepLow:find("bayonet", 1, true) or wepLow:find("knife", 1, true) then
        return "melee"
    end
    for _, kw in ipairs({
        "grenade", "stick", "frag", "smoke", "incendiary", "dynamite", "mine", "bazooka",
        "panzerfaust", "piat", "flieger", "lunge", "flare", "shapedcharge", "rmn50", "atmine", "apmine",
    }) do
        if wepLow:find(kw, 1, true) then
            return "gadget"
        end
    end
    if info and safeGet(info, "isExplosionDamage") then
        return "gadget"
    end
    return nil
end

local function formatDamageRule(rule)
    if not rule then
        return "原版"
    end
    if rule.mode == "sweet" then
        return string.format("致死区%d-%dm→%.0f", math.floor(rule.minDist or 0), math.floor(rule.maxDist or 80), rule.value or 100)
    elseif rule.mode == "min" then
        return string.format("保底%.0f", rule.value)
    elseif rule.mode == "fixed" then
        return string.format("固定%.0f", rule.value)
    else
        return string.format("×%.2f", rule.value)
    end
end

local function applyRuleMath(baseDmg, rule, dist, isBullet, prefixLabel)
    if not rule then
        return baseDmg, "原版"
    end
    local v = tonumber(rule.value) or 1.0
    if rule.mode == "sweet" then
        local lo = tonumber(rule.minDist) or 0
        local hi = tonumber(rule.maxDist) or 80
        if isBullet and dist ~= nil and dist >= 0 and dist >= lo and dist <= hi then
            return math.max(baseDmg, v), string.format("🎯致死区命中(%d-%dm)", math.floor(lo), math.floor(hi))
        end
        return baseDmg, string.format("区外原伤(%d-%dm)", math.floor(lo), math.floor(hi))
    elseif rule.mode == "min" then
        return math.max(baseDmg, v), (prefixLabel or "") .. formatDamageRule(rule)
    elseif rule.mode == "fixed" then
        return v, (prefixLabel or "") .. formatDamageRule(rule)
    else
        return baseDmg * v, (prefixLabel or "") .. formatDamageRule(rule)
    end
end

local function parseDamageRulesText(text)
    local r = {
        enabled = false,
        scope = "human",
        globalMult = 1.0,
        incomingMult = 1.0,
        cats = {},
        weps = {},
        wepCatMap = {},
    }
    if not text or text == "" then
        return r
    end
    for line in text:gmatch("[^\r\n]+") do
        local parts = {}
        for part in (line .. "\t"):gmatch("([^\t]*)\t") do
            table.insert(parts, part)
        end
        local tag = parts[1]
        if tag == "ENABLED" and parts[2] then
            r.enabled = (parts[2] == "1" or parts[2]:lower() == "true")
        elseif tag == "SCOPE" and parts[2] then
            local sc = parts[2]:lower()
            if sc == "human" or sc == "allies" or sc == "all" then
                r.scope = sc
            end
        elseif tag == "GLOBAL_MULT" and parts[2] then
            local v = tonumber(parts[2])
            if v and v >= 0.05 and v <= 50.0 then
                r.globalMult = v
            end
        elseif tag == "INCOMING_MULT" and parts[2] then
            local v = tonumber(parts[2])
            if v and v >= 0.0 and v <= 20.0 then
                r.incomingMult = v
            end
        elseif (tag == "CAT" or tag == "WEP") and parts[2] and parts[3] and parts[4] then
            local v = tonumber(parts[4])
            local md = parts[3]:lower()
            if v and (md == "mult" or md == "min" or md == "fixed" or md == "sweet") then
                local entry = { mode = md, value = v }
                if md == "sweet" then
                    local lo = math.max(0, math.min(1000, tonumber(parts[5]) or 0))
                    local hi = math.max(lo, math.min(1000, tonumber(parts[6]) or 80))
                    entry.minDist = lo
                    entry.maxDist = hi
                end
                if tag == "CAT" then
                    r.cats[parts[2]:lower()] = entry
                else
                    r.weps[parts[2]:lower()] = entry
                end
            end
        elseif tag == "MAP" and parts[2] and parts[3] then
            r.wepCatMap[parts[2]:lower()] = parts[3]:lower()
        end
    end
    return r
end

local function loadDamageRules()
    local ok, raw = pcall(function()
        return File:Read(DAMAGE_RULES_FILE)
    end)
    if ok and raw then
        lastDamageRulesRaw = raw
        damageRules = parseDamageRulesText(raw)
    end
end

local function saveDamageRulesFlagOnly()
    -- Rewrite only top settings while keeping CAT/WEP/MAP lines from lastDamageRulesRaw
    local out = {
        "ENABLED\t" .. (damageRules.enabled and "1" or "0"),
        "SCOPE\t" .. tostring(damageRules.scope or "human"),
        string.format("GLOBAL_MULT\t%.3f", damageRules.globalMult or 1.0),
        string.format("INCOMING_MULT\t%.3f", damageRules.incomingMult or 1.0),
    }
    for ck, cr in pairs(damageRules.cats) do
        if cr.mode == "sweet" then
            table.insert(out, string.format("CAT\t%s\tsweet\t%.3f\t%.1f\t%.1f", ck, cr.value, cr.minDist or 0, cr.maxDist or 80))
        else
            table.insert(out, string.format("CAT\t%s\t%s\t%.3f", ck, cr.mode, cr.value))
        end
    end
    for wk, wr in pairs(damageRules.weps) do
        if wr.mode == "sweet" then
            table.insert(out, string.format("WEP\t%s\tsweet\t%.3f\t%.1f\t%.1f", wk, wr.value, wr.minDist or 0, wr.maxDist or 80))
        else
            table.insert(out, string.format("WEP\t%s\t%s\t%.3f", wk, wr.mode, wr.value))
        end
    end
    for wk, ck in pairs(damageRules.wepCatMap) do
        table.insert(out, string.format("MAP\t%s\t%s", wk, ck))
    end
    local raw = table.concat(out, "\n") .. "\n"
    lastDamageRulesRaw = raw
    pcall(function()
        File:Write(DAMAGE_RULES_FILE, raw)
    end)
end

local function countTable(t)
    local n = 0
    for _ in pairs(t or {}) do
        n = n + 1
    end
    return n
end

local function recordDamageHit(dirTag, wepShort, origDmg, newDmg, ruleTag, dist, flags)
    local line = string.format("%.1f\t%s\t%s\t%.1f\t%.1f\t%s\t%.0f\t%s",
        simClock or 0, dirTag, wepShort, origDmg, newDmg, ruleTag, dist or -1, flags or "")
    table.insert(damageLogLines, line)
    if #damageLogLines > 25 then
        table.remove(damageLogLines, 1)
    end
    damageLogDirty = true
end

loadDamageRules()

pcall(function()
    Hooks:Install("Soldier:Damage", 100, function(hook, soldier, info, giverInfo)
        if not info then
            return
        end
        local origDmg = tonumber(safeGet(info, "damage")) or 0
        if origDmg <= 0 or origDmg >= 3000 then
            return
        end

        local victimPlayer = soldier and safeGet(soldier, "player")
        local giver = giverInfo and safeGet(giverInfo, "giver")
        local victimIsHuman = isHuman(victimPlayer)
        local giverIsHuman = isHuman(giver)

        -- Ignore friendly-fire splash between teammates
        local friendly = (giver ~= nil and victimPlayer ~= nil and giver ~= victimPlayer and safeGet(giver, "teamId") == safeGet(victimPlayer, "teamId"))
        if friendly then
            return
        end

        local rawWep = tostring(safeGet(giverInfo, "weaponUnlockName") or "")
        local wepShort = shortName(rawWep)
        if wepShort == "?" or wepShort == "" then
            wepShort = safeGet(info, "isExplosionDamage") and "Explosion" or "Unknown"
        end
        local wepLow = wepShort:lower()
        local isBullet = safeGet(info, "isBulletDamage") and true or false

        -- Compute exact 3D engagement distance before rule evaluation (used by BF1 Sweet Spot & live hit log)
        local dist = -1
        if damageRules.enabled or giverIsHuman or victimIsHuman then
            pcall(function()
                local at = safeGet(info, "position")
                if not at or (at.x == 0 and at.y == 0 and at.z == 0) then
                    at = soldier and safeGet(safeGet(soldier, "worldTransform"), "trans")
                end
                local from = safeGet(info, "origin")
                if (not from or (from.x == 0 and from.y == 0 and from.z == 0)) and giver and safeGet(giver, "soldier") then
                    from = safeGet(safeGet(giver.soldier, "worldTransform"), "trans")
                end
                if at and from then
                    local dx, dy, dz = at.x - from.x, at.y - from.y, at.z - from.z
                    dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                end
            end)
        end

        local newDmg = origDmg
        local ruleTag = "原版"

        if damageRules.enabled then
            -- 1. Outgoing attack rules
            if giver ~= nil and giver ~= victimPlayer then
                local sc = damageRules.scope or "human"
                local scopeOk = false
                if sc == "all" then
                    scopeOk = true
                elseif sc == "human" then
                    scopeOk = giverIsHuman
                elseif sc == "allies" then
                    scopeOk = giverIsHuman or (humanTeamId > 0 and tonumber(safeGet(giver, "teamId")) == humanTeamId)
                end

                if scopeOk then
                    local wRule = damageRules.weps[wepLow]
                    if wRule then
                        newDmg, ruleTag = applyRuleMath(origDmg, wRule, dist, isBullet, "单枪 ")
                    else
                        local catKey = classifyWeaponUnlock(wepLow, info)
                        local cRule = catKey and damageRules.cats[catKey] or nil
                        if cRule then
                            newDmg, ruleTag = applyRuleMath(origDmg, cRule, dist, isBullet, "大类 ")
                        elseif math.abs((damageRules.globalMult or 1.0) - 1.0) > 0.001 then
                            newDmg = origDmg * damageRules.globalMult
                            ruleTag = string.format("全局 ×%.2f", damageRules.globalMult)
                        end
                    end
                end
            end

            -- 2. Incoming damage scaling for human player
            if victimIsHuman and giver ~= victimPlayer then
                local im = damageRules.incomingMult or 1.0
                if math.abs(im - 1.0) > 0.001 then
                    newDmg = newDmg * im
                    if ruleTag == "原版" then
                        ruleTag = string.format("受击 ×%.2f", im)
                    else
                        ruleTag = ruleTag .. string.format(" + 受击×%.2f", im)
                    end
                end
            end

            -- Clamp safely below roadkill/suicide threshold (3000)
            if newDmg < 0 then
                newDmg = 0
            elseif newDmg > 2999 then
                newDmg = 2999
            end
            if math.abs(newDmg - origDmg) > 0.001 then
                pcall(function()
                    info.damage = newDmg
                end)
            end
        end

        -- Record live hit feed for human attacker or human victim (throttled flush in UpdateManager)
        if giverIsHuman or victimIsHuman then
            local flags = isBullet and "B" or (safeGet(info, "isExplosionDamage") and "E" or "M")
            recordDamageHit(giverIsHuman and "OUT" or "IN", wepShort, origDmg, newDmg, ruleTag, dist, flags)
        end
    end)
end)

-- Vehicle custom-loadout deploy helper (uses SelectVehicleSpawn + SpawnInVehicle preferredUnlockNames)
local function normVeh(s)
    return tostring(s or ""):lower():gsub("[%s_%-]", "")
end

local function startVehicleDeploy(player, vehQuery, explicitTokens)
    if not player then
        return false
    end
    local soldier = safeGet(player, "soldier")
    if soldier and safeGet(soldier, "isValid") and safeGet(soldier, "isAlive") then
        reply(player, "请先回到部署界面（阵亡/未部署状态）再出击自定义载具")
        return false
    end
    local team = tonumber(safeGet(player, "teamId")) or 0
    if team == 0 then
        reply(player, "无法读取阵营编号")
        return false
    end
    local qNorm = normVeh(vehQuery)
    local pname = tostring(safeGet(player, "name") or safeGet(player, "id"))

    local spawners = {}
    pcall(function()
        local it = EntityManager:GetIterator("ServerBFSoldierSpawnEntity")
        local ent = it:Next()
        while ent do
            local sp = VehicleSpawnerEntity(ent)
            if sp and sp.isValid and sp.offersVehicles and sp.canGiveVehicle then
                local asSpawn = SpawnEntity(sp)
                local enabled = (asSpawn == nil) or asSpawn.isEnabled
                if enabled then
                    local okB, bundles = pcall(function()
                        return sp:GetVehicleBundles(team)
                    end)
                    if okB and bundles then
                        for _, b in ipairs(bundles) do
                            local bs = tostring(b)
                            local bshort = shortName(bs)
                            if qNorm == "" or normVeh(bshort):find(qNorm, 1, true) or normVeh(bs):find(qNorm, 1, true) then
                                table.insert(spawners, { spawner = sp, bundle = bs })
                            end
                        end
                    end
                end
            end
            ent = it:Next()
        end
    end)

    if #spawners == 0 then
        reply(player, "当前地图或本阵营暂无可用的 [" .. tostring(vehQuery) .. "] 载具刷新点（请确认有空余坦克/飞机位）")
        return false
    end

    local chosen = spawners[1]
    if not selectCrewKit(player, chosen.bundle) then
        reply(player, "切换车长/飞行员兵种失败，无法出击载具")
        return false
    end

    -- Collect preferred unlock tokens (explicit > saved vehiclePresets matching vehQuery or bundle name)
    local tokens = explicitTokens
    if (not tokens or #tokens == 0) and vehiclePresets[pname] then
        local bNorm = normVeh(shortName(chosen.bundle))
        for vid, list in pairs(vehiclePresets[pname]) do
            local vNorm = normVeh(vid)
            if vNorm == qNorm or bNorm:find(vNorm, 1, true) or vNorm:find(qNorm, 1, true) then
                tokens = list
                break
            end
        end
    end

    local selected, why = false, "unknown"
    for _, cand in ipairs(spawners) do
        local okR, sel, rWhy = pcall(function()
            return player:SelectVehicleSpawn(cand.spawner, cand.bundle)
        end)
        if okR and sel then
            chosen = cand
            selected = true
            break
        else
            why = tostring(rWhy or sel)
        end
    end
    if not selected then
        reply(player, "预约载具刷新点失败 (" .. tostring(why) .. ")，可能暂无可用载具位")
        return false
    end

    pendingVehDeploy[pname] = {
        player = player,
        spawner = chosen.spawner,
        bundle = chosen.bundle,
        tokens = tokens or {},
        waited = 0.0,
    }
    reply(player, string.format("已预约载具 %s（携带 %d 项配件/涂装），等待资源流式加载约 4 秒后自动出击...", shortName(chosen.bundle), #(tokens or {})))
    return true
end

local function tickVehicleDeploys(dt)
    for pname, d in pairs(pendingVehDeploy) do
        d.waited = d.waited + dt
        local pl = d.player
        local sp = d.spawner
        if not pl or not safeGet(pl, "isValid") or not sp or not safeGet(sp, "isValid") or d.waited > 15.0 then
            if pl and safeGet(pl, "isValid") and sp and safeGet(sp, "isValid") then
                pcall(function()
                    pl:CancelVehicleSpawn(sp)
                end)
            end
            reply(pl, "载具出击等待超时，已取消预约")
            pendingVehDeploy[pname] = nil
        elseif d.waited >= 3.5 and safeGet(sp, "vehicleReady") then
            local ok, res, unlocks = pcall(function()
                return pl:SpawnInVehicle(sp, d.bundle, d.tokens)
            end)
            if ok and res == 0 then
                reply(pl, string.format("出击成功！%s 已挂载 %d 项载具配件/涂装", shortName(d.bundle), tonumber(unlocks) or 0))
            else
                reply(pl, string.format("载具出击被引擎拒绝 (result=%s)。提示：新开地图需先步兵部署过 1 次，且确保载具点未被占用", tostring(res)))
            end
            pendingVehDeploy[pname] = nil
        end
    end
end

Events:Subscribe("Level:Loaded", function()
    levelExported = false
    lastSoldierRef = {}
    wasAlive = {}
    pendingSpawnApply = {}
    appliedVisualKey = {}
    recentKills = {}
    pendingVehDeploy = {}
    logSync("Level:Loaded -> reset spawn/visual state")
end)

Events:Subscribe("Player:Killed", function(victim, killer, weapon, roadKill, headshot, wasDown)
    if not killer or not victim then
        return
    end
    if not isHuman(killer) then
        return
    end
    local kid = safeGet(killer, "id")
    local vid = safeGet(victim, "id")
    if kid == nil or vid == nil or kid == vid then
        return
    end
    -- Deduplicate down/bleedout double-fire within 2 seconds
    local dkey = tostring(kid) .. ":" .. tostring(vid)
    if recentKills[dkey] and (simClock - recentKills[dkey]) < 2.0 then
        return
    end
    recentKills[dkey] = simClock

    local pname = tostring(safeGet(killer, "name") or kid)
    local wname = tostring(weapon or "Unknown")
    mastery[pname] = mastery[pname] or {}
    local rec = mastery[pname][wname]
    if not rec then
        rec = { kills = 0, headshots = 0 }
        mastery[pname][wname] = rec
    end
    local oldLv, maxLv, kind = masteryLevel(rec.kills, wname)
    rec.kills = rec.kills + 1
    if headshot then
        rec.headshots = rec.headshots + 1
    end
    local newLv = masteryLevel(rec.kills, wname)
    saveMastery()
    if newLv > oldLv then
        if kind == "dogtag" then
            local medal = DOGTAG_NAMES[newLv] or ("阶" .. tostring(newLv))
            reply(killer, string.format("%s 解锁 %s 狗牌！（累计 %d 杀 / %d 爆头）", shortName(wname), medal, rec.kills, rec.headshots))
        elseif newLv >= maxLv then
            reply(killer, string.format("%s 达到满级 Rank %d 黄金精通！（累计 %d 杀 / %d 爆头）", shortName(wname), newLv, rec.kills, rec.headshots))
        else
            reply(killer, string.format("%s 升至 Rank %d/%d！（累计 %d 杀 / %d 爆头）", shortName(wname), newLv, maxLv, rec.kills, rec.headshots))
        end
    end
end)

-- Split once per command level. Keep the spelling and internal spacing
-- of arguments (including localized equipment names) intact.
local function splitCommand(input)
    local first, last = input:find("%S+")
    if not first then return "", "" end
    local tail = input:sub(last + 1):gsub("^%s+", ""):gsub("%s+$", "")
    return input:sub(first, last), tail
end

local function handleDamageChat(player, input)
    local action, args = splitCommand(input)
    local sub = action:lower()
    if sub == "on" then
        damageRules.enabled = true
        saveDamageRulesFlagOnly()
        reply(player, string.format("伤害热调已开启（范围:%s · 全局×%.2f · 受击×%.2f · 大类%d/单枪%d）",
            damageRules.scope, damageRules.globalMult, damageRules.incomingMult, countTable(damageRules.cats), countTable(damageRules.weps)))
    elseif sub == "off" then
        damageRules.enabled = false
        saveDamageRulesFlagOnly()
        reply(player, "伤害热调已关闭（已恢复原版伤害）")
    elseif sub == "mult" then
        local mv = tonumber(args)
        if mv and mv >= 0.05 and mv <= 50.0 then
            damageRules.enabled = true
            damageRules.globalMult = mv
            saveDamageRulesFlagOnly()
            reply(player, string.format("全局伤害倍率已热改为 ×%.2f（实时生效）", mv))
        else
            reply(player, "用法: !dmg mult <倍率，如 1.5>")
        end
    else
        reply(player, string.format("伤害热调[%s] 范围:%s 全局×%.2f 受击×%.2f 大类:%d 单枪:%d（用法: !dmg on | off | mult 1.5）",
            damageRules.enabled and "开启" or "关闭", damageRules.scope, damageRules.globalMult, damageRules.incomingMult,
            countTable(damageRules.cats), countTable(damageRules.weps)))
    end
end

local function handleGunChat(player, input)
    local action, args = splitCommand(input)
    local run = commands[action:lower()]
    if type(run) ~= "function" then run = commands.help end
    run(player, args)
end

local function handleVehicleChat(player, input)
    local vehicle, suffix = splitCommand(input)
    if suffix ~= "" then vehicle = vehicle .. " " .. suffix end
    startVehicleDeploy(player, vehicle, nil)
end

local chatRoutes = {
    ["!veh"] = handleVehicleChat,
    ["!gun"] = handleGunChat,
    ["!dmg"] = handleDamageChat,
}

local function onCompanyChat(player, _, text)
    if type(text) ~= "string" or not text:find("^%s*!") then return nil end
    local prefix, input = splitCommand(text)
    prefix = prefix:lower()
    local route = chatRoutes[prefix]
    if not route then return nil end
    local ok, err = pcall(route, player, input)
    if not ok then
        local label = prefix == "!veh" and "载具出击出错: " or "执行出错: "
        reply(player, label .. tostring(err))
    end
    -- Consume only commands owned by this plugin.
    return false
end

Events:Subscribe("Player:Chat", onCompanyChat)

Events:Subscribe("UpdateManager:Update", function(deltaTime, pass)
    if pass ~= UpdatePass.UpdatePass_PreSim then
        return
    end
    local dt = deltaTime or 0
    simClock = simClock + dt
    checkTimer = checkTimer + dt
    pollTimer = pollTimer + dt
    statusTimer = statusTimer + dt
    damageLogTimer = damageLogTimer + dt

    if damageLogDirty and damageLogTimer >= 0.6 then
        damageLogTimer = 0
        damageLogDirty = false
        pcall(function()
            File:Write(DAMAGE_LOG_FILE, table.concat(damageLogLines, "\n") .. "\n")
        end)
    end

    if next(pendingVehDeploy) ~= nil then
        tickVehicleDeploys(dt)
    end

    -- Delayed post-spawn re-apply (handles 1st tick where weaponsComponent isn't ready yet)
    for pname, job in pairs(pendingSpawnApply) do
        job.delay = job.delay - dt
        if job.delay <= 0 then
            pendingSpawnApply[pname] = nil
            local pl = job.player
            if pl and safeGet(pl, "isValid") then
                local sol = safeGet(pl, "soldier")
                if sol and safeGet(sol, "isValid") and safeGet(sol, "isAlive") then
                    local okW = applyWeaponPreset(pl, false)
                    if okW and job.notify then
                        local _, kn = getKit(pl)
                        reply(pl, string.format("已自动同步 [%s] 连队配装（武器/瞄具/枪皮/专长）", kitShortKey(kn)))
                    end
                end
            end
        end
    end

    local players = nil
    local needCheck = checkTimer >= 0.45
    local needPoll = pollTimer >= 1.25
    local needStatus = statusTimer >= 2.5
    if not needCheck and not needPoll and not needStatus then
        return
    end

    pcall(function()
        players = PlayerManager:GetPlayers()
    end)
    if not players then
        return
    end

    -- External GUI hot-reload check on data/preset.txt + forced sync_trigger.txt
    if needPoll then
        pollTimer = 0
        local hasHuman = false
        for _, pl in ipairs(players) do
            if isHuman(pl) then
                hasHuman = true
                local tid = tonumber(safeGet(pl, "teamId")) or 0
                if tid > 0 then
                    humanTeamId = tid
                end
                break
            end
        end
        if hasHuman then
            -- Hot-reload real-time weapon damage rules (data/damage_rules.txt)
            local okD, rawD = pcall(function()
                return File:Read(DAMAGE_RULES_FILE)
            end)
            if okD and rawD and rawD ~= lastDamageRulesRaw then
                lastDamageRulesRaw = rawD
                damageRules = parseDamageRulesText(rawD)
                logSync(string.format("damageRulesReload enabled=%s scope=%s g=%.2f in=%.2f cats=%d weps=%d",
                    tostring(damageRules.enabled), tostring(damageRules.scope), damageRules.globalMult, damageRules.incomingMult,
                    countTable(damageRules.cats), countTable(damageRules.weps)))
                for _, pl in ipairs(players) do
                    if isHuman(pl) then
                        reply(pl, damageRules.enabled
                            and string.format("伤害热调已同步（%s · 全局×%.2f · 受击×%.2f · 大类%d/单枪%d）",
                                damageRules.scope, damageRules.globalMult, damageRules.incomingMult,
                                countTable(damageRules.cats), countTable(damageRules.weps))
                            or "伤害热调已关闭（恢复原版伤害）")
                    end
                end
            end
            local okR, raw = pcall(function()
                return File:Read(PRESET_FILE)
            end)
            local okT, trig = pcall(function()
                return File:Read(SYNC_TRIGGER_FILE)
            end)
            local forcedSync = (okT and trig ~= nil and trig ~= "")
            if forcedSync then
                pcall(function()
                    File:Delete(SYNC_TRIGGER_FILE)
                end)
            end
            if okR and raw and (raw ~= lastPresetRaw or forcedSync) then
                lastPresetRaw = raw
                presets, vehiclePresets = parsePresetsText(raw)
                appliedVisualKey = {}
                syncCount = syncCount + 1
                needStatus = true
                logSync(string.format("hotReload syncCount=%d forced=%s bytes=%d", syncCount, tostring(forcedSync), #raw))
                for _, pl in ipairs(players) do
                    if isHuman(pl) then
                        applyVisualPreset(pl, false)
                        local okWep = applyWeaponPreset(pl, false)
                        reply(pl, okWep and "已热同步桌面连队配装（武器/枪皮已生效，人物外观下次部署生效）" or "已热同步桌面连队配装（部署落地自动生效）")
                    end
                end
            end
            -- Check external vehicle deploy request (data/veh_deploy.txt)
            local okV, vraw = pcall(function()
                return File:Read(VEH_DEPLOY_FILE)
            end)
            if okV and vraw and vraw ~= "" then
                pcall(function()
                    File:Delete(VEH_DEPLOY_FILE)
                end)
                local targetPlayer, vehId, csv = vraw:match("^([^\t\r\n]+)\t([^\t\r\n]+)\t?([^\r\n]*)")
                if vehId then
                    local toks = {}
                    for tok in (csv or ""):gmatch("[^,]+") do
                        local t = tok:match("^%s*(.-)%s*$")
                        if t and t ~= "" then
                            table.insert(toks, t)
                        end
                    end
                    for _, pl in ipairs(players) do
                        if isHuman(pl) and (targetPlayer == "*" or tostring(safeGet(pl, "name")) == targetPlayer) then
                            startVehicleDeploy(pl, vehId, #toks > 0 and toks or nil)
                            break
                        end
                    end
                end
            end
        end
    end

    if needCheck then
        checkTimer = 0
        for _, player in ipairs(players) do
            if isHuman(player) then
                local pname = tostring(safeGet(player, "name") or safeGet(player, "id"))
                local soldier = safeGet(player, "soldier")
                local alive = soldier and safeGet(soldier, "isValid") and safeGet(soldier, "isAlive")

                -- Auto-export full runtime catalog once after human spawns in a new level
                if alive and not levelExported then
                    levelExported = true
                    pcall(function()
                        exportCompanyCatalog(nil)
                    end)
                end

                -- Push visual preset when kit changes or upon returning to deploy screen (death -> redeploy)
                local kit, kname = getKit(player)
                if not alive and wasAlive[pname] then
                    wasAlive[pname] = false
                    lastSoldierRef[pname] = nil
                    appliedVisualKey[pname] = nil
                end
                if kit then
                    local kkey = kitShortKey(kname)
                    local p = getPresetFor(pname, kkey)
                    if p and (p.char or next(p.outfits or {})) then
                        local vtag = kkey .. ":" .. tostring(p.char or 1)
                        if not appliedVisualKey[pname] or appliedVisualKey[pname]:sub(1, #vtag) ~= vtag then
                            applyVisualPreset(player, false)
                        end
                    end
                end

                -- Apply weapons/sights/skins/specs on every fresh spawn
                -- NOTE: ServerSoldierEntity has NO uniqueId property in TONGA; detect spawn via alive 0->1 transition + soldier userdata ref!
                if alive then
                    local sref = tostring(soldier) .. ":" .. kitShortKey(kname)
                    if (not wasAlive[pname]) or (lastSoldierRef[pname] ~= sref) then
                        wasAlive[pname] = true
                        lastSoldierRef[pname] = sref
                        logSync(string.format("spawnDetected [%s] kit=%s sref=%s hasWepComp=%s", pname, kitShortKey(kname), sref, tostring(safeGet(soldier, "weaponsComponent") ~= nil)))
                        local okNow = applyWeaponPreset(player, false)
                        if okNow then
                            reply(player, string.format("已自动同步 [%s] 连队配装（武器/瞄具/枪皮/专长）", kitShortKey(kname)))
                            -- Queue a silent 0.6s safety check only if initial weaponsComponent wasn't ready
                            if safeGet(soldier, "weaponsComponent") == nil then
                                pendingSpawnApply[pname] = { player = player, delay = 0.6, notify = false }
                            end
                        else
                            pendingSpawnApply[pname] = { player = player, delay = 0.6, notify = true }
                        end
                    end
                end
            end
        end
    end

    -- Write compact live status heartbeat for Offline Company desktop UI
    if needStatus then
        statusTimer = 0
        local human = nil
        for _, pl in ipairs(players) do
            if isHuman(pl) then
                human = pl
                break
            end
        end
        if human then
            local mapName = ""
            pcall(function()
                mapName = tostring(Game:GetMapName() or "")
            end)
            local _, kname = getKit(human)
            local soldier = safeGet(human, "soldier")
            local alive = (soldier and safeGet(soldier, "isValid") and safeGet(soldier, "isAlive")) and true or false
            local statusJson = string.format(
                '{"version":"0.4.1","player":%s,"team":%d,"map":%s,"kit":%s,"alive":%s,"syncCount":%d,"spawnApplies":%d}\n',
                jsonEscape(safeGet(human, "name") or ""),
                tonumber(safeGet(human, "teamId")) or 0,
                jsonEscape(mapName),
                jsonEscape(kitShortKey(kname)),
                alive and "true" or "false",
                syncCount,
                spawnApplyCount
            )
            if statusJson ~= lastStatusRaw then
                lastStatusRaw = statusJson
                pcall(function()
                    File:Write(STATUS_FILE, statusJson)
                end)
            end
        end
    end
end)
