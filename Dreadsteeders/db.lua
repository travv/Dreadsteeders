-- Dreadsteeders: the warlock database. Pure logic, no WoW API calls, so the tests drive it directly.
--
-- One record per warlock, keyed on the full name exactly as the client gives it. Forever names
-- can be two words ("First Last"), so a key is never split on spaces.
--
-- status:
--   watching   seen below 60, at watchMin or above (the feed)
--   fresh      seen below 60, later seen at 60. Ding window = (lastSubAt, first60At]
--   new60      first ever sighting is at 60, after the baseline period (may have leveled offline)
--   baseline   first ever sighting is at 60 while the database was still filling up
--   old60      fresh or new60 older than the fresh window
--   dismissed  hidden from the list by the player
local _, DS = ...
local M = {}
DS.store = M

M.MAX = 60
M.PRUNE_SUB_SEC = 30 * 86400      -- forget a 57-59 nobody has seen for 30 days
M.COVER_GAP_SEC = 600             -- a gap longer than this between scans does not count as coverage

M.DEFAULTS = {
  interval = 60,          -- seconds between armings
  watchMin = 59,          -- lowest level tracked (57 or 58 on a quiet realm)
  freshDays = 7,          -- fresh / new60 age out to old60 after this
  baselineHours = 6,      -- hours of scan coverage before a first sighting at 60 counts as new60
  checks = 8,             -- name-check queries per cycle (each covers many watched names)
  nameMatch = "contains", -- how /who matches n-"...": "contains" or "prefix"
  sound = false,
  showButton = true,
}

function M.newRealm(now)
  return {
    locks = {},
    meta = { createdAt = now, coverageSec = 0, lastScanAt = nil, scans = 0, capHits = 0, timeouts = 0 },
    splits = {},
  }
end

-- Coverage = time the database has been actively watching. Called once per completed scan.
function M.noteScan(realm, now)
  local m = realm.meta
  if m.lastScanAt then
    local gap = now - m.lastScanAt
    if gap > 0 then m.coverageSec = m.coverageSec + math.min(gap, M.COVER_GAP_SEC) end
  end
  m.lastScanAt = now
  m.scans = m.scans + 1
end

function M.baselineDone(realm, settings)
  return realm.meta.coverageSec >= (settings.baselineHours or M.DEFAULTS.baselineHours) * 3600
end

local function freshish(status) return status == "fresh" or status == "new60" end
M.freshish = freshish

-- Record one sighting. obs = { name, level, race, guild, zone, src }.
-- Returns the record and an event string: "fresh", "new60", "new", "update" or nil (ignored).
function M.observe(realm, settings, obs, now)
  local name, level = obs.name, tonumber(obs.level)
  if type(name) ~= "string" or name == "" or not level or level <= 0 then return nil end
  local watchMin = settings.watchMin or M.DEFAULTS.watchMin
  local rec = realm.locks[name]
  if not rec and level < watchMin then return nil end

  local event
  if not rec then
    rec = { name = name, firstSeen = now, level = level, src = obs.src }
    realm.locks[name] = rec
    if level >= M.MAX then
      rec.first60At = now
      if M.baselineDone(realm, settings) then
        rec.status, event = "new60", "new60"
      else
        rec.status, event = "baseline", "new"
      end
    else
      rec.status, event = "watching", "new"
    end
  elseif level >= M.MAX and (rec.level or 0) < M.MAX then
    -- The ding we are here for.
    rec.first60At = now
    if rec.status ~= "dismissed" then rec.status = "fresh" end
    rec.seen = nil
    rec.level = level
    event = "fresh"
  else
    -- Levels never go down; a lower number is a stale source (e.g. an old guild roster line).
    if level > (rec.level or 0) then rec.level = level end
    event = "update"
  end

  if level < M.MAX then
    rec.lastSubAt, rec.lastSubLevel = now, level
  end
  rec.lastSeen = now
  if obs.race and obs.race ~= "" then rec.race = obs.race end
  if obs.guild ~= nil then rec.guild = obs.guild ~= "" and obs.guild or nil end
  if obs.zone and obs.zone ~= "" then rec.zone = obs.zone end
  return rec, event
