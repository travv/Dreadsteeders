-- Dreadsteeders: the scan button and the list window. Stock game styling (Blizzard templates).
local _, DS = ...
local M = {}
DS.ui = M

local LOCK = "|cff9482c9"           -- warlock class color
local ROWS = 14
local TABS = {
  { key = "fresh", label = "Fresh 60s",
    tip = "Warlocks who reached 60 recently. Best ones first: seen at %s, then seen again at 60.",
    empty = "No fresh 60s yet.\n\nWhen a warlock seen at %s shows up at 60 on a later scan, they land here." },
  { key = "watching", label = "Watching %s",
    tip = "Warlocks at %s. Each one moves to Fresh 60s when a scan sees them at 60. Change the level with /ds watch 57, 58 or 59.",
    empty = "No warlocks at %s seen yet.\n\nClick Scan (or bind a key to it) to start filling this list." },
  { key = "all60", label = "All 60s",
    tip = "Every level 60 warlock in the database, including ones that were already 60 when first seen.",
    empty = "No level 60 warlocks seen yet." },
}
M.TABS = TABS

local COLS = {
  { key = "name", label = "Name", w = 140, tip = "Character name. Left-click puts /who Name in your chat box; right-click for more." },
  { key = "guild", label = "Guild", w = 120, tip = "Guild when last seen." },
  { key = "level", label = "Lvl", w = 32, tip = "Level when last seen." },
  { key = "zone", label = "Zone", w = 120, tip = "Zone when last seen." },
  { key = "ding", label = "Hit 60", w = 140, tip = "When they reached 60. 'between 2h and 5m ago' means: seen below 60 two hours ago, first seen at 60 five minutes ago." },
  { key = "seen", label = "Seen", w = 48, tip = "Time since last seen by a scan or nearby." },
}
M.COLS = COLS

local function now() return GetServerTime() end

-- "59" or "57-59", from the watch level setting.
function M.watchRange()
  local lo = math.min(DS.db.settings.watchMin or 59, 59)
  return lo == 59 and "59" or (lo .. "-59")
end

local function fill(text) return (text:gsub("%%s", M.watchRange())) end
M.fill = fill

local function tooltip(owner, title, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l, nil, nil, nil, true) end
  GameTooltip:Show()
end

local function hideTip() GameTooltip:Hide() end

-- ================================================================ scan button

-- A mouse click arrives twice (down and up) when registered for both; a key binding arrives once,
-- on key down or key up depending on the ActionButtonUseKeyDown setting. Act on the matching one.
function M.wantClick(down)
  if down == nil then return true end
  return (down and true or false) == (C_CVar.GetCVarBool("ActionButtonUseKeyDown") and true or false)
end

function M.buildButton()
  local b = CreateFrame("Button", "DreadsteedersScanButton", UIParent, "UIPanelButtonTemplate")
  b:SetSize(120, 24)
  b:SetFrameStrata("MEDIUM")
  b:SetMovable(true)
  b:SetClampedToScreen(true)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:RegisterForDrag("LeftButton")
  local pos = DS.db.ui.button
  b:ClearAllPoints()
  b:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 0, pos.y or -200)

  local glow = b:CreateTexture(nil, "OVERLAY")
  glow:SetTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
  glow:SetBlendMode("ADD")
  glow:SetAllPoints()
  glow:Hide()
  b.glow = glow
  local ag = glow:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0.2)
  a:SetToAlpha(1)
  a:SetDuration(0.8)
  b.pulse = ag

  local badge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  badge:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", 0, 1)
  b.badge = badge

  b:SetScript("OnClick", function(self, button, down)
    if not M.wantClick(down) or IsShiftKeyDown() then return end
    if button == "RightButton" then M.toggle() else DS.cmd.scan() end
  end)
  b:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  b:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    DS.db.ui.button = { point = point, x = x, y = y }
  end)
  b:SetScript("OnEnter", function(self) M.buttonTooltip(self) end)
  b:SetScript("OnLeave", hideTip)
  M.button = b
  M.refreshButton()
  return b
end

