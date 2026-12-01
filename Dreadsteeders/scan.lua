-- Dreadsteeders: /who scanning.
--
-- C_FriendList.SendWho needs a hardware event (a click or keypress) on Forever. So a timer only
-- ARMS the next scan; the scan itself is sent by M.fire, which runs only from the scan button's
-- OnClick (mouse or key binding) or the /dread scan slash command. Nothing on a timer calls M.fire.
--
-- Each click sends one query from a rotation. A query that hits the 50-result cap is split on
-- later rounds: a level range into single levels, a single level into one query per race.
--
-- Queries are plain /who text (c-"Warlock" 59 r-"Human"), the same thing a player types.
-- Do NOT use SendWho's structured filters table: on Forever its classIDs / raceIDs are an
-- EXCLUDE list (Blizzard's Who window sends the UNchecked classes). v0.1.0 sent classIDs = {9}
-- and got back everyone except warlocks.
local _, DS = ...
local M = {}
DS.scan = M

M.MIN_GAP = 5            -- seconds between our sends (server throttle)
M.TIMEOUT = 5            -- give up on a reply after this
M.SPLIT_TTL = 6 * 3600   -- retry the unsplit query after this

M.armed = true
M.nextArmAt = 0
M.pending = nil          -- { q, sentAt, tok }
M.lastSentAt = nil
M.cursor = 0
M.tok = 0
M.last = nil             -- last completed scan, for the tooltip and /dread debug
M.muted = nil

-- ---------------------------------------------------------------- names and classes

function M.resolveClass()
  for id = 1, 20 do
    local name, token = GetClassInfo(id)
    if token == "WARLOCK" then
      M.classID, M.className = id, name
      return id
    end
  end
end

function M.isWarlock(info)
  if info.filename then return info.filename == "WARLOCK" end
  return M.className ~= nil and info.classStr == M.className
end

-- Strip our own realm from "Name-Realm". Forever names may contain a space; never split on it.
function M.normName(full)
  if type(full) ~= "string" then return nil end
  local realm = GetNormalizedRealmName()
  if realm and realm ~= "" then
    local suffix = "-" .. realm
    if #full > #suffix and full:sub(-#suffix) == suffix then return full:sub(1, -#suffix - 1) end
  end
  return full
end

function M.races()
  if not M.raceList then
    local list = {}
    for _, f in ipairs(C_FriendList.GetWhoRaceFilters() or {}) do
      if f.ID and f.name then list[#list + 1] = { id = f.ID, name = f.name } end
    end
    M.raceList = list
  end
  return M.raceList
end

-- ---------------------------------------------------------------- queries

local function query(lo, hi, race)
  local q = { lo = lo, hi = hi }
  q.text = lo == hi and tostring(lo) or (lo .. "-" .. hi)
  q.key = q.text
  q.label = "level " .. q.text
  if race then
    q.race, q.raceName = race.id, race.name
    q.key = q.key .. "/r" .. race.id
    q.label = q.label .. " " .. race.name
  end
  return q
end
M.query = query

-- The text sent to the server for a query.
function M.whoText(q)
  local classTag = WHO_TAG_CLASS or "c-"
  local raceTag = WHO_TAG_RACE or "r-"
  local t = classTag .. '"' .. (M.className or "Warlock") .. '" ' .. q.text
  if q.raceName then t = t .. " " .. raceTag .. '"' .. q.raceName .. '"' end
  return t
end

function M.roots(cfg)
  local lo = math.min(cfg.watchMin or 59, 60)
  local out = { query(60, 60) }
  if lo <= 59 then out[#out + 1] = query(lo, 59) end
  return out
end

function M.children(q)
  if q.lo < q.hi then
    local out = {}
    for l = q.lo, q.hi do out[#out + 1] = query(l, l) end
    return out
  end
  if not q.race then
    local out = {}
    for _, r in ipairs(M.races()) do out[#out + 1] = query(q.lo, q.hi, r) end
    if #out > 0 then return out end
  end
  return nil
end

function M.leaves(realm, cfg, now)
  local out = {}
  local function expand(q)
    local at = realm.splits[q.key]
    if at and now - at < M.SPLIT_TTL then
      local kids = M.children(q)
      if kids then
        for _, k in ipairs(kids) do expand(k) end
        return
      end
    end
    out[#out + 1] = q
  end
  for _, q in ipairs(M.roots(cfg)) do expand(q) end
  for key, at in pairs(realm.splits) do
    if now - at >= M.SPLIT_TTL then realm.splits[key] = nil end
  end
  return out
end

function M.peek(realm, cfg, now)
  local leaves = M.leaves(realm, cfg, now)
  return leaves[(M.cursor % #leaves) + 1], #leaves
end

-- ---------------------------------------------------------------- arming (timer side, never sends)

function M.tick(now)
  if not M.armed and now >= M.nextArmAt then
    M.armed = true
    return true
  end
  return false
end

function M.secondsLeft(now)
  if M.armed then return 0 end
  return math.max(0, M.nextArmAt - now)
end

-- ---------------------------------------------------------------- the Who window on Forever

-- LFGWhoListFrame (vanilla-style group finder, tab 3) pops itself open on every WHO_LIST_UPDATE.
-- Mute it for our own query only, and give it back on the next frame.
function M.mute()
  local f = LFGWhoListFrame
  if f and f.IsEventRegistered and f:IsEventRegistered("WHO_LIST_UPDATE") then
    f:UnregisterEvent("WHO_LIST_UPDATE")
    M.muted = f
  end
end

function M.unmute()
  if M.muted then
    M.muted:RegisterEvent("WHO_LIST_UPDATE")
    M.muted = nil
  end
  if not (LFGWhoListFrame and LFGWhoListFrame:IsShown()) then
    C_FriendList.SetWhoToUi(false)
  end
end

function M.whoWindowOpen()
  return LFGWhoListFrame ~= nil and LFGWhoListFrame:IsShown() == true
end

-- ---------------------------------------------------------------- send (hardware event only)

-- Returns true, query or false, reason ("busy", "wait", "whoopen", "noclass").
function M.fire(realm, cfg, now)
  if M.pending and now - M.pending.sentAt < M.TIMEOUT then return false, "busy" end
  if M.lastSentAt and now - M.lastSentAt < M.MIN_GAP then return false, "wait" end
  if M.whoWindowOpen() then return false, "whoopen" end
  if not M.classID and not M.resolveClass() then return false, "noclass" end
  local leaves = M.leaves(realm, cfg, now)
  local q = leaves[(M.cursor % #leaves) + 1]
  M.cursor = M.cursor + 1
  M.tok = M.tok + 1
  M.pending = { q = q, sentAt = now, tok = M.tok }
  M.lastSentAt = now
  M.armed = false
  M.nextArmAt = now + (cfg.interval or 60)
  M.mute()
  C_FriendList.SetWhoToUi(true)
  local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social or 1
  M.lastText = M.whoText(q)
  M.sending = true
  C_FriendList.SendWho(M.lastText, origin)
  M.sending = false
  local tok = M.tok
  C_Timer.After(M.TIMEOUT + 1, function() M.timeout(tok) end)
  return true, q
end

function M.timeout(tok)
  if M.pending and M.pending.tok == tok then
    M.pending = nil
    local realm = DS.realm and DS.realm()
    if realm then realm.meta.timeouts = realm.meta.timeouts + 1 end
    M.unmute()
  end
end

-- Someone else sent a /who (the player typed one, or another addon). Hooked in core.lua.
-- Drop our pending query so their results are not mistaken for ours.
function M.onForeignSend()
  if M.sending then return end
  if M.pending then
    M.pending = nil
    if M.muted then M.unmute() end
  end
end

-- ---------------------------------------------------------------- results

-- Returns a list of { rec, event } and the source ("scan" for ours, "who" for anyone else's).
function M.onWhoList(realm, cfg, now)
  local num, total = C_FriendList.GetNumWhoResults()
  num, total = num or 0, total or num or 0
  local mine = M.pending
  local src = mine and "scan" or "who"
  local found, events = 0, {}
  for i = 1, num do
    local info = C_FriendList.GetWhoInfo(i)
    if info and M.isWarlock(info) then
      found = found + 1
      local rec, ev = DS.store.observe(realm, cfg, {
        name = M.normName(info.fullName), level = info.level, race = info.raceStr,
        guild = info.fullGuildName or "", zone = info.area, src = src,
      }, now)
      if rec then events[#events + 1] = { rec = rec, event = ev } end
    end
  end
  if mine then
    M.pending = nil
    C_Timer.After(0, M.unmute)
    DS.store.noteScan(realm, now)
    local capped = total > num
    M.last = { q = mine.q, num = num, total = total, warlocks = found, other = num - found, at = now, capped = capped }
    if capped then
      if M.children(mine.q) then
        realm.splits[mine.q.key] = now
        M.last.split = true
      else
        realm.meta.capHits = realm.meta.capHits + 1
      end
    end
  end
  return events, src
end
