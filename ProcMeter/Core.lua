--[[ ProcMeter — WoW Forever
     Mesure le taux de proc de l'arme en main (par coup et par minute) et le DPS, arme par arme.

     Ce que WoW Forever laisse lire aux add-ons :
       * le journal de combat est FERMÉ (s'inscrire à COMBAT_LOG_EVENT_UNFILTERED est interdit) ;
       * UNIT_COMBAT donne chaque coup reçu par la cible : type (WOUND, MISS…), critique, école.
         Le montant est une valeur secrète (souvent illisible) ;
       * le compteur de dégâts de Blizzard (C_DamageMeter) donne, une fois le combat fini,
         vos dégâts par sort, donc les dégâts exacts du proc.

     Comment on compte :
       * un coup physique qui touche la cible = un événement WOUND d'école physique ;
       * un proc « chance quand vous touchez » arrive dans la même image que le coup qui l'a
         déclenché : deux coups physiques dans la même image = un coup + un proc ;
       * ces paires ne sont qu'une estimation en direct (des coups rapprochés se confondent,
         des procs arrivent dans une autre image). Après le combat, le compteur de Blizzard
         donne les dégâts exacts du proc ; un proc frappant toujours à peu près pareil, le
         nombre réel de procs = dégâts de proc / dégâts d'un proc (référence apprise sur les
         combats où les paires vues correspondent au compteur).
     Limites : jouez seul (les coups des autres sur votre cible comptent aussi) et seule votre
     cible est suivie. Les saignements (Griffure, Rake) comptent comme des coups.
]]
local ADDON, ns = ...

---------------------------------------------------------------------------
-- Valeurs secrètes
---------------------------------------------------------------------------
local IsSecret = issecretvalue or function() return false end
local function Readable(v) if v ~= nil and not IsSecret(v) then return v end end
local function Show(v)
    if v == nil then return "nil" end
    if IsSecret(v) then return "<secret>" end
    return tostring(v)
end
local function Safe(fn, ...)
    if not fn then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return Readable(a), Readable(b), Readable(c), Readable(d)
end

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local format = string.format

local function round(x) return floor(x + 0.5) end
local function Comma(x, n) return (format("%." .. (n or 1) .. "f", x):gsub("%.", ",")) end
local function Thousands(n)
    local s = tostring(round(n)):reverse():gsub("(%d%d%d)", "%1 "):reverse()
    return (s:gsub("^ ", ""))
end
local function Duration(s)
    s = round(s or 0)
    if s < 60 then return s .. " s" end
    if s < 3600 then return format("%d min %02d s", floor(s / 60), s % 60) end
    return format("%d h %02d min", floor(s / 3600), floor(s % 3600 / 60))
end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100ProcMeter|r : " .. msg) end

---------------------------------------------------------------------------
-- Arme en main
---------------------------------------------------------------------------
local SLOT_MAINHAND = 16
local weapon        -- { id, link, name, quality, icon, spellID, spellName }

local function SpellName(id)
    if not Readable(id) then return nil end
    if C_Spell and C_Spell.GetSpellName then return (Safe(C_Spell.GetSpellName, id)) end
    if GetSpellInfo then return (Safe(GetSpellInfo, id)) end
end

-- Le client récent range ces fonctions dans C_Item ; les globales peuvent ne plus exister.
local GetItemInfoFn  = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemSpellFn = (C_Item and C_Item.GetItemSpell) or GetItemSpell

-- Début de la ligne « Chance quand vous touchez : » de l'infobulle, dans la langue du client
local PROC_PREFIXES = { ITEM_SPELL_TRIGGER_ONPROC, "Chances quand vous touchez", "Chance on hit" }

