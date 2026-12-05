-- Pints Recipe Sources: the Profession Book. Every recipe of every profession in one book - where each comes from
-- (trainer, vendor, drop, quest...), what it makes, which of your characters already know it or could learn it, what the
-- recipe goes for on the auction house, and an arrow on the map to where it drops or is sold. Mark the ones you want and
-- the Farm list gathers them by zone.
-- Open it with the minimap button, /rsrc book or /pbook.
local API = RecipeSourcesAPI
if not API or not API.BookEntries then return end
local D = RecipeSourcesData

local PROFS = { { 171, "Alchemy" }, { 164, "Blacksmithing" }, { 333, "Enchanting" }, { 202, "Engineering" }, { 165, "Leatherworking" },
	{ 197, "Tailoring" }, { 185, "Cooking" }, { 129, "First Aid" }, { 186, "Mining" } }
local PNAME = {}; for _, p in ipairs(PROFS) do PNAME[p[1]] = p[2] end
local CATS = { { "all", "All" }, { "drop", "Drops" }, { "vendor", "Vendors" }, { "trainer", "Trainers" }, { "other", "Quest / other" } }
local SHOWS = { { "all", "Everything" }, { "nobody", "Nobody knows" }, { "here", "Not on this character" }, { "bis", "On a BiS list" } }
local INK, INK2, HEAD = { 0.20, 0.12, 0.05 }, { 0.38, 0.27, 0.15 }, { 0.45, 0.10, 0.05 }
local CATCOL = { drop = "|cffa33a1a", vendor = "|cff1a5aa3", trainer = "|cff2a7a2a", other = "|cff7a4a8a" }
local CATTAG = { drop = "Drop", vendor = "Vendor", trainer = "Trainer", other = "Other" }

local W, H, LIST_W, ROW_H = 1000, 640, 440, 18
local book, rows, detail = nil, {}, nil
local state            -- RecipeSourcesDB.book
local list = {}        -- the rows shown on the left page
local selected

local function S()
	local DB = API.DB()
	if not DB then return { farm = {} } end
	DB.book = DB.book or {}
	local b = DB.book
	b.prof = b.prof or 197; b.cat = b.cat or "all"; b.show = b.show or "all"; b.farm = b.farm or {}
	return b
end
local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local function ItemName(id)
	if not id then return nil end
	local n, _, q = GII(id)
	if n then return n, q end
	if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end
local function ItemIcon(id)
	if not id then return nil end
	local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
	return f and f(id)
end
-- 10g 97s 99c, in dark ink on the page (gold, silver, copper letters coloured)
local function Money(c)
	if not c then return "-" end
	c = math.floor(c + 0.5)
	local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local G, S, C = "|cffb8860bg|r", "|cff7a7a7as|r", "|cffa0522dc|r"
	if g > 0 then return ("%d%s %02d%s %02d%s"):format(g, G, sv, S, cp, C) end
	if sv > 0 then return ("%d%s %02d%s"):format(sv, S, cp, C) end
	return cp .. C
end

---------------------------------------------------------------- your characters
local function RF()
	local A = _G.PintsAuctions
	if A and A.RF then return A.RF() end
	return (GetRealmName() or "?") .. " " .. (UnitFactionGroup("player") or "")
end
local function ClassName(name, class)
	local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if col then return ("|cff%02x%02x%02x%s|r"):format(col.r * 255, col.g * 255, col.b * 255, name) end
	return name
