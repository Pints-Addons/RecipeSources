-- Recipe Sources: unknown recipes for the open profession and where to get them.
-- Standalone: all recipe, source and cost data is bundled in RecipeData.lua (built from the CMaNGOS Classic database).
-- Skill-up colors are learned from your own profession windows as your characters level.
-- coins drawn with the money icons (WoW Forever's own coin text came out as bare digits: 6s 64c showed as "664")
local GetCoinTextureString = function(v)
	v = math.floor((tonumber(v) or 0) + 0.5)
	local neg = v < 0; if neg then v = -v end
	local g, s, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
	if s > 0 then out[#out + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
	if c > 0 or #out == 0 then out[#out + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
	return (neg and "-" or "") .. table.concat(out, " ")
end

local ADDON = ...
-- Compatibility: WoW Forever runs on the modern game client, where these older functions moved or were renamed.
local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local GetItemInfoInstant = GetItemInfoInstant or (C_Item and C_Item.GetItemInfoInstant)
local GetSpellInfo = GetSpellInfo or function(s)
	local i = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(s)
	if i then return i.name, nil, i.iconID, i.castTime, i.minRange, i.maxRange, i.spellID, i.originalIconID end
end

local ev = CreateFrame("Frame")
local DB, CDB

local SKILL = {
	["Alchemy"]=171, ["Blacksmithing"]=164, ["Enchanting"]=333, ["Engineering"]=202,
	["Leatherworking"]=165, ["Tailoring"]=197, ["Cooking"]=185, ["First Aid"]=129,
	["Fishing"]=356, ["Mining"]=186, ["Smelting"]=186,
}
-- specialization skill -> parent profession
local SPEC = { [9788]=164,[9787]=164,[17039]=164,[17040]=164,[17041]=164,
	[10656]=165,[10658]=165,[10660]=165,[20219]=202,[20222]=202 }
local ROOTS = { [-732]="zone", [-75]="instance", [-698]="world", [-734]="event", [-36]="event", [-303]="pvp" }
local ORDER = { discover=0, trainer=1, vendor=2, quest=3, drop=4, object=5, zonedrop=6, world=7, event=8, other=9 }
local CAT = { discover="other", trainer="trainer", vendor="vendor", drop="drop", zonedrop="drop", world="drop",
	quest="other", object="other", event="other", other="other" }
local KINDNAME = { discover="Discovered", trainer="Trainer", vendor="Vendor", quest="Quest", drop="Drop", object="Container",
	zonedrop="Zone drop", world="World drop", event="World event", other="Other" }

local cache = {}      -- skillID -> entries
local scanning = {}   -- skillID -> true
local active          -- "trade" | "craft"
local panel, rows = nil, {}
local tabs = {}

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	return (GetSpellInfo(id))
end
-- WoW Forever's own recipes can teach a spell the game client has no name for until you've learned it: then the name
-- comes from the recipe item ("Recipe: Sage's Tea" -> "Sage's Tea"), or from what it makes
local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local function RecipeNameFromItems(id, item)
	if item then
		local n = GII(item)
		if n and not (issecretvalue and issecretvalue(n)) then
			local short = n:match("^[^:]+:%s*(.+)$")
			return short or n
		end
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
	end
	local mk = RecipeSourcesData and RecipeSourcesData.make and RecipeSourcesData.make[id]
	local made = mk and mk[1]
	if made and made > 0 then
		local n = GII(made)
		if n and not (issecretvalue and issecretvalue(n)) then return n end
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, made) end
	end
end

local function MapName(mapID)
	local info = mapID and C_Map.GetMapInfo(mapID)
	return info and info.name
end

local D = RecipeSourcesData

local function NPCName(id)
	local n = D.npc[id]
	return (n and n[1]) or ("NPC #" .. id)
end

local function MyFaction()
	local f = UnitFactionGroup("player")
	return (f == "Horde" and 1) or (f == "Alliance" and 2) or 0
end

---------------------------------------------------------------- world position -> zone + map coordinates
local INSTANCE = { [33]="Shadowfang Keep", [34]="The Stockade", [36]="The Deadmines", [43]="Wailing Caverns",
	[47]="Razorfen Kraul", [48]="Blackfathom Deeps", [70]="Uldaman", [90]="Gnomeregan", [109]="Sunken Temple",
	[129]="Razorfen Downs", [189]="Scarlet Monastery", [209]="Zul'Farrak", [229]="Blackrock Spire",
	[230]="Blackrock Depths", [249]="Onyxia's Lair", [289]="Scholomance", [309]="Zul'Gurub", [329]="Stratholme",
	[349]="Maraudon", [389]="Ragefire Chasm", [409]="Molten Core", [429]="Dire Maul", [469]="Blackwing Lair",
	[509]="Ruins of Ahn'Qiraj", [531]="Temple of Ahn'Qiraj", [533]="Naxxramas", [30]="Alterac Valley",
	[489]="Warsong Gulch", [529]="Arathi Basin" }
local CONTINENT = { [0] = 1415, [1] = 1414 }     -- Eastern Kingdoms, Kalimdor
local zoneLists, swapXY, locCache = {}, nil, {}

local function ZoneList(cont)
	if zoneLists[cont] then return zoneLists[cont] end
	local list = {}
	local ok, kids = pcall(C_Map.GetMapChildrenInfo, CONTINENT[cont], nil, true)
	for _, info in ipairs(ok and kids or {}) do
		if info.mapType == 3 then   -- zones (cities included)
			local _, a = C_Map.GetWorldPosFromMapPos(info.mapID, CreateVector2D(0, 0))
			local _, b = C_Map.GetWorldPosFromMapPos(info.mapID, CreateVector2D(1, 1))
			if a and b then
				local ax, ay = a:GetXY()
				local bx, by = b:GetXY()
				if ax ~= bx and ay ~= by then
					list[#list + 1] = { id = info.mapID, ax = ax, ay = ay, bx = bx, by = by, area = math.abs((bx - ax) * (by - ay)) }
				end
			end
		end
	end
	table.sort(list, function(p, q) return p.area < q.area end)   -- cities before the zones around them
	zoneLists[cont] = list
	return list
end

local function UV(z, wx, wy, swap)
	if swap then return (wx - z.ax) / (z.bx - z.ax), (wy - z.ay) / (z.by - z.ay) end
	return (wy - z.ay) / (z.by - z.ay), (wx - z.ax) / (z.bx - z.ax)
end

-- Work out once which way round the client's world coordinates are, using a trainer we know is in Stormwind.
local function Calibrate()
	if swapXY ~= nil then return end
	swapXY = false
	local n = D.npc[1346]   -- Georgio Bolero, Stormwind tailoring trainer
	local z
	for _, zz in ipairs(ZoneList(0)) do if zz.id == 1453 then z = zz end end
	if n and n[2] == 0 and z then
		local u, v = UV(z, n[3], n[4], false)
		if not (u >= 0 and u <= 1 and v >= 0 and v <= 1) then swapXY = true end
	end
end

-- returns zoneName, uiMapID, x, y (0-100) or the instance name
local function Locate(map, wx, wy)
	if not map then return end
	local key = map .. ":" .. tostring(wx) .. ":" .. tostring(wy)
	local c = locCache[key]
	if c then return c[1], c[2], c[3], c[4] end
	local res = { INSTANCE[map] }
	if CONTINENT[map] and wx then
		Calibrate()
		for _, z in ipairs(ZoneList(map)) do
			local u, v = UV(z, wx, wy, swapXY)
			if u >= 0 and u <= 1 and v >= 0 and v <= 1 then
				res = { MapName(z.id), z.id, u * 100, v * 100 }
				break
			end
		end
	end
	locCache[key] = res
	return res[1], res[2], res[3], res[4]
end

local function NPCPlace(id, s)
	local n = D.npc[id]
	if n and n[2] then s.zone, s.map, s.x, s.y = Locate(n[2], n[3], n[4]) end
	s.cont = n and n[2]
	s.wx, s.wy = n and n[3], n and n[4]
end

---------------------------------------------------------------- recipe list for a profession
-- source rows: {'t',npc} {'v',npc,limited} {'d',npc,chance} {'w',lo,hi} {'q',quest} {'o',object}
--   {'x',kind,name,zone,text,faction,limited} (WoW Forever's own recipes, from its data files)
-- the other faction's vendors and quests can still be shown for recipes that are items (they can be traded or sold on
-- the neutral auction house); trainers can't - nobody can learn from the other side's trainer
local FACNAME = { [1] = "Horde", [2] = "Alliance" }
local function MakeSource(row, fac, isItem)
	local k = row[1]
	local other
	if k == "t" or k == "v" then
		local n = D.npc[row[2]]
		if n and n[5] ~= 0 and n[5] ~= fac then
			if k == "t" or not (isItem and DB.otherFaction) then return end
			other = FACNAME[n[5]]
		end
		local s = { kind = (k == "t") and "trainer" or "vendor", npc = row[2], limited = row[3] == 1, other = other }
		NPCPlace(row[2], s)
		return s
	elseif k == "d" then
		local s = { kind = "drop", mobs = { row[2] }, chance = row[3] }
		NPCPlace(row[2], s)
		return s
	elseif k == "w" then
		return { kind = "world", lo = row[2], hi = row[3] }
	elseif k == "q" then
		local q = D.quest[row[2]]
		if q and q[2] ~= 0 and q[2] ~= fac then
			if not (isItem and DB.otherFaction) then return end
			other = FACNAME[q[2]]
		end
		local s = { kind = "quest", name = q and q[1] or ("Quest #" .. row[2]), other = other }
		if q and q[3] ~= 0 then NPCPlace(q[3], s); s.giver = q[3] end
		return s
	elseif k == "x" then
		-- WoW Forever's own recipes (ForeverTailoring.lua and the like): named vendor, drop text or quest, with its zone
		local f = row[6] or 0
		if f ~= 0 and f ~= fac then
			if not (isItem and DB.otherFaction) then return end
			other = FACNAME[f]
		end
		return { kind = row[2], name = row[3], zone = row[4], text = row[5], limited = row[7] or nil, other = other }
	elseif k == "o" then
		local o = D.object[row[2]]
		local s = { kind = "object", name = o and o[1] or "Container" }
		if o and o[2] then s.zone, s.map, s.x, s.y = Locate(o[2], o[3], o[4]) end
		return s
	end
end

-- What you've seen yourself at vendors and trainers (WoW Forever moved, added and dropped some): a vendor you've seen
-- selling it is shown with where they really are; one that isn't in the built-in list is added; a trainer you've
-- seen teach it is named, with where they stand. Marked "seen".
local function PSeen(e, fac)
	local sv = e.itemID and DB.seenVend and DB.seenVend[e.itemID]
	if sv then
		for npc, v in pairs(sv) do
			local mine = (v.fac or 0) == 0 or v.fac == fac
			if mine or DB.otherFaction then
				local hit
				for _, s in ipairs(e.sources) do
					if s.kind == "vendor" and s.npc and NPCName(s.npc) == npc then hit = s; break end
				end
				if not hit then hit = { kind = "vendor", name = npc }; table.insert(e.sources, 1, hit) end
				hit.zone, hit.map, hit.x, hit.y, hit.limited, hit.seen = v.zone, v.map, v.x, v.y, v.limited, true
				hit.cont = nil
				if not mine then hit.other = (v.fac == 1) and "Horde" or "Alliance" end
			end
		end
	end
	local st = DB.seenTrain and DB.seenTrain[e.name]
	if st then
		local list = {}
		for npc, t in pairs(st) do if (t.fac or 0) == 0 or t.fac == fac then list[#list + 1] = { npc, t } end end
		if #list > 0 then
			local hit
			for _, s in ipairs(e.sources) do if s.kind == "trainer" then hit = s; break end end
			if not hit then hit = { kind = "trainer" }; table.insert(e.sources, 1, hit) end
			table.sort(list, function(a, b) return a[1] < b[1] end)
			hit.trainers, hit.seen = list, true
			hit.name, hit.zone, hit.map, hit.x, hit.y = list[1][1], list[1][2].zone, list[1][2].map, list[1][2].x, list[1][2].y
		end
	end
end
local function Scan(skillID, done)
	if cache[skillID] then return done(cache[skillID]) end
	if not D then return done(nil, "Recipe data file is missing.") end
	local fac, out = MyFaction(), {}
	local px, py, _, here = UnitPosition("player")     -- (world position, in the same order as the data: the nearest trainer is listed first)
	for id, r in pairs(D.recipes) do
		local spec = r[4]
		if r[1] == skillID and (spec == 0 or IsPlayerSpell(spec)) then
			local e = { id = id, learnedAt = r[2], itemID = (r[3] > 0) and r[3] or nil, sources = {} }
			for _, row in ipairs(r[5]) do
				local s = MakeSource(row, fac, r[3] > 0)
				if s then e.sources[#e.sources + 1] = s end
			end
			if PSeen then PSeen(e, fac) end
			if #e.sources > 0 then
				table.sort(e.sources, function(a, b)
					if (a.other ~= nil) ~= (b.other ~= nil) then return b.other ~= nil end    -- your own faction's sources first
					if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
					local ah, bh = a.cont == here, b.cont == here          -- this continent first
					if ah ~= bh then return ah end
					-- trainers: the nearest one first
					if a.kind == "trainer" and ah and py and a.wx and b.wx then
						return (a.wx - px) ^ 2 + (a.wy - py) ^ 2 < (b.wx - px) ^ 2 + (b.wy - py) ^ 2
					end
					return (a.chance or 0) > (b.chance or 0)
				end)
				-- how many other trainers teach it (shown as "+N more" beside the nearest)
				local nt, first = 0, nil
				for _, s2 in ipairs(e.sources) do if s2.kind == "trainer" then nt = nt + 1; first = first or s2 end end
				if first then first.more = nt - 1 end
				e.name = SpellName(id) or RecipeNameFromItems(id, e.itemID) or ("Recipe " .. id)
				-- profession rank-ups share the profession's own name ("Engineering"); show which rank it is
				local RANKS = { [50] = "Journeyman", [125] = "Expert", [200] = "Artisan" }
				if not e.itemID and RANKS[e.learnedAt] and not e.name:find(" ") and e.name:find("ing$") or (not e.itemID and RANKS[e.learnedAt] and (e.name == "First Aid")) then
					e.name = RANKS[e.learnedAt] .. " " .. e.name
					e.rankUp = true
				end
				out[#out + 1] = e
			end
		end
	end
	table.sort(out, function(a, b)
		if a.learnedAt ~= b.learnedAt then return a.learnedAt < b.learnedAt end
		return a.name < b.name
	end)
	cache[skillID] = out
	done(out)
end

---------------------------------------------------------------- known recipes
-- the modern game client (WoW Forever) has one profession window with a different set of functions
local MODERN = not GetTradeSkillLine and C_TradeSkillUI ~= nil
local DIFF = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }
local function ModernSkill()
	local info = C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
	if not (info and info.professionName and info.professionName ~= "") then
		info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	end
	if not info then return end
	local name = info.parentProfessionName or info.professionName
	if name and not SKILL[name] then
		for k in pairs(SKILL) do if type(k) == "string" and name:find(k, 1, true) then name = k; break end end
	end
	return name, info.skillLevel, info.maxSkillLevel
end

local function CurrentSkill()
	if MODERN then return ModernSkill() end
	if active == "craft" and GetCraftDisplaySkillLine then
		local name, rank, maxRank = GetCraftDisplaySkillLine()
		return name, rank, maxRank
	elseif active == "trade" then
		local name, rank, maxRank = GetTradeSkillLine()
		return name, rank, maxRank
	end
end

local function RememberKnown(skillID)
	CDB.known[skillID] = CDB.known[skillID] or {}
	local k = CDB.known[skillID]
	local _, rank = CurrentSkill()
	local function seen(name, t)
		if not name or t == "header" then return end
		k[name] = true
		local c = ({ optimal = "o", medium = "y", easy = "g", trivial = "x" })[t]
		if not (c and rank) then return end
		DB.obs[name] = DB.obs[name] or {}
		local o = DB.obs[name]
		o[c .. "min"] = math.min(o[c .. "min"] or rank, rank)
		o[c .. "max"] = math.max(o[c .. "max"] or rank, rank)
	end
	if MODERN then
		for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs() or {}) do
			local r = C_TradeSkillUI.GetRecipeInfo(id)
			if r and r.learned then seen(r.name, DIFF[r.relativeDifficulty]) end
			-- the window's own group ("Stamina Food", "Soothing Drinks"...), for the food type pick list
			if r and r.categoryID and C_TradeSkillUI.GetCategoryInfo then
				local c = C_TradeSkillUI.GetCategoryInfo(r.categoryID)
				local p = c and c.parentCategoryID and C_TradeSkillUI.GetCategoryInfo(c.parentCategoryID)
				if p and p.parentCategoryID and p.name then c = p end      -- (a sub-group: use the group above it)
				if c and c.name and c.name ~= "" then DB.cat = DB.cat or {}; DB.cat[id] = c.name; if r.name then DB.cat[r.name] = c.name end end
			end
		end
	elseif active == "trade" then
		for i = 1, (GetNumTradeSkills() or 0) do
			local name, t = GetTradeSkillInfo(i)
			seen(name, t)
		end
	elseif active == "craft" then
		for i = 1, (GetNumCrafts() or 0) do
			local name, _, t = GetCraftInfo(i)
			seen(name, t)
		end
	end
end

local function IsKnown(skillID, e)
	if IsPlayerSpell(e.id) then return true end
	local k = CDB.known[skillID]
	return k and k[e.name]
end

-- Cooking: what kind of food a recipe makes. WoW Forever's profession window groups them ("Stamina Food"...); those
-- groups are remembered whenever it's open. Anything not seen there is sorted by what the food's tooltip says.
local FOOD_GUESS = {   -- tooltip text, group (checked in order)
	{ "spell damage", "Spell Damage Food" }, { "healing spells", "Spell Damage Food" }, { "attack power", "Attack Power Food" },
	{ "critical strike", "Combat Prowess Food" }, { "chance to hit", "Combat Prowess Food" }, { "fishing", "Fisherman's Delights" },
	{ "strength", "Strength Food" }, { "agility", "Agility Food" }, { "intellect", "Intellect Food" }, { "stamina", "Stamina Food" },
}
local tipScan
local function TipText(item)
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local d = C_TooltipInfo.GetItemByID(item)
		if not (d and d.lines) then return end
		local t = {}
		for _, l in ipairs(d.lines) do if l.leftText and not (issecretvalue and issecretvalue(l.leftText)) then t[#t + 1] = l.leftText end end
		return table.concat(t, " ")
	end
	tipScan = tipScan or CreateFrame("GameTooltip", "RecipeSourcesScanTip", nil, "GameTooltipTemplate")
	tipScan:SetOwner(UIParent, "ANCHOR_NONE"); tipScan:ClearLines(); tipScan:SetItemByID(item)
	local t = {}
	for i = 1, tipScan:NumLines() do local fs = _G["RecipeSourcesScanTipTextLeft" .. i]; t[#t + 1] = fs and fs:GetText() or "" end
	tipScan:Hide()
	return table.concat(t, " ")
end
local foodGuess, healFood = {}, {}
-- food whose buff raises healing (the game's window files it with spell damage or elsewhere): its own group
local function HealingFood(item)
	if healFood[item] ~= nil then return healFood[item] end
	if not GetItemInfo(item) then return nil end
	local t = (TipText(item) or ""):lower()
	if t == "" then return nil end
	-- (healing only: "damage and healing done by spells" is spell damage food)
	healFood[item] = (t:find("healing", 1, true) and not t:find("damage", 1, true) and (t:find("increases", 1, true) or t:find("improves", 1, true) or t:find("well fed", 1, true))) and true or false
	return healFood[item]
end
local function FoodType(e)
	local mk = D and D.make and D.make[e.id]
	local item = mk and mk[1]
	if item and HealingFood(item) then return "Healing Food" end
	local c = DB.cat and (DB.cat[e.id] or DB.cat[e.name])
	if c then return c end
	if foodGuess[e.id] then return foodGuess[e.id] end
	if not item then return "Miscellaneous Cuisines" end
	if not GetItemInfo(item) then return nil end              -- (not loaded yet: asked for, sorted on the next refresh)
	local t = (TipText(item) or ""):lower()
	if t == "" then return nil end
	local g
	if t:find("well fed") or t:find("increases") or t:find("improves") then
		for _, f in ipairs(FOOD_GUESS) do if t:find(f[1], 1, true) then g = f[2]; break end end
	end
	if not g and t:find("mana") and not t:find("health") then g = "Soothing Drinks" end
	g = g or "Miscellaneous Cuisines"
	foodGuess[e.id] = g
	return g
end

---------------------------------------------------------------- text helpers
local function Loc(s)
	local t = s.zone or ""
	if s.x and s.y then t = string.format("%s (%.0f, %.0f)", t, s.x, s.y) end
	return t
end

-- World drops have no mob list: in Classic they come from ordinary mobs near the recipe's item level.
local ZONES = {  -- name, min, max, faction (1 Horde, 2 Alliance, 0 contested)
	{"Elwynn Forest",1,10,2},{"Dun Morogh",1,10,2},{"Teldrassil",1,10,2},{"Durotar",1,10,1},{"Mulgore",1,10,1},
	{"Tirisfal Glades",1,10,1},{"Westfall",10,20,2},{"Loch Modan",10,20,2},{"Darkshore",10,20,2},
	{"The Barrens",10,25,1},{"Silverpine Forest",10,20,1},{"Redridge Mountains",15,25,2},{"Stonetalon Mountains",15,27,0},
	{"Ashenvale",18,30,0},{"Duskwood",18,30,2},{"Hillsbrad Foothills",20,30,0},{"Wetlands",20,30,2},
	{"Thousand Needles",25,35,0},{"Alterac Mountains",30,40,0},{"Arathi Highlands",30,40,0},{"Desolace",30,40,0},
	{"Stranglethorn Vale",30,45,0},{"Dustwallow Marsh",35,45,0},{"Badlands",35,45,0},{"Swamp of Sorrows",35,45,0},
	{"Feralas",40,50,0},{"The Hinterlands",40,50,0},{"Tanaris",40,50,0},{"Searing Gorge",43,50,0},
	{"Azshara",45,55,0},{"Blasted Lands",45,55,0},{"Un'Goro Crater",48,55,0},{"Felwood",48,55,0},
	{"Burning Steppes",50,58,0},{"Western Plaguelands",51,58,0},{"Eastern Plaguelands",53,60,0},
	{"Winterspring",55,60,0},{"Silithus",55,60,0},
}

local function WorldInfo(s)
	local lo, hi = s.lo or 1, s.hi or 60
	local fac, mid, list = MyFaction(), (lo + hi) / 2, {}
	for _, z in ipairs(ZONES) do
		if (z[4] == 0 or z[4] == fac) and z[2] <= hi and z[3] >= lo then list[#list+1] = z end
	end
	table.sort(list, function(a, b) return math.abs((a[2]+a[3])/2 - mid) < math.abs((b[2]+b[3])/2 - mid) end)
	local names = {}
	for i = 1, math.min(#list, 4) do names[i] = list[i][1] end
	return lo, hi, names
end

local function SourceLine(s)
	if s.kind == "world" then
		local lo, hi, names = WorldInfo(s)
		return string.format("World drop: mobs lvl %d-%d%s", lo, hi, names[1] and (" (" .. names[1] .. (names[2] and ", " .. names[2] or "") .. ")") or "")
	end
	if s.kind == "trainer" then
		if s.trainers then
			return "Trainer: " .. s.name .. (s.zone and (" - " .. Loc(s)) or "") .. (#s.trainers > 1 and (" (+" .. (#s.trainers - 1) .. " more)") or "") .. " |cff40ff40seen|r"
		end
		-- the nearest trainer who teaches it (your faction), with where they stand
		if s.npc then
			return "Trainer: " .. NPCName(s.npc) .. (s.zone and (" - " .. Loc(s)) or "") .. ((s.more or 0) > 0 and (" (+" .. s.more .. " more)") or "")
		end
		return "Trainer"
	end
	if s.kind == "discover" then return "|cff66ccffDiscovered|r crafting " .. (s.from or "?") .. (s.skill and (" at skill " .. s.skill) or "") end
	local tag = s.other and ("|cffff5050[" .. s.other .. "]|r ") or ""
	if s.text then return tag .. s.text end
	if s.kind == "vendor" then return tag .. "Vendor: " .. (s.name or NPCName(s.npc)) .. (s.limited and " (limited)" or "") .. (s.zone and (" - " .. Loc(s)) or "") .. (s.seen and " |cff40ff40seen|r" or "") end
	if s.kind == "drop" then
		local m = NPCName(s.mobs[1])
		if s.chance and s.chance > 0 then m = m .. string.format(" (%s%%)", s.chance >= 1 and string.format("%.0f", s.chance) or string.format("%.2g", s.chance)) end
		return "Drop: " .. m .. (s.zone and (" - " .. Loc(s)) or "")
	end
	if s.kind == "quest" then return tag .. "Quest: " .. s.name .. (s.zone and (" - " .. s.zone) or "") end
	if s.kind == "object" then return "Container: " .. s.name .. (s.zone and (" - " .. s.zone) or "") end
	return KINDNAME[s.kind] .. (s.zone and (" - " .. s.zone) or "")
end

---------------------------------------------------------------- costs
-- Trainer costs are recorded when you open any profession trainer; vendor prices when you open a vendor.
-- Until then a vendor price is estimated from the item's sell value (vendors charge 4x sell price).
local function Money(c)
	return GetCoinTextureString and GetCoinTextureString(c) or (c .. "c")
end
-- recorded at a trainer (exact) or the built-in base price (estimate, before rep discounts)
local function TrainerCost(e)
	local c = DB.trainCost[e.name]
	if c then return c end
	-- prices other players' trainers showed in WoW Forever (HarvestCosts.lua)
	local H = MODERN and _G.RecipeSourcesHarvest
	c = H and H.trainCost and H.trainCost[e.name]
	if c then return c end
	c = D.cost[e.id]
	if c then return c, true end
end
local function VendorCost(e)
	if not e.itemID then return end
	if DB.vendCost[e.itemID] then return DB.vendCost[e.itemID] end
	if D.price[e.itemID] then return D.price[e.itemID] end
	local sell = select(11, GetItemInfo(e.itemID))
	if sell and sell > 0 then return sell * 4, true end
end
local function Afford(c, txt)
	if c > (GetMoney() or 0) then return "|cffff4040" .. txt .. "|r" end
	return "|cffffffff" .. txt .. "|r"
end
-- cost for the source shown on the row ("vendor" or "trainer")
local function RowCost(e)
	local first = e.sources[1].kind
	local wantVendor = DB.src == "vendor" or (DB.src ~= "trainer" and first == "vendor")
	local hasTrainer, hasVendor = false, false
	for _, s in ipairs(e.sources) do
		if s.kind == "trainer" then hasTrainer = true elseif s.kind == "vendor" then hasVendor = true end
	end
	if wantVendor and hasVendor then
		local c, est = VendorCost(e)
		if c then return Afford(c, (est and "~" or "") .. Money(c)) end
		return "|cff909090price ?|r"
	elseif hasTrainer and (DB.src == "all" or DB.src == "trainer") and first == "trainer" then
		local c, est = TrainerCost(e)
		if c then return Afford(c, (est and "~" or "") .. Money(c)) end
		return "|cff909090cost ? (visit a trainer)|r"
	end
end

local function ShortSources(e, cat)
	if cat and cat ~= "all" and cat ~= "trainer" then
		local m, n = nil, 0
		for _, s in ipairs(e.sources) do if CAT[s.kind] == cat then n = n + 1; m = m or s end end
		if m then
			local t = SourceLine(m)
			if #e.sources > 1 then t = t .. string.format(" (+%d more)", #e.sources - 1) end
			return t
		end
	end
	local first = e.sources[1]
	local txt = SourceLine(first)
	if first.kind == "trainer" then
		local others = 0
		for _, s in ipairs(e.sources) do if s.kind ~= "trainer" then others = others + 1 end end
		if others > 0 then txt = txt .. ", " .. SourceLine(e.sources[#e.sources - others + 1]) end
		if others > 1 then txt = txt .. string.format(" (+%d)", others - 1) end
	elseif #e.sources > 1 then
		txt = txt .. string.format(" (+%d more)", #e.sources - 1)
	end
	return txt
end

---------------------------------------------------------------- skill-up colors
local C_RED, C_ORANGE, C_YELLOW, C_GREEN, C_GREY = "|cffff2020", "|cffff8040", "|cffffff00", "|cff40bf40", "|cff808080"
-- Red until you can learn it. After that: the real skill-up color once any character on this account
-- has seen the recipe in a profession window (colors fill in as you level); green until then.
local function DiffColor(e, rank)
	if rank < e.learnedAt then return C_RED end
	local o = DB.obs[e.name]
	if not o then return C_GREEN end
	if o.xmin and rank >= o.xmin then return C_GREY end
	if o.gmin and rank >= o.gmin then return C_GREEN end
	if o.ymin and rank >= o.ymin then return C_YELLOW end
	if o.omax and rank <= o.omax then return C_ORANGE end
	if o.omin and not (o.ymin or o.gmin or o.xmin) then return C_ORANGE end
	return C_ORANGE
end

---------------------------------------------------------------- UI
local ROW_H, PANEL_W, PANEL_H = 30, 380, 440

local function ShowTooltip(row)
	local e = row.entry
	if not e then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if e.itemID then GameTooltip:SetItemByID(e.itemID) else GameTooltip:SetSpellByID(e.id) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Requires skill " .. e.learnedAt, 1, 0.82, 0)
	local hasT, hasV
	for _, s in ipairs(e.sources) do if s.kind == "trainer" then hasT = true elseif s.kind == "vendor" then hasV = true end end
	if hasT then
		local c, est = TrainerCost(e)
		GameTooltip:AddLine("Training cost: " .. (c and (Afford(c, Money(c)) .. (est and "  (estimated - rep discounts may lower it)" or "")) or "unknown - open a trainer once to record it"), 1, 0.82, 0, true)
	end
	if hasV then
		local c, est = VendorCost(e)
		GameTooltip:AddLine("Vendor price: " .. (c and (Afford(c, Money(c)) .. (est and "  (estimated)" or "")) or "unknown"), 1, 0.82, 0)
	end
	local ob = DB.obs[e.name]
	if ob and (ob.ymin or ob.gmin or ob.xmin) then
		local p = {}
		if ob.ymin then p[#p + 1] = C_YELLOW .. "yellow by " .. ob.ymin .. "|r" end
		if ob.gmin then p[#p + 1] = C_GREEN .. "green by " .. ob.gmin .. "|r" end
		if ob.xmin then p[#p + 1] = C_GREY .. "grey by " .. ob.xmin .. "|r" end
		GameTooltip:AddLine("Skill-ups seen: " .. table.concat(p, ", "), 0.8, 0.8, 0.8, true)
	elseif not ob then
		GameTooltip:AddLine("Skill-up colors appear once a character on this account has this recipe.", 0.6, 0.6, 0.6, true)
	end
	local trainers, n = {}, 0
	for _, s in ipairs(e.sources) do
		if s.kind == "trainer" then
			if #trainers < 4 then trainers[#trainers+1] = NPCName(s.npc) .. (s.zone and (" (" .. s.zone .. ")") or "") end
			n = n + 1
		end
	end
	if n > 0 then
		GameTooltip:AddLine("Trainers:", 0.4, 1, 0.4)
		for _, t in ipairs(trainers) do GameTooltip:AddLine("  " .. t, 1, 1, 1) end
		if n > 4 then GameTooltip:AddLine(string.format("  ...and %d more", n - 4), 0.7, 0.7, 0.7) end
	end
	local shown = 0
	for _, s in ipairs(e.sources) do
		if s.kind ~= "trainer" then
			if shown == 0 then GameTooltip:AddLine("Other sources:", 0.4, 1, 0.4) end
			shown = shown + 1
			if shown <= 10 then
				if s.kind == "world" then
					local lo, hi, names = WorldInfo(s)
					GameTooltip:AddLine(string.format("  World drop - any mob about level %d-%d (approx.)", lo, hi), 1, 1, 1, true)
					GameTooltip:AddLine("  Mob type: not fixed; most often humanoids", 0.8, 0.8, 0.8, true)
					if names[1] then GameTooltip:AddLine("  Zones: " .. table.concat(names, ", "), 0.8, 0.8, 0.8, true) end
				elseif s.kind == "drop" and #s.mobs > 1 then
					local names = {}
					for i = 1, math.min(#s.mobs, 6) do names[#names+1] = NPCName(s.mobs[i]) end
					local more = #s.mobs > 6 and string.format(" +%d", #s.mobs - 6) or ""
					GameTooltip:AddLine("  Drop: " .. table.concat(names, ", ") .. more .. (s.zone and (" - " .. s.zone) or ""), 1, 1, 1, true)
				else
					GameTooltip:AddLine("  " .. SourceLine(s), 1, 1, 1, true)
				end
			end
		end
	end
	if shown > 10 then GameTooltip:AddLine(string.format("  ...and %d more", shown - 10), 0.7, 0.7, 0.7) end
	if TomTom and row.wp then GameTooltip:AddLine("Click: set TomTom waypoint", 0.5, 0.8, 1) end
	GameTooltip:Show()
end

local function RowClick(row)
	local s = row.wp
	if not (s and TomTom and TomTom.AddWaypoint) then return end
	local title = row.entry.name .. " - " .. SourceLine(s)
	pcall(TomTom.AddWaypoint, TomTom, s.map, s.x / 100, s.y / 100, { title = title })
	print("|cff66ccffRecipe Sources:|r waypoint set - " .. title)
end

local function GetRow(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, panel.content)
	r:SetSize(PANEL_W - 44, ROW_H)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetColorTexture(1, 1, 1, 0.08)
	r.l1 = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.l1:SetPoint("TOPLEFT", 4, -2); r.l1:SetPoint("RIGHT", -40, 0); r.l1:SetJustifyH("LEFT"); r.l1:SetWordWrap(false)
	r.lvl = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	r.lvl:SetPoint("TOPRIGHT", -2, -3)
	r.l2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.l2:SetPoint("TOPLEFT", r.l1, "BOTTOMLEFT", 8, -1); r.l2:SetPoint("RIGHT", -2, 0); r.l2:SetJustifyH("LEFT"); r.l2:SetWordWrap(false)
	r.l2:SetTextColor(0.75, 0.75, 0.75)
	r:SetScript("OnEnter", ShowTooltip)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", RowClick)
	rows[i] = r
	return r
end

local function SetHeader(r, text)
	r.entry, r.wp = nil, nil
	r.l1:SetText("|cffffd100" .. text .. "|r")
	r.l1:SetFontObject("GameFontNormalLarge")
	r.l2:SetText(""); r.lvl:SetText("")
	r:EnableMouse(false)
end

local function SetEntry(r, e, rank, known)
	r.entry = e
	r.wp = nil
	for _, s in ipairs(e.sources) do if s.map and s.x and s.kind ~= "trainer" then r.wp = s; break end end
	r.l1:SetFontObject("GameFontNormal")
	local col = DiffColor(e, rank)
	r.l1:SetText(col .. e.name .. "|r")
	r.lvl:SetText(e.learnedAt > 0 and (col .. e.learnedAt .. "|r") or "")
	local cost = (not known) and RowCost(e)
	r.l2:SetText(ShortSources(e, DB.src) .. (cost and ("   " .. cost) or ""))
	r:EnableMouse(true)
end

local function Render()
	if not (panel and panel:IsShown()) then return end
	local name, rank, maxRank = CurrentSkill()
	local skillID = name and SKILL[name]
	for _, r in ipairs(rows) do r:Hide() end
	if not skillID then
		panel.status:SetText((name or "This window") .. " isn't supported.")
		return
	end
	rank = rank or 0
	RememberKnown(skillID)
	local list = cache[skillID]
	if not list then
		panel.status:SetText("Loading " .. name .. " recipes...")
		Scan(skillID, function(res, err)
			if not res then panel.status:SetText(err or "No data.") return end
			Render()
		end)
		return
	end
	local status, src = DB.status, DB.src
	local cooking = (skillID == SKILL["Cooking"])
	local food = cooking and DB.food or nil
	local foodCount = {}
	local function srcOK(e)
		if cooking then
			local ft = FoodType(e) or "Sorting..."
			foodCount[ft] = (foodCount[ft] or 0) + 1
			if food and ft ~= food then return end
		end
		if src == "all" then return true end
		for _, x in ipairs(e.sources) do if CAT[x.kind] == src then return true end end
	end
	local nowL, laterL, knownL = {}, {}, {}
	-- WoW Forever: recipes your characters have discovered while crafting (see "discoveries" below)
	local discL, inList = {}, {}
	local disc = DB.disc or {}
	local function discSources(dname)
		local d, out = disc[dname], {}
		for from, f in pairs(d and d.from or {}) do out[#out + 1] = { kind = "discover", from = from, skill = f.min } end
		table.sort(out, function(a, b) return (a.skill or 0) < (b.skill or 0) end)
		return out
	end
	for _, e in ipairs(list) do
		inList[e.name] = true
		if disc[e.name] and not e.hasDisc then
			e.hasDisc = true
			for k, ds in ipairs(discSources(e.name)) do table.insert(e.sources, k, ds) end
		end
	end
	for dname, d in pairs(disc) do
		if d.prof == name and not inList[dname] and not (d.id and IsPlayerSpell(d.id)) and not (CDB.known[skillID] and CDB.known[skillID][dname]) then
			local src = discSources(dname)
			if #src > 0 then discL[#discL + 1] = { id = d.id, name = dname, learnedAt = src[1].skill or 0, sources = src, disc = true } end
		end
	end
	table.sort(discL, function(a, b) if a.learnedAt ~= b.learnedAt then return a.learnedAt < b.learnedAt end return a.name < b.name end)
	for _, e in ipairs(list) do
		if srcOK(e) then
			-- (a rank you already have: the game doesn't always say the rank-up spell is known, but your skill cap does -
			-- Journeyman lifts it to 150, Expert to 225, Artisan to 300)
			local RANK_CAP = { [50] = 150, [125] = 225, [200] = 300 }
			local hasRank = e.rankUp and RANK_CAP[e.learnedAt] and (maxRank or 0) >= RANK_CAP[e.learnedAt]
			if IsKnown(skillID, e) or hasRank then knownL[#knownL+1] = e
			elseif e.learnedAt <= rank then nowL[#nowL+1] = e
			else laterL[#laterL+1] = e end
		end
	end
	local i = 0
	local function add(fn, ...) i = i + 1; local r = GetRow(i); fn(r, ...); r:Show() end
	local function bracketed(L, known)
		local bracket
		for _, e in ipairs(L) do
			local b = math.floor(e.learnedAt / 25) * 25
			if b ~= bracket then
				bracket = b
				local cnt = 0
				for _, x in ipairs(L) do if math.floor(x.learnedAt / 25) * 25 == b then cnt = cnt + 1 end end
				add(SetHeader, string.format("Skill %d-%d (%d)", b, b + 24, cnt))
			end
			add(SetEntry, e, rank, known)
		end
	end
	panel.status2:SetText("")
	if status == "learned" then
		panel.status:SetText(string.format("%s %d/%d  -  %d learned recipes", name, rank, maxRank or 0, #knownL))
		bracketed(knownL, true)
	else
		local total, missing, anyEst = 0, 0, false
		for _, e in ipairs(nowL) do
			if e.sources[1].kind == "trainer" then
				local c, est = TrainerCost(e)
				if c then total = total + c; anyEst = anyEst or est else missing = missing + 1 end
			end
		end
		local train = total > 0 and ("Train all learnable now: " .. Afford(total, (anyEst and "~" or "") .. Money(total)) .. (missing > 0 and " +?" or "")) or ""
		panel.status:SetText(string.format("%s %d/%d  -  %d learnable now, %d unlearned", name, rank, maxRank or 0, #nowL, #nowL + #laterL))
		panel.status2:SetText(train)
		add(SetHeader, string.format("Learnable now (%d)", #nowL))
		for _, e in ipairs(nowL) do add(SetEntry, e, rank) end
		if #discL > 0 and (src == "all" or src == "other") then
			add(SetHeader, string.format("Discover while crafting (%d)", #discL))
			for _, e in ipairs(discL) do add(SetEntry, e, rank) end
		end
		if status == "unlearned" then bracketed(laterL) end
	end
	panel.content:SetHeight(math.max(1, i * ROW_H))
	-- (the scroll range is worked out again for the new length - it kept the old, shorter list's, so the bottom of a
	-- longer list couldn't be scrolled to - and a scroll past the new end comes back)
	local sf = panel.sf
	if sf then
		if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
		local maxV = math.max(0, i * ROW_H - (sf:GetHeight() or 0))
		if (sf:GetVerticalScroll() or 0) > maxV then sf:SetVerticalScroll(maxV) end
		if sf.ScrollBar and sf.ScrollBar.SetMinMaxValues then sf.ScrollBar:SetMinMaxValues(0, maxV) end
	end
	-- the food type pick list sits under the source buttons (Cooking only)
	panel.foodCount = foodCount
	panel.food:SetShown(cooking)
	if not cooking then panel.foodMenu:Hide() end
	panel.food:SetText("Food type: " .. (food or "All") .. "  |TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12:0:0|t")
	panel.sf:ClearAllPoints()
	panel.sf:SetPoint("TOPLEFT", 10, cooking and -138 or -114)
	panel.sf:SetPoint("BOTTOMRIGHT", -30, 10)
end

local STATUS = { { "unlearned", "All unlearned" }, { "now", "Learnable now" }, { "learned", "Learned" } }
local SOURCES = { { "all", "All" }, { "trainer", "Trainer" }, { "vendor", "Vendor" }, { "drop", "Drop" }, { "other", "Quest/Other" } }

local function FilterRow(list, field, y, w)
	local prev, btns = nil, {}
	for _, f in ipairs(list) do
		local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		b:SetSize(w, 20)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", 10, y) end
		b:SetText(f[2])
		b:SetNormalFontObject("GameFontNormalSmall"); b:SetHighlightFontObject("GameFontHighlightSmall"); b:SetDisabledFontObject("GameFontDisableSmall")
		b.key = f[1]
		b:SetScript("OnClick", function(self)
			DB[field] = self.key
			for _, x in ipairs(btns) do x:SetEnabled(x.key ~= DB[field]) end
			Render()
		end)
		b:SetEnabled(b.key ~= DB[field])
		btns[#btns+1] = b
		prev = b
	end
end

local function CreatePanel()
	panel = CreateFrame("Frame", "RecipeSourcesPanel", UIParent, "BackdropTemplate")
	panel:SetSize(PANEL_W, PANEL_H)
	panel:SetFrameStrata("HIGH")
	panel:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	panel:SetBackdropColor(0, 0, 0, 0.92)
	panel:Hide()
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Learnable Recipes")
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 0, 0)
	close:SetScript("OnClick", function() DB.open = false; panel:Hide() end)
	panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status:SetPoint("TOPLEFT", 12, -32); panel.status:SetPoint("RIGHT", -12, 0); panel.status:SetJustifyH("LEFT"); panel.status:SetWordWrap(false)
	panel.status2 = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status2:SetPoint("TOPLEFT", 12, -46); panel.status2:SetPoint("RIGHT", -12, 0); panel.status2:SetJustifyH("LEFT"); panel.status2:SetWordWrap(false)

	FilterRow(STATUS, "status", -64, 116)
	-- other faction's vendor and quest recipes (they're items: trade them, or buy on the neutral auction house)
	local of = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	of:SetSize(22, 22); of:SetPoint("TOPRIGHT", -150, -6)
	of.text = of:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); of.text:SetPoint("LEFT", of, "RIGHT", 0, 1); of.text:SetText("Other faction")
	of:SetChecked(DB.otherFaction and true or false)
	of:SetScript("OnClick", function(self) DB.otherFaction = self:GetChecked() and true or false; wipe(cache); Render() end)
	of:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Show the other faction's recipes")
		GameTooltip:AddLine("Adds recipes sold by the other faction's vendors or given by their quests, marked in red. They're items, so a friend on the other side, or the neutral auction house, can get them to you. Trainer recipes stay hidden - those can't cross over.", 1, 1, 1, true)
		GameTooltip:Show() end)
	of:SetScript("OnLeave", function() GameTooltip:Hide() end)
	FilterRow(SOURCES, "src", -88, 68)

	-- food type pick list (Cooking)
	local fb = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	fb:SetSize(240, 20); fb:SetPoint("TOPLEFT", 10, -112)
	fb:SetNormalFontObject("GameFontNormalSmall"); fb:SetHighlightFontObject("GameFontHighlightSmall")
	fb:Hide()
	panel.food = fb
	local menu = CreateFrame("Frame", nil, panel, "BackdropTemplate")
	menu:SetFrameStrata("DIALOG")
	menu:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	menu:SetPoint("TOPLEFT", fb, "BOTTOMLEFT", 0, -2)
	menu:SetWidth(240)
	menu:Hide()
	menu.btns = {}
	panel.foodMenu = menu
	local ORDER_F = { "Stamina Food", "Strength Food", "Agility Food", "Intellect Food", "Spell Damage Food", "Healing Food", "Attack Power Food",
		"Combat Prowess Food", "Fisherman's Delights", "Soothing Drinks", "Miscellaneous Cuisines" }
	local function Pick(v)
		DB.food = v
		menu:Hide()
		Render()
	end
	fb:SetScript("OnClick", function()
		if menu:IsShown() then menu:Hide() return end
		local counts, list, seenF = panel.foodCount or {}, { false }, {}
		for _, n in ipairs(ORDER_F) do if counts[n] then list[#list + 1] = n; seenF[n] = true end end
		local extra = {}
		for n in pairs(counts) do if not seenF[n] then extra[#extra + 1] = n end end
		table.sort(extra)
		for _, n in ipairs(extra) do list[#list + 1] = n end
		if DB.food and not counts[DB.food] then list[#list + 1] = DB.food end
		local total = 0
		for _, c in pairs(counts) do total = total + c end
		for _, b in ipairs(menu.btns) do b:Hide() end
		for k, v in ipairs(list) do
			local b = menu.btns[k]
			if not b then
				b = CreateFrame("Button", nil, menu)
				b:SetSize(228, 18); b:SetPoint("TOPLEFT", 6, -6 - (k - 1) * 18)
				b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.12)
				b.t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.t:SetPoint("LEFT", 4, 0)
				b.n = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); b.n:SetPoint("RIGHT", -4, 0)
				menu.btns[k] = b
			end
			b.v = v or nil
			local cur = (DB.food or false) == v
			b.t:SetText((cur and "|cffffd100" or "") .. (v or "All food types") .. (cur and "|r" or ""))
			b.n:SetText(tostring(v and (counts[v] or 0) or total))
			b:SetScript("OnClick", function(self) Pick(self.v) end)
			b:Show()
		end
		menu:SetHeight(12 + #list * 18)
		menu:Show()
	end)
	fb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Food type")
		GameTooltip:AddLine("Show only one kind of food. The groups are the ones in your Cooking window; the numbers count the recipes in this list (all statuses, before the source buttons).", 1, 1, 1, true)
		GameTooltip:Show() end)
	fb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel:HookScript("OnHide", function() menu:Hide() end)

	local sf = CreateFrame("ScrollFrame", "RecipeSourcesScroll", panel, "UIPanelScrollFrameTemplate")
	panel.sf = sf
	sf:SetPoint("TOPLEFT", 10, -114)
	sf:SetPoint("BOTTOMRIGHT", -30, 10)
	panel.content = CreateFrame("Frame", nil, sf)
	panel.content:SetSize(PANEL_W - 44, 1)
	sf:SetScrollChild(panel.content)
	panel:SetScript("OnShow", Render)
end

-- where you're standing (by the vendor or trainer): zone, map, x, y (0-100)
local function HereNow()
	local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local x, y
	if m then
		local ok, pos = pcall(C_Map.GetPlayerMapPosition, m, "player")
		if ok and pos then x, y = pos:GetXY() end
	end
	if x and issecretvalue and (issecretvalue(x) or issecretvalue(y)) then x, y = nil, nil end
	return GetRealZoneText(), m, x and math.floor(x * 1000 + 0.5) / 10, y and math.floor(y * 1000 + 0.5) / 10
end
local trainerReported, trainerFiltersDone, trainerTotal = nil, nil, 0
local PSeenDirty
local function ScanTrainer(final)
	if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceCost) then return end
	-- once per visit: show every service type (incl. ones you can't learn yet) and open collapsed groups
	if not trainerFiltersDone and (GetNumTrainerServices() or 0) > 0 then
		trainerFiltersDone = true
		if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
			for _, t in ipairs({ "available", "unavailable", "used" }) do
				if not GetTrainerServiceTypeFilter(t) then SetTrainerServiceTypeFilter(t, 1) end
			end
		end
		if ExpandTrainerSkillLine then pcall(ExpandTrainerSkillLine, 0) end
	end
	local n = 0
	for i = 1, (GetNumTrainerServices() or 0) do
		local name, rank, cat = GetTrainerServiceInfo(i)
		if name and name ~= "" and cat ~= "header" then
			local c = GetTrainerServiceCost(i)
			if type(c) == "number" then
				n = n + 1
				DB.trainCost[name] = c
				-- every rank on its own, with the level it needs: "Renew|Rank 3" = { cost, level, profession trainer? }
				-- (gathered by Pint's Add-ons to fill in the built-in prices for everyone)
				DB.trainRank = DB.trainRank or {}
				local lvl = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(i)
				local prof = IsTradeskillTrainer and IsTradeskillTrainer() or false
				DB.trainRank[name .. "|" .. ((type(rank) == "string" and rank) or "")] = { c, type(lvl) == "number" and lvl or nil, prof and true or nil }
				-- who teaches it, and where (a profession trainer's recipes only)
				local npc = UnitName("npc")
				if prof and npc and not (issecretvalue and issecretvalue(npc)) then
					local zone, m, x, y = HereNow()
					DB.seenTrain = DB.seenTrain or {}
					DB.seenTrain[name] = DB.seenTrain[name] or {}
					DB.seenTrain[name][npc] = { zone = zone, map = m, x = x, y = y, fac = MyFaction() }
					PSeenDirty = true
				end
			end
		end
	end
	trainerTotal = math.max(trainerTotal, n)
	if PSeenDirty then PSeenDirty = nil; wipe(cache) end
	if n > 0 and not trainerReported then
		trainerReported = true
		print(("|cff66ccffRecipe Sources:|r recorded %d training costs from this trainer."):format(n))
	elseif final and not trainerReported and ev.trainerOpen then
		print(("|cff66ccffRecipe Sources:|r couldn't read this trainer's list (%d services seen)."):format(GetNumTrainerServices() or 0))
	end
	if panel and panel:IsShown() then Render() end
end

local function ScanMerchant()
	if not (GetMerchantNumItems and GetMerchantItemID) then return end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	for i = 1, (GetMerchantNumItems() or 0) do
		local id = GetMerchantItemID(i)
		if id then
			local classID = select(6, instant(id))
			if classID == 9 then   -- Recipe
				local _, _, price, qty, avail = GetMerchantItemInfo(i)
				if price and price > 0 then DB.vendCost[id] = math.floor(price / math.max(qty or 1, 1)) end
				-- who sells it, and where (they're standing in front of you)
				local npc = UnitName("npc")
				if npc and not (issecretvalue and issecretvalue(npc)) then
					local zone, m, x, y = HereNow()
					DB.seenVend = DB.seenVend or {}
					DB.seenVend[id] = DB.seenVend[id] or {}
					DB.seenVend[id][npc] = { zone = zone, map = m, x = x, y = y, limited = (type(avail) == "number" and avail >= 0) or nil, fac = MyFaction() }
					-- limited stock: how many it had, and when it came back after selling out (the restock time, an upper bound)
					if type(avail) == "number" and avail >= 0 then
						DB.stock = DB.stock or {}
						DB.stock[npc] = DB.stock[npc] or {}
						local s = DB.stock[npc][id] or {}
						local now = time()
						if avail == 0 then
							if not (s.n == 0 and s.zeroT) then s.zeroT = now end
						elseif s.zeroT then
							local gap = now - s.zeroT
							if not s.rs or gap < s.rs then s.rs = gap end
							s.zeroT = nil
						end
						s.n, s.t = avail, now
						if not s.max or avail > s.max then s.max = avail end
						DB.stock[npc][id] = s
					end
					wipe(cache)
				end
			end
		end
	end
end

local function TradeHost() return TradeSkillFrame or ProfessionsFrame end
-- Classic's profession windows have a see-through margin, hence the old offsets; the modern window (WoW Forever)
-- doesn't, so it has its own pair (moved with the same /rsrc commands there)
local function Off() if MODERN then return DB.mpx, DB.mpy, DB.mtx, DB.mty end return DB.px, DB.py, DB.tx, DB.ty end
local function ActiveFrame()
	if active == "craft" then return CraftFrame end
	return TradeHost()
end

local function ShowPanel()
	local host = ActiveFrame()
	if not host then return end
	if not panel then CreatePanel() end
	panel:ClearAllPoints()
	local px, py = Off()
	panel:SetPoint("TOPLEFT", host, "TOPRIGHT", px, py)
	panel:Show()
	Render()
end

local function TogglePanel()
	if panel and panel:IsShown() then DB.open = false; panel:Hide()
	else DB.open = true; ShowPanel() end
end

local function MakeTab(host, which)
	if not host or tabs[which] then return end
	local b = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
	b:SetSize(100, 22)
	b:SetText("Learnable")
	local _, _, tx, ty = Off()
	b:SetPoint("TOPRIGHT", host, "BOTTOMRIGHT", tx, ty)
	b:SetScript("OnClick", function() active = which; TogglePanel() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Recipe Sources")
		GameTooltip:AddLine("Unknown recipes and where to learn them.", 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	host:HookScript("OnHide", function() if panel and active == which then panel:Hide() end end)
	tabs[which] = b
end

local function OnOpen(which)
	active = which
	MakeTab(which == "craft" and CraftFrame or TradeHost(), which)
	local name = CurrentSkill()
	local supported = name and SKILL[name]
	if tabs[which] then tabs[which]:SetShown(supported and true or false) end
	if supported then
		Scan(SKILL[name], function() if panel and panel:IsShown() then Render() end end) -- warm cache
		if DB.open then ShowPanel() elseif panel then panel:Hide() end
	elseif panel then
		panel:Hide()
	end
end

---------------------------------------------------------------- discoveries (WoW Forever)
-- On WoW Forever a recipe can be learned by crafting another one. When a recipe is learned within a few seconds of
-- crafting (and not at a trainer or from a recipe item), it's written down - what you were crafting and your skill -
-- for every character on the account, and shown under "Discover while crafting".
local lastCraft, lastDisc, lastDiscT
-- a recipe a trainer teaches (by its spell, or its name) is never a discovery
local trainerNames
local function TrainerTaught(recipeID, rname)
	local r = recipeID and D.recipes[recipeID]
	if r then for _, row in ipairs(r[5] or {}) do if row[1] == "t" then return true end end end
	if rname then
		if not trainerNames then
			trainerNames = {}
			for id, rr in pairs(D.recipes) do
				for _, row in ipairs(rr[5] or {}) do
					if row[1] == "t" then local n = SpellName(id); if n then trainerNames[n] = true end; break end
				end
			end
		end
		return trainerNames[rname] or false
	end
	return false
end
do
	local mf, last = CreateFrame("Frame"), nil
	mf:RegisterEvent("PLAYER_MONEY"); mf:RegisterEvent("PLAYER_ENTERING_WORLD")
	mf:SetScript("OnEvent", function() local m = GetMoney(); if last and m < last then ev.paidAt = GetTime() end; last = m end)
end
local function TrainerUp()
	if ev.trainerOpen then return true end
	if ev.trainerClosed and GetTime() - ev.trainerClosed < 5 then return true end    -- (the learning can land just after it shuts)
	if ClassTrainerFrame and ClassTrainerFrame.IsShown and ClassTrainerFrame:IsShown() then return true end
	if ev.paidAt and GetTime() - ev.paidAt < 3 then return true end                    -- (gold just went: you paid a trainer)
	return false
end
local function Discovered(recipeID, rname)
	if not (MODERN and DB) or TrainerUp() then return end
	-- (a discovery lands as the craft finishes: within a few seconds of the last one, not 20)
	if not lastCraft or GetTime() - lastCraft.t > 6 then return end
	if not rname and recipeID then local r = C_TradeSkillUI.GetRecipeInfo(recipeID); rname = (r and r.name) or SpellName(recipeID) end
	if not rname or rname == lastCraft.name then return end
	if TrainerTaught(recipeID, rname) then return end
	DB.disc = DB.disc or {}
	if lastDisc == rname and GetTime() - (lastDiscT or 0) < 3 then
		if recipeID and DB.disc[rname] and not DB.disc[rname].id then DB.disc[rname].id = recipeID end
		return
	end
	lastDisc, lastDiscT = rname, GetTime()
	local prof, rank = ModernSkill()
	local d = DB.disc[rname] or { from = {} }
	DB.disc[rname] = d
	d.id, d.prof = d.id or recipeID, d.prof or prof
	local f = d.from[lastCraft.name or "?"] or {}
	d.from[lastCraft.name or "?"] = f
	f.n = (f.n or 0) + 1
	if rank then f.min = math.min(f.min or rank, rank) end
	f.t = time()
	print(("|cff66ccffLearnable Recipes:|r discovered |cffffffff%s|r while crafting %s%s - noted for all your characters."):format(rname, lastCraft.name or "?", rank and (" (skill " .. rank .. ")") or ""))
	if panel and panel:IsShown() then C_Timer.After(0.3, Render) end
end
if MODERN then
	if C_TradeSkillUI.CraftRecipe then
		hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(id)
			local r = id and C_TradeSkillUI.GetRecipeInfo(id)
			lastCraft = { id = id, name = r and r.name, t = GetTime() }
		end)
	end
	local LEARN = ERR_LEARN_RECIPE_S and ("^" .. ERR_LEARN_RECIPE_S:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$")
	local dv = CreateFrame("Frame")
	for _, e in ipairs({ "NEW_RECIPE_LEARNED", "UNIT_SPELLCAST_SUCCEEDED", "CHAT_MSG_SYSTEM" }) do pcall(dv.RegisterEvent, dv, e) end
	dv:SetScript("OnEvent", function(_, e, a1, a2, a3)
		if e == "UNIT_SPELLCAST_SUCCEEDED" then
			if a1 ~= "player" or not lastCraft then return end
			-- still crafting: keep the clock running; anything else (a recipe item's "learning", say) ends it
			if a3 == lastCraft.id then lastCraft.t = GetTime() else lastCraft = nil end
		elseif e == "NEW_RECIPE_LEARNED" then
			Discovered(a1)
		elseif e == "CHAT_MSG_SYSTEM" and LEARN and type(a1) == "string" and not (type(issecretvalue) == "function" and issecretvalue(a1)) then
			local n = a1:match(LEARN)
			if n then Discovered(nil, (n:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|r", ""):gsub("^%[", ""):gsub("%]$", ""))) end
		end
	end)
end

-- (pcall: an event this game version doesn't have is skipped instead of stopping the add-on loading)
for _, e in ipairs({ "ADDON_LOADED", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE",
	"SKILL_LINES_CHANGED", "GET_ITEM_INFO_RECEIVED", "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED", "TRADE_SKILL_CLOSE",
	"CRAFT_CLOSE", "MERCHANT_SHOW", "PLAYER_MONEY" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		RecipeSourcesDB = RecipeSourcesDB or {}
		RecipeSourcesCharDB = RecipeSourcesCharDB or {}
		DB, CDB = RecipeSourcesDB, RecipeSourcesCharDB
		DB.status = DB.status or "unlearned"
		DB.src = DB.src or "all"
		DB.tx = DB.tx or -40
		DB.ty = DB.ty or 76
		DB.px = DB.px or -34
		DB.py = DB.py or -12
		DB.mpx, DB.mpy, DB.mtx, DB.mty = DB.mpx or 66, DB.mpy or 0, DB.mtx or 0, DB.mty or -2
		-- (WoW Forever: the profession window has a column of profession tabs down its right side; the panel now sits
		-- past them. Moves the old default spot once; a spot set with /rsrc is kept.)
		if not DB.mpxTabs then DB.mpxTabs = true; if DB.mpx == 4 then DB.mpx = 66 end end
		DB.trainCost = DB.trainCost or {}
		DB.vendCost = DB.vendCost or {}
		DB.obs = DB.obs or {}
		if DB.open == nil then DB.open = true end
		-- (a recipe trained while crafting was once taken for a discovery - Runecloth Bandage from Doctor Gregory Victor:
		-- discoveries of trainer recipes are dropped)
		C_Timer.After(2, function()
			for n, d in pairs(DB.disc or {}) do if TrainerTaught(d.id, n) then DB.disc[n] = nil end end
		end)
		CDB.known = CDB.known or {}
	elseif event == "TRAINER_SHOW" then
		trainerReported, trainerFiltersDone, trainerTotal = nil, nil, 0
		ev.trainerOpen = true
		for _, d in ipairs({ 0.5, 1.5 }) do C_Timer.After(d, function() pcall(ScanTrainer) end) end
		C_Timer.After(3, function()
			local ok, err = pcall(ScanTrainer, true)
			if not ok then print("|cff66ccffRecipe Sources:|r couldn't read trainer - " .. tostring(err)) end
		end)
	elseif event == "TRAINER_UPDATE" then
		if not ev.trainPending then
			ev.trainPending = true
			C_Timer.After(0.3, function() ev.trainPending = nil; pcall(ScanTrainer) end)
		end
	elseif event == "TRAINER_CLOSED" then
		trainerReported = nil
		ev.trainerOpen = nil; ev.trainerClosed = GetTime()
	elseif event == "TRADE_SKILL_CLOSE" or event == "CRAFT_CLOSE" then
		if panel and ((event == "TRADE_SKILL_CLOSE" and active == "trade") or (event == "CRAFT_CLOSE" and active == "craft")) then panel:Hide() end
	elseif event == "MERCHANT_SHOW" then
		C_Timer.After(0.2, function() pcall(ScanMerchant) end)
	elseif event == "TRADE_SKILL_SHOW" then
		OnOpen("trade")
	elseif event == "CRAFT_SHOW" then
		OnOpen("craft")
	elseif ((event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE") and active == "trade") or (event == "CRAFT_UPDATE" and active == "craft") or event == "SKILL_LINES_CHANGED" or event == "GET_ITEM_INFO_RECEIVED" or event == "PLAYER_MONEY" then
		if panel and panel:IsShown() then
			if not ev.pending then
				ev.pending = true
				C_Timer.After(0.3, function() ev.pending = nil; Render() end)
			end
		end
	end
end)

SLASH_RECIPESOURCES1 = "/rsrc"
SlashCmdList.RECIPESOURCES = function(msg)
	local cmd, a, b = strsplit(" ", (msg or ""):lower())
	if cmd == "tab" and tonumber(a) and tonumber(b) then
		if MODERN then DB.mtx, DB.mty = tonumber(a), tonumber(b) else DB.tx, DB.ty = tonumber(a), tonumber(b) end
		local _, _, tx, ty = Off()
		for which, t in pairs(tabs) do
			t:ClearAllPoints()
			t:SetPoint("TOPRIGHT", which == "craft" and CraftFrame or TradeHost(), "BOTTOMRIGHT", tx, ty)
		end
		print("Recipe Sources: tab offset", tx, ty)
	elseif cmd == "panel" and tonumber(a) and tonumber(b) then
		if MODERN then DB.mpx, DB.mpy = tonumber(a), tonumber(b) else DB.px, DB.py = tonumber(a), tonumber(b) end
		if panel and panel:IsShown() then ShowPanel() end
		print("Recipe Sources: panel offset", Off())
	elseif cmd == "classic" then
		local U = RecipeSourcesData.unconfirmed
		if not U then print("|cff66ccffRecipe Sources|r: nothing is hidden outside WoW Forever.") return end
		RecipeSourcesDB = RecipeSourcesDB or {}
		RecipeSourcesDB.showUnconfirmed = not RecipeSourcesDB.showUnconfirmed
		for id, r in pairs(U) do RecipeSourcesData.recipes[id] = RecipeSourcesDB.showUnconfirmed and r or nil end
		wipe(cache)
		print("|cff66ccffRecipe Sources|r: " .. (RecipeSourcesDB.showUnconfirmed and "showing" or "hiding") .. " Classic recipes not confirmed on WoW Forever.")
		if panel and panel:IsShown() then Render() end
	elseif cmd == "book" then
		if RecipeSourcesAPI.ToggleBook then RecipeSourcesAPI.ToggleBook() end
	elseif cmd == "rescan" then
		wipe(cache)
		print("Recipe Sources: cache cleared")
		if panel and panel:IsShown() then Render() end
	else
		print("|cff66ccffRecipe Sources|r - open a profession and click the Learnable tab.")
		print("  /rsrc tab <x> <y>   move the tab (default -40 76)")
		print("  /rsrc panel <x> <y> move the list (default -34 -12)")
		if RecipeSourcesData.unconfirmed then print("  /rsrc classic       show/hide Classic recipes not confirmed on WoW Forever") end
		print("  /rsrc rescan        rebuild the recipe list")
		print("  /rsrc book (or /pbook)  the Profession Book - every recipe, where it comes from, who knows it")
	end
end

---------------------------------------------------------------- for other add-ons (Pint's BiS Journey)
-- RecipeSourcesAPI.Where(spellID): where the recipe is learned - a list of lines ("Vendor: Meilosh - Felwood (65, 2)"),
-- your own faction's first - and the recipe item's id. RecipeSourcesAPI.RepNeeded(itemID): "Timbermaw Hold - Honored"
-- when the recipe item asks for a reputation (read from its tooltip; nil until the item has loaded).
RecipeSourcesAPI = RecipeSourcesAPI or {}
function RecipeSourcesAPI.Where(spellID)
	local r = D and D.recipes and D.recipes[spellID]
	if not r then return end
	local fac, out = MyFaction(), {}
	local e = { id = spellID, learnedAt = r[2], itemID = (r[3] > 0) and r[3] or nil, sources = {} }
	for _, row in ipairs(r[5]) do
		local ok, s = pcall(MakeSource, row, fac, r[3] > 0)
		if ok and s then e.sources[#e.sources + 1] = s end
	end
	if PSeen then pcall(PSeen, e, fac) end
	table.sort(e.sources, function(a, b)
		if (a.other ~= nil) ~= (b.other ~= nil) then return b.other ~= nil end
		return (ORDER[a.kind] or 9) < (ORDER[b.kind] or 9)
	end)
	for _, s in ipairs(e.sources) do
		local ok, line = pcall(SourceLine, s)
		if ok and line then out[#out + 1] = { kind = s.kind, text = line } end
	end
	return out, e.itemID
end
-- RecipeSourcesAPI.WhereItem(itemID): the same, by the recipe item (a pattern, formula, plans...) - nil if it isn't one
local itemSpell
function RecipeSourcesAPI.WhereItem(itemID)
	if not (itemID and D and D.recipes) then return end
	if not itemSpell then
		itemSpell = {}
		for sid, r in pairs(D.recipes) do if r[3] and r[3] > 0 then itemSpell[r[3]] = sid end end
	end
	local sid = itemSpell[itemID]
	if sid then return RecipeSourcesAPI.Where(sid) end
end
local repTip
function RecipeSourcesAPI.RepNeeded(itemID)
	if not itemID or not GetItemInfo(itemID) then return end
	local lines = {}
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local d = C_TooltipInfo.GetItemByID(itemID)
		for _, l in ipairs(d and d.lines or {}) do
			if l.leftText and not (issecretvalue and issecretvalue(l.leftText)) then lines[#lines + 1] = l.leftText end
		end
	else
		repTip = repTip or CreateFrame("GameTooltip", "RecipeSourcesRepTip", nil, "GameTooltipTemplate")
		repTip:SetOwner(UIParent, "ANCHOR_NONE"); repTip:ClearLines(); repTip:SetItemByID(itemID)
		for i = 1, repTip:NumLines() do local fs = _G["RecipeSourcesRepTipTextLeft" .. i]; lines[#lines + 1] = fs and fs:GetText() or "" end
		repTip:Hide()
	end
	local STAND = { Neutral = 1, Friendly = 1, Honored = 1, Revered = 1, Exalted = 1 }
	for _, t in ipairs(lines) do
		local f, st = t:match("^Requires (.-) %- (%a+)$")
		if f and STAND[st] then return f .. " - " .. st end
	end
end

---------------------------------------------------------------- for the Profession Book (Book.lua)
-- RecipeSourcesAPI.BookEntries(skillID): every recipe of a profession (all specialisations), each with its sources -
-- { id, name, learnedAt, itemID, spec, made, reagents, sources = { {kind, cat, text, zone, map, x, y, chance, limited}, ... } }
local npcByName
local function NPCByName(name)
	if not npcByName then
		npcByName = {}
		for id, n in pairs(D.npc or {}) do if n[1] and not npcByName[n[1]] then npcByName[n[1]] = id end end
	end
	return name and npcByName[name]
end
local bookCache = {}
function RecipeSourcesAPI.BookEntries(skillID)
	if bookCache[skillID] then return bookCache[skillID] end
	if not (D and D.recipes) then return {} end
	local fac, out = MyFaction(), {}
	for id, r in pairs(D.recipes) do
		if r[1] == skillID then
			local e = { id = id, learnedAt = r[2], itemID = (r[3] > 0) and r[3] or nil, spec = (r[4] or 0) ~= 0 and r[4] or nil, sources = {} }
			for _, row in ipairs(r[5] or {}) do
				local ok, s = pcall(MakeSource, row, fac, r[3] > 0)
				if ok and s then e.sources[#e.sources + 1] = s end
			end
			e.name = SpellName(id) or RecipeNameFromItems(id, e.itemID) or ("Recipe " .. id)
			if PSeen then pcall(PSeen, e, fac) end
			table.sort(e.sources, function(a, b)
				if (a.other ~= nil) ~= (b.other ~= nil) then return b.other ~= nil end
				if (ORDER[a.kind] or 9) ~= (ORDER[b.kind] or 9) then return (ORDER[a.kind] or 9) < (ORDER[b.kind] or 9) end
				return (a.chance or 0) > (b.chance or 0)
			end)
			for _, s in ipairs(e.sources) do
				s.cat = CAT[s.kind] or "other"
				local ok, line = pcall(SourceLine, s)
				s.line = ok and line or KINDNAME[s.kind] or "?"
				-- a drop named only in text ("Drop: Deadwind Ogre Mage (Deadwind Pass)"): where that mob stands, when the data knows it
				if not s.map and s.text then
					local who = s.text:match("^Drop: ([^%(,+]+)")
					who = who and who:gsub("%s+$", "")
					local nid = NPCByName(who)
					if nid then
						NPCPlace(nid, s)
						-- say where: "(Ashenvale)" becomes "(Ashenvale 31, 22)"; with no zone in the text, add " - Zone (x, y)"
						if s.zone then
							local lt = s.line
							local i, j = lt:find("(" .. s.zone .. ")", 1, true)
							if s.x and i then
								s.line = lt:sub(1, j - 1) .. string.format(" %.0f, %.0f", s.x, s.y) .. lt:sub(j)
							elseif not i then
								s.line = lt .. " - " .. Loc(s)
							end
						end
					end
				end
				if s.kind == "world" then local _, _, names = WorldInfo(s); s.zones = names end
			end
			local mk = D.make and D.make[id]
			if mk then e.made, e.reagents = mk[1], mk[2] end
			local rank = { [50] = "Journeyman", [125] = "Expert", [200] = "Artisan" }
			if not e.itemID and rank[e.learnedAt] and (e.name:find("ing$") and not e.name:find(" ") or e.name == "First Aid") then
				e.name = rank[e.learnedAt] .. " " .. e.name; e.rankUp = true
			end
			out[#out + 1] = e
		end
	end
	table.sort(out, function(a, b) if a.learnedAt ~= b.learnedAt then return a.learnedAt < b.learnedAt end return a.name < b.name end)
	bookCache[skillID] = out
	return out
end
-- this character knows it (its spellbook, or the profession window seen with it)
-- a profession rank (Journeyman, Expert, Artisan) is behind you once your skill cap is past it - the skill window says
-- so, Pint's Professions notes it, or you're already past the old cap
local RANK_CAP = { [50] = 150, [125] = 225, [200] = 300 }
function RecipeSourcesAPI.RankKnown(skillID, e, rank, max)
	local cap = RANK_CAP[e.learnedAt]
	if not (e.rankUp and cap) then return nil end
	return (max and max >= cap) or (rank and rank > cap - 75) or false
end
local function MySkill(skillID)
	local c = PintsProfessionsCharDB and PintsProfessionsCharDB.skill and PintsProfessionsCharDB.skill[skillID]
	if type(c) == "table" then return c[1], c[2] end
	if GetNumSkillLines and GetSkillLineInfo then
		local want = ({ [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [165] = "Leatherworking",
			[197] = "Tailoring", [185] = "Cooking", [129] = "First Aid", [186] = "Mining" })[skillID]
		for i = 1, GetNumSkillLines() do
			local name, _, _, rank, _, _, max = GetSkillLineInfo(i)
			if name == want then return rank, max end
		end
	end
end
-- this character's rank and cap in a profession (nil: doesn't have it)
function RecipeSourcesAPI.MySkill(skillID)
	local r, m = MySkill(skillID)
	if not r and GetProfessions and GetProfessionInfo then
		for _, i in pairs({ GetProfessions() }) do
			local ok, _, _, rank, max, _, _, line = pcall(GetProfessionInfo, i)
			if ok and line == skillID then return rank, max end
		end
	end
	return r, m
end
function RecipeSourcesAPI.KnownHere(skillID, e)
	if e.rankUp then local r, m = MySkill(skillID); local k = RecipeSourcesAPI.RankKnown(skillID, e, r, m); if k ~= nil then return k end end
	if IsPlayerSpell and IsPlayerSpell(e.id) then return true end
	local k = CDB and CDB.known and CDB.known[skillID]
	return k and k[e.name] and true or false
end
function RecipeSourcesAPI.DB() return DB end
-- what a limited-supply vendor had last time you looked: { n = count, t = when, max, zeroT = sold out since, rs = restock seconds (at most) }
function RecipeSourcesAPI.Stock(npcName, itemID)
	local v = npcName and DB and DB.stock and DB.stock[npcName]
	return v and v[itemID]
end
function RecipeSourcesAPI.ClearBook() wipe(bookCache) end

---------------------------------------------------------------- a vendor's limited recipes, in its tooltip
-- Hovering a vendor who sells recipes in limited supply (Qia in Everlook - Runecloth Bag and the like) lists them
-- under its name: the recipe, whether you know of it on this character, and how many it had when you last looked (and
-- how long it takes to come back, once seen). From the recipe data and from vendors you've opened.
local byNpc, byName
local function VendorIndex()
	if byNpc then return end
	byNpc, byName = {}, {}
	for _, r in pairs(D and D.recipes or {}) do
		local item = r[3] and r[3] > 0 and r[3]
		if item then
			for _, row in ipairs(r[5] or {}) do
				if row[1] == "v" and row[3] == 1 then byNpc[row[2]] = byNpc[row[2]] or {}; byNpc[row[2]][item] = true
				elseif row[1] == "x" and row[2] == "vendor" and row[7] and type(row[3]) == "string" then
					local n = row[3]:gsub(" %b()$", "")
					byName[n] = byName[n] or {}; byName[n][item] = true
				end
			end
		end
	end
end
local function Secret(v) return type(issecretvalue) == "function" and issecretvalue(v) end
local function VendorTip(tt)
	if not (tt and tt.GetUnit) or DB and DB.vendorTips == false then return end
	local ok, _, unit = pcall(tt.GetUnit, tt)
	if not ok or not unit or Secret(unit) or UnitIsPlayer(unit) then return end
	local guid, name = UnitGUID(unit), UnitName(unit)
	if Secret(guid) or Secret(name) then return end
	VendorIndex()
	local npc = guid and tonumber((select(6, strsplit("-", guid))))
	local items = {}
	for id in pairs(npc and byNpc[npc] or {}) do items[id] = true end
	for id in pairs(name and byName[name] or {}) do items[id] = true end
	-- (vendors you've opened yourself: what they had in limited supply)
	for id, who in pairs(DB and DB.seenVend or {}) do if who[name] and who[name].limited then items[id] = true end end
	local list = {}
	for id in pairs(items) do list[#list + 1] = id end
	if #list == 0 then return end
	local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	table.sort(list, function(a, b) return (GII(a) or "") < (GII(b) or "") end)
	tt:AddLine(" ")
	tt:AddLine("Limited supply:", 1, 0.82, 0)
	for i, id in ipairs(list) do
		if i > 10 then tt:AddLine(("...and %d more"):format(#list - 10), 0.6, 0.6, 0.6); break end
		local n, _, q = GII(id)
		local col = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
		local st = DB and DB.stock and DB.stock[name] and DB.stock[name][id]
		local right = ""
		if st and st.n then
			right = (st.n > 0 and ("|cff40ff40" .. st.n .. " left|r") or "|cffff5050sold out|r")
			if st.t then right = right .. ("  |cff909090%s ago|r"):format(SecondsToTime and SecondsToTime(time() - st.t, true) or "") end
			if st.rs then right = right .. ("  |cff909090restock ~%s|r"):format(SecondsToTime and SecondsToTime(st.rs, true) or "") end
		end
		tt:AddDoubleLine("  " .. col .. (n or ("item " .. id)) .. "|r", right)
	end
	tt:Show()
end
if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) if tt == GameTooltip then pcall(VendorTip, tt) end end)
else
	GameTooltip:HookScript("OnTooltipSetUnit", function(tt) pcall(VendorTip, tt) end)
end