-- Ligne « chance quand vous touchez » de l'infobulle de l'arme en main : texte, et sort s'il est fourni
local function TooltipProc()
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return end
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", SLOT_MAINHAND)
    if not ok or type(data) ~= "table" or type(Readable(data.lines)) ~= "table" then return end
    for _, line in ipairs(data.lines) do
        local text = Readable(line.leftText)
        if type(text) == "string" then
            for _, p in ipairs(PROC_PREFIXES) do
                if p ~= "" and text:find(p, 1, true) then
                    return text, Readable(line.spellID)
                end
            end
        end
    end
end

local function ReadWeapon()
    local link = Safe(GetInventoryItemLink, "player", SLOT_MAINHAND)
    if not link then return nil end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return nil end
    local w = { id = id, link = link }
    local name, quality, icon
    if GetItemInfoFn then
        local ok, n, _, q, _, _, _, _, _, _, ic = pcall(GetItemInfoFn, link)
        if ok then name, quality, icon = Readable(n), Readable(q), Readable(ic) end
    end
    -- le nom figure aussi dans le lien : « |h[Tranche-os]|h »
    w.name = name or link:match("|h%[(.-)%]|h")
    w.quality = quality or Safe(GetInventoryItemQuality, "player", SLOT_MAINHAND)
    w.icon = icon or Safe(GetInventoryItemTexture, "player", SLOT_MAINHAND)
    local sName, sID = Safe(GetItemSpellFn, link)
    local tipText, tipSpell = TooltipProc()
    w.spellID = sID or tipSpell
    w.spellName = sName or SpellName(w.spellID)
    w.procText = tipText
    w.proc = (w.spellID or tipText) and true or nil
    return w
end

---------------------------------------------------------------------------
-- Données
---------------------------------------------------------------------------
local DB                  -- ProcMeterDB
local function WeaponStats(w)
    local s = DB.weapons[w.id]
    if not s then
        s = { fights = 0, time = 0, hits = 0, procs = 0, damage = 0, dmgTime = 0,
              procDamage = 0, meterProcs = 0, unseen = 0 }
        DB.weapons[w.id] = s
    end
    s.name, s.link, s.quality, s.icon = w.name or s.name, w.link, w.quality or s.quality, w.icon or s.icon
    s.spellID, s.spellName, s.proc = w.spellID, w.spellName, w.proc
    return s
end

local fight               -- combat en cours, ou dernier combat terminé
local pendT, pendN, pendAmt = nil, 0, nil   -- coups physiques de l'image en cours

local function NewFight()
    weapon = ReadWeapon() or weapon
    fight = { weapon = weapon, start = GetTime(), hits = 0, procs = 0, live = 0, liveOK = true,
              active = true }
end

local dirty = true
local function Debug(msg) if DB and DB.debug then Print("|cff888888" .. msg .. "|r") end end

-- Fin d'une image : n coups physiques arrivés ensemble = 1 coup + (n - 1) procs
local function Flush()
    if pendN == 0 or not fight then pendN, pendT, pendAmt = 0, nil, nil; return end
    local procs = pendN - 1
    fight.hits = fight.hits + pendN - procs
    fight.procs = fight.procs + procs
    if procs > 0 then
        Debug(format("proc vu (%d coups dans la même image%s)", pendN,
            pendAmt and (" : " .. table.concat(pendAmt, " + ")) or ""))
    end
    pendN, pendT, pendAmt = 0, nil, nil
    dirty = true
end