end
-- { knows = {"Name", ...}, could = {...}, low = {...} } from Pint's Professions' and Pint's Tips' notes of every character
local function Who(skill, e)
	local out = { knows = {}, could = {}, low = {} }
	local me = UnitName("player")
	local P = _G.PintsProfessionsDB
	local chars = P and P.chars and P.chars[RF()]
	local tk = PintsTipsDB and PintsTipsDB.knownRecipes
	local realm = GetRealmName and GetRealmName()
	if realm and issecretvalue and issecretvalue(realm) then realm = nil end
	local seen = {}
	local function add(n, class, knows, rank)
		if seen[n] then return end
		seen[n] = true
		local label = ClassName(n, class) .. (rank and ("|cff8a7050 " .. rank .. "|r") or "")
		if knows then out.knows[#out.knows + 1] = label
		elseif rank and rank >= e.learnedAt then out.could[#out.could + 1] = label
		elseif rank then out.low[#out.low + 1] = label .. "|cff8a7050 (needs " .. e.learnedAt .. ")|r" end
	end
	-- this character first, from Recipe Sources' own notes
	local myRank
	if chars and chars[me] and chars[me].skill and type(chars[me].skill[skill]) == "table" then myRank = chars[me].skill[skill][1] end
	if API.KnownHere(skill, e) then add(me, select(2, UnitClass("player")), true, myRank) end
	for n, ch in pairs(chars or {}) do
		local k = ch.known and ch.known[skill]
		local sk = ch.skill and ch.skill[skill]
		local rank = type(sk) == "table" and sk[1] or nil
		local tipsKnow = tk and realm and tk[realm] and tk[realm][n] and tk[realm][n][e.id]
		-- (a profession rank: known once their skill cap is past it)
		if e.rankUp and type(sk) == "table" and API.RankKnown(skill, e, sk[1], sk[2]) then tipsKnow = true end
		if rank or (k and k[e.id]) or tipsKnow then add(n, ch.class, (k and k[e.id]) or tipsKnow, rank) end
	end
	return out
end

---------------------------------------------------------------- BiS enchants (Pint's Alts' BiS Journey lists)
-- every enchant on any spec's list, by its spell (or the item it makes - an arcanum, an armor kit): which specs, which
-- slot, and whether it's their best or a fallback
local SLOTNAME = { finger = "Ring", trinket = "Trinket", head = "Head", neck = "Neck", shoulder = "Shoulders", back = "Back", chest = "Chest", wrist = "Wrists", hands = "Hands",
	waist = "Waist", legs = "Legs", feet = "Feet", mainhand = "Main hand", offhand = "Off hand", twohand = "Two-hand", ranged = "Ranged" }
local bisIdx
local function SpecName(slug)
	return (slug:gsub("%-dps%-", " (DPS) "):gsub("%-tank%-", " (tank) "):gsub("%-", " "):gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end):gsub("%(Dps%)", "(DPS)"):gsub("%(Tank%)", "(tank)"))
end
local function BisIndex()
	if bisIdx then return bisIdx end
	bisIdx = { s = {}, i = {}, g = {} }
	-- crafted gear on the BiS gear lists (Pint's Alts, BisData.lua): by level bracket, 60 being endgame
	local G = _G.PintsBisData
	for spec, brackets in pairs(G and G.specs or {}) do
		for bracket, slots in pairs(brackets) do
			for slot, ids in pairs(slots) do
				for rank, id in ipairs(ids) do
					bisIdx.g[id] = bisIdx.g[id] or {}
					table.insert(bisIdx.g[id], { spec = spec, slot = slot, rank = rank, bracket = bracket, gear = true, leveling = bracket < 60 })
				end
			end
		end
	end
	local E = _G.PintsBisJourneyEnchants
	for spec, slots in pairs(E and E.specs or {}) do
		for slot, list in pairs(slots) do
			for rank, e in ipairs(list) do
				local t = (e[1] == "s") and bisIdx.s or bisIdx.i
				t[e[2]] = t[e[2]] or {}
				table.insert(t[e[2]], { spec = spec, slot = slot, rank = rank, leveling = E.note and E.note[spec] and true or false })
			end
		end
	end
	return bisIdx
end
-- the specs that want this recipe's enchant (by its spell, or the item it makes)
local function BisFor(e)
	local idx = BisIndex()
	local out = {}
	for _, x in ipairs(idx.s[e.id] or {}) do out[#out + 1] = x end
	if e.made then
		for _, x in ipairs(idx.i[e.made] or {}) do out[#out + 1] = x end
		for _, x in ipairs(idx.g[e.made] or {}) do out[#out + 1] = x end
	end
	return out
end
-- the row's colour: green - #1 on an endgame list; yellow - on an endgame list, not #1; pink - only on lower-level
-- (leveling) lists. nil when it's on none.
local BISCOL = { green = { 0.25, 0.75, 0.25 }, yellow = { 0.95, 0.80, 0.10 }, pink = { 0.95, 0.45, 0.70 } }
local BISHEX = { green = "2a8a2a", yellow = "b8860b", pink = "c0508a" }
local BISTAG = { green = "[BiS]", yellow = "[BiS list]", pink = "[leveling BiS]" }
local function BisLevel(list)
	local lvl
	for _, x in ipairs(list) do
		if not x.leveling then
			if x.rank == 1 then return "green" end
			lvl = "yellow"
		elseif not lvl then lvl = "pink" end
	end
	return lvl
end

---------------------------------------------------------------- the map arrow
local function Arrow(e, s)
	if not (s and s.map and s.x and s.y) then return end
	local title = e.name .. " - " .. (s.line or "")
	if TomTom and TomTom.AddWaypoint then
		pcall(TomTom.AddWaypoint, TomTom, s.map, s.x / 100, s.y / 100, { title = title })
	elseif C_Map and C_Map.SetUserWaypoint and UiMapPoint then
		local ok = pcall(function()
			if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(s.map) then error("no") end
			C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x / 100, s.y / 100))
			if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
		end)
		if not ok then print("|cff66ccffRecipe Sources:|r can't put a pin on that map.") return end
	else return end
	print(("|cff66ccffRecipe Sources:|r map arrow set - %s (%.0f, %.0f)"):format(title, s.x, s.y))
end

---------------------------------------------------------------- what's listed
local function MainCat(e)
	-- the cheapest way to get it, for the list's tag: trainer before vendor before drop
	local best
	for _, s in ipairs(e.sources) do
		if not s.other then
			if s.cat == "trainer" then return "trainer" end
			if s.cat == "vendor" then best = "vendor" elseif s.cat == "drop" and best ~= "vendor" then best = "drop" elseif not best then best = s.cat end
		end
	end
	return best or (e.sources[1] and e.sources[1].cat) or "other"
end
local function HasCat(e, cat)
	if cat == "all" then return true end
	for _, s in ipairs(e.sources) do if s.cat == cat then return true end end
end
local function Build()
	local st = S()
	wipe(list)
	local q = book.search:GetText()
	q = (q and q ~= "") and q:lower() or nil
	if st.view == "farm" then
		-- the farm list: every marked recipe, any profession, under the zone where it drops or is sold
		local byZone, zones = {}, {}
		for _, p in ipairs(PROFS) do
			for _, e in ipairs(API.BookEntries(p[1])) do
				if st.farm[e.id] and (not q or e.name:lower():find(q, 1, true)) then
					local z
					for _, s in ipairs(e.sources) do if not s.other and s.zone and s.cat ~= "trainer" then z = s.zone; break end end
					if not z then for _, s in ipairs(e.sources) do if s.zones and s.zones[1] then z = "World drop (" .. s.zones[1] .. ")"; break end end end
					z = z or "Anywhere"
					if not byZone[z] then byZone[z] = {}; zones[#zones + 1] = z end
					byZone[z][#byZone[z] + 1] = { e = e, skill = p[1] }
				end
			end
		end
		table.sort(zones)
		for _, z in ipairs(zones) do
			list[#list + 1] = { head = z .. "  |cff8a7050(" .. #byZone[z] .. ")|r" }
			table.sort(byZone[z], function(a, b) return a.e.name < b.e.name end)
			for _, r in ipairs(byZone[z]) do list[#list + 1] = r end
		end
		if #list == 0 then list[1] = { head = "Nothing marked yet - pick a recipe and tick \"On my farm list\"." } end
		return
	end
	local band
	for _, e in ipairs(API.BookEntries(st.prof)) do
		local ok = HasCat(e, st.cat) and (not q or e.name:lower():find(q, 1, true))
		if ok and st.show == "bis" then ok = #BisFor(e) > 0
		elseif ok and st.show ~= "all" then
			local w = Who(st.prof, e)
			if st.show == "nobody" and #w.knows > 0 then ok = false end
			if st.show == "here" and API.KnownHere(st.prof, e) then ok = false end
		end
		if ok then
			local b = e.learnedAt < 75 and "Apprentice (1-75)" or e.learnedAt < 150 and "Journeyman (75-150)" or e.learnedAt < 225 and "Expert (150-225)" or "Artisan (225-300)"
			if b ~= band then band = b; list[#list + 1] = { head = b } end
			list[#list + 1] = { e = e, skill = st.prof }
		end
	end
	if #list == 0 then list[1] = { head = "No recipes match." } end
end

---------------------------------------------------------------- the right page
local function ClearDetail()
	for _, f in ipairs(detail.items) do f:Hide() end
	detail.used = 0
end
local function DText(text, font, col, indent, gap)
	detail.used = detail.used + 1
	local f = detail.items[detail.used]
	if not f then
		f = CreateFrame("Button", nil, detail.child)
		f.t = f:CreateFontString(nil, "OVERLAY"); f.t:SetPoint("TOPLEFT"); f.t:SetJustifyH("LEFT")
		f:SetScript("OnEnter", function(self) if self.tip then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); self.tip(GameTooltip); GameTooltip:Show() end end)
		f:SetScript("OnLeave", function() GameTooltip:Hide() end)
		detail.items[detail.used] = f
	end
	f.t:SetFontObject(font or "GameFontNormal"); f.t:SetShadowOffset(0, 0)
	f.t:SetWidth(W - LIST_W - 80 - (indent or 0)); f.t:SetText(text)
	f.t:SetTextColor((col or INK)[1], (col or INK)[2], (col or INK)[3])
	f:ClearAllPoints(); f:SetPoint("TOPLEFT", indent or 0, -(detail.y + (gap or 4)))
	local h = f.t:GetStringHeight() or 14
	f:SetSize(W - LIST_W - 80 - (indent or 0), h)
	detail.y = detail.y + (gap or 4) + h
	f:SetScript("OnClick", nil); f.tip = nil
	f:Show()
	return f
end
local function ShowDetail()
	if not detail then return end
	ClearDetail(); detail.y = 0
	local r = selected
	if not r or not r.e then
		DText("Pick a recipe on the left.", "GameFontNormalLarge", INK2, 0, 20)
		detail.farm:Hide(); detail.child:SetHeight(100); return
	end
	local e, skill = r.e, r.skill
	local st = S()
	DText(e.name, "QuestTitleFont", HEAD, 0, 2)
	DText(("Requires %s (%d)"):format(PNAME[skill] or "?", e.learnedAt) .. (e.spec and ("  |cff8a7050- " .. (GetSpellInfo and GetSpellInfo(e.spec) or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.spec)) or "a specialisation") .. " only|r") or ""), "GameFontNormal", INK2)
	if e.itemID then
		local f = DText("Recipe item: " .. (ItemName(e.itemID) or ("item " .. e.itemID)), "GameFontNormalSmall", INK2)
		f.tip = function(tt) tt:SetItemByID(e.itemID) end
		-- a reputation the recipe asks for (its tooltip's "Requires <faction> - <standing>")
		local rep = API.RepNeeded and API.RepNeeded(e.itemID)
		if rep then DText("|cffa33a1aRequires reputation:|r " .. rep, "GameFontNormal", INK) end
	end
	-- what it makes, and the reagents
	if e.made and e.made > 0 then
		DText("Makes", "GameFontNormalLarge", HEAD, 0, 12)
		local f = DText("|T" .. (ItemIcon(e.made) or 134400) .. ":16|t " .. (ItemName(e.made) or ("item " .. e.made)), "GameFontNormal", INK, 8)
		f.tip = function(tt) tt:SetItemByID(e.made) end
		local regs = {}
		for _, rg in ipairs(e.reagents or {}) do regs[#regs + 1] = rg[2] .. "x " .. (ItemName(rg[1]) or ("item " .. rg[1])) end
		if #regs > 0 then DText(table.concat(regs, ",  "), "GameFontNormalSmall", INK2, 8) end
	end
	-- where to get it
	DText("Where to get it", "GameFontNormalLarge", HEAD, 0, 12)
	for _, s in ipairs(e.sources) do
		local col = CATCOL[s.cat] or "|cff000000"
		local arrow = (s.map and s.x) and "  |cff1a5aa3[map arrow]|r" or ""
		local line = s.line or "?"
		if s.kind == "world" and s.zones and #s.zones > 0 then line = line end
		local f = DText(col .. "-|r " .. line:gsub("|cff40ff40", "|cff1a7a1a") .. arrow, "GameFontNormal", INK, 8)
		if s.map and s.x then
			f:SetScript("OnClick", function() Arrow(e, s) end)
			f.tip = function(tt) tt:AddLine(s.line or ""); tt:AddLine(("Click: arrow to %s (%.0f, %.0f)"):format(s.zone or "there", s.x, s.y), 0.5, 0.8, 1) end
		end
	end
	if #e.sources == 0 then DText("No source known.", "GameFontNormal", INK2, 8) end
	-- your characters
	DText("Your characters", "GameFontNormalLarge", HEAD, 0, 12)
	local w = Who(skill, e)
	if #w.knows > 0 then DText("|cff1a7a1aAlready knows:|r " .. table.concat(w.knows, ", "), "GameFontNormal", INK, 8) end
	if #w.could > 0 then DText("|cff8a5a10Could learn:|r " .. table.concat(w.could, ", "), "GameFontNormal", INK, 8) end
	if #w.low > 0 then DText("|cff8a7050Skill too low:|r " .. table.concat(w.low, ", "), "GameFontNormalSmall", INK2, 8) end
	if #w.knows + #w.could + #w.low == 0 then DText("None of your characters has " .. (PNAME[skill] or "this profession") .. " (that Pint's Professions has seen).", "GameFontNormalSmall", INK2, 8) end
	-- the auction house
	local A = _G.PintsAuctions
	if e.itemID and A and A.Price then
		DText("Auction house (the recipe)", "GameFontNormalLarge", HEAD, 0, 12)
		local p, t = A.Price(e.itemID)
		local parts = {}
		parts[#parts + 1] = "Latest scan: " .. (p and Money(p) or "|cff8a7050not seen|r") .. ((p and t and A.Ago) and ("|cff8a7050 (" .. A.Ago(t) .. ")|r") or "")
		DText(parts[1], "GameFontNormal", INK, 8)
		if A.Average then
			local a3, n3 = A.Average(e.itemID, 3)
			local a7, n7 = A.Average(e.itemID, 7)
			local aa, na = A.Average(e.itemID, nil)
			local t2 = {}
			if a3 then t2[#t2 + 1] = "3-day " .. Money(a3) end
			if a7 then t2[#t2 + 1] = "7-day " .. Money(a7) end
			if aa then t2[#t2 + 1] = "all-time " .. Money(aa) .. "|cff8a7050 (" .. na .. " days)|r" end
			if #t2 > 0 then DText("Averages: " .. table.concat(t2, "   "), "GameFontNormalSmall", INK2, 8) end
		end
	end
	-- which specs' best-in-slot lists have this enchant
	local bis = BisFor(e)
	if #bis > 0 then
		DText("On BiS lists", "GameFontNormalLarge", HEAD, 0, 12)
		-- endgame first, then by rank; gear lists name their level bracket
		table.sort(bis, function(a, b)
			if a.leveling ~= b.leveling then return not a.leveling end
			if a.rank ~= b.rank then return a.rank < b.rank end
			if (a.bracket or 60) ~= (b.bracket or 60) then return (a.bracket or 60) > (b.bracket or 60) end
			return a.spec < b.spec
		end)
		local shown = 0
		for _, x in ipairs(bis) do
			shown = shown + 1
			if shown > 30 then DText("|cff8a7050...and " .. (#bis - 30) .. " more|r", "GameFontNormalSmall", INK2, 8, 2); break end
			local col = (not x.leveling) and (x.rank == 1 and BISHEX.green or BISHEX.yellow) or BISHEX.pink
			local tag = x.rank == 1 and "best" or ("choice " .. x.rank)
			local where = x.gear and ("gear, level " .. x.bracket .. " list") or (x.leveling and "enchant, leveling list" or "enchant")
			DText(("|cff%s%s|r - %s  |cff%s(%s)|r  |cff8a7050%s|r"):format(col, SpecName(x.spec), SLOTNAME[x.slot] or (x.slot:gsub("^%l", string.upper)), col, tag, where), "GameFontNormal", INK, 8, 2)
		end
	end
	-- the farm list tick
	detail.farm:ClearAllPoints(); detail.farm:SetPoint("TOPLEFT", detail.child, "TOPLEFT", -4, -(detail.y + 14))
	detail.farm:SetChecked(st.farm[e.id] and true or false); detail.farm:Show()
	detail.y = detail.y + 40
	detail.child:SetHeight(detail.y + 10)
end

---------------------------------------------------------------- the left page
local function Row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, book.listChild)
	r:SetSize(LIST_W - 40, ROW_H); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(); r.hl:SetColorTexture(0.55, 0.35, 0.1, 0.18); r.hl:Hide()
	r.bis = r:CreateTexture(nil, "BACKGROUND", nil, -1); r.bis:SetAllPoints(); r.bis:Hide()
	r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(14, 14); r.icon:SetPoint("LEFT", 2, 0)
	r.t = r:CreateFontString(nil, "OVERLAY", "GameFontNormal"); r.t:SetPoint("LEFT", 20, 0); r.t:SetJustifyH("LEFT"); r.t:SetWidth(LIST_W - 150); r.t:SetShadowOffset(0, 0)
	r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); r.tag:SetPoint("RIGHT", -4, 0); r.tag:SetShadowOffset(0, 0)
	r:SetScript("OnClick", function(self) if self.data and self.data.e then selected = self.data; book.Refresh(true) end end)
	rows[i] = r
	return r
end
local function DrawList()
	local st = S()
	for i, d in ipairs(list) do
		local r = Row(i)
		r.data = d
		if d.head then
			r.icon:Hide(); r.tag:SetText(""); r.bis:Hide()
			r.t:SetFontObject("GameFontNormalLarge"); r.t:SetText(d.head); r.t:SetTextColor(HEAD[1], HEAD[2], HEAD[3])
			r:EnableMouse(false); r.hl:Hide()
		else
			local e = d.e
			r:EnableMouse(true)
			r.icon:SetTexture(ItemIcon(e.made) or ItemIcon(e.itemID) or 134939); r.icon:Show()
			local known = API.KnownHere(d.skill, e)
			r.t:SetFontObject("GameFontNormal")
			local lvl = BisLevel(BisFor(e))
			r.t:SetText(("|cff8a7050%d|r  %s%s%s"):format(e.learnedAt, known and "|cff1a7a1a" or "", e.name, known and " (known)|r" or "") .. (st.farm[e.id] and "  |cffa33a1a*|r" or "")
				.. (lvl and ("  |cff" .. BISHEX[lvl] .. BISTAG[lvl] .. "|r") or ""))
			r.bis:SetShown(lvl and true or false)
			if lvl then local c = BISCOL[lvl]; r.bis:SetColorTexture(c[1], c[2], c[3], lvl == "pink" and 0.20 or 0.26) end
			r.t:SetTextColor(INK[1], INK[2], INK[3])
			local c = MainCat(e)
			r.tag:SetText((CATCOL[c] or "") .. (CATTAG[c] or "") .. "|r" .. (st.view == "farm" and ("|cff8a7050  " .. (PNAME[d.skill] or "") .. "|r") or ""))
			r.hl:SetShown(selected and selected.e == e)
		end
		r:Show()
	end
	for i = #list + 1, #rows do rows[i]:Hide() end
	book.listChild:SetHeight(math.max(1, #list * ROW_H))
end

---------------------------------------------------------------- the window
local function Btn(parent, text, w, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
	return b
end
local function Create()
	local st = S()
	book = CreateFrame("Frame", "RecipeSourcesBook", UIParent, "BackdropTemplate")
	book:SetSize(W, H); book:SetFrameStrata("HIGH"); book:SetClampedToScreen(true); book:SetToplevel(true)
	book:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
	book:SetBackdropColor(0.29, 0.17, 0.08, 1)
	if st.pos then book:SetPoint(st.pos[1], UIParent, st.pos[1], st.pos[2], st.pos[3]) else book:SetPoint("CENTER") end
	book:SetMovable(true); book:EnableMouse(true); book:RegisterForDrag("LeftButton")
	book:SetScript("OnDragStart", book.StartMoving)
	book:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); local p, _, _, x, y = self:GetPoint(); S().pos = { p, x, y } end)
	tinsert(UISpecialFrames, "RecipeSourcesBook")
	-- the two pages (parchment), with a spine between
	local function Page(x, w)
		local p = book:CreateTexture(nil, "BORDER"); p:SetPoint("TOPLEFT", x, -86); p:SetSize(w, H - 104)
		p:SetColorTexture(0.92, 0.85, 0.68, 1)
		local sh = book:CreateTexture(nil, "ARTWORK"); sh:SetAllPoints(p); sh:SetColorTexture(0.55, 0.40, 0.2, 0.10)
		return p
	end
	Page(16, LIST_W - 4); Page(LIST_W + 18, W - LIST_W - 34)
	local spine = book:CreateTexture(nil, "ARTWORK"); spine:SetPoint("TOPLEFT", LIST_W + 10, -86); spine:SetSize(10, H - 104); spine:SetColorTexture(0.2, 0.11, 0.05, 1)
	local title = book:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); title:SetPoint("TOPLEFT", 20, -14); title:SetText("|cffd4a017Pint's|r Profession Book")
	local close = CreateFrame("Button", nil, book, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -4, -4)
	book.search = CreateFrame("EditBox", nil, book, "SearchBoxTemplate"); book.search:SetSize(180, 20); book.search:SetPoint("TOPRIGHT", -40, -12)
	book.search:SetScript("OnTextChanged", function(self) if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end; book.Refresh() end)
	-- profession buttons, and the farm list
	book.profBtns = {}
	local x = 16
	for _, p in ipairs(PROFS) do
		local w = math.max(68, (#p[2]) * 7 + 16)
		local b = Btn(book, p[2], w, function() local s = S(); s.prof = p[1]; s.view = nil; selected = nil; book.Refresh() end)
		b:SetPoint("TOPLEFT", x, -36); b.skill = p[1]; book.profBtns[#book.profBtns + 1] = b
		x = x + w + 2
	end
	book.farmBtn = Btn(book, "Farm list", 90, function() local s = S(); s.view = (s.view ~= "farm") and "farm" or nil; selected = nil; book.Refresh() end)
	book.farmBtn:SetPoint("TOPLEFT", x + 8, -36)
	book.shopBtn = Btn(book, "BiS shopping lists", 140, function() API.MakeShoppingLists() end)
	book.shopBtn:SetPoint("LEFT", book.farmBtn, "RIGHT", 6, 0)
	book.shopBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:AddLine("BiS shopping lists")
		GameTooltip:AddLine("Makes two lists on Pint's Auctions' Shopping tab: \"BiS recipes\" - endgame BiS enchant and crafted-gear recipes this character hasn't learned - and this character's BiS gear it doesn't have. Only things seen on the auction house go in.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	book.shopBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- filters: source and who
	local function Cycle(label, opts, key, xx)
		local b = Btn(book, "", 170, nil)
		b:SetPoint("TOPLEFT", xx, -60)
		local function name() local s = S(); for _, o in ipairs(opts) do if o[1] == s[key] then return o[2] end end return opts[1][2] end
		b.Update = function() b:SetText(label .. ": " .. name()) end
		b:SetScript("OnClick", function()
			local s = S(); local i = 1
			for k, o in ipairs(opts) do if o[1] == s[key] then i = k end end
			s[key] = opts[i % #opts + 1][1]; selected = nil; book.Refresh()
		end)
		return b
	end
	book.catBtn = Cycle("Source", CATS, "cat", 16)
	book.showBtn = Cycle("Show", SHOWS, "show", 190)
	book.count = book:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); book.count:SetPoint("LEFT", book.showBtn, "RIGHT", 12, 0)
	-- left page: the list
	local sf = CreateFrame("ScrollFrame", nil, book, "UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 24, -94); sf:SetSize(LIST_W - 40, H - 120)
	book.listChild = CreateFrame("Frame", nil, sf); book.listChild:SetSize(LIST_W - 40, 1); sf:SetScrollChild(book.listChild)
	book.listScroll = sf
	-- right page: the recipe
	local df = CreateFrame("ScrollFrame", nil, book, "UIPanelScrollFrameTemplate")
	df:SetPoint("TOPLEFT", LIST_W + 32, -98); df:SetSize(W - LIST_W - 80, H - 126)
	detail = { items = {}, used = 0, y = 0 }
	detail.child = CreateFrame("Frame", nil, df); detail.child:SetSize(W - LIST_W - 80, 1); df:SetScrollChild(detail.child)
	detail.farm = CreateFrame("CheckButton", nil, detail.child, "UICheckButtonTemplate"); detail.farm:SetSize(26, 26)
	detail.farm.label = detail.farm:CreateFontString(nil, "OVERLAY", "GameFontNormal"); detail.farm.label:SetPoint("LEFT", detail.farm, "RIGHT", 2, 0)
	detail.farm.label:SetText("On my farm list"); detail.farm.label:SetTextColor(HEAD[1], HEAD[2], HEAD[3]); detail.farm.label:SetShadowOffset(0, 0)
	detail.farm:SetScript("OnClick", function(self)
		if not (selected and selected.e) then return end
		S().farm[selected.e.id] = self:GetChecked() and true or nil
		book.Refresh(true)
	end)
	-- (item names come in a moment after they're asked for)
	book:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	book:SetScript("OnEvent", function()
		if book.pend then return end
		book.pend = true
		C_Timer.After(0.5, function() book.pend = nil; if book:IsShown() then book.Refresh(true) end end)
	end)
	function book.Refresh(keepList)
		local s = S()
		for _, b in ipairs(book.profBtns) do
			local on = s.view ~= "farm" and b.skill == s.prof
			b:GetFontString():SetTextColor(on and 1 or 0.75, on and 0.82 or 0.75, on and 0.1 or 0.75)
			if b.LockHighlight then if on then b:LockHighlight() else b:UnlockHighlight() end end
		end
		local nFarm = 0; for _ in pairs(s.farm) do nFarm = nFarm + 1 end
		book.farmBtn:SetText("Farm list (" .. nFarm .. ")")
		if s.view == "farm" then book.farmBtn:LockHighlight() else book.farmBtn:UnlockHighlight() end
		book.catBtn.Update(); book.showBtn.Update()
		book.catBtn:SetShown(s.view ~= "farm"); book.showBtn:SetShown(s.view ~= "farm")
		Build()
		local n = 0; for _, d in ipairs(list) do if d.e then n = n + 1 end end
		book.count:SetText(n .. " recipes"); book.count:SetTextColor(0.9, 0.8, 0.6)
		if not keepList then book.listScroll:SetVerticalScroll(0) end
		DrawList()
		ShowDetail()
	end
end
---------------------------------------------------------------- shopping lists for Pint's Auctions
-- Two lists on the auction house's Shopping tab, made fresh each time:
--   "BiS recipes": recipes for enchants and crafted gear on an endgame BiS list (green or yellow) that this character
--   hasn't learned, whose recipe has been seen on the auction house (so it can be bought there);
--   "BiS gear (<name>)": this character's BiS gear for its spec - the level-60 list and the one for its level - that it
--   doesn't have (worn, in bags or bank), seen on the auction house.
local function Seen(A, id)
	if not id then return false end
	if A.Price and A.Price(id) then return true end
	if A.Average and A.Average(id, nil) then return true end
	return false
end
function API.MakeShoppingLists(quiet)
	local A = _G.PintsAuctions
	if not (A and A.db and A.db.lists) then if not quiet then print("|cff66ccffRecipe Sources:|r Pint's Auctions isn't loaded - the lists go into its Shopping tab.") end return end
	-- recipes
	local terms, have = {}, {}
	for _, p in ipairs(PROFS) do
		for _, e in ipairs(API.BookEntries(p[1])) do
			local lvl = BisLevel(BisFor(e))
			if (lvl == "green" or lvl == "yellow") and e.itemID and not API.KnownHere(p[1], e) and Seen(A, e.itemID) then
				local n = ItemName(e.itemID)
				if n and not have[n] then have[n] = true; terms[#terms + 1] = { text = n, exact = true } end
			end
		end
	end
	A.db.lists["BiS recipes"] = terms
	-- gear
	local me = UnitName("player")
	local gear, seen = {}, {}
	local G = _G.PintsBisData
	local L = _G.PintsLedgerDB
	local rec = L and L.chars and L.chars[GetRealmName()] and L.chars[GetRealmName()][me]
	local cls = select(2, UnitClass("player")):lower()
	local spec = L and L.ui and L.ui.bisSpec and L.ui.bisSpec[GetRealmName() .. "." .. me]
	if not (spec and G and G.specs and G.specs[spec]) then
		local sp = rec and rec.spec and rec.spec:lower():gsub(" combat$", ""):gsub("%s+", "-")
		if sp == "feral" then sp = "feral-dps" end
		spec = sp and G and G.specs and G.specs[sp .. "-" .. cls] and (sp .. "-" .. cls) or nil
	end
	if spec then
		local lvl = UnitLevel("player") or 60
		local br = 20; for _, b in ipairs({ 20, 30, 40, 50, 60 }) do if lvl >= b then br = b end end
		for _, bracket in ipairs({ 60, br }) do
			for _, ids in pairs(G.specs[spec][bracket] or {}) do
				for _, id in ipairs(ids) do
					if not seen[id] then
						seen[id] = true
						local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
						if count == 0 and Seen(A, id) then
							local n = ItemName(id)
							if n then gear[#gear + 1] = { text = n, exact = true } end
						end
					end
				end
			end
		end
	end
	local gname = "BiS gear (" .. me .. ")"
	A.db.lists[gname] = gear
	if not quiet then
		print(("|cff66ccffRecipe Sources:|r shopping lists made for Pint's Auctions - \"BiS recipes\" (%d) and \"%s\" (%d%s). Only items seen on the auction house are in them; a full scan finds more."):format(#terms, gname, #gear, spec and "" or ", no BiS spec known for this character"))
	end
	return #terms, #gear
end

-- (kept up to date: made again, quietly, each time you open the auction house)
do
	local ah = CreateFrame("Frame")
	pcall(ah.RegisterEvent, ah, "AUCTION_HOUSE_SHOW")
	ah:SetScript("OnEvent", function() pcall(API.MakeShoppingLists, true) end)
end

local function Toggle()
	-- (a new window starts out shown: hidden first, so the first click opens it instead of closing it)
	if not book then Create(); book:Hide() end
	if book:IsShown() then book:Hide() else book:Show(); book.Refresh() end
end
API.ToggleBook = Toggle

---------------------------------------------------------------- minimap button, slash
SLASH_PINTSBOOK1 = "/pbook"
SLASH_PINTSBOOK2 = "/professionbook"
SlashCmdList.PINTSBOOK = function(msg)
	if (msg or ""):lower():match("^%s*shop") then API.MakeShoppingLists(); return end
	if (msg or ""):lower():match("minimap") then
		local s = S(); s.minimap = s.minimap or {}; s.minimap.hide = not s.minimap.hide
		local Icon = LibStub and LibStub("LibDBIcon-1.0", true)
		if Icon and Icon:IsRegistered("PintsProfessionBook") then if s.minimap.hide then Icon:Hide("PintsProfessionBook") else Icon:Show("PintsProfessionBook") end
		elseif API.bookButton then API.bookButton:SetShown(not s.minimap.hide) end
		return
	end
	Toggle()
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
	local s = S(); s.minimap = s.minimap or {}
	local ICON = "Interface\\Icons\\INV_Misc_Book_11"
	local function Tip(tt) tt:AddLine("Pint's Profession Book"); tt:AddLine("Every recipe, where it comes from, who knows it", 1, 1, 1); tt:AddLine("Click: open   /pbook minimap: hide", 0.6, 0.6, 0.6) end
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	local Icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if LDB and Icon then
		local obj = LDB:NewDataObject("PintsProfessionBook", { type = "launcher", text = "Profession Book", icon = ICON, OnClick = Toggle, OnTooltipShow = Tip })
		pcall(Icon.Register, Icon, "PintsProfessionBook", obj, s.minimap)
		return
	end
	local b = CreateFrame("Button", "PintsProfessionBookMinimapButton", Minimap)
	b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local ic = b:CreateTexture(nil, "BACKGROUND"); ic:SetTexture(ICON); ic:SetSize(20, 20); ic:SetPoint("CENTER", 0, 1); ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local border = b:CreateTexture(nil, "OVERLAY"); border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); border:SetSize(53, 53); border:SetPoint("TOPLEFT")
	local function Place() local a = math.rad(s.minimap.angle or 215); b:ClearAllPoints(); b:SetPoint("CENTER", Minimap, "CENTER", 80 * math.cos(a), 80 * math.sin(a)) end
	Place()
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", function()
		local mx, my = Minimap:GetCenter(); local px, py = GetCursorPosition(); local sc = Minimap:GetEffectiveScale()
		s.minimap.angle = math.deg(math.atan2(py / sc - my, px / sc - mx)); Place() end) end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnClick", Toggle)
	b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_LEFT"); Tip(GameTooltip); GameTooltip:Show() end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetShown(not s.minimap.hide)
	API.bookButton = b
end)
