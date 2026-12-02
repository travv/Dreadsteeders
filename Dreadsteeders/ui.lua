-- Dreadsteeders: the scan button and the list window.
-- Flat dark style: solid Dracula panels, 1px borders, one purple accent, Geist type.
local _, DS = ...
local M = {}
DS.ui = M

local MEDIA = "Interface\\AddOns\\Dreadsteeders\\media\\"
local FONT = MEDIA .. "Geist-Regular.ttf"
local FONT_BOLD = MEDIA .. "Geist-SemiBold.ttf"
local FONT_MONO = MEDIA .. "GeistMono-Regular.ttf"

-- Dracula (github.com/dracula/dracula-theme, MIT), plus two darker panel shades.
local function hex(h) return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 } end
local C = {
  bg = hex("282a36"), panel = hex("21222c"), line = hex("44475a"), dim = hex("343746"),
  fg = hex("f8f8f2"), comment = hex("6272a4"), muted = hex("a4a9c4"),
  cyan = hex("8be9fd"), green = hex("50fa7b"), orange = hex("ffb86c"), pink = hex("ff79c6"),
  purple = hex("bd93f9"), red = hex("ff5555"), yellow = hex("f1fa8c"),
}
M.C = C
local function code(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
local LOCK = "|cff9482c9"           -- warlock class color (names in chat and tooltips)

local ROWS = 14
local ROW_H = 20
local TABS = {
  { key = "fresh", label = "Fresh 60s", w = 128, color = C.green,
    tip = "Warlocks who reached 60 recently. Best ones first: seen at %s, then seen again at 60.",
    empty = "No fresh 60s yet.", emptyBody = "When a warlock seen at %s shows up at 60 on a later scan, they land here." },
  { key = "watching", label = "Watching %s", w = 150, color = C.cyan,
    tip = "Warlocks at %s. Each one moves to Fresh 60s when a scan sees them at 60. Change the level with /ds watch 57, 58 or 59.",
    empty = "No warlocks at %s seen yet.", emptyBody = "Click Scan (or bind a key to it) to start filling this list." },
  { key = "all60", label = "All 60s", w = 112, color = C.purple,
    tip = "Every level 60 warlock in the database, including ones that were already 60 when first seen.",
    empty = "No level 60 warlocks seen yet.", emptyBody = "They show up here as scans find them." },
}
M.TABS = TABS

local COLS = {
  { key = "name", label = "NAME", w = 150, tip = "Character name. Left-click puts /who Name in your chat box; right-click for more." },
  { key = "guild", label = "GUILD", w = 120, tip = "Guild when last seen." },
  { key = "level", label = "LVL", w = 34, tip = "Level when last seen." },
  { key = "zone", label = "ZONE", w = 120, tip = "Zone when last seen." },
  { key = "ding", label = "HIT 60", w = 160, tip = "When they reached 60. 'between 2h and 5m ago' means: seen below 60 two hours ago, first seen at 60 five minutes ago." },
  { key = "seen", label = "SEEN", w = 44, tip = "Time since last seen by a scan or nearby." },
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

-- ---------------------------------------------------------------- drawing helpers

local function text(parent, size, kind, color)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  local path = kind == "bold" and FONT_BOLD or kind == "mono" and FONT_MONO or FONT
  fs:SetFont(path, size, "")
  if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
  local c = color or C.fg
  fs:SetTextColor(c[1], c[2], c[3], 1)
  fs:SetWordWrap(false)
  return fs
end

local function tex(parent, color, alpha, layer)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  t:SetColorTexture(color[1], color[2], color[3], alpha or 1)
  return t
end

local function fillBg(parent, color, alpha)
  local t = tex(parent, color, alpha)
  t:SetAllPoints()
  return t
end

-- 1px border on all four sides.
local function border(parent, color, alpha)
  local b = {}
  local function edge(p1, p2, w, h)
    local t = tex(parent, color, alpha, "BORDER")
    t:SetPoint(p1)
    t:SetPoint(p2)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    b[#b + 1] = t
  end
  edge("TOPLEFT", "TOPRIGHT", nil, 1)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
  edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
  edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
  return b
end

local function hline(parent, y, color, alpha)
  local t = tex(parent, color or C.line, alpha or 1, "BORDER")
  t:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
  t:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)
  t:SetHeight(1)
  return t
end

local function tooltip(owner, title, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l, nil, nil, nil, true) end
  GameTooltip:Show()
end

local function hideTip() GameTooltip:Hide() end

-- A flat button: solid fill, 1px border, centered label. kind = "primary" (purple) or "quiet".
local function flatButton(parent, w, h, name)
  local b = CreateFrame("Button", name, parent)
  b:SetSize(w, h)
  b.bg = fillBg(b, C.line)
  b.edge = border(b, C.line, 1)
  local label = text(b, 12, "bold")
  label:SetPoint("CENTER", b, "CENTER", 0, 0)
  b:SetFontString(label)
  b.label = label
  return b
end

-- Scan button looks: armed (purple, pulses), ready, waiting.
local function styleScan(b, state)
  local bg, fg, edge = C.line, C.fg, C.line
  if state == "armed" then bg, fg, edge = C.purple, C.bg, C.purple
  elseif state == "ready" then bg, fg, edge = C.line, C.fg, C.comment
  else bg, fg, edge = C.dim, C.comment, C.dim end
  b.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
  for _, e in ipairs(b.edge) do e:SetColorTexture(edge[1], edge[2], edge[3], 1) end
  b.label:SetTextColor(fg[1], fg[2], fg[3], 1)
  if type(b.timer) == "table" then
    local tc = state == "armed" and C.bg or C.comment
    b.timer:SetTextColor(tc[1], tc[2], tc[3], 1)
  end
end

-- ================================================================ scan button

-- A mouse click arrives twice (down and up) when registered for both; a key binding arrives once,
-- on key down or key up depending on the ActionButtonUseKeyDown setting. Act on the matching one.
function M.wantClick(down)
  if down == nil then return true end
  return (down and true or false) == (C_CVar.GetCVarBool("ActionButtonUseKeyDown") and true or false)
end

function M.buildButton()
  local b = flatButton(UIParent, 132, 26, "DreadsteedersScanButton")
  b:SetFrameStrata("MEDIUM")
  b:SetMovable(true)
  b:SetClampedToScreen(true)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:RegisterForDrag("LeftButton")
  local pos = DS.db.ui.button
  b:ClearAllPoints()
  b:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 0, pos.y or -200)

  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", b, "LEFT", 12, 0)
  local timer = text(b, 11, "mono", C.comment)
  timer:SetPoint("RIGHT", b, "RIGHT", -10, 0)
  b.timer = timer

  -- soft pulse while armed
  local glow = tex(b, C.fg, 0.18, "ARTWORK")
  glow:SetAllPoints()
  glow:SetBlendMode("ADD")
  glow:Hide()
  b.glow = glow
  local ag = glow:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0)
  a:SetToAlpha(1)
  a:SetDuration(0.9)
  b.pulse = ag

  -- "3 new" pill above the right edge
  local pill = CreateFrame("Frame", nil, b)
  pill:SetSize(44, 14)
  pill:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", 0, 3)
  pill.bg = fillBg(pill, C.green)
  local badge = text(pill, 10, "bold", C.bg)
  badge:SetPoint("CENTER")
  b.badge, b.pill = badge, pill
  pill:Hide()

  local sub = text(b, 10, nil, C.muted)
  sub:SetPoint("TOP", b, "BOTTOM", 0, -4)
  sub:SetWidth(240)
  b.sub = sub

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
  local p = DS.scan.progress(realm, cfg, t)
  local lines = {
    "Left-click: send the next /who in the cycle.",
    "Right-click: open the list.  Shift-drag: move this button.",
    "Bind a key to it under Key Bindings > AddOns > Dreadsteeders.",
    " ",
    "Next: " .. p.label .. "  (" .. p.text .. ")",
    string.format("Cycle step %d of %d: level 60 and %s with no zone, name checks of the watched %ss, then %d zones at 60 and %s.",
      p.step, p.steps, M.watchRange(), M.watchRange(), p.zones, M.watchRange()),
    "Name checks ask for level 60 warlocks whose names share a few letters, so one /who checks many watched names.",
    "After each /who the button waits " .. DS.scan.gap() .. "s" .. (DS.scan.gapIsAuto() and " (measured; it backs off if the server drops a reply)." or "."),
  }
  if not DS.scan.armed and not DS.scan.pending then
    lines[#lines + 1] = "Lights up again in " .. DS.scan.secondsLeft(t) .. "s; you can click before then."
  end
  local last = DS.scan.last
  if last then
    lines[#lines + 1] = string.format("Last scan: %s, %d warlocks, %s ago%s", last.q.label, last.warlocks,
      DS.store.ago(t - last.at), last.capped and " (hit the 50 cap, splitting)" or "")
  end
  local unseen = DS.store.unseen(realm)
  if unseen > 0 then lines[#lines + 1] = unseen .. " new on the Fresh 60s tab." end
  tooltip(owner, "Dreadsteeders", lines)
end

-- Label, timer text, whether a click would scan, and the look.
function M.buttonState(t)
  if DS.scan.pending then return "Scanning...", "", false, "wait" end
  local gap = DS.scan.gapLeft(t)
  if gap > 0 then return "Wait " .. gap .. "s", "", false, "wait" end
  if DS.scan.armed then return "Scan now", "", true, "armed" end
  return "Scan", DS.scan.secondsLeft(t) .. "s", true, "ready"
end

-- Short "where in the cycle" line under the floating button.
function M.shortProgress(p)
  if p.stage == "zone" then return p.zoneIndex .. "/" .. p.zones .. "  " .. (p.q.zone or "") end
  if p.stage == "watch" then return "name check " .. p.text:match("(%d+ of %d+)$") end
  return "any zone (" .. p.text:match("(%d+ of %d+)$") .. ")"
end

-- Stage chip: short caps label and its color.
function M.chip(p)
  if DS.scan.pending then return "SCANNING", C.orange end
  if p.stage == "zone" then return "ZONE " .. p.zoneIndex .. "/" .. p.zones, C.purple end
  local i, n = p.text:match("(%d+) of (%d+)$")
  if p.stage == "watch" then return "NAME CHECK " .. i .. "/" .. n, C.pink end
  return "ANY ZONE " .. i .. "/" .. n, C.cyan
end

function M.refreshButton()
  local t = now()
  local label, timer, ready, look = M.buttonState(t)
  local f = M.frame
  if f and f.scanBtn then
    f.scanBtn:SetText(label)
    f.scanBtn:SetEnabled(ready)
    styleScan(f.scanBtn, look)
  end
  local b = M.button
  if not b then return end
  if not DS.db.settings.showButton then b:Hide() return end
  b:Show()
  -- The floating button stays clickable while waiting (right-click opens the list), so it only
  -- looks disabled; a left-click during the wait does nothing.
  b:SetText(label)
  b.timer:SetText(timer)
  styleScan(b, look)
  if look == "armed" then
    b.glow:Show()
    if not b.pulse:IsPlaying() then b.pulse:Play() end
  else
    b.glow:Hide()
    b.pulse:Stop()
  end
  local realm = DS.realm()
  if DS.scan.pending then
    local q = DS.scan.pending.q
    b.sub:SetText(q.zone or (q.name and ("checking " .. q.name)) or (q.sub and ('names with "' .. q.sub .. '"')) or "any zone")
  else
    b.sub:SetText("next: " .. M.shortProgress(DS.scan.progress(realm, DS.db.settings, t)))
  end
  local unseen = DS.store.unseen(realm)
  if unseen > 0 then
    b.badge:SetText(unseen .. " new")
    b.pill:Show()
  else
    b.badge:SetText("")
    b.pill:Hide()
  end
  M.refreshStatus()
end

-- The status card: what is scanning / next, where in the cycle, the last result.
function M.statusLines(t)
  local realm, cfg = DS.realm(), DS.db.settings
  local line1, right, p
  p = DS.scan.progress(realm, cfg, t)
  if DS.scan.pending then
    line1 = "Scanning: " .. DS.scan.pending.q.label .. "..."
    right = ""
  else
    local gap = DS.scan.gapLeft(t)
    line1 = (gap > 0 and ("Wait " .. gap .. "s, then: ") or "Next: ") .. p.label
    right = "step " .. p.step .. " of " .. p.steps .. "  \194\183  gap " .. DS.scan.gap() .. "s" .. (DS.scan.gapIsAuto() and " (auto)" or "")
  end
  local last, line2 = DS.scan.last, ""
  if last then
    local what
    if last.q.name then
      what = last.offline and "offline" or "online"
    elseif last.q.sub then
      what = last.capped and ("too many matches (server had " .. last.total .. "), will use other name parts")
        or (last.covered .. " checked, " .. (last.dinged or 0) .. " now 60")
    else
      what = last.warlocks .. " warlocks" .. (last.capped and (" (server had " .. last.total .. ", showed " .. last.num .. ")") or "")
    end
    line2 = "Last: " .. last.q.label .. ": " .. what .. ", " .. DS.store.ago(t - last.at) .. " ago"
  end
  return line1, right, line2, p
end

function M.refreshStatus()
  local f = M.frame
  if not f or not f:IsShown() or not f.status then return end
  local l1, r, l2, p = M.statusLines(now())
  f.status:SetText(l1)
  f.statusRight:SetText(r)
  f.status2:SetText(l2)
  local chipText, chipColor = M.chip(p)
  f.chip.label:SetText(chipText)
  f.chip.bg:SetColorTexture(chipColor[1], chipColor[2], chipColor[3], 1)
  f.chip:SetWidth(math.max(40, (f.chip.label:GetStringWidth() or 40) + 14))
  local frac = p.steps > 0 and math.min(1, (p.step - 1) / p.steps) or 0
  f.barFill:SetWidth(math.max(1, f.barW * frac))
  f.barFill:SetColorTexture(chipColor[1], chipColor[2], chipColor[3], 1)
end

-- ================================================================ list window

local W, H = 680, 486

function M.buildFrame()
  local f = CreateFrame("Frame", "DreadsteedersFrame", UIParent)
  f:SetSize(W, H)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "DreadsteedersFrame") end
  fillBg(f, C.bg, 0.97)
  border(f, C.line, 1)

  -- header
  local head = tex(f, C.panel, 1, "ARTWORK")
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(37)
  local title = text(f, 15, "bold", C.purple)
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
  title:SetText("Dreadsteeders")
  local subtitle = text(f, 11, nil, C.comment)
  subtitle:SetPoint("LEFT", title, "RIGHT", 10, -1)
  subtitle:SetText("warlocks who just hit 60")
  local close = CreateFrame("Button", nil, f)
  close:SetSize(26, 26)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
  close.label = text(close, 16, "bold", C.comment)
  close.label:SetPoint("CENTER")
  close.label:SetText("\195\151")
  close:SetScript("OnClick", function() f:Hide() end)
  close:SetScript("OnEnter", function(self) self.label:SetTextColor(C.red[1], C.red[2], C.red[3], 1) end)
  close:SetScript("OnLeave", function(self) self.label:SetTextColor(C.comment[1], C.comment[2], C.comment[3], 1) end)
  f.close = close
  hline(f, -38, C.line)

  -- tabs: flat, underline on the selected one, live counts
  f.Tabs = {}
  local tx = 8
  for i, t in ipairs(TABS) do
    local tab = CreateFrame("Button", nil, f)
    tab:SetSize(t.w, 30)
    tab:SetPoint("TOPLEFT", f, "TOPLEFT", tx, -39)
    local label = text(tab, 12, "bold", C.comment)
    label:SetPoint("LEFT", tab, "LEFT", 10, 0)
    tab:SetFontString(label)
    tab:SetText(fill(t.label))
    tab.label = label
    local count = text(tab, 11, "mono", C.comment)
    count:SetPoint("LEFT", label, "RIGHT", 7, 0)
    tab.count = count
    local under = tex(tab, t.color, 1, "ARTWORK")
    under:SetPoint("BOTTOMLEFT", 6, 0)
    under:SetPoint("BOTTOMRIGHT", -6, 0)
    under:SetHeight(2)
    under:Hide()
    tab.under = under
    tab:SetScript("OnClick", function() M.selectTab(i) end)
    tab:SetScript("OnEnter", function(self)
      if f.tab ~= i then self.label:SetTextColor(C.fg[1], C.fg[2], C.fg[3], 1) end
      tooltip(self, fill(t.label), { fill(t.tip) })
    end)
    tab:SetScript("OnLeave", function() M.styleTabs() hideTip() end)
    f.Tabs[i] = tab
    tx = tx + t.w + 2
  end
  hline(f, -69, C.line)

  -- status card
  local card = CreateFrame("Frame", nil, f)
  card:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -78)
  card:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -78)
  card:SetHeight(54)
  fillBg(card, C.panel)
  border(card, C.line, 0.6)
  local chip = CreateFrame("Frame", nil, card)
  chip:SetSize(80, 16)
  chip:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
  chip.bg = fillBg(chip, C.purple)
  chip.label = text(chip, 10, "bold", C.bg)
  chip.label:SetPoint("CENTER")
  f.chip = chip
  local status = text(card, 12, "bold", C.fg)
  status:SetPoint("LEFT", chip, "RIGHT", 10, 0)
  status:SetPoint("RIGHT", card, "RIGHT", -210, 0)
  status:SetJustifyH("LEFT")
  f.status = status
  local statusRight = text(card, 11, "mono", C.comment)
  statusRight:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
  statusRight:SetJustifyH("RIGHT")
  f.statusRight = statusRight
  f.barW = W - 20 - 20
  local barBg = tex(card, C.line, 1, "ARTWORK")
  barBg:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -30)
  barBg:SetSize(f.barW, 3)
  local barFill = tex(card, C.purple, 1, "OVERLAY")
  barFill:SetPoint("TOPLEFT", barBg, "TOPLEFT", 0, 0)
  barFill:SetSize(1, 3)
  f.barFill = barFill
  local status2 = text(card, 11, nil, C.muted)
  status2:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -38)
  status2:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -38)
  status2:SetJustifyH("LEFT")
  f.status2 = status2

  -- column headers
  local x = 20
  f.headers = {}
  for i, c in ipairs(COLS) do
    local h = CreateFrame("Button", nil, f)
    h:SetSize(c.w, 18)
    h:SetPoint("TOPLEFT", f, "TOPLEFT", x, -142)
    local fs = text(h, 10, "bold", C.comment)
    fs:SetPoint("LEFT")
    fs:SetText(c.label)
    h:SetScript("OnEnter", function(self) tooltip(self, c.label, { c.tip }) end)
    h:SetScript("OnLeave", hideTip)
    f.headers[i] = h
    x = x + c.w + 4
  end
  hline(f, -162, C.line)

  -- rows: zebra stripes, hover highlight
  f.rows = {}
  for r = 1, ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -164 - ROW_H * (r - 1))
    row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -164 - ROW_H * (r - 1))
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if r % 2 == 0 then fillBg(row, C.panel, 0.55) end
    local hover = tex(row, C.line, 0.7, "ARTWORK")
    hover:SetAllPoints()
    hover:Hide()
    row.hover = hover
    row.cells = {}
    local cx = 10
    for i, c in ipairs(COLS) do
      local kind = (c.key == "seen" or c.key == "level") and "mono" or (c.key == "name" and "bold" or nil)
      local fs = text(row, 11, kind, C.fg)
      fs:SetPoint("LEFT", row, "LEFT", cx, 0)
      fs:SetWidth(c.w)
      fs:SetJustifyH("LEFT")
      row.cells[i] = fs
      cx = cx + c.w + 4
    end
    row:SetScript("OnClick", function(self, button) M.rowClick(self, button) end)
    row:SetScript("OnEnter", function(self) self.hover:Show() M.rowTooltip(self) end)
    row:SetScript("OnLeave", function(self) self.hover:Hide() hideTip() end)
    row:Hide()
    f.rows[r] = row
  end
  f.offset = 0
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    f.offset = math.max(0, f.offset - delta * 3)
    M.render()
  end)

  local empty = text(f, 12, nil, C.muted)
  empty:SetPoint("CENTER", f, "CENTER", 0, -40)
  empty:SetWidth(460)
  empty:SetWordWrap(true)
  empty:SetJustifyH("CENTER")
  f.empty = empty

  -- footer
  hline(f, -(H - 38), C.line)
  local footer = text(f, 11, nil, C.comment)
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 13)
  footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -140, 13)
  footer:SetJustifyH("LEFT")
  f.footer = footer

  local scanBtn = flatButton(f, 116, 26)
  scanBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 6)
  scanBtn:SetText("Scan now")
  scanBtn:SetScript("OnClick", function() DS.cmd.scan() end)
  scanBtn:SetScript("OnEnter", function(self) M.buttonTooltip(self) end)
  scanBtn:SetScript("OnLeave", hideTip)
  f.scanBtn = scanBtn

  f.tab = 1
  f:SetScript("OnShow", function() M.render() end)
  M.frame = f
  M.styleTabs()
  return f