local function OnTargetHit(amount)
    if not fight or not fight.active then NewFight() end
    local now = GetTime()
    if pendT and pendT ~= now then Flush() end
    pendT, pendN = now, pendN + 1
    local a = Readable(amount)
    if a then
        fight.live = fight.live + a
        pendAmt = pendAmt or {}
        pendAmt[#pendAmt + 1] = a
    else
        fight.liveOK = false
    end
end

---------------------------------------------------------------------------
-- Compteur de dégâts de Blizzard (lisible hors combat seulement)
---------------------------------------------------------------------------
local function MeterRead(spellID, spellName)
    if not (C_DamageMeter and Enum and Enum.DamageMeterSessionType and Enum.DamageMeterType) then return end
    local cur, done = Enum.DamageMeterSessionType.Current, Enum.DamageMeterType.DamageDone
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, cur, done)
    if not ok or type(session) ~= "table" or not Readable(session.combatSources) then return end
    local me
    for _, src in ipairs(session.combatSources) do
        if Readable(src.isLocalPlayer) then me = src; break end
    end
    if not me then return end
    local r = { damage = Readable(me.totalAmount), duration = Readable(session.durationSeconds) }
    r.duration = r.duration or Safe(C_DamageMeter.GetSessionDurationSeconds, cur)
    if spellID or spellName then
        local guid = Readable(me.sourceGUID)
        local ok2, detail = pcall(C_DamageMeter.GetCombatSessionSourceFromType, cur, done, guid)
        if ok2 and type(detail) == "table" and Readable(detail.combatSpells) then
            r.procDamage = 0
            for _, sp in ipairs(detail.combatSpells) do
                local id, amt = Readable(sp.spellID), Readable(sp.totalAmount)
                if id and amt and (id == spellID or (spellName and SpellName(id) == spellName)) then
                    r.procDamage = r.procDamage + amt
                end
            end
        end
    end
    return r
end

local function FinishFight(f)
    local w = f.weapon
    if not w then return end
    local s = WeaponStats(w)
    local m = MeterRead(w.spellID, w.spellName)
    f.time = (m and m.duration and m.duration > 0) and m.duration or max(f.stop - f.start, 1)
    if m and m.damage then f.damage = m.damage elseif f.liveOK and f.live > 0 then f.damage = f.live end
    if w.spellID and m and m.procDamage then
        -- Le compteur de Blizzard donne les dégâts exacts du proc, et un proc fait toujours à peu
        -- près les mêmes dégâts : le nombre de procs se déduit de leurs dégâts, en prenant comme
        -- référence les combats où les paires vues correspondent au compteur. Les paires vues
        -- dans une même image ne servent plus qu'à l'affichage pendant le combat.
        f.procDamage = m.procDamage
        local seen, physical = f.procs, f.hits + f.procs
        local procs = 0
        if m.procDamage > 0 then
            local ref = (s.avgProcs or 0) > 0 and s.avgDmg / s.avgProcs or nil
            if not ref and seen > 0 then ref = m.procDamage / seen end
            procs = max(ref and round(m.procDamage / ref) or seen, 1)
            if seen > 0 and procs == seen then
                s.avgDmg, s.avgProcs = (s.avgDmg or 0) + m.procDamage, (s.avgProcs or 0) + seen
            end
        end
        procs = min(procs, physical)
        Debug(format("dégâts de proc %s → %d proc(s) (%d vu(s) en combat)", Comma(m.procDamage, 0), procs, seen))
        f.procs, f.hits = procs, physical - procs
    end
    if f.hits == 0 and not f.damage then return end      -- combat sans coup porté
    s.fights = s.fights + 1
    s.time = s.time + f.time
    s.hits, s.procs = s.hits + f.hits, s.procs + f.procs
    if f.damage then s.damage, s.dmgTime = s.damage + f.damage, s.dmgTime + f.time end
    if f.procDamage then s.procDamage, s.meterProcs = s.procDamage + f.procDamage, s.meterProcs + f.procs end
    s.last = time()
    dirty = true
end

---------------------------------------------------------------------------
-- Panneau (même style que la Fiche de combat / le Rapport de mort)
---------------------------------------------------------------------------
local FLAT = "Interface\\Buttons\\WHITE8x8"
local C_TEXT  = { 0.96, 0.96, 0.96 }
local C_LABEL = { 0.70, 0.70, 0.70 }
local C_DIM   = { 0.48, 0.48, 0.48 }
local C_GOLD  = { 1.00, 0.82, 0.00 }
local C_GOOD  = { 0.40, 0.85, 0.40 }
local C_BAD   = { 1.00, 0.42, 0.35 }
local W, PAD, ROW = 290, 10, 16
local COL1, COL2 = -92, -PAD          -- bords droits des colonnes « Combat » et « Total »

