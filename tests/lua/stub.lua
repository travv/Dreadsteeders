-- Minimal WoW client stub so Dreadsteeders loads and runs under plain luajit.
-- Only what the addon touches. Frames are inert objects that record a few properties.

local S = {
  now = 1764600000,          -- server epoch seconds
  realm = "Forever Test",
  nrealm = "ForeverTest",
  faction = "Alliance",
  zone = "Ironforge",
  printed = {},
  tickers = {},
  after = {},
  whoSent = {},              -- every SendWho call: { text, origin, filters }
  whoToUi = false,
  who = { rows = {}, total = nil },
  units = {},                -- [unit] = { name, realm, class, level, faction, race, guild, player = true }
  guild = nil,               -- player's guild name
  roster = {},               -- { name, level, zone, online, class }
  group = { n = 0, raid = false },
  shift = false,
  keyDown = false,           -- ActionButtonUseKeyDown
  chatOpened = {},
  menus = {},
  sounds = {},
}
STUB = S

function GetServerTime() return S.now end
function GetTime() return S.now - 1764590000 end
function GetRealmName() return S.realm end
function GetNormalizedRealmName() return S.nrealm end
function GetZoneText() return S.zone end
function IsShiftKeyDown() return S.shift end
function PlaySound(id) table.insert(S.sounds, id) end

local CLASSES = { [1] = { "Warrior", "WARRIOR" }, [8] = { "Mage", "MAGE" }, [9] = { "Warlock", "WARLOCK" } }
function GetClassInfo(id)
  local c = CLASSES[id]
  if c then return c[1], c[2], id end
end

Enum = { SocialWhoOrigin = { Unknown = 0, Social = 1, Chat = 2, Item = 3 } }

C_FriendList = {
  GetWhoRaceFilters = function()
    return { { name = "Human", ID = 1 }, { name = "Gnome", ID = 7 } }
  end,
  SetWhoToUi = function(v) S.whoToUi = v end,
  SendWho = function(text, origin, filters) table.insert(S.whoSent, { text = text, origin = origin, filters = filters }) end,
  GetNumWhoResults = function() return #S.who.rows, S.who.total or #S.who.rows end,
  GetWhoInfo = function(i) return S.who.rows[i] end,
}

C_CVar = { GetCVarBool = function(name) if name == "ActionButtonUseKeyDown" then return S.keyDown end return false end }

C_Timer = {
  NewTicker = function(sec, fn) local t = { sec = sec, fn = fn, Cancel = function() end } table.insert(S.tickers, t) return t end,
  After = function(sec, fn) table.insert(S.after, { sec = sec, fn = fn }) end,
}

-- Run every pending C_Timer.After callback (as if the delays passed).
function S.runAfter()
  local pending = S.after
  S.after = {}
  for _, a in ipairs(pending) do a.fn() end
end

-- Advance time by n seconds, running every 1s ticker once per second.
function S.advance(n)
  for _ = 1, n do
    S.now = S.now + 1
    for _, t in ipairs(S.tickers) do if t.sec == 1 then t.fn() end end
  end
end

function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...)
    local r = { orig(...) }
    fn(...)
    return unpack(r)
  end
end

-- ---------------------------------------------------------------- units, guild, group

local function u(unit) return S.units[unit] end
function UnitIsPlayer(unit) return u(unit) ~= nil end
function UnitIsUnit(a, b) return a == b or (u(a) ~= nil and u(a) == u(b)) end
function UnitClassBase(unit) return u(unit) and u(unit).class end
function UnitLevel(unit) return u(unit) and u(unit).level or 0 end
function UnitName(unit) if u(unit) then return u(unit).name, u(unit).realm end end
function UnitRace(unit) return u(unit) and u(unit).race end
function UnitFactionGroup(unit)
  if unit == "player" then return S.faction end
  return u(unit) and u(unit).faction
end
function GetGuildInfo(unit)
  if unit == "player" then return S.guild end
  return u(unit) and u(unit).guild
end
function GetNumGroupMembers() return S.group.n end
function IsInRaid() return S.group.raid end
function GetNumGuildMembers() return #S.roster end
function GetGuildRosterInfo(i)
  local m = S.roster[i]
  if not m then return nil end
  -- name, rankName, rankIndex, level, classDisplayName, zone, publicNote, officerNote, isOnline, status, class
  return m.name, "Member", 3, m.level, "Warlock", m.zone, "", "", m.online, 0, m.class
end

ChatFrameUtil = { OpenChat = function(text) table.insert(S.chatOpened, text) end }

-- The context menu builder runs against a fake root that records its entries.
MenuUtil = {
  CreateContextMenu = function(owner, builder)
    local menu = { owner = owner, items = {} }
    local root = {
      CreateTitle = function(_, t) table.insert(menu.items, { title = t }) end,
      CreateButton = function(_, t, fn) table.insert(menu.items, { text = t, fn = fn }) end,
    }
    builder(owner, root)
    table.insert(S.menus, menu)
    return menu
  end,
}

function PanelTemplates_SetNumTabs(f, n) rawset(f, "numTabs", n) end
function PanelTemplates_SetTab(f, i) rawset(f, "selectedTab", i) end
function PanelTemplates_TabResize() end
function ButtonFrameTemplate_HidePortrait() end
UISpecialFrames = {}

-- ---------------------------------------------------------------- frames

local Widget = {}
Widget.__index = function(self, k)
  local v = rawget(Widget, k)
  if v ~= nil then return v end
  return function() return self end