end

function M.styleTabs()
  local f = M.frame
  if not f then return end
  for i, tab in ipairs(f.Tabs) do
    local on = f.tab == i
    local c = on and C.fg or C.comment
    tab.label:SetTextColor(c[1], c[2], c[3], 1)
    local cc = on and TABS[i].color or C.comment
    tab.count:SetTextColor(cc[1], cc[2], cc[3], 1)
    if on then tab.under:Show() else tab.under:Hide() end
  end
end

-- Tab text follows the watch level setting.
function M.relabel()
  local f = M.frame
  if not f then return end
  for i, t in ipairs(TABS) do f.Tabs[i]:SetText(fill(t.label)) end
  M.render()
end

function M.selectTab(i)
  local f = M.frame
  f.tab = i
  f.offset = 0
  M.styleTabs()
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

-- Per-cell colors: level by band, the hit-60 text by how sure we are.
local DING_COLOR = { fresh = C.green, new60 = C.orange, baseline = C.comment, old60 = C.comment, dismissed = C.comment }

local function color(fs, c) fs:SetTextColor(c[1], c[2], c[3], 1) end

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
      color(row.cells[1], C.fg)
      color(row.cells[2], C.muted)
      color(row.cells[3], (rec.level or 0) >= 60 and C.purple or C.cyan)
      color(row.cells[4], C.muted)
      color(row.cells[5], DING_COLOR[rec.status] or C.comment)
      color(row.cells[6], C.comment)
      row:Show()
    else
      row.rec = nil
      row:Hide()
    end
  end
  if #list == 0 then
    f.empty:SetText(code(C.fg) .. fill(tab.empty) .. "|r\n\n" .. fill(tab.emptyBody))
  else
    f.empty:SetText("")
  end
  if tab.key == "fresh" then
    DS.store.markSeen(realm)
    M.refreshButton()
  end
  -- live counts on the tabs
  for i, tb in ipairs(TABS) do
    f.Tabs[i].count:SetText(tostring(#DS.store.list(realm, tb.key, DS.db.settings)))
  end
  f.footer:SetText(M.footerText(realm, #list, t))
  M.refreshStatus()
end

function M.footerText(realm, shown, t)
  local cfg = DS.db.settings
  local c = DS.store.counts(realm)
  local parts = { shown .. " listed", c.total .. " warlocks tracked" }
  if not DS.store.baselineDone(realm, cfg) then
    parts[#parts + 1] = string.format("baseline %.1f of %d h watched", realm.meta.coverageSec / 3600, cfg.baselineHours)
  end
  if #DS.store.list(realm, "fresh") > ROWS or shown > ROWS then parts[#parts + 1] = "scroll for more" end
  return table.concat(parts, "  \194\183  ")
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
