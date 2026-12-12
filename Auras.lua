-- Healers of Azeroth by DinX: buffs and debuffs on the group frames.
--
-- Drawn with Blizzard's AuraContainer (CustomAuraContainerTemplate): it is
-- made for this and keeps working in combat, also when the client hides the
-- auras from add-ons; its icons have their own tooltip, time and border.
--
-- Clicking: an aura icon itself takes no clicks from add-ons. So every row
-- you can click is a container of its own with a secure button underneath
-- that has the size of that row (Blizzard resizes the container, the button
-- follows its anchors). An empty row has no size and cannot be clicked.
--   * a row per kind of debuff you can dispel (Magic, Disease, ...): a click
--     casts the dispel for that kind on that member;
--   * a row per class buff you give (Fortitude, Shadow Protection, ...): a
--     click casts it again.
-- Other debuffs and buffs are shown only; a click there heals as usual.
-- With Shift, Ctrl or Alt a click on a row does the same (the row has one job).
-- Everything is built and armed out of combat; in combat Blizzard keeps it up.
local _, ns = ...
local HoA = ns.HoA
local L = HoA.L

local A = HoA:NewModule("Auras")

local function cfg() return HoA.char end

-- per class: dispel rows. Each row shows the debuffs of its kinds; a click
-- casts the first spell of the list you know.
A.DISPELS = {
	PRIEST = {
		{ key = "magic", kinds = { Magic = true }, spells = { "Dispel Magic" } },
		{ key = "disease", kinds = { Disease = true }, spells = { "Abolish Disease", "Cure Disease" } },
	},
	PALADIN = {
		{ key = "cleanse", kinds = { Magic = true, Disease = true, Poison = true }, spells = { "Cleanse", "Purify" } },
	},
	DRUID = {
		{ key = "curse", kinds = { Curse = true }, spells = { "Remove Curse" } },
		{ key = "poison", kinds = { Poison = true }, spells = { "Abolish Poison", "Cure Poison" } },
	},
	SHAMAN = {
		{ key = "poison", kinds = { Poison = true }, spells = { "Cure Poison" } },
		{ key = "disease", kinds = { Disease = true }, spells = { "Cure Disease" } },
	},
	MAGE = {
		{ key = "curse", kinds = { Curse = true }, spells = { "Remove Lesser Curse", "Remove Curse" } },
	},
}

-- per class: buff rows by spell ID (every rank, and the group version); a
-- click casts the spell (its highest rank). The IDs are Classic's; a buff
-- with another ID on this client simply does not show in its row.
A.BUFFS = {
	PRIEST = {
		{ key = "fort", spell = "Power Word: Fortitude", ids = { 1243, 1244, 1245, 2791, 10937, 10938, 21562, 21564 } },
		{ key = "shadow", spell = "Shadow Protection", ids = { 976, 10957, 10958, 27683 } },
		{ key = "spirit", spell = "Divine Spirit", ids = { 14752, 14818, 14819, 27841, 27681 } },
		{ key = "fear", spell = "Fear Ward", ids = { 6346 } },
	},
	DRUID = {
		{ key = "mark", spell = "Mark of the Wild", ids = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 21849, 21850 } },
		{ key = "thorns", spell = "Thorns", ids = { 467, 782, 1075, 8914, 9756, 9910 } },
	},
	MAGE = {
		{ key = "int", spell = "Arcane Intellect", ids = { 1459, 1460, 1461, 10156, 10157, 23028 } },
	},
}

local function myClass() return select(2, UnitClass("player")) end

local function idSet(list)
	local s = {}
	for _, id in ipairs(list) do s[id] = true end
	return s
end

-- icon size for a frame of this size
local function iconSize(w, h)
	return math.max(9, math.floor(math.min(w or 90, h or 38) * 0.38 + 0.5))
end

---------------------------------------------------------------------------
-- One icon: Blizzard's aura button with our icon, time, border and count
---------------------------------------------------------------------------
local function initializer(size)
	return function(frame)
		pcall(frame.SetSize, frame, size, size)
		local icon = frame:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		pcall(frame.SetIcon, frame, icon)
		local cd = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
		cd:SetAllPoints()
		pcall(cd.SetReverse, cd, true)
		pcall(cd.SetDrawEdge, cd, false)
		pcall(cd.SetHideCountdownNumbers, cd, true)
		pcall(frame.SetDurationCooldown, frame, cd)
		-- the colour of the kind (blue Magic, brown Disease, ...) as a border
		local border = frame:CreateTexture(nil, "OVERLAY")
		border:SetPoint("TOPLEFT", -1, 1)
		border:SetPoint("BOTTOMRIGHT", 1, -1)
		local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
		pcall(frame.AddDispelTypeTexture, frame, border, { style = style and style.Border or nil })
		local count = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		count:SetPoint("BOTTOMRIGHT", 2, -1)
		pcall(frame.SetApplicationCount, frame, count)
		-- the tooltip stays (mouse over); clicks go to the row's button or the frame
		if not cfg().auraTooltips then
			pcall(frame.EnableMouse, frame, false)
		else
			pcall(frame.SetMouseClickEnabled, frame, false)
		end
		pcall(frame.SetTooltipAnchorPoint, frame, "ANCHOR_TOP")
	end
