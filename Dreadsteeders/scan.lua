-- Dreadsteeders: /who scanning.
--
-- C_FriendList.SendWho needs a hardware event (a click or keypress) on Forever. So a timer only
-- ARMS the next scan; the scan itself is sent by M.fire, which runs only from the scan button's
-- OnClick (mouse or key binding) or the /ds scan slash command. Nothing on a timer calls M.fire.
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

M.TIMEOUT = 5            -- give up on a reply after this
M.LATE_SEC = 10          -- a reply this soon after a timeout still counts as ours

-- The gap between our sends. Measured, not assumed: auto mode starts at 3s, a missing reply
-- (timeout) adds 1s, and 30 replies in a row try 1s less. /ds gap N fixes it.
M.GAP_START, M.GAP_MIN, M.GAP_MAX, M.GAP_OK_STEP = 3, 2, 8, 30
M.SPLIT_TTL = 6 * 3600   -- retry the unsplit query after this

M.armed = true
M.nextArmAt = 0
M.pending = nil          -- { q, sentAt, tok }
M.lastSentAt = nil
M.tok = 0
M.last = nil             -- last completed scan, for the tooltip and /ds debug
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

-- ---------------------------------------------------------------- zones

-- Where 59s and 60s spend time (enUS names). Zones the scans actually see 59-60 warlocks in are
-- learned on top of these, so Forever-specific names get picked up on their own.
M.SEED_ZONES = {
  "Burning Steppes", "Eastern Plaguelands", "Western Plaguelands", "Winterspring", "Silithus",
  "Un'Goro Crater", "Felwood", "Azshara", "Searing Gorge", "Blasted Lands", "Deadwind Pass",
  "Moonglade", "Blackrock Mountain", "Blackrock Depths", "Blackrock Spire", "Stratholme",
  "Scholomance", "Dire Maul", "Molten Core",
}
M.CITY_ZONES = {
  Alliance = { "Stormwind City", "Ironforge" },
  Horde = { "Orgrimmar", "Undercity" },
}
M.LEARN_MIN = 2              -- learned zone joins the cycle after this many 59-60 warlock sightings
M.EMPTY_SKIP = 4             -- this many empty zone queries in a row (two passes of 60 + 59) ...
M.SKIP_SEC = 6 * 3600        -- ... skips the zone for this long

local function zoneStat(realm, zone)
  realm.zones = realm.zones or {}
  local z = realm.zones[zone]
  if not z then
    z = { seen = 0, empty = 0 }
    realm.zones[zone] = z
  end
  return z
end

-- Sorted by name, so the cycle order stays put as zones are learned.
function M.zoneList(realm, now)
  local set = {}
  for _, z in ipairs(M.SEED_ZONES) do set[z] = true end
  for _, z in ipairs(M.CITY_ZONES[UnitFactionGroup("player")] or {}) do set[z] = true end
  for name, z in pairs(realm.zones or {}) do
    if z.seen >= M.LEARN_MIN then set[name] = true end
  end
  local out = {}
  for name in pairs(set) do
    local z = realm.zones and realm.zones[name]
    if not (z and z.skipUntil and z.skipUntil > now) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- ---------------------------------------------------------------- queries

local function query(lo, hi, race, zone)
  local q = { lo = lo, hi = hi }
  q.text = lo == hi and tostring(lo) or (lo .. "-" .. hi)
  q.key = q.text
  q.label = "level " .. q.text
  if race then
    q.race, q.raceName = race.id, race.name
    q.key = q.key .. "/r" .. race.id
    q.label = q.label .. " " .. race.name
  end
  if zone then
    q.zone = zone
    q.key = q.key .. "/z" .. zone
    q.label = q.label .. " in " .. zone
  end
  return q
end
M.query = query

-- A name check: one watched warlock, asked for by name. Finds them at any level, so a 59 who
-- has dinged shows up at 60 even when every 60 query is full.
local function nameQuery(name)
  return { name = name, key = "n/" .. name, label = "check " .. name }
end
M.nameQuery = nameQuery

M.CHECK_FRESH_SEC = 15 * 60  -- don't name-check someone any scan has seen in the last 15 minutes

-- Batched name checks. /who's name filter matches part of a name, so c-"Warlock" 60 n-"ogg"
-- returns every level 60 warlock with "ogg" in their name. Pick parts shared by many watched
-- 59s and by few known 60s: one /who then checks a dozen watched names, and any of them who
-- dinged comes back at 60.
M.SUB_LIMIT = 30             -- known 60s a part may match (room left under the 50 cap)
M.SUB_BAD_SEC = 6 * 3600     -- a part whose query hit the cap is not used again for this long

