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
local SHOWS = { { "all", "Everything" }, { "nobody", "Nobody knows" }, { "here", "Not on this character" }, { "bis", "On a BiS list" }, { "bisend", "Endgame BiS" } }
local INK, INK2, HEAD = { 0.20, 0.12, 0.05 }, { 0.38, 0.27, 0.15 }, { 0.45, 0.10, 0.05 }
local CATCOL = { drop = "|cffa33a1a", vendor = "|cff1a5aa3", trainer = "|cff2a7a2a", other = "|cff7a4a8a" }
local CATTAG = { drop = "Drop", vendor = "Vendor", trainer = "Trainer", other = "Other" }

local W, H, LIST_W, ROW_H = 1000, 670, 440, 18
local PAGE_H = H - 134          -- (the pages; the tabs run along the bottom under them)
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
-- the zones a recipe can be had in (drops, vendors, quests - not trainers; a world drop under "World drop")
local function ZonesOf(e)
	local out, seen = {}, {}
	local function add(z) if z and not seen[z] then seen[z] = true; out[#out + 1] = z end end
	for _, s in ipairs(e.sources) do
		if not s.other then
			if s.cat == "trainer" then add("Trainers (cities)")
			elseif s.kind == "world" then add("World drop" .. (s.zones and s.zones[1] and (" (" .. s.zones[1] .. ")") or ""))
			else add(s.zone or (s.text and s.text:match("%(([^%(%)]+)%)%s*$")) or nil) end
		end
	end
	if #out == 0 then add("Anywhere / not known") end
	return out
end
local function Build()
	local st = S()
	wipe(list)
	local q = book.search:GetText()
	q = (q and q ~= "") and q:lower() or nil
	if st.view == "vendor" then
		-- vendors: recipes a reputation buys, by faction (the standing each asks for), then the other vendors one by one
		local byG, groups, isRep, kind = {}, {}, {}, {}
		local function put(g, it) if not byG[g] then byG[g] = {}; groups[#groups + 1] = g end; byG[g][#byG[g] + 1] = it end
		for _, e in ipairs(API.BookEntries(st.prof)) do
			local ok = (not q or e.name:lower():find(q, 1, true))
			if ok and st.show == "bis" then ok = #BisFor(e) > 0
			elseif ok and st.show == "bisend" then local l = BisLevel(BisFor(e)); ok = l == "green" or l == "yellow"
			elseif ok and st.show == "nobody" then ok = #Who(st.prof, e).knows == 0
			elseif ok and st.show == "here" then ok = not API.KnownHere(st.prof, e) end
			if ok and st.hideKnown and API.KnownHere(st.prof, e) then ok = false end
			if ok then
				local vends = {}
				for _, sv in ipairs(e.sources) do if sv.cat == "vendor" and not sv.other then vends[#vends + 1] = sv end end
				if #vends > 0 then
					local repTxt = e.itemID and API.RepNeeded and API.RepNeeded(e.itemID)
					local fac, standing
					if repTxt then fac, standing = repTxt:match("^(.-) %- (%a+)$") end
					local lines = {}; for _, sv in ipairs(vends) do lines[#lines + 1] = sv.line end
					if fac then
						local g = fac .. "  |cff8a7050(reputation)|r"
						isRep[g] = true
						local v1 = vends[1]
						put(g, { e = e, skill = st.prof, lines = lines, standing = standing, limited = v1.limited,
							vname = v1.name or (v1.npc and D.npc[v1.npc] and D.npc[v1.npc][1]) })
					else
						for _, sv in ipairs(vends) do
							local who = sv.name or (sv.npc and D.npc[sv.npc] and D.npc[sv.npc][1]) or "Vendor"
							local g = who .. (sv.zone and ("  |cff8a7050- " .. sv.zone .. "|r") or "")
							put(g, { e = e, skill = st.prof, lines = { sv.line }, limited = sv.limited, vname = who })
							if sv.limited then kind[g] = 2 end
						end
					end
				end
			end
		end
		-- 1 reputation, 2 vendors with limited-supply recipes, 3 vendors whose recipes are always in stock
		for _, g in ipairs(groups) do kind[g] = isRep[g] and 1 or kind[g] or 3 end
		book.vendorKind = kind
		table.sort(groups, function(a, b)
			if kind[a] ~= kind[b] then return kind[a] < kind[b] end
			if #byG[a] ~= #byG[b] then return #byG[a] > #byG[b] end
			return a < b
		end)
		book.zoneData = byG
		if not st.vendorSel or not byG[st.vendorSel] then st.vendorSel = groups[1] end
		local STAND = { Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }
		local heads, HEAD = {}, { "Reputation", "Vendors with limited recipes", "Vendors - always in stock" }
		for _, g in ipairs(groups) do
			table.sort(byG[g], function(a, b)
				local sa, sb = STAND[a.standing or ""] or 0, STAND[b.standing or ""] or 0
				if sa ~= sb then return sa < sb end
				if (a.limited or false) ~= (b.limited or false) then return a.limited and true or false end
				return a.e.learnedAt < b.e.learnedAt
			end)
			if not heads[kind[g]] then heads[kind[g]] = true; list[#list + 1] = { head = HEAD[kind[g]] } end
			list[#list + 1] = { zone = g, n = #byG[g] }
		end
		if #list == 0 then list[1] = { head = "No vendor recipes match." } end
		return
	end
	if st.view == "farm" or st.view == "zone" then
		-- by zone: the left page lists the zones (with how many recipes), the right page the recipes in the one picked.
		-- Farm list: your marked recipes from every profession; By zone: this profession's, through the filters above.
		local byZone, zones = {}, {}
		local function put(e, skill)
			for _, z in ipairs(ZonesOf(e)) do
				if not byZone[z] then byZone[z] = {}; zones[#zones + 1] = z end
				byZone[z][#byZone[z] + 1] = { e = e, skill = skill }
			end
		end
		if st.view == "farm" then
			for _, p in ipairs(PROFS) do
				for _, e in ipairs(API.BookEntries(p[1])) do
					if st.farm[e.id] and (not q or e.name:lower():find(q, 1, true)) and not (st.hideKnown and API.KnownHere(p[1], e)) then put(e, p[1]) end
				end
			end
		else
			for _, e in ipairs(API.BookEntries(st.prof)) do
				local ok = HasCat(e, st.cat) and (not q or e.name:lower():find(q, 1, true))
				if ok and st.show == "bis" then ok = #BisFor(e) > 0
			elseif ok and st.show == "bisend" then local l = BisLevel(BisFor(e)); ok = l == "green" or l == "yellow"
				elseif ok and st.show == "nobody" then ok = #Who(st.prof, e).knows == 0
				elseif ok and st.show == "here" then ok = not API.KnownHere(st.prof, e) end
				if ok and st.hideKnown and API.KnownHere(st.prof, e) then ok = false end
				if ok then put(e, st.prof) end
			end
		end
		-- (most recipes first; the catch-all groups last)
		table.sort(zones, function(a, b)
			local la, lb = a:find("^Trainers") or a:find("^Anywhere") or a:find("^World drop"), b:find("^Trainers") or b:find("^Anywhere") or b:find("^World drop")
			if (la and true or false) ~= (lb and true or false) then return not la end
			if #byZone[a] ~= #byZone[b] then return #byZone[a] > #byZone[b] end
			return a < b
		end)
		book.zoneData = byZone
		local key = (st.view == "farm") and "farmZone" or "zoneSel"
		if not st[key] or not byZone[st[key]] then st[key] = zones[1] end
		for _, z in ipairs(zones) do
			table.sort(byZone[z], function(a, b) if a.e.learnedAt ~= b.e.learnedAt then return a.e.learnedAt < b.e.learnedAt end return a.e.name < b.e.name end)
			list[#list + 1] = { zone = z, n = #byZone[z] }
		end
		if #list == 0 then list[1] = { head = (st.view == "farm") and "Nothing marked yet - pick a recipe and tick \"On my farm list\"." or "No recipes match." } end
		return
	end
	local band
	for _, e in ipairs(API.BookEntries(st.prof)) do
		local ok = HasCat(e, st.cat) and (not q or e.name:lower():find(q, 1, true))
		if ok and st.show == "bis" then ok = #BisFor(e) > 0
			elseif ok and st.show == "bisend" then local l = BisLevel(BisFor(e)); ok = l == "green" or l == "yellow"
		elseif ok and st.show ~= "all" then
			local w = Who(st.prof, e)
			if st.show == "nobody" and #w.knows > 0 then ok = false end
			if st.show == "here" and API.KnownHere(st.prof, e) then ok = false end
		end
		if ok and st.hideKnown and API.KnownHere(st.prof, e) then ok = false end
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
	if detail.repCard then detail.repCard:Hide() end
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
local ShowDetail
---------------------------------------------------------------- your standing with a faction (Vendors tab)
local FAC_ID = { ["Timbermaw Hold"] = 576, ["Argent Dawn"] = 529, ["Thorium Brotherhood"] = 59, ["Cenarion Circle"] = 609,
	["Zandalar Tribe"] = 270, ["Hydraxian Waterlords"] = 749, ["Brood of Nozdormu"] = 910, ["Darkmoon Faire"] = 909,
	["Gadgetzan"] = 369, ["Everlook"] = 577, ["Ratchet"] = 470, ["Booty Bay"] = 21, ["Wintersaber Trainers"] = 589,
	["Frostwolf Clan"] = 729, ["Stormpike Guard"] = 730, ["The Defilers"] = 510, ["The League of Arathor"] = 509,
	["Warsong Outriders"] = 889, ["Silverwing Sentinels"] = 890, ["Ravenholdt"] = 349, ["Bloodsail Buccaneers"] = 87 }
-- a token of each faction for the card's picture (an item it's known by)
local FAC_ICON = { ["Timbermaw Hold"] = 21377, ["Argent Dawn"] = 12844, ["Thorium Brotherhood"] = 17010,
	["Cenarion Circle"] = 20404, ["Zandalar Tribe"] = 19858, ["Hydraxian Waterlords"] = 17333 }
local TIER_START = { [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }
local TIER_ID = { Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }
local function Num(n) local s = tostring(math.floor(n)); while true do local k; s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2"); if k == 0 then return s end end end
local function Secret(v) return issecretvalue and issecretvalue(v) end
-- standingID (1-8), bar start, bar end, value (all absolute), or nil if this character hasn't met them
local function MyRep(name)
	local id = FAC_ID[name]
	if id and C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
		if ok and d and d.name and not Secret(d.currentStanding) then return d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding end
	end
	if id and GetFactionInfoByID then
		local ok, n, _, st, lo, hi, v = pcall(GetFactionInfoByID, id)
		if ok and n and st and not Secret(v) then return st, lo, hi, v end
	end
	local num = (GetNumFactions and GetNumFactions()) or 0
	for i = 1, num do
		local n, _, st, lo, hi, v = GetFactionInfo(i)
		if n == name and not Secret(v) then return st, lo, hi, v end
	end
end
local function RepCard(name)
	local c = detail.repCard
	if not c then
		c = CreateFrame("Frame", nil, detail.child, BackdropTemplateMixin and "BackdropTemplate" or nil)
		c:SetSize(W - LIST_W - 80, 64)
		if c.SetBackdrop then
			c:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
			c:SetBackdropColor(0.30, 0.19, 0.08, 0.92); c:SetBackdropBorderColor(0.75, 0.58, 0.25, 1)
		end
		c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetSize(44, 44); c.icon:SetPoint("LEFT", 10, 0)
		c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		c.ring = c:CreateTexture(nil, "OVERLAY"); c.ring:SetSize(76, 76); c.ring:SetPoint("CENTER", c.icon, "CENTER", 0, 0)
		c.ring:SetTexture("Interface\\Buttons\\UI-Quickslot2")
		c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 12, 2)
		c.stand = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); c.stand:SetPoint("TOPRIGHT", -12, -9)
		c.bar = CreateFrame("StatusBar", nil, c); c.bar:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 12, -20); c.bar:SetPoint("RIGHT", -12, 0); c.bar:SetHeight(13)
		c.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		c.bar.bg = c.bar:CreateTexture(nil, "BACKGROUND"); c.bar.bg:SetAllPoints(); c.bar.bg:SetColorTexture(0, 0, 0, 0.55)
		c.bar.spark = c.bar:CreateTexture(nil, "OVERLAY"); c.bar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
		c.bar.spark:SetBlendMode("ADD"); c.bar.spark:SetSize(20, 30)
		c.bar.txt = c.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); c.bar.txt:SetPoint("CENTER", 0, 1)
		c.pips = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); c.pips:SetPoint("TOPLEFT", c.bar, "BOTTOMLEFT", 0, -4)
		c.next = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); c.next:SetPoint("TOPRIGHT", c.bar, "BOTTOMRIGHT", 0, -4)
		detail.repCard = c
	end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local icon = FAC_ICON[name] and instant and select(5, instant(FAC_ICON[name]))
	c.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_Book_09")
	c.name:SetText(name); c.name:SetTextColor(1, 0.85, 0.45)
	local st, lo, hi, v = MyRep(name)
	local col = (FACTION_BAR_COLORS and FACTION_BAR_COLORS[st or 4]) or { r = 0.8, g = 0.7, b = 0.2 }
	c.bar:SetStatusBarColor(col.r, col.g, col.b)
	if st and lo and hi and v then
		local span = math.max(1, hi - lo)
		c.bar:SetMinMaxValues(0, span); c.bar:SetValue(v - lo)
		c.stand:SetText(_G["FACTION_STANDING_LABEL" .. st] or "?"); c.stand:SetTextColor(col.r, col.g, col.b)
		c.bar.txt:SetText(st >= 8 and "Exalted" or (Num(v - lo) .. " / " .. Num(span)))
		local f = (v - lo) / span
		c.bar.spark:SetPoint("CENTER", c.bar, "LEFT", f * (W - LIST_W - 80 - 78), 0); c.bar.spark:SetShown(f > 0.01 and f < 0.99)
		c.next:SetText(st < 8 and ("|cffd8c8a0" .. Num(hi - v) .. " to " .. (_G["FACTION_STANDING_LABEL" .. (st + 1)] or "next") .. "|r") or "|cff40ff40Maxed|r")
	else
		c.bar:SetMinMaxValues(0, 1); c.bar:SetValue(0); c.bar.spark:Hide()
		c.stand:SetText("Not met yet"); c.stand:SetTextColor(0.7, 0.7, 0.7)
		c.bar.txt:SetText("This character hasn't met them"); c.next:SetText("")
	end
	-- the standings that open these recipes: lit once you're there
	local pips = {}
	for _, tn in ipairs({ "Friendly", "Honored", "Revered", "Exalted" }) do
		pips[#pips + 1] = ((st or 0) >= TIER_ID[tn] and "|cff40ff40" or "|cff8a7a60") .. tn .. "|r"
	end
	c.pips:SetText(table.concat(pips, "  |cffc8a060*|r  "))
	c:ClearAllPoints(); c:SetPoint("TOPLEFT", 0, -(detail.y + 8)); c:Show()
	detail.y = detail.y + 8 + 64
	return st, v
end
-- a limited-supply recipe: what the vendor had when you last looked, and how long it took to come back
local function Dur(s)
	s = math.max(0, math.floor(s))
	local fl = math.floor
	if s >= 86400 then return ("%dd %dh"):format(fl(s / 86400), fl((s % 86400) / 3600)) end
	if s >= 3600 then return ("%dh %dm"):format(fl(s / 3600), fl((s % 3600) / 60)) end
	return ("%dm"):format(math.max(1, fl(s / 60)))
end
local function StockLine(vname, itemID)
	local s = API.Stock and API.Stock(vname, itemID)
	if not s then return "|cff8a7050Restock timer not known yet - open this vendor to start tracking it|r" end
	local now, t = time(), ""
	if s.n and s.n > 0 then t = ("|cff1a7a1aIn stock (%d)|r when you looked %s ago"):format(s.n, Dur(now - s.t))
	else t = ("|cffa33a1aSold out|r when you looked %s ago"):format(Dur(now - s.t)) end
	if s.rs then
		t = t .. (" - restocks within ~%s"):format(Dur(s.rs))
		if s.n == 0 and s.zeroT then
			local left = s.zeroT + s.rs - now
			t = t .. (left > 0 and (" (back by ~%s from now)"):format(Dur(left)) or " (should be back now)")
		end
	else
		t = t .. " - restock time: buy it out and look again later to learn it"
	end
	return t
end
-- vendors who won't trade at all below a standing (on top of what each recipe asks for)
local VENDOR_MIN = { [12944] = "Thorium Brotherhood - Friendly",   -- Lokhtos Darkbargainer
	[11557] = "Timbermaw Hold - Friendly" }                            -- Meilosh
-- a vendor who won't trade below a standing: say so, and where the same recipe needs no reputation at all
--   "Lokhtos Darkbargainer only trades from Thorium Brotherhood - Friendly. No reputation needed from Kania (Silithus)."
local function VName(s) return s.name or (s.npc and D.npc[s.npc] and D.npc[s.npc][1]) or "This vendor" end
local function VendorMinLine(e, s)
	local vm = s.npc and VENDOR_MIN[s.npc]
	if not vm then return end
	local free = {}
	for _, o in ipairs(e.sources) do
		if o.cat == "vendor" and not o.other and o ~= s and not (o.npc and VENDOR_MIN[o.npc]) then
			free[#free + 1] = VName(o) .. (o.zone and (" (" .. o.zone .. ")") or "")
		end
	end
	return "|cffa33a1a" .. VName(s) .. " only trades from " .. vm .. ".|r"
		.. (#free > 0 and (" |cff1a7a1aNo reputation needed from " .. table.concat(free, ", ") .. ".|r") or " |cff8a7050The only vendor with it.|r")
end
local function ShowZone()
	local st = S()
	local key = (st.view == "farm") and "farmZone" or (st.view == "vendor") and "vendorSel" or "zoneSel"
	local z = st[key]
	local items = z and book.zoneData and book.zoneData[z]
	ClearDetail(); detail.y = 0; detail.farm:Hide()
	if not items then DText("Pick a zone on the left.", "GameFontNormalLarge", INK2, 0, 20); detail.child:SetHeight(100); return end
	DText((z:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), "QuestTitleFont", HEAD, 0, 2)
	DText(#items .. (#items == 1 and " recipe" or " recipes") .. " - click one for its page", "GameFontNormalSmall", INK2)
	local lastProf, lastHead
	local vk = st.view == "vendor" and book.vendorKind and book.vendorKind[z]
	local myStand, myVal
	if vk == 1 then myStand, myVal = RepCard(z:match("^(.-)  ") or z) end
	for _, it in ipairs(items) do
		local e = it.e
		if st.view == "farm" and it.skill ~= lastProf then lastProf = it.skill; DText(PNAME[it.skill] or "", "GameFontNormalLarge", HEAD, 0, 10) end
		-- vendors: a reputation's recipes by the standing each needs; a vendor's limited-supply ones apart from the rest
		local tid = TIER_ID[it.standing or ""]
		local h = (vk == 1 and ((it.standing or "?") .. ((tid and myStand and myStand >= tid) and "  |cff1a7a1a- you're there|r"
			or (tid and myVal and ("  |cff8a7050- " .. Num(TIER_START[tid] - myVal) .. " to go|r")) or "")))
			or (vk == 2 and (it.limited and "Limited supply - restocks" or "Always in stock")) or (vk == 3 and "Always in stock") or nil
		if h and h ~= lastHead then lastHead = h; DText(h, "GameFontNormalLarge", HEAD, 0, 10) end
		local lvl = BisLevel(BisFor(e))
		local known = API.KnownHere(it.skill, e)
		-- what to do here: the source lines for this zone
		local here = {}
		if it.lines then for _, l in ipairs(it.lines) do here[#here + 1] = l end end
		if it.standing and vk ~= 1 then here[#here + 1] = "|cffa33a1aNeeds " .. it.standing .. "|r" end
		if it.limited and e.itemID then here[#here + 1] = StockLine(it.vname, e.itemID) end
		-- a reputation the recipe asks for (its tooltip), or the one a vendor here asks for before trading at all
		local rep = not it.standing and e.itemID and API.RepNeeded and API.RepNeeded(e.itemID)
		local vmLine
		if not rep and not it.standing then
			for _, s in ipairs(e.sources) do
				if s.cat == "vendor" and s.npc and VENDOR_MIN[s.npc] and s.zone == z then vmLine = VendorMinLine(e, s); break end
			end
		end
		if not it.standing and not rep and e.itemID and not GII(e.itemID) and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, e.itemID) end
		if not it.lines then for _, s in ipairs(e.sources) do
			local sz = (s.cat == "trainer" and "Trainers (cities)") or (s.kind == "world" and ("World drop" .. (s.zones and s.zones[1] and (" (" .. s.zones[1] .. ")") or "")))
				or s.zone or (s.text and s.text:match("%(([^%(%)]+)%)%s*$"))
			if sz == z and not s.other then here[#here + 1] = s.line end
		end end
		local f = DText(("|cff8a7050%d|r  %s%s|r%s%s"):format(e.learnedAt, known and "|cff1a7a1a" or "|cff331f0d", e.name, known and " (known)" or "",
			lvl and ("  |cff" .. BISHEX[lvl] .. BISTAG[lvl] .. "|r") or ""), "GameFontNormal", INK, 8, 6)
		f:SetScript("OnClick", function() book.zonePick = it; ShowDetail() end)
		f.tip = function(tt) tt:AddLine(e.name); tt:AddLine("Click for its page", 0.5, 0.8, 1) end
		if #here > 0 then DText("|cff6a5030" .. table.concat(here, "\n") .. "|r", "GameFontNormalSmall", INK2, 20, 1) end
		if rep then DText("|cffa33a1aRequires reputation:|r " .. rep, "GameFontNormalSmall", INK, 20, 1) end
		if vmLine then DText(vmLine, "GameFontNormalSmall", INK, 20, 1) end
	end
	detail.child:SetHeight(detail.y + 20)
end
function ShowDetail()
	if not detail then return end
	local st0 = S()
	local grouped = st0.view == "zone" or st0.view == "farm" or st0.view == "vendor"
	if grouped and not book.zonePick then return ShowZone() end
	ClearDetail(); detail.y = 0
	local r = grouped and book.zonePick or selected
	if r and r.e and grouped then
		local back = DText("|cff1a5aa3< back to the list|r", "GameFontNormalSmall", INK, 0, 0)
		back:SetScript("OnClick", function() book.zonePick = nil; ShowDetail() end)
	end
	if not r or not r.e then
		DText("Pick a recipe on the left.", "GameFontNormalLarge", INK2, 0, 20)
		detail.farm:Hide(); detail.child:SetHeight(100); return
	end
	local e, skill = r.e, r.skill
	local st = S()
	DText(e.name, "QuestTitleFont", HEAD, 0, 2)
	DText(("Requires %s (%d)"):format(PNAME[skill] or "?", e.learnedAt) .. (e.spec and ("  |cff8a7050- " .. (GetSpellInfo and GetSpellInfo(e.spec) or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.spec)) or "a specialisation") .. " only|r") or ""), "GameFontNormal", INK2)
	if e.itemID then
		-- the recipe as a link: its icon and quality-coloured name, whether it binds (BoP / BoE); hover for its tooltip,
		-- Shift-click to link it in chat
		local _, link, quality, _, _, _, _, _, _, _, _, _, _, bind = GII(e.itemID)
		local BIND = { [1] = "|cffa33a1aBinds when picked up|r", [2] = "|cff1a7a1aBinds when equipped|r", [3] = "|cff8a7050Binds when used|r" }
		local name = ItemName(e.itemID) or ("item " .. e.itemID)
		local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
		local shown = (qc and qc.hex or "|cff1a5aa3") .. "[" .. name .. "]|r"
		local f = DText("Recipe item: |T" .. (ItemIcon(e.itemID) or 134939) .. ":16|t " .. shown
			.. (BIND[bind] and ("  " .. BIND[bind]) or (bind == 0 and "  |cff1a7a1aNo binding (tradeable)|r" or "")), "GameFontNormal", INK2)
		f.tip = function(tt) tt:SetItemByID(e.itemID); tt:AddLine("Shift-click: link it in chat", 0.5, 0.8, 1) end
		f:SetScript("OnClick", function()
			local l = link or select(2, GII(e.itemID))
			if l and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(l) end
		end)
		-- (the game hasn't loaded the item yet: look again a couple of times)
		if not bind and (r.bindTries or 0) < 3 then r.bindTries = (r.bindTries or 0) + 1; C_Timer.After(0.5, function() if selected == r or book.zonePick == r then ShowDetail() end end) end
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
		-- can you buy it now: a limited-supply recipe's stock, and a vendor who wants a standing before trading at all
		if s.cat == "vendor" and not s.other then
			local vname = s.name or (s.npc and D.npc[s.npc] and D.npc[s.npc][1])
			if s.limited and e.itemID then DText(StockLine(vname, e.itemID), "GameFontNormalSmall", INK2, 22, 1) end
			local vl = VendorMinLine(e, s)
			if vl then DText(vl, "GameFontNormalSmall", INK2, 22, 1) end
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
	r.t = r:CreateFontString(nil, "OVERLAY", "GameFontNormal"); r.t:SetPoint("LEFT", 20, 0); r.t:SetJustifyH("LEFT"); r.t:SetWidth(LIST_W - 190); r.t:SetShadowOffset(0, 0)
	r.t:SetWordWrap(false)
	r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); r.tag:SetPoint("RIGHT", -4, 0); r.tag:SetShadowOffset(0, 0)
	r.bt = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); r.bt:SetPoint("RIGHT", -52, 0); r.bt:SetShadowOffset(0, 0)
	r:SetScript("OnClick", function(self)
		local d = self.data
		if d and d.zone then local s = S(); s[(s.view == "farm") and "farmZone" or (s.view == "vendor") and "vendorSel" or "zoneSel"] = d.zone; book.zonePick = nil; book.Refresh(true)
		elseif d and d.e then selected = d; book.Refresh(true) end
	end)
	rows[i] = r
	return r
end
local function DrawList()
	local st = S()
	for i, d in ipairs(list) do
		local r = Row(i)
		r.data = d
		if d.zone then
			local key = (st.view == "farm") and "farmZone" or (st.view == "vendor") and "vendorSel" or "zoneSel"
			r.icon:Hide(); r.bis:Hide(); r.bt:SetText("")
			r.t:SetFontObject("GameFontNormal"); r.t:SetText(d.zone); r.t:SetTextColor(INK[1], INK[2], INK[3])
			r.tag:SetText("|cff8a7050" .. d.n .. (d.n == 1 and " recipe" or " recipes") .. "|r")
			r:EnableMouse(true); r.hl:SetShown(st[key] == d.zone)
		elseif d.head then
			r.icon:Hide(); r.tag:SetText(""); r.bis:Hide(); r.bt:SetText("")
			r.t:SetFontObject("GameFontNormalLarge"); r.t:SetText(d.head); r.t:SetTextColor(HEAD[1], HEAD[2], HEAD[3])
			r:EnableMouse(false); r.hl:Hide()
		else
			local e = d.e
			r:EnableMouse(true)
			r.icon:SetTexture(ItemIcon(e.made) or ItemIcon(e.itemID) or 134939); r.icon:Show()
			local known = API.KnownHere(d.skill, e)
			r.t:SetFontObject("GameFontNormal")
			local lvl = BisLevel(BisFor(e))
			r.t:SetText(("|cff8a7050%d|r  %s%s%s"):format(e.learnedAt, known and "|cff1a7a1a" or "", e.name, known and " (known)|r" or "") .. (st.farm[e.id] and "  |cffa33a1a*|r" or ""))
			r.bt:SetText(lvl and ("|cff" .. BISHEX[lvl] .. BISTAG[lvl] .. "|r") or "")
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
		local p = book:CreateTexture(nil, "BORDER"); p:SetPoint("TOPLEFT", x, -86); p:SetSize(w, PAGE_H)
		p:SetColorTexture(0.92, 0.85, 0.68, 1)
		local sh = book:CreateTexture(nil, "ARTWORK"); sh:SetAllPoints(p); sh:SetColorTexture(0.55, 0.40, 0.2, 0.10)
		return p
	end
	Page(16, LIST_W - 4); Page(LIST_W + 18, W - LIST_W - 34)
	local spine = book:CreateTexture(nil, "ARTWORK"); spine:SetPoint("TOPLEFT", LIST_W + 10, -86); spine:SetSize(10, PAGE_H); spine:SetColorTexture(0.2, 0.11, 0.05, 1)
	local title = book:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); title:SetPoint("TOPLEFT", 20, -14); title:SetText("|cffd4a017Pint's|r Profession Book")
	local close = CreateFrame("Button", nil, book, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -4, -4)
	book.search = CreateFrame("EditBox", nil, book, "SearchBoxTemplate"); book.search:SetSize(180, 20); book.search:SetPoint("TOPRIGHT", -40, -12)
	book.search:SetScript("OnTextChanged", function(self) if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end; book.Refresh() end)
	-- profession buttons, and the farm list
	book.profBtns = {}
	-- (all nine across the top, sized to fit inside the cover)
	local x, bw = 16, math.floor((W - 32 - 8 * 3) / #PROFS)
	for _, p in ipairs(PROFS) do
		local b = Btn(book, p[2], bw, function() local s = S(); s.prof = p[1]; if s.view == "farm" then s.view = nil end; selected = nil; book.Refresh() end)
		b:SetPoint("TOPLEFT", x, -36); b.skill = p[1]; book.profBtns[#book.profBtns + 1] = b
		x = x + bw + 3
	end
	-- tabs along the bottom: every recipe by skill, the recipes by the zone you get them in, your farm list by zone;
	-- and the shopping lists
	book.tabs = {}
	local TABS = { { nil, "All recipes - by skill", 170 }, { "zone", "By zone - where to farm or buy", 220 }, { "vendor", "Vendors - by reputation and vendor", 240 }, { "farm", "Farm list", 150 } }
	for i, t in ipairs(TABS) do
		local b = Btn(book, t[2], t[3], function() local s = S(); s.view = t[1]; selected = nil; book.zonePick = nil; book.Refresh() end)
		if i == 1 then b:SetPoint("BOTTOMLEFT", 16, 14) else b:SetPoint("LEFT", book.tabs[i - 1], "RIGHT", 6, 0) end
		b.view = t[1]; book.tabs[i] = b
	end
	book.farmBtn = book.tabs[4]
	book.shopBtn = Btn(book, "BiS shopping lists", 140, function() API.MakeShoppingLists() end)
	book.shopBtn:SetPoint("BOTTOMRIGHT", -16, 14)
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
	-- known recipes (this character): shown or hidden, on top of the Show filter
	book.knownBtn = Btn(book, "", 150, function() local s = S(); s.hideKnown = not s.hideKnown or nil; selected = nil; book.Refresh() end)
	book.knownBtn:SetPoint("TOPLEFT", 364, -60)
	book.knownBtn.Update = function() book.knownBtn:SetText(S().hideKnown and "Known: hidden" or "Known: shown") end
	book.count = book:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); book.count:SetPoint("LEFT", book.knownBtn, "RIGHT", 12, 0)
	-- left page: the list
	local sf = CreateFrame("ScrollFrame", nil, book, "UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 24, -94); sf:SetSize(LIST_W - 40, PAGE_H - 16)
	book.listChild = CreateFrame("Frame", nil, sf); book.listChild:SetSize(LIST_W - 40, 1); sf:SetScrollChild(book.listChild)
	book.listScroll = sf
	-- right page: the recipe
	local df = CreateFrame("ScrollFrame", nil, book, "UIPanelScrollFrameTemplate")
	df:SetPoint("TOPLEFT", LIST_W + 32, -98); df:SetSize(W - LIST_W - 80, PAGE_H - 22)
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
		book.farmBtn:SetText("Farm list (" .. nFarm .. ") - by zone")
		for _, t in ipairs(book.tabs) do t:SetEnabled(t.view ~= s.view) end
		book.catBtn.Update(); book.showBtn.Update(); book.knownBtn.Update()
		book.catBtn:SetShown(s.view ~= "farm" and s.view ~= "vendor"); book.showBtn:SetShown(s.view ~= "farm")
		Build()
		local n, nz = 0, 0; for _, d in ipairs(list) do if d.e then n = n + 1 elseif d.zone then nz = nz + 1 end end
		book.count:SetText(nz > 0 and (nz .. " zones") or (n .. " recipes")); book.count:SetTextColor(0.9, 0.8, 0.6)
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
local shopRetry = 0
function API.MakeShoppingLists(quiet, retry)
	if not retry then shopRetry = 0 end
	local A = _G.PintsAuctions
	local waiting = 0         -- (items whose names the game hasn't sent yet: asked for, and the lists made again shortly)
	if not (A and A.db and A.db.lists) then if not quiet then print("|cff66ccffRecipe Sources:|r Pint's Auctions isn't loaded - the lists go into its Shopping tab.") end return end
	-- recipes
	local terms, have, mine, haveMine = {}, {}, {}, {}
	local byProf = {}      -- [profession] = this character's learnable ones of it
	for _, p in ipairs(PROFS) do
		local rank = API.MySkill and API.MySkill(p[1])
		for _, e in ipairs(API.BookEntries(p[1])) do
			local lvl = BisLevel(BisFor(e))
			if (lvl == "green" or lvl == "yellow") and e.itemID and not API.KnownHere(p[1], e) and Seen(A, e.itemID) then
				local n = ItemName(e.itemID)
				if not n then waiting = waiting + 1 end
				if n and not have[n] then have[n] = true; terms[#terms + 1] = { text = n, exact = true } end
				-- (and the ones this character could learn right now: it has the profession and the skill for it)
				if n and rank and rank >= (e.learnedAt or 0) and not haveMine[n] then
					haveMine[n] = true; mine[#mine + 1] = { text = n, exact = true }
					byProf[p[2]] = byProf[p[2]] or {}; table.insert(byProf[p[2]], { text = n, exact = true })
				end
			end
		end
	end
	A.db.lists["BiS recipes"] = terms
	A.db.lists["BiS recipes I can learn (" .. (UnitName("player") or "?") .. ")"] = mine
	-- and one list per profession this character has ("BiS Enchanting recipes (Rain)"), so a single profession can be
	-- shopped on its own; a profession with nothing left to buy has no list (an old one is cleared)
	for _, p in ipairs(PROFS) do
		local key = "BiS " .. p[2] .. " recipes (" .. (UnitName("player") or "?") .. ")"
		A.db.lists[key] = (byProf[p[2]] and #byProf[p[2]] > 0) and byProf[p[2]] or nil
	end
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
							if n then gear[#gear + 1] = { text = n, exact = true } else waiting = waiting + 1 end
						end
					end
				end
			end
		end
	end
	local gname = "BiS gear (" .. me .. ")"
	A.db.lists[gname] = gear
	-- (an item the game hadn't named yet was left out: once its name comes in, the lists are made again - a few tries)
	if waiting > 0 and shopRetry < 4 then
		shopRetry = shopRetry + 1
		C_Timer.After(2, function() pcall(API.MakeShoppingLists, true, true) end)
	end
	if not quiet then
		print(("|cff66ccffRecipe Sources:|r shopping lists made for Pint's Auctions - \"BiS recipes\" (%d), \"BiS recipes I can learn\" (%d) and \"%s\" (%d%s). Only items seen on the auction house are in them; a full scan finds more."):format(#terms, #mine, gname, #gear, spec and "" or ", no BiS spec known for this character"))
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
-- open the book at a recipe: its spell, or (isItem) the item it makes or the recipe item - from Pint's BiS Journey
function API.OpenBook(id, isItem)
	local R = RecipeSourcesData and RecipeSourcesData.recipes
	if not (R and id) then return end
	local spell = not isItem and R[id] and id
	if not spell and isItem then
		for sid, m in pairs(RecipeSourcesData.make or {}) do if m[1] == id and R[sid] then spell = sid; break end end
		if not spell then for sid, r in pairs(R) do if r[3] == id then spell = sid; break end end end
	end
	if not spell then return end
	if not book then Create(); book:Hide() end
	local s = S()
	s.view = nil; s.prof = R[spell][1]; book.zonePick = nil; selected = nil
	if book.search:GetText() ~= "" then book.search:SetText("") end
	book:Show(); book.Refresh()
	local function find() for i, d in ipairs(list) do if d.e and d.e.id == spell then return i, d end end end
	local i, d = find()
	if not d then s.cat = "all"; s.show = "all"; s.hideKnown = nil; book.Refresh(); i, d = find() end   -- (a filter hid it)
	if not d then return end
	selected = d; book.Refresh(true)
	local sc = book.listScroll
	sc:SetVerticalScroll(math.min(math.max(0, (i - 8) * ROW_H), sc:GetVerticalScrollRange() or 0))
	return true
end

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
