-- Healers of Azeroth by DinX: the buff panel for party and raid.
--
-- * Overview: which class buffs your group misses, and who (on mouse-over).
--   Only the buffs of classes that are in the group count.
-- * Buff button: every click casts your class buff on ONE member who misses it,
--   then the button points at the next one. Is a whole (sub)group missing it
--   (3 or more), the group version is cast instead when you know it.
--
-- One click is one cast, on Blizzard's own secure button: the add-on only picks
-- who is next. Auras can only be read out of combat, and a secure button can't
-- change in combat, so the button rests during a fight.
local _, ns = ...
local HoA = ns.HoA
local L = HoA.L
local Safe = HoA.Safe

local B = HoA:NewModule("Buffs")

-- every class buff that counts for the group. mana = only members with mana need it.
-- names: any of these on someone means the buff is there.
B.CATALOG = {
	{ key = "fort", class = "PRIEST", label = "Fortitude", single = "Power Word: Fortitude", group = "Prayer of Fortitude" },
	{ key = "spirit", class = "PRIEST", label = "Spirit", single = "Divine Spirit", group = "Prayer of Spirit", mana = true },
	{ key = "shadow", class = "PRIEST", label = "Shadow Protection", single = "Shadow Protection", group = "Prayer of Shadow Protection" },
	{ key = "mark", class = "DRUID", label = "Mark of the Wild", single = "Mark of the Wild", group = "Gift of the Wild" },
	{ key = "int", class = "MAGE", label = "Intellect", single = "Arcane Intellect", group = "Arcane Brilliance", mana = true },
	{ key = "blessing", class = "PALADIN", label = "Blessing", single = "Blessing of Kings", group = "Greater Blessing of Kings",
		casts = { { "Blessing of Kings", "Greater Blessing of Kings" }, { "Blessing of Might", "Greater Blessing of Might" },
			{ "Blessing of Wisdom", "Greater Blessing of Wisdom" } },
		alt = { "Blessing of Might", "Greater Blessing of Might", "Blessing of Wisdom", "Greater Blessing of Wisdom",
			"Blessing of Salvation", "Greater Blessing of Salvation", "Blessing of Light", "Greater Blessing of Light" } },
}
B.GROUP_MIN = 3 -- this many missing in one (sub)group: the group version

local function cfg() return HoA.char end