-- Name parts of 2-4 letters. Never across the space in a two-word name.
-- prefix mode: only the start of the first word (if /who turns out to match name starts only).
function M.nameParts(name, mode)
  local out, seen = {}, {}
  local lower = name:lower()
  local function add(p)
    if not seen[p] then seen[p] = true out[#out + 1] = p end
  end
  if mode == "prefix" then
    local w = lower:match("^(%S+)") or lower
    for k = 2, math.min(4, #w) do add(w:sub(1, k)) end
    return out
  end
  for w in lower:gmatch("%S+") do
    for k = 2, 4 do
      for i = 1, #w - k + 1 do add(w:sub(i, i + k - 1)) end
    end
  end
  return out
end

local function subQuery(part, covers)
  return { sub = part, covers = covers, key = "s/" .. part,
           label = 'names with "' .. part .. '" (' .. #covers .. " watched)" }
end
M.subQuery = subQuery

-- Watched warlocks due a check: not seen or checked for 15 minutes.
function M.dueNames(realm, cfg, now)
  local due = {}
  for _, rec in ipairs(DS.store.list(realm, "watching", cfg)) do
    local last = math.max(rec.lastSeen or 0, rec.checkedAt or 0)
    if now - last >= M.CHECK_FRESH_SEC then due[#due + 1] = rec.name end
  end
  table.sort(due)
  return due
end

-- Greedy set cover: each query covers as many uncovered due names as it can, within the cost limit.
function M.watchBatch(realm, cfg, now)
  local n = cfg.checks or 8
  if n <= 0 then return {} end
  local due = M.dueNames(realm, cfg, now)
  if #due == 0 then return {} end
  local mode = cfg.nameMatch or "contains"
  realm.subBad = realm.subBad or {}
  for part, at in pairs(realm.subBad) do
    if now - at >= M.SUB_BAD_SEC then realm.subBad[part] = nil end
  end
  -- how many known 60s each part would also return (always contains-style: the server's real matching)
  local cost = {}
  for name, rec in pairs(realm.locks) do
    if (rec.level or 0) >= 60 then
      for _, p in ipairs(M.nameParts(name, mode)) do cost[p] = (cost[p] or 0) + 1 end
    end
  end
  local holders = {}
  for _, name in ipairs(due) do
    for _, p in ipairs(M.nameParts(name, mode)) do
      if not realm.subBad[p] and (cost[p] or 0) <= M.SUB_LIMIT then
        holders[p] = holders[p] or {}
        table.insert(holders[p], name)
      end
    end
  end
  local covered, out = {}, {}
  while #out < n do
    local best, bestNew, bestCost
    for p, names in pairs(holders) do
      local new = 0
      for _, nm in ipairs(names) do if not covered[nm] then new = new + 1 end end
      if new > 0 then
        local c = cost[p] or 0
        if not best or new > bestNew or (new == bestNew and (c < bestCost or (c == bestCost and p < best))) then
          best, bestNew, bestCost = p, new, c
        end
      end
    end
    if not best then break end
    local covers = {}
    for _, nm in ipairs(holders[best]) do
      if not covered[nm] then covered[nm] = true covers[#covers + 1] = nm end
    end
    out[#out + 1] = subQuery(best, covers)
  end
  -- Anyone no part could cover gets a full-name check, while slots last.
  for _, nm in ipairs(due) do
    if #out >= n then break end
    if not covered[nm] then
      covered[nm] = true
      out[#out + 1] = nameQuery(nm)
    end
  end
  return out
end

-- The text sent to the server for a query.
function M.whoText(q)
  local classTag = WHO_TAG_CLASS or "c-"
  local nameTag = WHO_TAG_NAME or "n-"
  if q.name then return classTag .. '"' .. (M.className or "Warlock") .. '" ' .. nameTag .. '"' .. q.name .. '"' end
  if q.sub then return classTag .. '"' .. (M.className or "Warlock") .. '" 60 ' .. nameTag .. '"' .. q.sub .. '"' end
  local raceTag = WHO_TAG_RACE or "r-"
  local zoneTag = WHO_TAG_ZONE or "z-"
  local t = classTag .. '"' .. (M.className or "Warlock") .. '" ' .. q.text
  if q.raceName then t = t .. " " .. raceTag .. '"' .. q.raceName .. '"' end
  if q.zone then t = t .. " " .. zoneTag .. '"' .. q.zone .. '"' end
  return t
end

function M.roots(cfg, zone)
  local lo = math.min(cfg.watchMin or 59, 60)
  local out = { query(60, 60, nil, zone) }
  if lo <= 59 then out[#out + 1] = query(lo, 59, nil, zone) end
  return out
end

function M.children(q)
  if q.name or q.sub then return nil end
  if q.lo < q.hi then
    local out = {}
    for l = q.lo, q.hi do out[#out + 1] = query(l, l, nil, q.zone) end
    return out
  end
  if not q.race then
    local out = {}
    for _, r in ipairs(M.races()) do out[#out + 1] = query(q.lo, q.hi, r, q.zone) end
    if #out > 0 then return out end
  end
  return nil
end

-- The queries for one stage: no zone (the broad pass) or one zone. Capped queries expand.
function M.leaves(realm, cfg, now, zone)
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
  for _, q in ipairs(M.roots(cfg, zone)) do expand(q) end
  return out
end

-- The cycle: the broad pass, then name checks of a few watched 59s, then each zone in turn,
-- then back to the broad pass. Stage keys: "" = broad pass, "@watch" = name checks, else the zone.
-- The name-check batch is picked when the cycle enters that stage and then held, so checking a
-- name (which moves it to the back of the queue) does not shift the rest of the batch.
M.WATCH_KEY = "@watch"

function M.stages(realm, cfg, now)
  for key, at in pairs(realm.splits) do
    if now - at >= M.SPLIT_TTL then realm.splits[key] = nil end
  end
  if M.pos.stage ~= M.WATCH_KEY or not M.batch then M.batch = M.watchBatch(realm, cfg, now) end
  local out = { { key = "", leaves = M.leaves(realm, cfg, now) }, { key = M.WATCH_KEY, leaves = M.batch } }
  for _, z in ipairs(M.zoneList(realm, now)) do
    out[#out + 1] = { key = z, leaves = M.leaves(realm, cfg, now, z) }
  end
  return out
end

M.pos = { stage = "", sub = 1 }

-- The next query. With advance, moves the cycle on by one.
function M.nextQuery(realm, cfg, now, advance)
  local stages = M.stages(realm, cfg, now)
  local si, sub = nil, M.pos.sub
  for i, st in ipairs(stages) do
    if st.key == M.pos.stage then si = i break end
  end
  if not si then
    -- The zone we were in left the cycle (skipped). Carry on with the next one by name.
    sub = 1
    for i, st in ipairs(stages) do
      if st.key > M.pos.stage then si = i break end
    end
    si = si or 1
  end
  -- Move past a finished stage, and past empty ones (no name checks due, say).
  local hops = 0
  while sub > #stages[si].leaves and hops <= #stages do
    si = si % #stages + 1
    sub = 1
    hops = hops + 1
  end
  local q = stages[si].leaves[sub]
  if advance then M.pos = { stage = stages[si].key, sub = sub + 1 } end
  return q, stages, si
end

-- Next query and the cycle length (for the tooltip).
function M.peek(realm, cfg, now)
  local q, stages = M.nextQuery(realm, cfg, now, false)
  local n = 0
  for _, st in ipairs(stages) do n = n + #st.leaves end
  return q, n, #stages - 2
end

-- Where the cycle is, for the button and the window. Describes the NEXT query.
-- { label, stage = "broad"|"watch"|"zone", text = "zone 4 of 23", step, steps, zoneIndex, zones }
function M.progress(realm, cfg, now)
  local q, stages, si = M.nextQuery(realm, cfg, now, false)
  local step, steps = 0, 0
  for i, st in ipairs(stages) do
    if i < si then step = step + #st.leaves end
    steps = steps + #st.leaves
  end
  local sub = (stages[si].key == M.pos.stage) and M.pos.sub or 1
  if sub > #stages[si].leaves then sub = 1 end
  step = step + sub
  local p = { q = q, label = q and q.label or "", step = step, steps = steps, zones = #stages - 2 }
  local key = stages[si].key
  if key == "" then
    p.stage, p.text = "broad", "broad pass " .. sub .. " of " .. #stages[si].leaves
  elseif key == M.WATCH_KEY then
    p.stage, p.text = "watch", "name check " .. sub .. " of " .. #stages[si].leaves
  else
    p.stage, p.zoneIndex = "zone", si - 2
    p.text = "zone " .. p.zoneIndex .. " of " .. p.zones
  end
  return p
end

-- ---------------------------------------------------------------- the gap between sends

function M.gapAuto()
  local db = DS.db
  if not db then return { gap = M.GAP_START, ok = 0 } end
  if type(db.gapAuto) ~= "table" then db.gapAuto = { gap = M.GAP_START, ok = 0 } end
  return db.gapAuto
end

function M.gap()
  local cfg = DS.db and DS.db.settings
  if cfg and type(cfg.gap) == "number" then return cfg.gap end
  return M.gapAuto().gap
end

function M.gapIsAuto()
  local cfg = DS.db and DS.db.settings
  return not (cfg and type(cfg.gap) == "number")
end

local function gapReply()
  if not M.gapIsAuto() then return end
  local g = M.gapAuto()
  g.ok = g.ok + 1
  if g.ok >= M.GAP_OK_STEP and g.gap > M.GAP_MIN then
    g.gap, g.ok = g.gap - 1, 0
  end
end

local function gapTimeout()
  if not M.gapIsAuto() then return end
  local g = M.gapAuto()
  g.gap, g.ok = math.min(g.gap + 1, M.GAP_MAX), 0
end

-- Seconds until the gap after a send is over (0 when clear).
function M.gapLeft(now)
  if not M.lastSentAt then return 0 end
  return math.max(0, M.gap() - (now - M.lastSentAt))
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
  if M.lastSentAt and now - M.lastSentAt < M.gap() then return false, "wait" end
  if M.whoWindowOpen() then return false, "whoopen" end
  if not M.classID and not M.resolveClass() then return false, "noclass" end
  local q = M.nextQuery(realm, cfg, now, true)
  M.tok = M.tok + 1
  M.late = nil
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
    -- Keep it a little longer: a slow reply still belongs to this query.
    M.late = { q = M.pending.q, sentAt = M.pending.sentAt, untilAt = GetServerTime() + M.LATE_SEC }
    M.pending = nil
    gapTimeout()
    local realm = DS.realm and DS.realm()
    if realm then realm.meta.timeouts = realm.meta.timeouts + 1 end
    M.unmute()
  end
end

-- Someone else sent a /who (the player typed one, or another addon). Hooked in core.lua.
-- Drop our pending query so their results are not mistaken for ours.
function M.onForeignSend()
  if M.sending then return end
  M.late = nil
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
  if not mine and M.late and now <= M.late.untilAt then mine = M.late end
  M.late = nil
  local src = mine and "scan" or "who"
  local found, events, dinged = 0, {}, 0
  for i = 1, num do
    local info = C_FriendList.GetWhoInfo(i)
    if info and M.isWarlock(info) then
      found = found + 1
      if info.area and info.area ~= "" and (info.level or 0) >= math.min(cfg.watchMin or 59, 59) then
        local z = zoneStat(realm, info.area)
        z.seen = z.seen + 1
      end
      local rec, ev = DS.store.observe(realm, cfg, {
        name = M.normName(info.fullName), level = info.level, race = info.raceStr,
        guild = info.fullGuildName or "", zone = info.area, src = src,
      }, now)
      if rec then
        events[#events + 1] = { rec = rec, event = ev }
        if ev == "fresh" then dinged = dinged + 1 end
      end
    end
  end
  if mine then
    M.pending = nil
    C_Timer.After(0, M.unmute)
    if mine.untilAt and M.muted then M.unmute() end
    DS.store.noteScan(realm, now)
    local capped = total > num
    M.last = { q = mine.q, num = num, total = total, warlocks = found, other = num - found, at = now,
               capped = capped, latency = now - mine.sentAt, dinged = dinged }
    realm.meta.latSum = (realm.meta.latSum or 0) + (now - mine.sentAt)
    realm.meta.latN = (realm.meta.latN or 0) + 1
    gapReply()
    if mine.q.sub then
      if capped then
        realm.subBad = realm.subBad or {}
        realm.subBad[mine.q.sub] = now
      else
        for _, nm in ipairs(mine.q.covers) do
          local rec = realm.locks[nm]
          if rec then rec.checkedAt = now end
        end
        M.last.covered = #mine.q.covers
      end
    end
    if mine.q.name then
      local rec = realm.locks[mine.q.name]
      if rec then rec.checkedAt = now end
      M.last.offline = found == 0
    end
    if mine.q.zone then
      local z = zoneStat(realm, mine.q.zone)
      z.lastAt = now
      if found > 0 then
        z.empty = 0
      else
        z.empty = z.empty + 1
        if z.empty >= M.EMPTY_SKIP then
          z.skipUntil, z.empty = now + M.SKIP_SEC, 0
        end
      end
    end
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