local ROWS = {
    { key = "dps",    label = "DPS" },
    { key = "hits",   label = "Coups qui touchent" },
    { key = "procs",  label = "Procs" },
    { key = "rate",   label = "Taux par coup" },
    { key = "ppm",    label = "Procs par minute" },
    { key = "avg",    label = "Dégâts par proc" },
    { key = "share",  label = "Part des procs (dégâts)" },
}
local MAX_OTHERS = 3

local panel

local function Text(parent, template, c, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end
local function Line(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(FLAT); t:SetHeight(1); t:SetVertexColor(1, 1, 1, 0.08)
    return t
end
local function PlaceLine(t, y)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", PAD, y); t:SetPoint("TOPRIGHT", -PAD, y)
end
local function Backdrop(f, bg, border)
    if not f.SetBackdrop and BackdropTemplateMixin then Mixin(f, BackdropTemplateMixin) end
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = bg and FLAT or nil, edgeFile = FLAT, edgeSize = 1 })
    if bg then f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4]) end
    f:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
end

local function CreatePanel()
    local tpl = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "ProcMeterPanel", UIParent, tpl)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetWidth(W)
    Backdrop(f, { 0.035, 0.035, 0.045, 0.92 }, { 0, 0, 0, 1 })
    f.inner = CreateFrame("Frame", nil, f, tpl)
    f.inner:SetPoint("TOPLEFT", 1, -1); f.inner:SetPoint("BOTTOMRIGHT", -1, 1)
    Backdrop(f.inner, nil, { 1, 1, 1, 0.07 })
    -- filet doré en haut
    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetTexture(FLAT)
    f.accent:SetPoint("TOPLEFT", 1, -1); f.accent:SetPoint("TOPRIGHT", -1, -1)
    f.accent:SetHeight(2)
    f.accent:SetVertexColor(C_GOLD[1], C_GOLD[2], C_GOLD[3], 0.85)
    if f.accent.SetGradient and CreateColor then
        pcall(f.accent.SetGradient, f.accent, "HORIZONTAL", CreateColor(1, 0.82, 0, 0.95), CreateColor(1, 0.82, 0, 0))
    end

    function f:Place()
        local s = DB.scale or 1
        self:SetScale(s)
        self:ClearAllPoints()
        local pos = DB.pos
        if pos then self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", pos[1] / s, pos[2] / s)
        else self:SetPoint("CENTER", UIParent, "CENTER", 300 / s, -100 / s) end
    end
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local s = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
        DB.pos = { self:GetLeft() * s, self:GetBottom() * s }
        self:Place()
    end)

    -- En-tête : icône et nom de l'arme, effet suivi
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(28, 28)
    f.icon:SetPoint("TOPLEFT", PAD, -PAD)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.title = Text(f, "GameFontNormal", C_GOLD)
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, -1)
    f.title:SetPoint("RIGHT", f, "RIGHT", -PAD - 14, 0)
    f.sub = Text(f, "GameFontHighlightSmall", C_LABEL)
    f.sub:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", 8, 1)
    f.sub:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(16, 16)
    f.close:SetPoint("TOPRIGHT", -4, -4)
    f.close.t = Text(f.close, "GameFontNormal", C_DIM, "CENTER")
    f.close.t:SetAllPoints(); f.close.t:SetText("X")
    f.close:SetScript("OnEnter", function(self) self.t:SetTextColor(1, 1, 1) end)
    f.close:SetScript("OnLeave", function(self) self.t:SetTextColor(C_DIM[1], C_DIM[2], C_DIM[3]) end)
    f.close:SetScript("OnClick", function() DB.hidden = true; f:Hide() end)

    local y = -PAD - 28 - 8
    f.sep1 = Line(f); PlaceLine(f.sep1, y)
    y = y - 6
    f.hCombat = Text(f, "GameFontDisableSmall", C_DIM, "RIGHT")
    f.hCombat:SetPoint("TOPRIGHT", COL1, y)
    f.hTotal = Text(f, "GameFontDisableSmall", C_DIM, "RIGHT")
    f.hTotal:SetPoint("TOPRIGHT", COL2, y)
    f.hTotal:SetText("TOTAL ARME")
    y = y - 14

    f.rows = {}
    for i, def in ipairs(ROWS) do
        local r = {}
        r.label = Text(f, "GameFontHighlightSmall", C_LABEL)
        r.label:SetPoint("TOPLEFT", PAD, y)
        r.a = Text(f, "GameFontHighlightSmall", C_TEXT, "RIGHT")
        r.a:SetPoint("TOPRIGHT", COL1, y)
        r.b = Text(f, "GameFontHighlight", C_TEXT, "RIGHT")
        r.b:SetPoint("TOPRIGHT", COL2, y + 1)
        r.label:SetText(def.label)
        f.rows[def.key] = r
        y = y - ROW
    end
    f.baseY = y

    f.sep2 = Line(f)
    f.oTitle = Text(f, "GameFontDisableSmall", C_DIM)
    f.oTitle:SetText("AUTRES ARMES  ·  DPS  ·  PROCS/MIN")
    f.others = {}
    for i = 1, MAX_OTHERS do
        local o = {}
        o.name = Text(f, "GameFontHighlightSmall", C_LABEL)
        o.val = Text(f, "GameFontHighlightSmall", C_TEXT, "RIGHT")
        f.others[i] = o
    end
    f.sep3 = Line(f)
    f.foot1 = Text(f, "GameFontHighlightSmall", C_LABEL)
    f.foot3 = Text(f, "GameFontHighlightSmall", C_LABEL)
    f.foot2 = Text(f, "GameFontDisableSmall", C_DIM)
    f.foot2:SetWordWrap(true)
    f.foot2:SetWidth(W - 2 * PAD)
    return f