end
function Widget:Show() rawset(self, "_shown", true) local s = rawget(self, "_scripts").OnShow if s then s(self) end end
function Widget:Hide() rawset(self, "_shown", false) end
function Widget:IsShown() return rawget(self, "_shown") == true end
function Widget:SetText(t) rawset(self, "_text", t) end
function Widget:GetText() return rawget(self, "_text") end
function Widget:GetPoint() return "CENTER", nil, "CENTER", 10, -150 end
function Widget:SetScript(name, fn) rawget(self, "_scripts")[name] = fn end
function Widget:GetScript(name) return rawget(self, "_scripts")[name] end
function Widget:RegisterEvent(name) rawget(self, "_events")[name] = true end
function Widget:UnregisterEvent(name) rawget(self, "_events")[name] = nil end
function Widget:IsEventRegistered(name) return rawget(self, "_events")[name] == true end
function Widget:SetColorTexture(r, g, b, a) rawset(self, "_color", { r, g, b, a }) end
function Widget:SetTextColor(r, g, b, a) rawset(self, "_tc", { r, g, b, a }) end
function Widget:SetWidth(w) rawset(self, "_w", w) end
function Widget:GetWidth() return rawget(self, "_w") or 0 end
function Widget:GetStringWidth() return #(tostring(rawget(self, "_text") or "")) * 6 end
function Widget:SetEnabled(v) rawset(self, "_enabled", v and true or false) end
function Widget:IsEnabled() return rawget(self, "_enabled") ~= false end
function Widget:IsPlaying() return rawget(self, "_playing") == true end
function Widget:Play() rawset(self, "_playing", true) end
function Widget:Stop() rawset(self, "_playing", false) end
local function newWidget(kind)
  return setmetatable({ _kind = kind, _scripts = {}, _events = {} }, Widget)
end
function Widget:CreateFontString() local w = newWidget("FontString") table.insert(S.fontStrings, w) return w end
function Widget:CreateTexture() return newWidget("Texture") end
function Widget:CreateAnimationGroup() return newWidget("AnimationGroup") end
function Widget:CreateAnimation() return newWidget("Animation") end

S.frames, S.fontStrings = {}, {}
function CreateFrame(kind, name, parent, template)
  local f = newWidget(kind)
  rawset(f, "_template", template)
  table.insert(S.frames, f)
  if name then _G[name] = f end
  return f
end
UIParent = newWidget("Frame")
GameTooltip = newWidget("GameTooltip")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) table.insert(S.printed, msg) end }
SlashCmdList = {}

-- Forever's Who list window (load-on-demand in the client; present here when a test wants it).
function S.loadWhoWindow()
  local f = newWidget("Frame")
  f:RegisterEvent("WHO_LIST_UPDATE")
  rawset(f, "_shown", false)
  LFGWhoListFrame = f
  return f
end

-- A simulated server. Answers the last SendWho from S.population the way Forever does:
-- text tokens c-"Class", r-"Race", a level or level range, and the structured filters table's
-- classIDs / raceIDs as EXCLUDE lists (that is how Blizzard's own Who window uses them).
local CLASS_IDS = { WARLOCK = 9, MAGE = 8, WARRIOR = 1 }
local RACE_IDS = { Human = 1, Gnome = 7 }
function S.serve()
  local q = S.whoSent[#S.whoSent]
  local text = q.text
  local class = text:match('c%-"([^"]+)"')
  local race = text:match('r%-"([^"]+)"')
  local namePart = text:match('n%-"([^"]+)"')
  local stripped = text:gsub('%a%-"[^"]*"', "")
  local lo, hi = stripped:match("(%d+)%-(%d+)")
  if not lo then lo = stripped:match("(%d+)") hi = lo end
  lo, hi = tonumber(lo), tonumber(hi)
  local exClass, exRace = {}, {}
  for _, id in ipairs(q.filters and q.filters.classIDs or {}) do exClass[id] = true end
  for _, id in ipairs(q.filters and q.filters.raceIDs or {}) do exRace[id] = true end
  local rows = {}
  for _, p in ipairs(S.population or {}) do
    local nm = p.fullName:lower()
    local nameOk = not namePart or (S.nameMatch == "prefix" and nm:sub(1, #namePart) == namePart:lower())
      or (S.nameMatch ~= "prefix" and nm:find(namePart:lower(), 1, true) ~= nil)
    local ok = nameOk and (not class or p.classStr == class) and (not race or p.raceStr == race)
      and (not lo or (p.level >= lo and p.level <= hi))
      and not exClass[CLASS_IDS[p.filename] or 0] and not exRace[RACE_IDS[p.raceStr] or 0]
    if ok then rows[#rows + 1] = p end
  end
  local total = #rows
  while #rows > 50 do table.remove(rows) end
  S.whoReply(rows, total)
end

-- Fire an event at every frame that registered it.
function S.fire(event, ...)
  for _, f in ipairs(S.frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

-- A /who reply. rows = list of WhoInfo tables.
function S.whoReply(rows, total)
  S.who = { rows = rows, total = total }
  S.fire("WHO_LIST_UPDATE")
end

function S.lock(name, level, extra)
  local r = { fullName = name, fullGuildName = "", level = level, raceStr = "Human", classStr = "Warlock",
              area = "Burning Steppes", filename = "WARLOCK", gender = 2 }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

function S.printedText() return table.concat(S.printed, "\n") end

return S