end

-- fresh / new60 older than the window become old60; stale sub-60 records are dropped.
function M.maintain(realm, settings, now)
  local window = (settings.freshDays or M.DEFAULTS.freshDays) * 86400
  local aged, pruned = 0, 0
  for name, rec in pairs(realm.locks) do
    if freshish(rec.status) and rec.first60At and now - rec.first60At > window then
      rec.status = "old60"
      aged = aged + 1
    elseif (rec.level or 0) < M.MAX and now - (rec.lastSeen or 0) > M.PRUNE_SUB_SEC then
      realm.locks[name] = nil
      pruned = pruned + 1
    end
  end
  return aged, pruned
end

function M.dismiss(realm, name)
  local rec = realm.locks[name]
  if not rec then return false end
  rec.prevStatus = rec.status ~= "dismissed" and rec.status or rec.prevStatus
  rec.status = "dismissed"
  return true
end

function M.undismiss(realm, name)
  local rec = realm.locks[name]
  if not rec or rec.status ~= "dismissed" then return false end
  rec.status = rec.prevStatus or ((rec.level or 0) >= M.MAX and "old60" or "watching")
  rec.prevStatus = nil
  return true
end

-- Case-insensitive lookup for slash commands. Exact match first.
function M.find(realm, name)
  if realm.locks[name] then return name end
  local lower = name:lower()
  for key in pairs(realm.locks) do
    if key:lower() == lower then return key end
  end
end

-- Lists for the window tabs.
local SORTS = {
  fresh = function(a, b) return (a.first60At or 0) > (b.first60At or 0) end,
  watching = function(a, b)
    if a.level ~= b.level then return a.level > b.level end
    return (a.lastSeen or 0) > (b.lastSeen or 0)
  end,
  all60 = function(a, b) return (a.first60At or 0) > (b.first60At or 0) end,
}

-- settings is optional; with it, the watching list hides levels below the current watch level.
function M.list(realm, which, settings)
  local out = {}
  local watchMin = settings and settings.watchMin or 0
  for _, rec in pairs(realm.locks) do
    local s = rec.status
    if which == "fresh" and freshish(s)
      or which == "watching" and s == "watching" and (rec.level or 0) >= watchMin
      or which == "all60" and (rec.level or 0) >= M.MAX and s ~= "dismissed" then
      out[#out + 1] = rec
    end
  end
  table.sort(out, SORTS[which])
  return out
end

-- Fresh / new60 the player has not looked at yet (the button badge).
function M.unseen(realm)
  local n = 0
  for _, rec in pairs(realm.locks) do
    if freshish(rec.status) and not rec.seen then n = n + 1 end
  end
  return n
end

function M.markSeen(realm)
  for _, rec in pairs(realm.locks) do
    if freshish(rec.status) then rec.seen = true end
  end
end

function M.counts(realm)
  local c = { watching = 0, fresh = 0, new60 = 0, baseline = 0, old60 = 0, dismissed = 0, total = 0 }
  for _, rec in pairs(realm.locks) do
    c[rec.status] = (c[rec.status] or 0) + 1
    c.total = c.total + 1
  end
  return c
end

-- "42s", "5m", "3h", "2d"
function M.ago(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return sec .. "s" end
  if sec < 3600 then return math.floor(sec / 60) .. "m" end
  if sec < 86400 then return math.floor(sec / 3600) .. "h" end
  return math.floor(sec / 86400) .. "d"
end

-- When they reached 60, as plain English.
function M.dingText(rec, now)
  if not rec.first60At then return "" end
  if rec.lastSubAt and rec.lastSubAt < rec.first60At then
    return "between " .. M.ago(now - rec.lastSubAt) .. " and " .. M.ago(now - rec.first60At) .. " ago"
  end
  local s = rec.status == "dismissed" and rec.prevStatus or rec.status
  if s == "baseline" then return "already 60" end
  return "60 when first seen, " .. M.ago(now - rec.first60At) .. " ago"
end