end

local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }

local function Rate(hits, procs) if hits > 0 then return procs / hits * 100 end end
local function PPM(procs, t) if t and t > 0 then return procs / t * 60 end end
local function Or(v, fmt) if v == nil then return "—" end return fmt(v) end
local function PctS(v) return Comma(v) .. " %" end

local function Fill(r, a, b) r.a:SetText(a); r.b:SetText(b) end

local function Render()
    dirty = false
    if not panel or not panel:IsShown() then return end
    local f = panel
    local w = weapon
    if not w then
        f.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        f.title:SetText("Aucune arme en main")
        f.sub:SetText("")
    else
        f.icon:SetTexture(w.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        f.title:SetText("|cff" .. (QUALITY[w.quality or 1] or "ffffff") .. (w.name or ("objet " .. w.id)) .. "|r")
        if w.spellID then f.sub:SetText("Effet suivi : |cffffffff" .. (w.spellName or ("sort " .. w.spellID)) .. "|r")
        elseif w.proc then f.sub:SetText("Effet suivi : |cffffffff« chances quand vous touchez »|r")
        else f.sub:SetText("|cff7a7a7aPas d'effet « chances quand vous touchez »|r") end
    end

    local s = w and DB.weapons[w.id]
    local cf = (fight and fight.weapon and w and fight.weapon.id == w.id) and fight or nil
    f.hCombat:SetText(cf and cf.active and "|cff66d966EN COMBAT|r" or "DERNIER COMBAT")
    local R = f.rows

    -- Colonne « combat »
    local cTime = cf and (cf.time or (GetTime() - cf.start))
    local cDps = cf and (cf.damage and cf.damage / cTime or (cf.active and cf.liveOK and cf.live > 0 and cf.live / cTime))
    local cAvg = cf and cf.procDamage and cf.procs > 0 and cf.procDamage / cf.procs
    local cShare = cf and cf.procDamage and cf.damage and cf.damage > 0 and cf.procDamage / cf.damage * 100
    -- Colonne « total »
    local sDps = s and s.dmgTime > 0 and s.damage / s.dmgTime
    local sAvg = s and (s.avgProcs or 0) > 0 and s.avgDmg / s.avgProcs
    local sShare = s and s.damage > 0 and s.procDamage > 0 and s.procDamage / s.damage * 100

    Fill(R.dps, Or(cDps or nil, function(v) return Comma(v) end), Or(sDps or nil, function(v) return Comma(v) end))
    Fill(R.hits, cf and Thousands(cf.hits) or "—", s and Thousands(s.hits) or "—")
    Fill(R.procs, cf and Thousands(cf.procs) or "—", s and Thousands(s.procs) or "—")
    local cRate, sRate = cf and Rate(cf.hits, cf.procs), s and Rate(s.hits, s.procs)
    Fill(R.rate, Or(cRate, PctS), Or(sRate, PctS))
    Fill(R.ppm, Or(cf and PPM(cf.procs, cTime), function(v) return Comma(v, 2) end),
        Or(s and PPM(s.procs, s.time), function(v) return Comma(v, 2) end))
    Fill(R.avg, Or(cAvg or nil, function(v) return Comma(v, 0) end), Or(sAvg or nil, function(v) return Comma(v, 0) end))
    Fill(R.share, Or(cShare or nil, PctS), Or(sShare or nil, PctS))

    local y = f.baseY

    -- Autres armes
    local others = {}
    for id, o in pairs(DB.weapons) do
        if (not w or id ~= w.id) and o.fights > 0 then others[#others + 1] = o end
    end
    table.sort(others, function(a, b) return (a.last or 0) > (b.last or 0) end)
    y = y - 6
    if #others > 0 then
        PlaceLine(f.sep2, y); f.sep2:Show()
        y = y - 6
        f.oTitle:SetPoint("TOPLEFT", PAD, y); f.oTitle:Show()
        y = y - 14
    else
        f.sep2:Hide(); f.oTitle:Hide()
    end
    for i = 1, MAX_OTHERS do
        local row, o = f.others[i], others[i]
        if o then
            row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT", PAD, y)
            row.name:SetPoint("RIGHT", f, "RIGHT", -110, 0)
            row.name:SetText("|cff" .. (QUALITY[o.quality or 1] or "ffffff") .. (o.name or (o.link and o.link:match("|h%[(.-)%]|h")) or "?") .. "|r")
            row.val:ClearAllPoints(); row.val:SetPoint("TOPRIGHT", COL2, y)
            local dps = o.dmgTime > 0 and Comma(o.damage / o.dmgTime) or "—"
            local ppm = (o.proc or o.spellID) and PPM(o.procs, o.time)
            row.val:SetText(dps .. "  ·  " .. (ppm and Comma(ppm, 2) or "—"))
            row.name:Show(); row.val:Show()
            y = y - ROW
        else
            row.name:Hide(); row.val:Hide()
        end
    end

    -- Pied
    y = y - 2
    PlaceLine(f.sep3, y)
    y = y - 6
    f.foot1:ClearAllPoints(); f.foot1:SetPoint("TOPLEFT", PAD, y)
    f.foot1:SetText(s and format("%d combat%s  ·  %s en combat", s.fights, s.fights > 1 and "s" or "", Duration(s.time))
        or "Aucun combat avec cette arme pour l'instant")
    y = y - 14
    -- Précision du taux (intervalle de confiance à 95 %)
    if s and s.hits > 0 and w and w.proc then
        local p = s.procs / s.hits
        local half = 1.96 * sqrt(max(p * (1 - p), 0.0001) / s.hits) * 100
        local c = (half <= 1) and C_GOOD or (half <= 2.5) and C_GOLD or C_BAD
        f.foot3:ClearAllPoints(); f.foot3:SetPoint("TOPLEFT", PAD, y)
        f.foot3:SetText(format("Précision du taux : |cff%02x%02x%02x± %s pts|r", round(c[1] * 255), round(c[2] * 255), round(c[3] * 255),
            Comma(half)))
        f.foot3:Show()
        y = y - 14
    else
        f.foot3:Hide()
    end
    local notes = {}
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then
        notes[#notes + 1] = "Compteur de dégâts de Blizzard absent : DPS et contrôle des procs indisponibles."
    end
    if #notes == 0 then notes[1] = "Jouez seul et gardez l'ennemi en cible. /procs aide" end
    f.foot2:ClearAllPoints(); f.foot2:SetPoint("TOPLEFT", PAD, y)
    f.foot2:SetText(table.concat(notes, "\n"))
    y = y - f.foot2:GetStringHeight() - PAD
    f:SetHeight(-y)
end

---------------------------------------------------------------------------
-- Événements
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local acc = 0
ev:SetScript("OnUpdate", function(_, elapsed)
    if pendT and GetTime() ~= pendT then Flush() end
    acc = acc + elapsed
    local live = fight and fight.active
    if acc >= (live and 0.25 or 1) and (dirty or live) then acc = 0; Render() end
end)

local function RefreshWeapon()
    local w = ReadWeapon()
    weapon = w
    if w then WeaponStats(w) end
    dirty = true
end

ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, a1, a2, a3, a4, a5)
    if event == "UNIT_COMBAT" then
        -- a1 = unité, a2 = action, a3 = drapeau (CRITICAL…), a4 = montant (secret), a5 = école
        if Readable(a2) == "WOUND" and Readable(a5) == 1 then OnTargetHit(a4) end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if not fight or not fight.active then NewFight() end
        dirty = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        if fight and fight.active then
            Flush()
            local f = fight
            f.active, f.stop = false, GetTime()
            -- le compteur de Blizzard redevient lisible juste après le combat
            C_Timer.After(0.5, function()
                local ok, err = pcall(FinishFight, f)
                if not ok then Print("erreur — " .. tostring(err)) end
            end)
        end
        dirty = true
    elseif event == "PLAYER_TARGET_CHANGED" then
        Flush()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if a1 == SLOT_MAINHAND then RefreshWeapon() end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if weapon and (not weapon.name or not weapon.icon or not weapon.proc) then RefreshWeapon() end
    elseif event == "PLAYER_LOGIN" then
        ProcMeterDB = ProcMeterDB or {}
        DB = ProcMeterDB
        DB.weapons = DB.weapons or {}
        panel = CreatePanel()
        panel:Place()
        if DB.hidden then panel:Hide() end
        RefreshWeapon()
        if not pcall(self.RegisterUnitEvent, self, "UNIT_COMBAT", "target") then
            pcall(self.RegisterEvent, self, "UNIT_COMBAT")
        end
        for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED",
            "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED" }) do pcall(self.RegisterEvent, self, e) end
    end
