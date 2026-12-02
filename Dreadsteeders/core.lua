-- Dreadsteeders: startup, events, slash commands. Loads last.
local ADDON, DS = ...
DS.cmd = {}

local LOCK = "|cff9482c9"
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(LOCK .. "Dreadsteeders|r: " .. msg) end
DS.say = say

local function now() return GetServerTime() end

-- ---------------------------------------------------------------- saved data

local function initDB()
  local db = DreadsteedersDB
  if type(db) ~= "table" then db = {} end
  db.settings = type(db.settings) == "table" and db.settings or {}
  -- v2: the watch level default moved from 57 to 59 (busy realm). Old saves stored 57 as a default.
  if (db.version or 1) < 2 and db.settings.watchMin == 57 then db.settings.watchMin = 59 end
  -- v3: checks now counts batched queries (each covers many names); the old default was 5.
  if (db.version or 1) < 3 and db.settings.checks == 5 then db.settings.checks = 8 end
  db.version = 3
  for k, v in pairs(DS.store.DEFAULTS) do
    if db.settings[k] == nil then db.settings[k] = v end
  end
  db.ui = type(db.ui) == "table" and db.ui or {}
  db.ui.button = type(db.ui.button) == "table" and db.ui.button or {}
  db.realms = type(db.realms) == "table" and db.realms or {}
  DreadsteedersDB = db
  DS.db = db
end

function DS.realm()
  local key = GetRealmName() or "?"
  local r = DS.db.realms[key]
  if not r then
    r = DS.store.newRealm(now())
    DS.db.realms[key] = r
  end
  return r
end

-- ---------------------------------------------------------------- sightings

local function announce(rec, event)
  if event == "fresh" and rec.status == "fresh" then
    say(string.format("%s%s|r just hit 60 (%s)%s%s.", LOCK, rec.name, DS.store.dingText(rec, now()),
      rec.guild and (", <" .. rec.guild .. ">") or "", rec.zone and (", " .. rec.zone) or ""))
    if DS.db.settings.sound then PlaySound(8959) end
  end
end

-- One sighting from any source. Returns the record and the event.
function DS.record(obs)
  local rec, event = DS.store.observe(DS.realm(), DS.db.settings, obs, now())
  if rec then
    announce(rec, event)
    DS.ui.render()
    DS.ui.refreshButton()
  end
  return rec, event
end

-- ---------------------------------------------------------------- commands

local REASONS = {
  busy = "still waiting on the last scan.",
  wait = "too soon after the last /who (5s gap).",
  whoopen = "the Who window is open; close it first so your own results are not replaced.",
  noclass = "could not find the Warlock class id.",
}

-- Called only from a click, a key binding or a typed slash command (all hardware events).
function DS.cmd.scan()
  local ok, why = DS.scan.fire(DS.realm(), DS.db.settings, now())
  -- busy / wait show on the buttons themselves; only say the reasons a player can act on.
  if not ok and why ~= "busy" and why ~= "wait" then say("not scanning: " .. (REASONS[why] or tostring(why))) end
  DS.ui.refreshButton()
  return ok
end

function DS.cmd.stats()
  local realm = DS.realm()
  local c = DS.store.counts(realm)
  local m = realm.meta
  say(string.format("%d tracked: %d watching " .. DS.ui.watchRange() .. ", %d fresh, %d new at 60, %d already 60, %d older, %d dismissed.",
    c.total, c.watching, c.fresh, c.new60, c.baseline, c.old60, c.dismissed))
  say(string.format("%d scans, %.1f h watched (baseline %d h%s), %d cap hits, %d timeouts.",
    m.scans, m.coverageSec / 3600, DS.db.settings.baselineHours,
    DS.store.baselineDone(realm, DS.db.settings) and ", done" or "", m.capHits, m.timeouts))
  say(string.format("gap %ds (%s), avg reply %.1fs over %d replies.", DS.scan.gap(),
    DS.scan.gapIsAuto() and "auto" or "fixed", (m.latSum or 0) / math.max(1, m.latN or 0), m.latN or 0))
end