local function names(e)
	local t = { e.single }
	if e.group then t[#t + 1] = e.group end
	for _, n in ipairs(e.alt or {}) do t[#t + 1] = n end
	return t
end

-- has unit the buff? true / false, nil when the client won't say (hidden)
function B.Has(unit, e)
	local get = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
	if not get then return nil end
	for _, n in ipairs(names(e)) do
		local ok, d = pcall(get, unit, n, "HELPFUL")
		if not ok or HoA.IsSecret(d) then return nil end
		if d then return true end
	end
	return false
end

-- the group now: { unit, name, class, sub (subgroup), mana, ok (alive, online, visible) }
function B.Members()
	local out = {}
	local function add(unit, sub)
		if not Safe(UnitExists(unit), false) then return end
		local _, class = UnitClass(unit)
		local ok = Safe(UnitIsConnected(unit), true) and not Safe(UnitIsDeadOrGhost(unit), false)
		out[#out + 1] = { unit = unit, name = Safe(UnitName(unit), "?"), class = Safe(class, nil), sub = sub or 1,
			mana = Safe(UnitPowerType(unit), 0) == 0, ok = ok }
	end
	if IsInRaid and IsInRaid() then
		for i = 1, 40 do
			local _, _, sub = GetRaidRosterInfo(i)
			add("raid" .. i, sub)
		end
	else
		add("player", 1)
		for i = 1, 4 do add("party" .. i, 1) end
	end
	return out
end

-- for each buff of a class in the group: { e, missing = { member, ... }, unknown = n }
function B:Scan(members)
	members = members or B.Members()
	local present = {}
	for _, m in ipairs(members) do if m.class then present[m.class] = true end end
	local out = {}
	for _, e in ipairs(B.CATALOG) do
		if present[e.class] then
			local row = { e = e, missing = {}, unknown = 0 }
			for _, m in ipairs(members) do
				if m.ok and (not e.mana or m.mana) then
					local has = B.Has(m.unit, e)
					if has == nil then row.unknown = row.unknown + 1
					elseif not has then row.missing[#row.missing + 1] = m end
				end
			end
			out[#out + 1] = row
		end
	end
	return out
end

local function known(name) return name and HoA.Bindings and HoA.Bindings:Known(name) end

local function inRange(spell, unit)
	if unit == "player" then return true end
	if C_Spell and C_Spell.IsSpellInRange then
		local ok, r = pcall(C_Spell.IsSpellInRange, spell, unit)
		if ok and not HoA.IsSecret(r) and r ~= nil then return r == true or r == 1 end
	end
	local ok, r = pcall(UnitInRange, unit)
	if ok and not HoA.IsSecret(r) and r ~= nil then return r and true or false end
	return true -- can't tell: let the client say "out of range"
end

-- the next cast: { e, spell, unit, name, group = true when the group version, left = missing in all }
function B:Pick(scan)
	local _, class = UnitClass("player")
	for _, row in ipairs(scan) do
		local e = row.e
		-- the first of its spells you know (a paladin without Kings blesses with Might)
		local single, group
		if e.class == class then
			for _, c in ipairs(e.casts or { { e.single, e.group } }) do
				if known(c[1]) then single, group = c[1], c[2] break end
			end
		end
		if single and #row.missing > 0 then
			local perSub = {}
			for _, m in ipairs(row.missing) do perSub[m.sub] = (perSub[m.sub] or 0) + 1 end
			for _, m in ipairs(row.missing) do
				if inRange(single, m.unit) then
					local useGroup = group and perSub[m.sub] >= B.GROUP_MIN and known(group)
					local spell = useGroup and group or single
					return { e = e, spell = spell, unit = m.unit, name = m.name, group = useGroup and true or false, left = #row.missing }
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local panel, button, lines
local MAX_LINES = #B.CATALOG

local function short(e) return L[e.label] end

local function build()
	local S = HoA.Style
	panel = CreateFrame("Frame", "HealersOfAzerothBuffs", UIParent, "BackdropTemplate")
	panel:SetSize(170, 40)
	S:Backdrop(panel, 0.8)
	local title = S:Font(panel, 11)
	title:SetPoint("TOPLEFT", 6, -5)
	title:SetText(L["Buffs"])
	title:SetTextColor(0.41, 0.80, 0.94)

	button = CreateFrame("Button", "HealersOfAzerothBuffButton", panel, "SecureActionButtonTemplate,BackdropTemplate")
	button:SetPoint("TOPLEFT", 4, -20)
	button:SetPoint("TOPRIGHT", -4, -20)
	button:SetHeight(22)
	button:RegisterForClicks("AnyUp", "AnyDown")
	S:Backdrop(button, 1)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(18, 18)
	button.icon:SetPoint("LEFT", 2, 0)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.text = S:Font(button, 11)
	button.text:SetPoint("LEFT", button.icon, "RIGHT", 4, 0)
	button.text:SetPoint("RIGHT", -3, 0)
	button.text:SetJustifyH("LEFT")
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(L["Buff button"], 0.41, 0.80, 0.94)
		GameTooltip:AddLine(L["Each click casts your buff on the next member who misses it. Not in combat."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)

	lines = {}
	for i = 1, MAX_LINES do
		local f = CreateFrame("Frame", nil, panel)
		f:SetHeight(14)
		f:SetPoint("TOPLEFT", 6, -46 - (i - 1) * 14)
		f:SetPoint("TOPRIGHT", -6, -46 - (i - 1) * 14)
		f.text = S:Font(f, 11)
		f.text:SetAllPoints()
		f.text:SetJustifyH("LEFT")
		f:EnableMouse(true)
		f:SetScript("OnEnter", function(self)
			if not self.row or #self.row.missing == 0 then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(L["Missing %s"]:format(short(self.row.e)), 1, 0.82, 0.25)
			for _, m in ipairs(self.row.missing) do GameTooltip:AddLine(m.name, 1, 1, 1) end
			GameTooltip:Show()
		end)
		f:SetScript("OnLeave", function() GameTooltip:Hide() end)
		f:Hide()
		lines[i] = f
	end

	B.panel, B.button = panel, button
	S:RegisterMover(panel, "buffs", L["Buffs"], function(fr)
		fr:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -180)
	end)
end

local function wanted()
	if not cfg().buffPanel then return false end
	-- also while you place the frames (Simulate party/raid, /hoa unlock)
	return (IsInGroup and IsInGroup()) or (HoA.Frames and HoA.Frames.preview) or not HoA:FramesLocked()
end

-- out of combat only: auras readable, the secure button may change
function B:Refresh()
	if not panel then return end
	if InCombatLockdown() then return end
	local show = wanted()
	panel:SetShown(show and true or false)
	if not show then return end
	local scan = self:Scan()
	local n = 0
	for _, row in ipairs(scan) do
		n = n + 1
		local f = lines[n]
		f.row = row
		local miss = #row.missing
		if miss == 0 then
			f.text:SetText("|cff55dd55" .. short(row.e) .. ": " .. L["everyone"] .. "|r")
		else
			f.text:SetText("|cffff7755" .. short(row.e) .. ": " .. (miss == 1 and L["1 missing"] or L["%d missing"]:format(miss)) .. "|r")
		end
		f:Show()
	end
	for i = n + 1, MAX_LINES do lines[i].row = nil lines[i]:Hide() end
	panel:SetHeight(48 + n * 14)

	local p = self:Pick(scan)
	self.next = p
	if p then
		button:SetAttribute("type", "spell")
		button:SetAttribute("spell", p.spell)
		button:SetAttribute("unit", p.unit)
		local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(p.spell)
		button.icon:SetTexture(tex or 136079)
		local txt = short(p.e) .. " > " .. p.name
		if p.group then txt = txt .. " (" .. L["group"] .. ")" end
		button.text:SetText(txt .. "  |cffaaaaaa" .. p.left .. "|r")
		button:SetAlpha(1)
	else
		button:SetAttribute("type", nil)
		button.icon:SetTexture(136079)
		button.text:SetText(L["Nothing to buff"])
		button:SetAlpha(0.6)
	end
end

local pending = false
local function soon()
	if pending then return end
	pending = true
	C_Timer.After(0.3, function()
		pending = false
		B:Refresh()
	end)
end
B.Soon = soon

function B:Toggle()
	cfg().buffPanel = not cfg().buffPanel
	HoA:Print(cfg().buffPanel and L["Buff panel on (shows in a group)."] or L["Buff panel off."])
	HoA:OutOfCombat("hoa-buffs", function() B:Refresh() end)
end

function B:OnEnable()
	build()
	HoA:On("GROUP_ROSTER_UPDATE", soon)
	HoA:On("PLAYER_ENTERING_WORLD", soon)
	HoA:On("SPELLS_CHANGED", soon)
	HoA:On("UNIT_AURA", function(_, unit)
		if unit == "player" or (type(unit) == "string" and (unit:find("^party") or unit:find("^raid"))) then soon() end
	end)
	HoA:On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit) if unit == "player" then soon() end end)
	HoA:On("PLAYER_REGEN_ENABLED", soon)
	-- a fight starts: the button rests (this is the last moment it may change)
	HoA:On("PLAYER_REGEN_DISABLED", function()
		if not button then return end
		pcall(button.SetAttribute, button, "type", nil)
		button.text:SetText(L["In combat"])
		button:SetAlpha(0.6)
	end)
	HoA:Listen("SETTINGS", function() HoA:OutOfCombat("hoa-buffs", function() B:Refresh() end) end)
	-- the range changes as people move: look again now and then
	if C_Timer.NewTicker then C_Timer.NewTicker(2, function() if panel and panel:IsShown() then B:Refresh() end end) end
	soon()
end