function M.buttonTooltip(owner)
  local realm, cfg, t = DS.realm(), DS.db.settings, now()
  local q, n, zones = DS.scan.peek(realm, cfg, t)
  local lines = {
    "Left-click: scan once (one /who for warlocks at " .. M.watchRange() .. " or 60).",
    "Right-click: open the list.  Shift-drag: move this button.",
    "Bind a key to it under Key Bindings > AddOns > Dreadsteeders.",
    " ",
    "Next query: " .. q.label,
    "One cycle: the broad pass, then " .. zones .. " zones one by one (" .. n .. " clicks).",
  }
  local last = DS.scan.last
  if last then
    lines[#lines + 1] = string.format("Last scan: %s, %d warlocks, %s ago%s", last.q.label, last.warlocks,
      DS.store.ago(t - last.at), last.capped and " (hit the 50 cap, splitting)" or "")
  end
  local unseen = DS.store.unseen(realm)
  if unseen > 0 then lines[#lines + 1] = unseen .. " new on the Fresh 60s tab." end
  tooltip(owner, "Dreadsteeders", lines)
end

function M.refreshButton()
  local b = M.button
  if not b then return end
  if not DS.db.settings.showButton then b:Hide() return end
  b:Show()
  local t = now()
  if DS.scan.pending then
    b:SetText("Scanning...")
    b.glow:Hide()
    b.pulse:Stop()
  elseif DS.scan.armed then
    b:SetText("Scan now")
    b.glow:Show()
    if not b.pulse:IsPlaying() then b.pulse:Play() end
  else
    b:SetText("Scan in " .. DS.scan.secondsLeft(t) .. "s")
    b.glow:Hide()
    b.pulse:Stop()
  end
  local unseen = DS.store.unseen(DS.realm())
  b.badge:SetText(unseen > 0 and (LOCK .. unseen .. " new|r") or "")
end

-- ================================================================ list window

function M.buildFrame()
  local f = CreateFrame("Frame", "DreadsteedersFrame", UIParent, "ButtonFrameTemplate")
  f:SetSize(660, 430)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  if type(ButtonFrameTemplate_HidePortrait) == "function" then ButtonFrameTemplate_HidePortrait(f) end
  if type(f.SetTitle) == "function" then f:SetTitle("Dreadsteeders") end
  f:Hide()
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "DreadsteedersFrame") end
  local body = type(f.Inset) == "table" and f.Inset or f

  -- column headers
  local x = 10
  f.headers = {}
  for i, c in ipairs(COLS) do
    local h = CreateFrame("Button", nil, body)
    h:SetSize(c.w, 18)
    h:SetPoint("TOPLEFT", body, "TOPLEFT", x, -6)
    local fs = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("LEFT")
    fs:SetText(c.label)
    h:SetScript("OnEnter", function(self) tooltip(self, c.label, { c.tip }) end)
    h:SetScript("OnLeave", hideTip)
    f.headers[i] = h
    x = x + c.w + 4
  end

  -- rows
  f.rows = {}
  for r = 1, ROWS do
    local row = CreateFrame("Button", nil, body)
    row:SetSize(x - 10, 20)
    row:SetPoint("TOPLEFT", body, "TOPLEFT", 10, -6 - 20 * r)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.cells = {}
    local cx = 0
    for i, c in ipairs(COLS) do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", row, "LEFT", cx, 0)
      fs:SetWidth(c.w)
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      row.cells[i] = fs
      cx = cx + c.w + 4
    end
    row:SetScript("OnClick", function(self, button) M.rowClick(self, button) end)
    row:SetScript("OnEnter", function(self) M.rowTooltip(self) end)
    row:SetScript("OnLeave", hideTip)
    row:Hide()
    f.rows[r] = row
  end
  f.offset = 0
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(_, delta)
    f.offset = math.max(0, f.offset - delta * 3)
    M.render()
  end)

  local empty = body:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  empty:SetPoint("CENTER", body, "CENTER", 0, 20)
  empty:SetWidth(440)
  empty:SetJustifyH("CENTER")
  f.empty = empty

  local footer = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 8)
  footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -120, 8)
  footer:SetJustifyH("LEFT")
  footer:SetWordWrap(false)
  f.footer = footer

  local scanBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  scanBtn:SetSize(96, 22)
  scanBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 4)
  scanBtn:SetText("Scan")
  scanBtn:SetScript("OnClick", function() DS.cmd.scan() end)
  scanBtn:SetScript("OnEnter", function(self) M.buttonTooltip(self) end)
  scanBtn:SetScript("OnLeave", hideTip)
  f.scanBtn = scanBtn

  -- bottom tabs
  f.Tabs = {}
  for i, t in ipairs(TABS) do
    local tab = CreateFrame("Button", "DreadsteedersFrameTab" .. i, f, "PanelTabButtonTemplate")
    tab:SetID(i)
    tab:SetText(fill(t.label))
    if i == 1 then
      tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
    else
      tab:SetPoint("LEFT", f.Tabs[i - 1], "RIGHT", 4, 0)
    end
    if type(PanelTemplates_TabResize) == "function" then PanelTemplates_TabResize(tab, 0) end
    tab:SetScript("OnClick", function() M.selectTab(i) end)
    tab:SetScript("OnEnter", function(self) tooltip(self, fill(t.label), { fill(t.tip) }) end)
    tab:SetScript("OnLeave", hideTip)
    f.Tabs[i] = tab
  end
  PanelTemplates_SetNumTabs(f, #TABS)
  f.tab = 1
  PanelTemplates_SetTab(f, 1)
  f:SetScript("OnShow", function() M.render() end)
  M.frame = f
  return f
end

-- Tab text follows the watch level setting.
function M.relabel()
  local f = M.frame
  if not f then return end
  for i, t in ipairs(TABS) do
    f.Tabs[i]:SetText(fill(t.label))
    if type(PanelTemplates_TabResize) == "function" then PanelTemplates_TabResize(f.Tabs[i], 0) end
  end
  M.render()
end

function M.selectTab(i)
  local f = M.frame
  f.tab = i
  f.offset = 0
  PanelTemplates_SetTab(f, i)
  M.render()
end

function M.toggle()
  local f = M.frame
  if f:IsShown() then f:Hide() else f:Show() M.render() end
end

function M.cellValues(rec, t)
  return {
    rec.name,
    rec.guild or "",
    tostring(rec.level or ""),
    rec.zone or "",
    rec.level and rec.level >= 60 and DS.store.dingText(rec, t) or "",
    DS.store.ago(t - (rec.lastSeen or t)),
  }
end

function M.render()
  local f = M.frame
  if not f or not f:IsShown() then return end
  local realm, t = DS.realm(), now()
  local tab = TABS[f.tab]
  local list = DS.store.list(realm, tab.key, DS.db.settings)
  local maxOff = math.max(0, #list - ROWS)
  if f.offset > maxOff then f.offset = maxOff end
  for r = 1, ROWS do
    local row, rec = f.rows[r], list[r + f.offset]
    if rec then
      row.rec = rec
      local vals = M.cellValues(rec, t)
      for i, fs in ipairs(row.cells) do fs:SetText(vals[i]) end
      if rec.status == "new60" then row.cells[5]:SetText("|cffaaaaaa" .. vals[5] .. "|r") end
      row:Show()
    else
      row.rec = nil
      row:Hide()
    end
  end
  f.empty:SetText(#list == 0 and fill(tab.empty) or "")
  if tab.key == "fresh" then
    DS.store.markSeen(realm)
    M.refreshButton()
  end
  f.footer:SetText(M.footerText(realm, #list, t))
end

function M.footerText(realm, shown, t)
  local cfg = DS.db.settings
  local c = DS.store.counts(realm)
  local parts = { shown .. " listed", c.total .. " warlocks tracked" }
  if not DS.store.baselineDone(realm, cfg) then
    parts[#parts + 1] = string.format("baseline %.1f of %d h watched", realm.meta.coverageSec / 3600, cfg.baselineHours)
  end
  local last = DS.scan.last
  if last then parts[#parts + 1] = "last scan " .. DS.store.ago(t - last.at) .. " ago" end
  return table.concat(parts, "  |  ")
end

function M.rowTooltip(row)
  local rec = row.rec
  if not rec then return end
  local t = now()
  local why = {
    fresh = "Seen below 60, then seen at 60: a real recent ding.",
    new60 = "Already 60 the first time we saw them, but the database was well established by then. Probably recent, not certain.",
    baseline = "Already 60 when the database was new.",
    old60 = "Reached 60 more than " .. DS.db.settings.freshDays .. " days ago.",
    watching = "At " .. tostring(rec.level) .. "; moves to Fresh 60s when seen at 60.",
    dismissed = "Hidden from the list.",
  }
  local lines = { why[rec.status] or rec.status }
  if rec.level and rec.level >= 60 then lines[#lines + 1] = "Hit 60: " .. DS.store.dingText(rec, t) end
  if rec.lastSubLevel then lines[#lines + 1] = "Last seen below 60 at level " .. rec.lastSubLevel end
  lines[#lines + 1] = "First seen " .. DS.store.ago(t - rec.firstSeen) .. " ago" .. (rec.race and (", " .. rec.race) or "")
  lines[#lines + 1] = " "
  lines[#lines + 1] = "Left-click: put /who " .. rec.name .. " in your chat box."
  lines[#lines + 1] = "Right-click: dismiss, or other options."
  tooltip(row, LOCK .. rec.name .. "|r", lines)
end

function M.whoInChat(name)
  ChatFrameUtil.OpenChat("/who " .. name)
end

function M.rowClick(row, button)
  local rec = row.rec
  if not rec then return end
  if button ~= "RightButton" then
    M.whoInChat(rec.name)
    return
  end
  local name = rec.name
  MenuUtil.CreateContextMenu(row, function(_, root)
    root:CreateTitle(name)
    root:CreateButton("/who in chat box", function() M.whoInChat(name) end)
    if rec.status == "dismissed" then
      root:CreateButton("Restore", function() DS.store.undismiss(DS.realm(), name) M.render() end)
    else
      root:CreateButton("Dismiss (hide from the list)", function() DS.store.dismiss(DS.realm(), name) M.render() end)
    end
  end)
end