end

-- a container with one group; grows to the left (right side rows) or right
local function newRow(b, key, filter, candidate, max, size, toLeft)
	local ok, box = pcall(CreateFrame, "AuraContainer", nil, b.hoaAuraTop, "CustomAuraContainerTemplate")
	if not ok or not box then return nil, box end
	if toLeft and AnchorUtil and AnchorUtil.FlowDirection then
		pcall(box.SetFlowLayoutAnchorPoint, box, "TOPRIGHT")
		pcall(box.SetFlowLayoutGrowthDirection, box, AnchorUtil.FlowDirection.Left, AnchorUtil.FlowDirection.Down)
	end
	local sort = _G.AuraContainerSortMethod
	local ok2, err = pcall(box.AddAuraGroup, box, key, filter, {
		maxFrameCount = max,
		candidateFilters = candidate,
		initializeFrame = initializer(size),
		sortMethod = sort and sort.Expiration or nil,
		layout = { elementSpacing = 1 },
	})
	if not ok2 then return nil, err end
	box.hoaKey = key
	return box
end

---------------------------------------------------------------------------
-- The secure button under a row: a click casts that row's spell
---------------------------------------------------------------------------
local function newClicker(b, box, spells, label)
	local ok, o = pcall(CreateFrame, "Button", nil, b, "SecureActionButtonTemplate,DisableUntrustedLayoutScriptsTemplate")
	if not ok or not o then ok, o = pcall(CreateFrame, "Button", nil, b, "SecureActionButtonTemplate") end
	if not ok or not o then return end
	o:SetAttribute("useparent-unit", true)
	o:RegisterForClicks("AnyUp")
	o:SetFrameLevel(b:GetFrameLevel() + 6) -- above the bars, under the icons
	-- the client may refuse to tie a secure button to the container: then the
	-- row still shows, only without its click
	if not pcall(o.SetAllPoints, o, box) then
		o:Hide()
		return
	end
	o.spells, o.label = spells, label
	o:HookScript("OnEnter", function(self)
		if not self.spell then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.label, 1, 1, 1)
		GameTooltip:AddLine(L["Click: "] .. self.spell, 0.55, 0.75, 1)
		GameTooltip:Show()
	end)
	o:HookScript("OnLeave", function(self) if GameTooltip:GetOwner() == self then GameTooltip:Hide() end end)
	return o
end

-- what a click on the row does (out of combat): its spell with every click and
-- modifier; the hover keys keep working over it. Nothing known: a click heals
-- as on the frame.
local function arm(o)
	if InCombatLockdown() or not o then return end
	local B = HoA.Bindings
	local spell
	for _, n in ipairs(o.spells) do
		if B:Known(n) then spell = n break end
	end
	B:Apply(o)
	if spell then
		for _, btn in ipairs(B.BUTTONS) do
			for _, m in ipairs(B.MODS) do
				o:SetAttribute(m[1] .. "type" .. btn[1], "spell")
				o:SetAttribute(m[1] .. "spell" .. btn[1], spell)
			end
		end
	end
	o:SetAttribute("hoaHover", cfg().hoverKeys and true or nil)
	o:SetAttribute("hoaKeys", B:HoverKeyList())
	if HoA.Frames and HoA.Frames.WrapHover then HoA.Frames:WrapHover(o) end
	o.spell = spell
end

---------------------------------------------------------------------------
-- Building the rows on one member button (out of combat, once)
---------------------------------------------------------------------------
local failed -- the client has no AuraContainer: say it once