function DS.cmd.debug()
  local realm, t = DS.realm(), now()
  local leaves = DS.scan.leaves(realm, DS.db.settings, t)
  local labels = {}
  for i, q in ipairs(leaves) do labels[i] = q.label end
  say("broad pass: " .. table.concat(labels, ", "))
  local zones = DS.scan.zoneList(realm, t)
  say(#zones .. " zones in the cycle: " .. table.concat(zones, ", "))
  local skipped = {}
  for name, z in pairs(realm.zones or {}) do
    if z.skipUntil and z.skipUntil > t then skipped[#skipped + 1] = name .. " (" .. DS.store.ago(z.skipUntil - t) .. ")" end
  end
  table.sort(skipped)
  if #skipped > 0 then say("skipped, empty lately: " .. table.concat(skipped, ", ")) end
  local p = DS.scan.progress(realm, DS.db.settings, t)
  say("next: " .. p.label .. " (" .. p.text .. ", step " .. p.step .. " of " .. p.steps .. ")")
  local batch = {}
  for i, q in ipairs(DS.scan.batch or {}) do batch[i] = q.sub and ('"' .. q.sub .. '" x' .. #q.covers) or q.name end
  say(#DS.scan.dueNames(realm, DS.db.settings, t) .. " watched due a check; name checks this cycle: "
    .. (#batch > 0 and table.concat(batch, ", ") or "none due"))
  say(string.format("gap %ds (%s), match %s", DS.scan.gap(), DS.scan.gapIsAuto() and "auto" or "fixed", DS.db.settings.nameMatch))
  if DS.scan.lastText then say("last /who sent: " .. DS.scan.lastText) end
  local l = DS.scan.last
  if l then
    say(string.format("last: %s, %d rows of %d total, %d warlocks, %d other classes, %s ago%s%s",
      l.q.label, l.num, l.total, l.warlocks, l.other, DS.store.ago(t - l.at),
      l.capped and ", CAPPED" or "", l.split and ", split" or ""))
  else
    say("no completed scan this session.")
  end
  say(string.format("armed=%s pending=%s classID=%s whoWindow=%s", tostring(DS.scan.armed),
    tostring(DS.scan.pending ~= nil), tostring(DS.scan.classID), tostring(DS.scan.whoWindowOpen())))
end

local HELP = {
  "/ds : open or close the list",
  "/ds scan : scan once (same as clicking the button)",
  "/ds stats : counts and baseline progress",
  "/ds dismiss Name / undismiss Name : hide or restore one warlock",
  "/ds watch N : lowest level watched, 57 to 59 (now %d)",
  "/ds checks N : name-check queries per cycle, 0 to 20; each covers many watched names (now %d)",
  "/ds gap N|auto : seconds between /who sends, 2 to 10, or auto-measured (now %s)",
  "/ds match contains|prefix : how /who matches part of a name (now %s)",
  "/ds interval N : seconds between armings (30 or more, now %d)",
  "/ds sound on|off : sound when a fresh 60 is found (now %s)",
  "/ds button on|off : show or hide the scan button",
  "/ds debug : the scan cycle (zones too) and the last scan's raw counts",
  "/ds inject LEVEL Name : fake a sighting to test the list (/ds clearinjected removes them)",
  "/ds reset confirm : wipe this realm's database",
}

local function help()
  for _, line in ipairs(HELP) do
    local cfg = DS.db.settings
    if line:find("watch N", 1, true) then say(line:format(cfg.watchMin))
    elseif line:find("interval N", 1, true) then say(line:format(cfg.interval))
    elseif line:find("checks N", 1, true) then say(line:format(cfg.checks))
    elseif line:find("gap N", 1, true) then say(line:format(DS.scan.gap() .. "s" .. (DS.scan.gapIsAuto() and " auto" or "")))
    elseif line:find("match contains", 1, true) then say(line:format(cfg.nameMatch))
    elseif line:find("sound on", 1, true) then say(line:format(cfg.sound and "on" or "off"))
    else say(line) end
  end
end

local function slash(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local realm = DS.realm()
  if cmd == "" then DS.ui.toggle()
  elseif cmd == "scan" then DS.cmd.scan()
  elseif cmd == "stats" then DS.cmd.stats()
  elseif cmd == "debug" then DS.cmd.debug()
  elseif cmd == "dismiss" or cmd == "undismiss" then
    local key = rest ~= "" and DS.store.find(realm, rest)
    if not key then say("no warlock named '" .. rest .. "' in the database.") return end
    local ok = DS.store[cmd](realm, key)
    say(ok and (key .. (cmd == "dismiss" and " dismissed." or " restored.")) or (key .. " was not dismissed."))
    DS.ui.render()
    DS.ui.refreshButton()
  elseif cmd == "watch" then
    local n = tonumber(rest)
    if not n or n < 57 or n > 59 then say("watch level must be 57, 58 or 59 (now " .. DS.db.settings.watchMin .. ").") return end
    DS.db.settings.watchMin = math.floor(n)
    say("watching warlocks at " .. DS.ui.watchRange() .. " (and 60).")
    DS.ui.relabel()
  elseif cmd == "checks" then
    local n = tonumber(rest)
    if not n or n < 0 or n > 20 then say("checks must be 0 to 20 (now " .. DS.db.settings.checks .. ").") return end
    DS.db.settings.checks = math.floor(n)
    DS.scan.batch = nil
    say(DS.db.settings.checks .. " name-check queries per cycle.")
  elseif cmd == "gap" then
    if rest == "auto" then
      DS.db.settings.gap = nil
      say("gap measured automatically (now " .. DS.scan.gap() .. "s).")
      return
    end
    local n = tonumber(rest)
    if not n or n < 2 or n > 10 then say("gap must be 2 to 10 seconds, or auto.") return end
    DS.db.settings.gap = math.floor(n)
    say("gap fixed at " .. DS.db.settings.gap .. "s.")
    DS.ui.refreshButton()
  elseif cmd == "match" then
    if rest ~= "contains" and rest ~= "prefix" then say("match must be contains or prefix (now " .. DS.db.settings.nameMatch .. ").") return end
    DS.db.settings.nameMatch = rest
    DS.scan.batch = nil
    say("name parts now match by " .. rest .. ".")
  elseif cmd == "interval" then
    local n = tonumber(rest)
    if not n or n < 30 then say("interval must be 30 seconds or more.") return end
    DS.db.settings.interval = math.floor(n)
    say("scans arm every " .. DS.db.settings.interval .. "s.")
  elseif cmd == "sound" then
    DS.db.settings.sound = rest == "on"
    say("sound " .. (DS.db.settings.sound and "on" or "off") .. ".")
  elseif cmd == "button" then
    DS.db.settings.showButton = rest ~= "off"
    DS.ui.refreshButton()
  elseif cmd == "inject" then
    local lvl, name = rest:match("^(%d+)%s+(.+)$")
    if not lvl then say("usage: /ds inject LEVEL Name") return end
    local rec, ev = DS.record({ name = name, level = tonumber(lvl), guild = "", zone = GetZoneText(), src = "inject" })
    if rec then rec.injected = true end
    say("injected " .. name .. " at " .. lvl .. " (" .. tostring(ev) .. ").")
  elseif cmd == "clearinjected" then
    local n = 0
    for key, rec in pairs(realm.locks) do
      if rec.injected then realm.locks[key] = nil n = n + 1 end
    end
    say("removed " .. n .. " injected records.")
    DS.ui.render()
    DS.ui.refreshButton()
  elseif cmd == "reset" then
    if rest ~= "confirm" then say("type /ds reset confirm to wipe " .. (GetRealmName() or "") .. ".") return end
    DS.db.realms[GetRealmName() or "?"] = nil
    say("database wiped for this realm.")
    DS.ui.render()
    DS.ui.refreshButton()
  else
    help()
  end
end

SLASH_DREADSTEEDERS1 = "/ds"
SLASH_DREADSTEEDERS2 = "/dread"
SLASH_DREADSTEEDERS3 = "/dreadsteeders"
SlashCmdList.DREADSTEEDERS = slash

BINDING_HEADER_DREADSTEEDERS = "Dreadsteeders"
_G["BINDING_NAME_CLICK DreadsteedersScanButton:LeftButton"] = "Scan for warlocks (one /who)"

-- ---------------------------------------------------------------- events

local handlers = {}
local frame = CreateFrame("Frame")

function handlers.ADDON_LOADED(name)
  if name ~= ADDON then return end
  initDB()
end

function handlers.PLAYER_LOGIN()
  if not DS.db then initDB() end
  DS.scan.resolveClass()
  local realm = DS.realm()
  local aged, pruned = DS.store.maintain(realm, DS.db.settings, now())
  DS.ui.buildButton()
  DS.ui.buildFrame()
  hooksecurefunc(C_FriendList, "SendWho", DS.scan.onForeignSend)
  -- The 1s ticker only updates the countdown and arms the next scan. It never sends a /who.
  C_Timer.NewTicker(1, function()
    DS.scan.tick(now())
    DS.ui.refreshButton()
  end)
  C_Timer.NewTicker(600, function() DS.store.maintain(DS.realm(), DS.db.settings, now()) end)
  local unseen = DS.store.unseen(realm)
  if unseen > 0 then say(unseen .. " fresh 60s waiting. /ds to open the list.") end
  if aged + pruned > 0 then DS.ui.render() end
end

function handlers.WHO_LIST_UPDATE()
  local events = DS.scan.onWhoList(DS.realm(), DS.db.settings, now())
  for _, e in ipairs(events) do announce(e.rec, e.event) end
  DS.ui.render()
  DS.ui.refreshButton()
end

function handlers.UPDATE_MOUSEOVER_UNIT() DS.passive.unit("mouseover") end
function handlers.PLAYER_TARGET_CHANGED() DS.passive.unit("target") end
function handlers.NAME_PLATE_UNIT_ADDED(unit) DS.passive.unit(unit) end
function handlers.GROUP_ROSTER_UPDATE() DS.passive.group() end
function handlers.GUILD_ROSTER_UPDATE() DS.passive.guild() end

for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(_, event, ...)
  if event ~= "ADDON_LOADED" and event ~= "PLAYER_LOGIN" and not DS.db then return end
  if event ~= "ADDON_LOADED" and event ~= "PLAYER_LOGIN" and not DS.ui.frame then return end
  handlers[event](...)
end)

DS.handlers = handlers