end)

-- Si UNIT_COMBAT n'a pas pu être limité à la cible, on filtre ici
do
    local orig = ev:GetScript("OnEvent")
    ev:SetScript("OnEvent", function(self, event, a1, ...)
        if event == "UNIT_COMBAT" and Readable(a1) ~= "target" then return end
        return orig(self, event, a1, ...)
    end)
end

---------------------------------------------------------------------------
-- Commandes
---------------------------------------------------------------------------
SLASH_PROCMETER1 = "/procs"
SLASH_PROCMETER2 = "/procmeter"
SlashCmdList.PROCMETER = function(msg)
    local cmd, arg = (msg or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "" then
        DB.hidden = panel:IsShown() or nil
        panel:SetShown(not DB.hidden)
        dirty = true
    elseif cmd == "reset" then
        if arg == "tout" or arg == "all" then
            wipe(DB.weapons); fight = nil
            Print("toutes les armes remises à zéro.")
        elseif weapon then
            DB.weapons[weapon.id] = nil
            if fight and fight.weapon and fight.weapon.id == weapon.id and not fight.active then fight = nil end
            WeaponStats(weapon)
            Print((weapon.name or "arme") .. " remise à zéro.")
        end
        dirty = true
    elseif cmd == "liste" or cmd == "list" then
        local any
        for _, o in pairs(DB.weapons) do
            if o.fights > 0 then
                any = true
                local dps = o.dmgTime > 0 and Comma(o.damage / o.dmgTime) or "—"
                local rate = Rate(o.hits, o.procs)
                Print(format("%s : DPS %s, %s procs / %s coups (%s), %s procs/min, %d combats",
                    o.link or o.name or "?", dps, Thousands(o.procs), Thousands(o.hits),
                    rate and PctS(rate) or "—", Comma(PPM(o.procs, o.time) or 0, 2), o.fights))
            end
        end
        if not any then Print("aucune arme mesurée pour l'instant.") end
    elseif cmd == "info" then
        -- Diagnostic : ce que le client renvoie pour l'arme en main
        local link = Safe(GetInventoryItemLink, "player", SLOT_MAINHAND)
        Print("lien : " .. Show(link))
        Print(format("API : C_Item.GetItemInfo %s, GetItemInfo %s, C_Item.GetItemSpell %s, GetItemSpell %s, C_TooltipInfo %s",
            Show(C_Item and C_Item.GetItemInfo ~= nil), Show(GetItemInfo ~= nil),
            Show(C_Item and C_Item.GetItemSpell ~= nil), Show(GetItemSpell ~= nil), Show(C_TooltipInfo ~= nil)))
        if link and GetItemSpellFn then
            local ok, a, b = pcall(GetItemSpellFn, link)
            Print(format("GetItemSpell : %s, %s, %s", Show(ok), Show(a), Show(b)))
        end
        Print("préfixe cherché : " .. Show(ITEM_SPELL_TRIGGER_ONPROC))
        if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
            local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", SLOT_MAINHAND)
            if ok and type(data) == "table" and type(Readable(data.lines)) == "table" then
                for i, line in ipairs(data.lines) do
                    Print(format("%d. %s%s", i, Show(line.leftText),
                        line.spellID and (" (sort " .. Show(line.spellID) .. ")") or ""))
                end
            else
                Print("infobulle illisible : " .. Show(ok) .. " " .. Show(data))
            end
        end
    elseif cmd == "debug" then
        DB.debug = not DB.debug or nil
        Print("détail des procs dans le chat : " .. (DB.debug and "activé" or "désactivé"))
    elseif cmd == "taille" or cmd == "size" then
        local n = tonumber((arg:gsub(",", ".")))
        if n and n > 5 then n = n / 100 end
        if n and n >= 0.5 and n <= 3 then
            DB.scale = n; panel:Place()
            Print(format("taille : %d %%.", round(n * 100)))
        else
            Print("ex. : /procs taille 120 (de 50 à 300)")
        end
    elseif cmd == "position" then
        DB.pos = nil; panel:Place()
        Print("panneau remis à sa place d'origine.")
    else
        Print("/procs — afficher ou masquer le panneau (cliquer-glisser pour le déplacer)")
        Print("/procs liste — résultats de toutes les armes dans le chat")
        Print("/procs reset — remettre l'arme en main à zéro (/procs reset tout : toutes les armes)")
        Print("/procs debug — écrire chaque proc détecté dans le chat")
        Print("/procs info — diagnostic de l'arme en main (nom, effet, infobulle)")
        Print("/procs taille <%> — taille du panneau (100 par défaut)")
        Print("/procs position — remettre le panneau à sa place d'origine")
    end
end