local function build(b, w, h)
	local class = myClass()
	local size = iconSize(w, h)
	local top = CreateFrame("Frame", nil, b)
	top:SetAllPoints()
	top:SetFrameLevel(b:GetFrameLevel() + 7)
	b.hoaAuraTop = top
	local rows = { dispel = {}, buffs = {}, clickers = {} }
	b.hoaAuras = rows

	-- right side, from the edge to the left: dispel rows, then other debuffs
	local canDispel = {}
	for _, d in ipairs(A.DISPELS[class] or {}) do
		for k in pairs(d.kinds) do canDispel[k] = true end
		local box, err = newRow(b, "dispel-" .. d.key, "HARMFUL", { includeDispelTypes = d.kinds }, 3, size, true)
		if not box then return nil, err end
		rows.dispel[#rows.dispel + 1] = box
		local o = newClicker(b, box, d.spells, L["Dispel"])
		if o then rows.clickers[#rows.clickers + 1] = o end
	end
	rows.debuffs = newRow(b, "debuffs", "HARMFUL", next(canDispel) and { excludeDispelTypes = canDispel } or nil, 3, size, true)

	-- bottom, after your HoTs: your class buffs (click: again), then other buffs
	local allIds = {}
	for _, bf in ipairs(A.BUFFS[class] or {}) do
		for _, id in ipairs(bf.ids) do allIds[id] = true end
		local box = newRow(b, "buff-" .. bf.key, "HELPFUL", { includeSpellIDs = idSet(bf.ids) }, 1, size, false)
		if box then
			rows.buffs[#rows.buffs + 1] = box
			local o = newClicker(b, box, { bf.spell }, L["Buff"])
			if o then rows.clickers[#rows.clickers + 1] = o end
		end
	end
	local other = { isFromPlayerOrPlayerPet = false }
	if next(allIds) then other.excludeSpellIDs = allIds end
	rows.others = newRow(b, "buffs", "HELPFUL", other, 6, size, false)
	return rows
end

-- place the rows (out of combat; the frame's width can change)
local function place(b, w)
	local rows = b.hoaAuras
	if not rows then return end
	local inset = (HoA.char.pets ~= false) and (math.max(6, math.floor((w or b:GetWidth()) * 0.2 + 0.5)) + 1) or 1
	local prev
	for _, box in ipairs(rows.dispel) do
		box:ClearAllPoints()
		if prev then box:SetPoint("RIGHT", prev, "LEFT", -1, 0) else box:SetPoint("RIGHT", b, "RIGHT", -(inset + 2), 0) end
		prev = box
	end
	if rows.debuffs then
		rows.debuffs:ClearAllPoints()
		if prev then rows.debuffs:SetPoint("RIGHT", prev, "LEFT", -1, 0)
		else rows.debuffs:SetPoint("RIGHT", b, "RIGHT", -(inset + 2), 0) end
	end
	-- after your HoTs (3 icons of 12 from the left)
	prev = nil
	local list = {}
	for _, box in ipairs(rows.buffs) do list[#list + 1] = box end
	if rows.others then list[#list + 1] = rows.others end
	for _, box in ipairs(list) do
		box:ClearAllPoints()
		if prev then box:SetPoint("LEFT", prev, "RIGHT", 1, 0) else box:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 42, 3) end
		prev = box
	end
end

-- shown or not, by the settings (also in a raid: other buffs only when asked)
local function show(b)
	local rows = b.hoaAuras
	if not rows then return end
	local c = cfg()
	local on = c.auras ~= false
	local raid = IsInRaid and IsInRaid()
	for _, box in ipairs(rows.dispel) do box:SetShown(on) end
	if rows.debuffs then rows.debuffs:SetShown(on) end
	for _, box in ipairs(rows.buffs) do box:SetShown(on and c.auraBuffs ~= false) end
	if rows.others then rows.others:SetShown(on and c.auraBuffs ~= false and (not raid or c.auraRaidBuffs == true)) end
	if not InCombatLockdown() then
		for _, o in ipairs(rows.clickers) do o:SetShown(on and c.auraClicks ~= false) end
	end
end

-- Frames.lua calls this for each member out of combat (Scan, Configure)
function A:Attach(b, w, h)
	if InCombatLockdown() or failed then return end
	if not b.hoaAuras then
		local ok, rows, err = pcall(build, b, w or b:GetWidth(), h or b:GetHeight())
		if not ok or not rows then
			failed = true
			b.hoaAuras = nil
			HoA:Print(L["Buffs and debuffs on the frames are not available on this client."]
				.. (HoA.debug and (" " .. tostring(ok and err or rows)) or ""))
			return
		end
	end
	place(b, w)
	for _, o in ipairs(b.hoaAuras.clickers) do arm(o) end
	show(b)
end

-- Frames.lua calls this on every update: follow the member's unit (allowed in
-- combat: the containers are no secure frames)
function A:Update(b, unit)
	local rows = b.hoaAuras
	if not rows or type(unit) ~= "string" then return end
	if rows.unit ~= unit then
		rows.unit = unit
		for _, box in ipairs(rows.dispel) do pcall(box.SetUnit, box, unit) end
		for _, box in ipairs(rows.buffs) do pcall(box.SetUnit, box, unit) end
		if rows.debuffs then pcall(rows.debuffs.SetUnit, rows.debuffs, unit) end
		if rows.others then pcall(rows.others.SetUnit, rows.others, unit) end
	end
	show(b)
end

-- on: the old single dispel icon steps aside (the border colour stays)
function A:Active()
	return not failed and cfg().auras ~= false
end

function A:OnEnable()
	-- a new spell (level up, trainer): the rows' clicks follow
	local function rearm()
		HoA:OutOfCombat("hoa-auras-arm", function()
			for _, b in pairs(HoA.Frames and HoA.Frames.byUnit or {}) do
				for _, o in ipairs(b.hoaAuras and b.hoaAuras.clickers or {}) do arm(o) end
			end
		end)
	end
	HoA:On("SPELLS_CHANGED", rearm)
	HoA:On("LEARNED_SPELL_IN_TAB", rearm)
	HoA:Listen("BINDINGS", rearm)
end
