-- Pints Recipe Sources: WoW Forever's Enchanting recipes that the Classic data doesn't have, with where each comes from
-- (trainer, vendor and zone, drop or quest), what it makes and what it costs. From Wowhead's WoW Forever database
-- (recipe and pattern pages, November 2026). Open a vendor and Recipe Sources notes exactly where they stand ("seen").
-- rows: { spell, learnedAt, recipeItem, { madeItem, { {reagent, count}, ... } }, trainingCost, vendorPrice, { sources } }
--   source {"x", kind, name, zone, text, faction (0 both / 1 Horde / 2 Alliance), limited}
if type(issecretvalue) ~= "function" then return end      -- (WoW Forever only)
local D = RecipeSourcesData
if not (D and D.recipes and D.make and D.cost and D.price) then return end
local ADD = {
{1230643,20,0,{279976,{{4470,1},{10940,1}}},105,0,{{"t",3011},{"t",3345},{"t",4213},{"t",4616},{"t",5157},{"t",7949},{"x","quest",nil,nil,"Quest reward"}}},
{1248458,70,249474,{0,{{10938,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Vile Fin Tidehunter (Silverpine Forest), Coastal Frenzy (Darkshore)"}}},
{1248459,90,249475,{0,{{10938,2}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Dark Strand Cultist"}}},
{1248460,140,249486,{0,{{11134,1}}},0,0,{{"x","quest","Mysterious Mysticism","Desolace","Quest: Mysterious Mysticism (a choice of reward) - Halea, Desolace (35, 92)"},{"x","vendor","Molkar, Gelkis Clan Quartermaster (15 Carved Centaur Totems)","Desolace",nil,0,nil},{"x","vendor","Gorhak, Magram Clan Quartermaster (60 Carved Centaur Totems)","Desolace",nil,0,nil}}},
{1248461,185,249487,{249144,{{11174,1},{11176,1},{11291,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Boulderfist Magus (Arathi Highlands)"}}},
{1248497,190,249488,{0,{{11137,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Mage Hunter (Desolace)"}}},
{1248498,205,249489,{0,{{11134,2}}},0,0,{{"x","quest","Mysterious Mysticism","Desolace","Quest: Mysterious Mysticism (a choice of reward) - Halea, Desolace (35, 92)"},{"x","vendor","Molkar, Gelkis Clan Quartermaster (15 Carved Centaur Totems)","Desolace",nil,0,nil},{"x","vendor","Gorhak, Magram Clan Quartermaster (60 Carved Centaur Totems)","Desolace",nil,0,nil}}},
{1248500,240,249514,{0,{{11176,3},{11174,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Deadwood Gardener (Felwood)"}}},
{1248505,245,249515,{249232,{{16202,1},{11176,1},{11291,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Muculent Ooze (Un'Goro Crater)"}}},
{1248509,215,249512,{249234,{{11174,2},{11137,1},{11291,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Dustbelcher Ogre Mage"}}},
{1248510,210,249511,{0,{{11137,2},{11139,1},{11174,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Firemane Scout (Dustwallow Marsh)"}}},
{1248511,220,249513,{0,{{11137,1},{11139,1},{11174,2}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Hatecrest Sorceress (Feralas)"}}},
{1248528,250,249516,{0,{{11176,2},{15407,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Spitelash Myrmidon (Azshara)"}}},
{1248599,295,249524,{0,{{16204,3},{16203,3},{14344,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Thuzadin Acolyte (Stratholme)"}}},
{1248668,290,249523,{0,{{14344,8},{16203,10},{16204,8},{12363,4}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Spectral Tutor (Scholomance)"}}},
{1249112,265,249520,{249470,{{11382,1},{7076,1},{14343,3}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Pyroguard Emberseer (Blackrock Spire)"}}},
{1249114,265,249521,{249473,{{11382,1},{7080,1},{14343,3}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Mother Smolderweb (Blackrock Spire)"}}},
{1263056,140,0,{279985,{{11137,2},{11174,1}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Charlga Razorflank (Razorfen Kraul)"}}},
{1263082,300,0,{279987,{{273128,1},{14344,2},{16203,4}}},0,0,{{"x","zonedrop",nil,nil,"Drop: Nanaya (Shaper's Terrace)"}}},
{1294054,295,274424,{0,{{248822,1},{14343,2},{16204,12},{16202,4}}},0,0,{{"x","vendor","Dala Fairmaw","Mount Hyjal",nil,0,nil}}},
-- (Durotar Supply and Logistics / Azeroth Commerce Authority recipes, bought with Merchant's Favor - Wowhead WoW Forever, December 12, 2026)
{1248752,130,249476,{249396,{{10978,1},{10939,2},{10940,5},{4605,1}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248754,130,249477,{249397,{{11084,1},{10939,1},{10940,2},{3013,5}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248755,130,249478,{249398,{{11084,1},{10939,2},{10940,3},{4470,1}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248757,140,249479,{0,{{10940,10},{11084,4},{11082,4},{249391,4},{249399,4}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248760,140,249480,{0,{{11083,6},{11084,4},{11082,6},{249391,4},{2775,4}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248805,140,249481,{0,{{11083,8},{11084,6},{11082,2},{249409,4},{249410,4}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248703,140,249482,{249392,{{11084,4},{10978,2},{11291,4},{11082,1},{10940,5},{249391,3}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248739,140,249483,{249393,{{11084,2},{10978,1},{11291,4},{11082,1},{11083,6},{1210,2}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248745,140,249484,{249394,{{10978,2},{11082,2},{10940,5}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248748,140,249485,{249395,{{10978,2},{11082,2},{11083,2}}},0,0,{{"x","vendor","Beneris (45 Merchant's Favor)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (45 Merchant's Favor)","Redridge Mountains",nil,2,nil}}},
{1248974,210,249493,{249441,{{11178,2},{11175,4},{11176,6},{249430,2},{249409,1},{11291,1}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249006,210,249494,{249442,{{11178,3},{11175,3},{11176,4},{249430,2},{249409,1},{2289,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249015,210,249495,{249443,{{11178,4},{11175,2},{11176,2},{249432,4},{249410,2},{11291,2}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249019,210,249496,{0,{{11175,4},{11178,4},{11176,10},{249410,4},{249425,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249057,210,249502,{0,{{11175,5},{11178,3},{11176,8},{249409,4},{249430,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249058,210,249503,{0,{{11175,3},{11178,5},{11176,4},{249391,4},{249424,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249059,210,249504,{0,{{11175,2},{11178,8},{11176,6},{249410,4},{249430,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249060,210,249505,{0,{{11175,8},{11178,2},{11176,2},{249409,4},{249430,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249061,220,249506,{249453,{{11178,6},{11177,2},{11291,4},{11175,4},{11176,6},{249409,2},{249430,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249064,220,249507,{249454,{{11178,4},{11177,4},{11291,4},{11175,6},{11176,8},{249409,2},{249430,4}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249069,220,249508,{249455,{{11178,3},{11177,1},{11291,2},{11175,2},{11176,3},{249409,1},{249430,2}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249070,220,249509,{249456,{{6037,4},{11175,12},{11135,12},{249409,1},{249430,2}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1249071,220,249510,{0,{{11176,10},{11175,4},{11178,2}}},0,0,{{"x","vendor","Beneris (120 Merchant's Favor, Friendly)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (120 Merchant's Favor, Friendly)","Redridge Mountains",nil,2,nil}}},
{1248607,300,249525,{0,{{248819,4},{16203,6},{7076,4},{12808,4},{20725,4},{248820,2}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248636,300,249526,{0,{{248819,4},{16203,6},{249726,4},{249274,4},{20725,4},{248820,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1249128,300,249529,{220606,{{14344,2},{16203,4},{16204,6},{249431,8},{249430,4},{249409,2},{11291,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1249152,300,249530,{228175,{{14344,4},{16203,3},{16204,4},{249431,8},{249430,4},{249409,2},{10308,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1249154,300,249532,{228176,{{14344,1},{16203,8},{16204,10},{249431,8},{249430,4},{249409,2},{11291,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1213626,300,249534,{0,{{20725,2},{14344,5},{12753,2}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248645,300,249535,{0,{{20725,2},{14344,5},{248822,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1213622,300,249536,{0,{{20725,2},{14344,5},{13180,5},{12735,2}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248650,275,249537,{249385,{{16203,1},{16204,3},{14344,2},{11291,1}}},0,0,{{"x","vendor","Beneris (180 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (180 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248661,300,249538,{0,{{16203,10}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248665,300,249539,{0,{{14344,3}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1219579,300,274393,{0,{{14344,6},{16204,18},{7082,1},{7080,1}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1219580,300,274394,{0,{{20725,3},{16204,24},{12938,1},{8831,6}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1248640,300,274398,{0,{{20725,4},{16203,8},{7076,4}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1219587,300,274399,{0,{{16203,3},{16204,9},{7078,1}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1220624,300,274401,{0,{{16203,3},{16204,9},{12808,12},{8831,2}}},0,0,{{"x","vendor","Beneris (240 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (240 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
{1328948,280,289560,{0,{{11178,2},{11176,8},{11175,2},{12361,1}}},0,0,{{"x","vendor","Beneris (180 Merchant's Favor, Honored)","The Barrens",nil,1,nil},{"x","vendor","Alynsia (180 Merchant's Favor, Honored)","Redridge Mountains",nil,2,nil}}},
}
for _, r in ipairs(ADD) do
	local id, lvl, item, make, train, price, src = r[1], r[2], r[3], r[4], r[5], r[6], r[7]
	if not D.recipes[id] then
		D.recipes[id] = { 333, lvl, item, 0, src }
		if make then D.make[id] = make end
		if train > 0 then D.cost[id] = train end
		if price > 0 and item > 0 and not D.price[item] then D.price[item] = price end
	end
end
