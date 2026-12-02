-- luajit tests for Dreadsteeders. ADDON_DIR points at the Dreadsteeders/ addon folder.
local dir = os.getenv("ADDON_DIR") or "Dreadsteeders"
package.path = (arg[0]:match("(.*/)") or "./") .. "?.lua;" .. package.path

local failures, passed = 0, 0
local function check(cond, msg)
  if cond then passed = passed + 1 else failures = failures + 1 print("FAIL: " .. msg) end
end
local function eq(a, b, msg) check(a == b, string.format("%s: expected %s, got %s", msg, tostring(b), tostring(a))) end

-- Load a fresh addon instance (fresh stub, fresh namespace) the way the client does.
local function boot(savedDB)
  package.loaded.stub = nil
  local S = require("stub")
  DreadsteedersDB = savedDB
  LFGWhoListFrame = nil
  local DS = {}
  local toc = io.open(dir .. "/Dreadsteeders.toc"):read("*a")
  for file in toc:gmatch("\n([%w_]+%.lua)") do
    local chunk = assert(loadfile(dir .. "/" .. file))
    chunk("Dreadsteeders", DS)
  end
  return S, DS
end

local function login(S)
  S.fire("ADDON_LOADED", "Dreadsteeders")
  S.fire("PLAYER_LOGIN")
end

local CFG = { watchMin = 57, freshDays = 7, baselineHours = 6 }
local HOUR, DAY = 3600, 86400

-- ================================================================ classification (pure db logic)
do
  local _, DS = boot(nil)
  local st = DS.store
  local t = 1000000
  local realm = st.newRealm(t)

  eq(st.observe(realm, CFG, { name = "Low Lock", level = 50 }, t), nil, "below watchMin is ignored")
  eq(realm.locks["Low Lock"], nil, "and not stored")

  local rec, ev = st.observe(realm, CFG, { name = "Summ Bert", level = 58, guild = "Night Watch", zone = "Felwood" }, t)
  eq(ev, "new", "first 58 sighting")
  eq(rec.status, "watching", "58 is watching")
  eq(realm.locks["Summ Bert"], rec, "two-word name is the key, unsplit")

  st.observe(realm, CFG, { name = "Summ Bert", level = 59 }, t + 2 * HOUR)
  eq(rec.lastSubLevel, 59, "last level below 60 tracked")
  eq(rec.lastSubAt, t + 2 * HOUR, "last time below 60 tracked")

  local _, ev2 = st.observe(realm, CFG, { name = "Summ Bert", level = 60, guild = "", zone = "Burning Steppes" }, t + 3 * HOUR)
  eq(ev2, "fresh", "57-59 then 60 is fresh")
  eq(rec.status, "fresh", "status fresh")
  eq(rec.first60At, t + 3 * HOUR, "first seen at 60")
  eq(rec.guild, nil, "left the guild (empty guild clears it)")
  eq(rec.zone, "Burning Steppes", "zone updated")
  eq(st.dingText(rec, t + 3 * HOUR + 300), "between 1h and 5m ago", "ding window text")

  local _, ev3 = st.observe(realm, CFG, { name = "Summ Bert", level = 60 }, t + 4 * HOUR)
  eq(ev3, "update", "a second 60 sighting is not a second ding")
  st.observe(realm, CFG, { name = "Summ Bert", level = 58 }, t + 5 * HOUR)
  eq(rec.level, 60, "level never goes down")
  eq(rec.status, "fresh", "stale lower sighting does not demote")

  -- first sighting at 60: baseline while coverage is short, new60 after
  local b = st.observe(realm, CFG, { name = "Old Timer", level = 60 }, t)
  eq(b.status, "baseline", "60 on a new database is baseline")
  eq(st.dingText(b, t), "already 60", "baseline ding text")
  for i = 1, 40 do st.noteScan(realm, t + i * 600) end
  eq(realm.meta.coverageSec, 39 * 600, "coverage sums scan gaps")
  st.noteScan(realm, t + 40 * 600 + 5 * HOUR)
  eq(realm.meta.coverageSec, 40 * 600, "a long gap counts at most 10 minutes")
  check(st.baselineDone(realm, CFG), "6h of coverage ends the baseline")
  local n = st.observe(realm, CFG, { name = "New Face", level = 60 }, t + DAY)
  eq(n.status, "new60", "60 on an established database is new60")
  check(st.dingText(n, t + DAY + 120):find("60 when first seen, 2m ago", 1, true), "new60 ding text")

  -- unseen badge
  eq(st.unseen(realm), 2, "fresh + new60 unseen")
  st.markSeen(realm)
  eq(st.unseen(realm), 0, "seen after viewing")

  -- lists
  local fresh = st.list(realm, "fresh")
  eq(#fresh, 2, "fresh tab = fresh + new60")
  eq(fresh[1].name, "New Face", "most recent 60 first")
  eq(#st.list(realm, "all60"), 3, "all 60s")
  st.observe(realm, CFG, { name = "Watcher A", level = 57 }, t)
  st.observe(realm, CFG, { name = "Watcher B", level = 59 }, t)
  local w = st.list(realm, "watching")
  eq(#w, 2, "watching list")
  eq(w[1].name, "Watcher B", "highest level first")

  -- dismiss
  check(st.dismiss(realm, "New Face"), "dismiss")
  eq(#st.list(realm, "fresh"), 1, "dismissed leaves the fresh tab")
  eq(#st.list(realm, "all60"), 2, "and the all tab")
  check(st.undismiss(realm, "New Face"), "undismiss")
  eq(realm.locks["New Face"].status, "new60", "restored to its old status")
  eq(st.find(realm, "summ bert"), "Summ Bert", "case-insensitive find")

  -- maintenance
  local aged, pruned = st.maintain(realm, CFG, t + 3 * HOUR + 8 * DAY)
  eq(rec.status, "old60", "fresh ages out after 7 days")
  check(aged >= 1, "aged count")
  eq(pruned, 0, "nothing stale enough to prune yet")
  local _, pruned2 = st.maintain(realm, CFG, t + 31 * DAY)
  eq(pruned2, 2, "sub-60s unseen for 30 days are pruned")
  check(realm.locks["Summ Bert"] ~= nil, "60s are never pruned")

  eq(st.ago(42), "42s", "ago seconds")
  eq(st.ago(3 * HOUR + 5), "3h", "ago hours")
end

-- ================================================================ login, button, scan once
do
  local S, DS = boot(nil)
  login(S)
  check(type(DreadsteedersDB) == "table", "saved table created")
  eq(DreadsteedersDB.settings.interval, 60, "default interval")
  eq(DS.scan.classID, 9, "warlock class id resolved")
  local b = DreadsteedersScanButton
  check(b ~= nil, "scan button exists (named, for the key binding)")
  eq(b:GetText(), "Scan now", "armed at login")

  -- click (mouse up; key-down setting off)
  b:GetScript("OnClick")(b, "LeftButton", true)
  eq(#S.whoSent, 0, "mouse down ignored when bindings act on key up")
  b:GetScript("OnClick")(b, "LeftButton", false)
  eq(#S.whoSent, 1, "click sends one /who")
  local sent = S.whoSent[1]
  eq(sent.text, 'c-"Warlock" 60', "first query is warlocks at 60, as typed /who text")
  eq(sent.filters, nil, "no structured filters (on Forever they EXCLUDE classes)")
  eq(S.whoToUi, true, "results routed to the UI event, not chat")
  check(b:GetText():find("Scanning...", 1, true), "button shows the scan in flight")
  eq(DreadsteedersFrame.scanBtn:IsEnabled(), false, "window Scan button disabled while scanning")
  eq(b.sub:GetText(), "any zone", "under the button: what is being scanned")

  -- second click while waiting
  b:GetScript("OnClick")(b, "LeftButton", false)
  eq(#S.whoSent, 1, "no second send while pending")
  check(not S.printedText():find("not scanning", 1, true), "no chat spam for a click while waiting")

  S.now = S.now + 1
  S.whoReply({ S.lock("Summ Bert", 60, { fullGuildName = "Night Watch" }), S.lock("Some Mage", 60, { filename = "MAGE", classStr = "Mage" }),
               S.lock("Far Away-OtherRealm", 60), S.lock("Home Boy-ForeverTest", 60) })
  local realm = DS.realm()
  check(realm.locks["Summ Bert"] ~= nil, "warlock recorded from the scan")
  eq(realm.locks["Summ Bert"].guild, "Night Watch", "guild recorded")
  eq(realm.locks["Some Mage"], nil, "other classes ignored")
  check(realm.locks["Far Away-OtherRealm"] ~= nil, "other realm keeps its suffix")
  check(realm.locks["Home Boy"] ~= nil, "own realm suffix stripped")
  eq(DS.scan.pending, nil, "pending cleared on reply")
  eq(DS.scan.last.warlocks, 3, "last scan counts warlocks")
  eq(DS.scan.last.other, 1, "and other classes")
  eq(realm.meta.scans, 1, "scan counted")
  eq(b:GetText(), "Wait 2s", "gap (3s auto) shown right after the reply (reply came 1s after the send)")
  eq(DreadsteedersFrame.scanBtn:GetText(), "Wait 2s", "window button counts down too")
  eq(DreadsteedersFrame.scanBtn:IsEnabled(), false, "and is disabled")
  check(b.sub:GetText():find("next: any zone (2 of 2)", 1, true), "next step under the button: " .. tostring(b.sub:GetText()))
  S.advance(1)
  eq(b:GetText(), "Wait 1s", "wait counts down")
  S.advance(1)
  eq(b:GetText(), "Scan", "clickable again after the gap")
  check(b.timer:GetText():find("^%d+s$") ~= nil, "re-arm countdown on the right: " .. tostring(b.timer:GetText()))
  eq(DreadsteedersFrame.scanBtn:IsEnabled(), true, "window button enabled again")

  -- the timer arms but never sends
  S.advance(120)
  eq(#S.whoSent, 1, "two minutes of ticks sent nothing")
  eq(b:GetText(), "Scan now", "armed again after the interval")
  for _, t in ipairs(S.tickers) do t.fn() end
  S.runAfter()
  eq(#S.whoSent, 1, "no timer or After callback ever sends a /who")

  -- next click = next query in the rotation
  S.keyDown = true
  b:GetScript("OnClick")(b, "LeftButton", false)
  eq(#S.whoSent, 1, "key-up ignored when bindings act on key down")
  b:GetScript("OnClick")(b, "LeftButton", true)
  eq(S.whoSent[2].text, 'c-"Warlock" 59', "second query is 59 (the default watch level)")
  S.shift = true
  S.now = S.now + 10
  S.runAfter()
  DS.scan.pending = nil
  b:GetScript("OnClick")(b, "LeftButton", true)
  eq(#S.whoSent, 2, "shift-click is for moving, never scans")
  S.shift = false
end

-- ================================================================ the 50 cap splits the query
do
  local S, DS = boot(nil)
  login(S)
  SlashCmdList.DREADSTEEDERS("watch 57")
  local realm = DS.realm()
  local function scanReply(rows, total)
    S.now = S.now + 6
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    local text = S.whoSent[#S.whoSent].text
    S.whoReply(rows, total)
    return text, S.whoSent[#S.whoSent]
  end
  local fifty = {}
  for i = 1, 50 do fifty[i] = S.lock("Lock " .. i, 58) end
  eq(scanReply({}, 0), 'c-"Warlock" 60', "rotation starts at 60")
  eq(scanReply(fifty, 73), 'c-"Warlock" 57-59', "then 57-59, capped at 50 of 73")
  check(DS.scan.last.capped and DS.scan.last.split, "cap noticed and split")
  local leaves = DS.scan.leaves(realm, DS.db.settings, S.now)
  local labels = {}
  for i, q in ipairs(leaves) do labels[i] = q.text end
  eq(table.concat(labels, ","), "60,57,58,59", "57-59 split into single levels")

  -- walk the rotation to 58 and cap it too: splits by race
  local guard = 0
  repeat
    S.now = S.now + 6
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    local text = S.whoSent[#S.whoSent].text
    if text == 'c-"Warlock" 58' then S.whoReply(fifty, 61) else S.whoReply({}, 0) end
    guard = guard + 1
  until text == 'c-"Warlock" 58' or guard > 10
  check(guard <= 4, "58 comes up within one rotation")
  leaves = DS.scan.leaves(realm, DS.db.settings, S.now)
  labels = {}
  for i, q in ipairs(leaves) do labels[i] = q.key end
  eq(table.concat(labels, ","), "60,57,58/r1,58/r7,59", "capped single level splits by race")

  -- a race-level query at the cap cannot split further: counted as a cap hit
  local q = DS.scan.query(58, 58, { id = 1, name = "Human" })
  DS.scan.pending = { q = q, sentAt = S.now, tok = 99 }
  S.whoReply(fifty, 55)
  eq(realm.meta.capHits, 1, "unsplittable cap counted")
  local _, sent = scanReply({}, 0)
  check(sent ~= nil, "rotation continues")
  local guard2, raceSent = 0, nil
  repeat
    local _, s2 = scanReply({}, 0)
    if s2.text:find('r-"', 1, true) then raceSent = s2 end
    guard2 = guard2 + 1
  until raceSent or guard2 > 100
  check(raceSent and (raceSent.text == 'c-"Warlock" 58 r-"Human"' or raceSent.text == 'c-"Warlock" 58 r-"Gnome"'),
    "race-split query adds r-\"Race\" to the text: " .. tostring(raceSent and raceSent.text))

  -- splits expire and the parent query comes back
  leaves = DS.scan.leaves(realm, DS.db.settings, S.now + 7 * HOUR)
  eq(#leaves, 2, "splits expire after 6h")
end

-- ================================================================ Forever's Who window
do
  local S, DS = boot(nil)
  local who = S.loadWhoWindow()
  login(S)
  SlashCmdList.DREADSTEEDERS("scan")
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), false, "Who window muted during our scan")
  S.whoReply({ S.lock("Summ Bert", 59) })
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), false, "still muted while our reply is handled")
  S.runAfter()
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), true, "given back on the next frame")
  eq(S.whoToUi, false, "UI routing restored while the window is closed")

  -- open Who window: refuse, so the player's own results stay
  rawset(who, "_shown", true)
  S.now = S.now + 10
  SlashCmdList.DREADSTEEDERS("scan")
  eq(#S.whoSent, 1, "no scan while the Who window is open")
  check(S.printedText():find("Who window is open", 1, true), "says why")
  rawset(who, "_shown", false)

  -- timeout: no reply ever comes
  SlashCmdList.DREADSTEEDERS("scan")
  eq(#S.whoSent, 2, "scan sent")
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), false, "muted")
  S.runAfter()
  eq(DS.scan.pending, nil, "pending dropped after the timeout")
  eq(DS.realm().meta.timeouts, 1, "timeout counted")
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), true, "unmuted after the timeout")

  -- the player's own /who while ours is pending: ours is dropped, theirs still feeds the database
  S.now = S.now + 10
  SlashCmdList.DREADSTEEDERS("scan")
  C_FriendList.SendWho("Felwood", 2)
  eq(DS.scan.pending, nil, "a foreign /who cancels our pending scan")
  eq(who:IsEventRegistered("WHO_LIST_UPDATE"), true, "and gives the window back at once")
  local scansBefore = DS.realm().meta.scans
  S.whoReply({ S.lock("Typed Lock", 59) })
  check(DS.realm().locks["Typed Lock"] ~= nil, "their results are ingested")
  eq(DS.realm().locks["Typed Lock"].src, "who", "marked as from a typed /who")
  eq(DS.realm().meta.scans, scansBefore, "not counted as our scan")
end

-- ================================================================ ding announce end to end
do
  local S, DS = boot(nil)
  login(S)
  SlashCmdList.DREADSTEEDERS("scan")      -- 60
  S.whoReply({})
  S.now = S.now + 61
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")      -- 57-59
  S.whoReply({ S.lock("Summ Bert", 59, { fullGuildName = "Night Watch" }) })
  S.now = S.now + 1800
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")      -- 60
  S.whoReply({ S.lock("Summ Bert", 60, { fullGuildName = "Night Watch", area = "Burning Steppes" }) })
  local out = S.printedText()
  check(out:find("Summ Bert|r just hit 60 (between 30m and 0s ago), <Night Watch>, Burning Steppes.", 1, true), "fresh 60 announced: " .. out)
  eq(#S.sounds, 0, "no sound by default")
  check(DreadsteedersScanButton.badge:GetText():find("1 new", 1, true), "badge shows 1 new")

  -- open the list on the Fresh tab
  SlashCmdList.DREADSTEEDERS("")
  local f = DreadsteedersFrame
  eq(f:IsShown(), true, "/dread opens the list")
  local row = f.rows[1]
  eq(row:IsShown(), true, "first row shown")
  eq(row.cells[1]:GetText(), "Summ Bert", "name column")
  eq(row.cells[2]:GetText(), "Night Watch", "guild column")
  eq(row.cells[3]:GetText(), "60", "level column")
  check(row.cells[5]:GetText():find("between", 1, true), "hit-60 column")
  eq(f.rows[2]:IsShown(), false, "only one row")
  eq(f.empty:GetText(), "", "no empty message")
  eq(DreadsteedersScanButton.badge:GetText(), "", "badge cleared after viewing")

  -- row clicks
  row:GetScript("OnClick")(row, "LeftButton")
  eq(S.chatOpened[1], "/who Summ Bert", "left-click puts /who Name in the chat box")
  eq(#S.whoSent, 3, "and sends nothing itself")
  row:GetScript("OnClick")(row, "RightButton")
  local menu = S.menus[1]
  eq(menu.items[1].title, "Summ Bert", "menu title")
  local dismissItem
  for _, it in ipairs(menu.items) do if it.text and it.text:find("Dismiss", 1, true) then dismissItem = it end end
  check(dismissItem ~= nil, "menu has dismiss")
  dismissItem.fn()
  eq(DS.realm().locks["Summ Bert"].status, "dismissed", "dismissed from the menu")
  eq(f.rows[1]:IsShown(), false, "gone from the list")
  check(f.empty:GetText():find("No fresh 60s yet", 1, true), "empty state text")

  -- tabs
  DS.ui.selectTab(2)
  check(f.empty:GetText():find("No warlocks at 59 seen yet", 1, true), "watching tab empty state follows the watch level")
  eq(f.Tabs[2]:GetText(), "Watching 59", "tab label follows the watch level")
  SlashCmdList.DREADSTEEDERS("watch 58")
  eq(f.Tabs[2]:GetText(), "Watching 58-59", "tab relabels on /dread watch")
  SlashCmdList.DREADSTEEDERS("watch 50")
  eq(DS.db.settings.watchMin, 58, "watch outside 57-59 refused")
  SlashCmdList.DREADSTEEDERS("watch 59")
  f.Tabs[3]:GetScript("OnClick")()
  eq(f.tab, 3, "tab click selects")
  check(f.footer:GetText():find("warlocks tracked", 1, true), "footer counts")
  check(f.footer:GetText():find("baseline", 1, true), "footer shows baseline progress")
end

-- ================================================================ passive sightings
do
  local S, DS = boot(nil)
  login(S)
  local realm = DS.realm()
  S.units.mouseover = { name = "Near Lock", class = "WARLOCK", level = 59, faction = "Alliance", race = "Gnome", guild = "Shadows" }
  S.fire("UPDATE_MOUSEOVER_UNIT")
  local r = realm.locks["Near Lock"]
  check(r ~= nil, "mouseover warlock recorded")
  eq(r and r.src, "seen", "source = seen")
  eq(r and r.guild, "Shadows", "guild from the unit")
  eq(r and r.zone, "Ironforge", "zone = where you are")
  S.units.target = { name = "Red Lock", class = "WARLOCK", level = 60, faction = "Horde" }
  S.fire("PLAYER_TARGET_CHANGED")
  eq(realm.locks["Red Lock"], nil, "other faction ignored")
  S.units.target = { name = "A Rogue", class = "ROGUE", level = 60, faction = "Alliance" }
  S.fire("PLAYER_TARGET_CHANGED")
  eq(realm.locks["A Rogue"], nil, "other class ignored")
  S.units.nameplate3 = { name = "Plate Lock", realm = "OtherRealm", class = "WARLOCK", level = 59, faction = "Alliance" }
  S.fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
  check(realm.locks["Plate Lock-OtherRealm"] ~= nil, "nameplate warlock recorded with realm")
  S.units.target = { name = "Skull Lock", class = "WARLOCK", level = -1, faction = "Alliance" }
  S.fire("PLAYER_TARGET_CHANGED")
  eq(realm.locks["Skull Lock"], nil, "unknown (skull) level ignored")
  S.units.party1 = { name = "Party Lock", class = "WARLOCK", level = 59, faction = "Alliance" }
  S.group = { n = 2, raid = false }
  S.fire("GROUP_ROSTER_UPDATE")
  check(realm.locks["Party Lock"] ~= nil, "party warlock recorded")

  S.guild = "Night Watch"
  S.roster = {
    { name = "Guild Lock-ForeverTest", level = 59, zone = "Winterspring", online = true, class = "WARLOCK" },
    { name = "Gone Lock-ForeverTest", level = 59, zone = "Winterspring", online = false, class = "WARLOCK" },
    { name = "Guild Mage-ForeverTest", level = 60, zone = "Winterspring", online = true, class = "MAGE" },
  }
  S.fire("GUILD_ROSTER_UPDATE")
  check(realm.locks["Guild Lock"] ~= nil, "online guild warlock recorded, realm stripped")
  eq(realm.locks["Gone Lock"], nil, "offline guild members ignored")
  eq(realm.locks["Guild Mage"], nil, "guild non-warlock ignored")
  eq(realm.locks["Guild Lock"].guild, "Night Watch", "guild = ours")

  -- a passive ding announces too
  S.now = S.now + 600
  S.units.mouseover.level = 60
  S.fire("UPDATE_MOUSEOVER_UNIT")
  eq(realm.locks["Near Lock"].status, "fresh", "passive ding is fresh")
  check(S.printedText():find("Near Lock|r just hit 60", 1, true), "passive ding announced")
  eq(#S.whoSent, 0, "passive sightings never send a /who")
end

-- ================================================================ slash commands and saved data
do
  local S, DS = boot(nil)
  login(S)
  eq(SLASH_DREADSTEEDERS1, "/ds", "/ds is the slash command")
  eq(SLASH_DREADSTEEDERS2, "/dread", "/dread still works")
  eq(SLASH_DREADSTEEDERS3, "/dreadsteeders", "/dreadsteeders still works")
  SlashCmdList.DREADSTEEDERS("inject 59 Test Lock")
  SlashCmdList.DREADSTEEDERS("inject 60 Test Lock")
  local realm = DS.realm()
  eq(realm.locks["Test Lock"].status, "fresh", "inject drives a fake ding")
  check(S.printedText():find("Test Lock|r just hit 60", 1, true), "inject announces")
  SlashCmdList.DREADSTEEDERS("dismiss test lock")
  eq(realm.locks["Test Lock"].status, "dismissed", "dismiss by name, any case")
  SlashCmdList.DREADSTEEDERS("undismiss Test Lock")
  eq(realm.locks["Test Lock"].status, "fresh", "undismiss")
  SlashCmdList.DREADSTEEDERS("dismiss Nobody Here")
  check(S.printedText():find("no warlock named 'Nobody Here'", 1, true), "unknown name message")
  SlashCmdList.DREADSTEEDERS("interval 10")
  eq(DS.db.settings.interval, 60, "interval under 30 refused")
  SlashCmdList.DREADSTEEDERS("interval 90")
  eq(DS.db.settings.interval, 90, "interval set")
  SlashCmdList.DREADSTEEDERS("sound on")
  eq(DS.db.settings.sound, true, "sound on")
  SlashCmdList.DREADSTEEDERS("stats")
  check(S.printedText():find("1 tracked", 1, true), "stats")
  SlashCmdList.DREADSTEEDERS("debug")
  check(S.printedText():find("broad pass: level 60, level 59", 1, true), "debug shows the rotation")
  SlashCmdList.DREADSTEEDERS("button off")
  eq(DreadsteedersScanButton:IsShown(), false, "button hidden")
  SlashCmdList.DREADSTEEDERS("button on")
  eq(DreadsteedersScanButton:IsShown(), true, "button shown")

  -- saved data survives a reload
  local saved = DreadsteedersDB
  local S2, DS2 = boot(saved)
  login(S2)
  eq(DS2.realm().locks["Test Lock"].status, "fresh", "database survives a reload")
  eq(DS2.db.settings.interval, 90, "settings survive")
  check(S2.printedText():find("1 fresh 60s waiting", 1, true), "login reminder about unseen fresh 60s")

  SlashCmdList.DREADSTEEDERS("clearinjected")
  eq(DS2.realm().locks["Test Lock"], nil, "injected records removed")
  SlashCmdList.DREADSTEEDERS("inject 59 Keep Lock")
  SlashCmdList.DREADSTEEDERS("reset")
  check(DS2.realm().locks["Keep Lock"] ~= nil, "reset needs confirm")
  SlashCmdList.DREADSTEEDERS("reset confirm")
  eq(DS2.realm().locks["Keep Lock"], nil, "reset confirm wipes")

  -- old/partial saved data gets defaults filled
  local S3, DS3 = boot({ settings = { interval = 45 } })
  login(S3)
  eq(DS3.db.settings.interval, 45, "kept setting")
  eq(DS3.db.settings.freshDays, 7, "missing default filled")
  check(type(DS3.db.ui.button) == "table", "ui table filled")
end


-- ================================================================ end to end against a simulated server
-- The stub server applies Forever's real filter semantics: SendWho's classIDs / raceIDs are an
-- EXCLUDE list. v0.1.0 sent classIDs = {9} and got everyone but warlocks; this catches that.
do
  local S, DS = boot(nil)
  login(S)
  S.population = {
    S.lock("Rando Lock", 59, { fullGuildName = "" }),
    S.lock("Other Lock", 60),
    S.lock("Low Lock", 57),
    S.lock("Some Mage", 59, { filename = "MAGE", classStr = "Mage" }),
    S.lock("Gnomish Lock", 59, { raceStr = "Gnome" }),
  }
  SlashCmdList.DREADSTEEDERS("scan")
  S.serve()
  S.now = S.now + 61
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")
  S.serve()
  local realm = DS.realm()
  check(realm.locks["Rando Lock"] ~= nil, "a random 59 warlock is found by our own scan")
  check(realm.locks["Gnomish Lock"] ~= nil, "every race found")
  check(realm.locks["Other Lock"] ~= nil, "the 60 found")
  eq(realm.locks["Low Lock"], nil, "57 is below the default watch level")
  eq(realm.locks["Some Mage"], nil, "mages not recorded")
  eq(DS.scan.last.other, 0, "the server only returned warlocks")
  eq(realm.locks["Rando Lock"].src, "scan", "source = our scan")
end

-- ================================================================ saved watch level migrates
do
  local S, DS = boot({ settings = { watchMin = 57, interval = 60 } })
  login(S)
  eq(DS.db.settings.watchMin, 59, "v0.1.0 default 57 moves to 59")
  eq(DS.db.version, 3, "db version 3")
  local S2, DS2 = boot({ version = 2, settings = { watchMin = 57 } })
  login(S2)
  eq(DS2.db.settings.watchMin, 57, "a 57 chosen after v0.2.0 is kept")
  local realm = DS.realm()
  DS.store.observe(realm, { watchMin = 57 }, { name = "Old 57", level = 57 }, S.now)
  DS.store.observe(realm, DS.db.settings, { name = "Now 59", level = 59 }, S.now)
  eq(#DS.store.list(realm, "watching", DS.db.settings), 1, "watching tab hides levels under the watch level")
  eq(#DS.store.list(realm, "watching"), 2, "but the record is kept")
end

-- ================================================================ zone cycle
do
  local S, DS = boot(nil)
  login(S)
  local realm = DS.realm()
  local function click(rows, total)
    S.now = S.now + 6
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    local text = S.whoSent[#S.whoSent].text
    S.whoReply(rows or {}, total)
    return text
  end
  local zones = DS.scan.zoneList(realm, S.now)
  local has = {}
  for _, z in ipairs(zones) do has[z] = true end
  check(has["Ironforge"] and has["Stormwind City"], "own faction's cities in the cycle")
  check(not has["Orgrimmar"], "other faction's cities left out")
  check(has["Burning Steppes"] and has["Eastern Plaguelands"], "high-level zones seeded")
  local sorted = true
  for i = 2, #zones do if zones[i - 1] > zones[i] then sorted = false end end
  check(sorted, "zones in name order")

  -- broad pass, then each zone at 60 and at 59, then the broad pass again
  local lock = { S.lock("Someone Here", 59) }
  local want = { 'c-"Warlock" 60', 'c-"Warlock" 59' }
  for _, z in ipairs(zones) do
    want[#want + 1] = 'c-"Warlock" 60 z-"' .. z .. '"'
    want[#want + 1] = 'c-"Warlock" 59 z-"' .. z .. '"'
  end
  want[#want + 1] = 'c-"Warlock" 60'
  want[#want + 1] = 'c-"Warlock" 59'
  local got = {}
  for i = 1, #want do got[i] = click(lock) end
  local same = true
  for i = 1, #want do if got[i] ~= want[i] then same = false print("  step " .. i .. ": " .. tostring(got[i]) .. " vs " .. want[i]) end end
  check(same, "cycle order: broad, then every zone at 60 and 59, then broad again")
  check(DS.scan.last.q.zone == nil, "back on the broad pass")

  -- the tooltip line describes the cycle
  local _, n, nz = DS.scan.peek(realm, DS.db.settings, S.now)
  eq(nz, #zones, "peek reports the zone count")
  eq(n, 2 + 2 * #zones, "one cycle = broad pass + 2 per zone")
end

do
  local S, DS = boot(nil)
  login(S)
  local realm = DS.realm()
  local function click(rows, total)
    S.now = S.now + 6
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    local text = S.whoSent[#S.whoSent].text
    S.whoReply(rows or {}, total)
    return text
  end
  -- learning: 59-60 warlocks seen in a zone not on the seed list
  local before = #DS.scan.zoneList(realm, S.now)
  click({ S.lock("Isle Lock", 60, { area = "Forever Isle" }) })
  eq(#DS.scan.zoneList(realm, S.now), before, "one sighting is not enough to learn a zone")
  click({ S.lock("Isle Lock Two", 59, { area = "Forever Isle" }) })
  local learned = false
  for _, z in ipairs(DS.scan.zoneList(realm, S.now)) do if z == "Forever Isle" then learned = true end end
  check(learned, "a zone with 2 sightings joins the cycle")

  -- empty zones get skipped for a while
  local first = DS.scan.zoneList(realm, S.now)[1]
  eq(first, "Azshara", "first zone by name")
  eq(click(), 'c-"Warlock" 60 z-"Azshara"', "zone stage starts")
  eq(click(), 'c-"Warlock" 59 z-"Azshara"', "same zone at 59")
  eq(realm.zones["Azshara"].empty, 2, "two empty zone replies counted")
  -- walk back around to Azshara and keep it empty
  local guard = 0
  repeat
    local t = click({ S.lock("Busy Lock", 60, { area = "Felwood" }) })
    guard = guard + 1
  until t == 'c-"Warlock" 59' or guard > 100
  local t1 = click()
  eq(t1, 'c-"Warlock" 60 z-"Azshara"', "Azshara again next cycle")
  click()
  check(realm.zones["Azshara"].skipUntil ~= nil, "4 empty replies in a row skip the zone")
  local inCycle = false
  for _, z in ipairs(DS.scan.zoneList(realm, S.now)) do if z == "Azshara" then inCycle = true end end
  check(not inCycle, "skipped zone left the cycle")
  SlashCmdList.DREADSTEEDERS("debug")
  check(S.printedText():find("skipped, empty lately: Azshara", 1, true), "debug lists skipped zones")
  eq(click(), 'c-"Warlock" 60 z-"Blackrock Depths"', "cycle carries on with the next zone by name")
  inCycle = false
  for _, z in ipairs(DS.scan.zoneList(realm, S.now + 7 * HOUR)) do if z == "Azshara" then inCycle = true end end
  check(inCycle, "skipped zone comes back after 6h")
  check((realm.zones["Felwood"].empty or 0) == 0, "a zone with warlocks is never counted empty")

  -- a capped zone query splits by race within the zone
  local fifty = {}
  for i = 1, 50 do fifty[i] = S.lock("City Lock " .. i, 60, { area = "Blackrock Depths" }) end
  eq(click(), 'c-"Warlock" 59 z-"Blackrock Depths"', "59 in the zone")
  local q = DS.scan.query(60, 60, nil, "Ironforge")
  DS.scan.pending = { q = q, sentAt = S.now, tok = 999 }
  S.whoReply(fifty, 80)
  local kids = DS.scan.leaves(realm, DS.db.settings, S.now, "Ironforge")
  eq(kids[1].key, "60/r1/zIronforge", "capped zone query splits by race in the zone")
  eq(DS.scan.whoText(kids[1]), 'c-"Warlock" 60 r-"Human" z-"Ironforge"', "race + zone text")
end

-- ================================================================ batched name checks: the Fresh 60s feed
do
  local S, DS = boot(nil)
  login(S)
  local realm = DS.realm()
  local cfg = DS.db.settings

  -- name parts never cross the space, prefix mode only uses the first word's start
  local parts = DS.scan.nameParts("Nibbles Cogglebot", "contains")
  local spaced = false
  for _, p in ipairs(parts) do if p:find(" ", 1, true) then spaced = true end end
  check(not spaced, "no name part spans the space")
  local has = {}
  for _, p in ipairs(parts) do has[p] = true end
  check(has["ogg"] and has["ni"] and has["lebo"], "parts from both words, 2-4 letters")
  eq(table.concat(DS.scan.nameParts("Nibbles Cogglebot", "prefix"), ","), "ni,nib,nibb", "prefix mode: first word starts")

  -- 40 watched 59s an hour stale, 60 known 60s
  local syll = { "ka", "zor", "mel", "dra", "vin", "tok", "bel", "rux" }
  local watched = {}
  for i = 1, 40 do
    local nm = syll[(i % 8) + 1] .. syll[((i * 3) % 8) + 1] .. "lock " .. string.char(96 + (i % 26) + 1) .. "x" .. i
    watched[#watched + 1] = nm
    DS.store.observe(realm, cfg, { name = nm, level = 59 }, S.now - 3600)
  end
  for i = 1, 60 do DS.store.observe(realm, cfg, { name = syll[(i % 8) + 1] .. syll[((i * 5) % 8) + 1] .. "lock Six" .. i, level = 60 }, S.now - 3600) end
  local batch = DS.scan.watchBatch(realm, cfg, S.now)
  check(#batch <= cfg.checks, "batch fits in " .. cfg.checks .. " queries: " .. #batch)
  local covered = {}
  for _, q in ipairs(batch) do
    if q.sub then for _, nm in ipairs(q.covers) do covered[nm] = true end else covered[q.name] = true end
  end
  local n = 0
  for _ in pairs(covered) do n = n + 1 end
  eq(n, 40, "all 40 watched names covered by " .. #batch .. " queries")
  local maxCost = 0
  for _, q in ipairs(batch) do
    if q.sub then
      local c = 0
      for name, rec in pairs(realm.locks) do if rec.level >= 60 and name:lower():find(q.sub, 1, true) then c = c + 1 end end
      if c > maxCost then maxCost = c end
    end
  end
  check(maxCost <= DS.scan.SUB_LIMIT, "no query expected to return more than 30 known 60s: " .. maxCost)
  check(batch[1].sub and #batch[1].covers >= 5, "first query covers many names: " .. tostring(batch[1].label))
  eq(DS.scan.whoText(batch[1]), 'c-"Warlock" 60 n-"' .. batch[1].sub .. '"', "batch query text")

  -- end to end through the simulated server: one watched 59 has dinged
  local dinger = batch[1].covers[2]
  S.population = {}
  for _, nm in ipairs(watched) do S.population[#S.population + 1] = S.lock(nm, nm == dinger and 60 or 59) end
  local function click()
    S.now = S.now + 6
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    S.serve()
    return S.whoSent[#S.whoSent].text
  end
  S.population0 = S.population
  S.population = {}            -- the broad pass sees nobody (everyone out of view)
  click() click()
  S.population = S.population0
  local p = DS.scan.progress(realm, cfg, S.now)
  eq(p.stage, "watch", "name checks after the broad pass")
  eq(p.text, "name check 1 of " .. #DS.scan.batch, "progress counts the batch")
  local sent = click()
  check(sent:find(' 60 n-"', 1, true), "batch query sent: " .. sent)
  eq(realm.locks[dinger].status, "fresh", "the watched 59 now at 60 is Fresh")
  check(S.printedText():find(dinger .. "|r just hit 60", 1, true), "and announced")
  eq(DS.scan.last.covered, #DS.scan.batch[1].covers, "every covered name marked checked")
  eq(DS.scan.last.dinged, 1, "one ding in that batch")
  eq(realm.locks[batch[1].covers[1]].checkedAt, S.now, "covered names get checkedAt")
  local q2 = DS.scan.batch[2]
  eq(DS.scan.nextQuery(realm, cfg, S.now, false).key, q2.key, "batch held in order inside the stage")

  -- the status band
  SlashCmdList.DREADSTEEDERS("")
  local f = DreadsteedersFrame
  check(f.status2:GetText():find("checked, 1 now 60", 1, true), "last line: checked + dings: " .. tostring(f.status2:GetText()))
  check(f.statusRight:GetText():find("gap 3s (auto)", 1, true), "band shows the gap: " .. tostring(f.statusRight:GetText()))
  check(DreadsteedersScanButton.sub:GetText():find("next: name check 2 of", 1, true), "floating button: " .. tostring(DreadsteedersScanButton.sub:GetText()))

  -- a capped part is not trusted: names stay due, part benched
  local q = DS.scan.subQuery("zz", { watched[5] })
  DS.scan.pending = { q = q, sentAt = S.now, tok = 500 }
  local fifty = {}
  for i = 1, 50 do fifty[i] = S.lock("Zz Filler" .. i, 60) end
  local before = realm.locks[watched[5]].checkedAt
  S.whoReply(fifty, 70)
  eq(realm.locks[watched[5]].checkedAt, before, "capped part: names not marked checked")
  check(realm.subBad.zz ~= nil, "capped part benched")
  local reuse = false
  for _, bq in ipairs(DS.scan.watchBatch(realm, cfg, S.now + 3600)) do if bq.sub == "zz" then reuse = true end end
  check(not reuse, "benched part not reused")

  -- leftovers get a full-name check
  local S2, DS2 = boot(nil)
  login(S2)
  local r2 = DS2.realm()
  DS2.store.observe(r2, DS2.db.settings, { name = "Qj", level = 59 }, S2.now - 3600)
  for i = 1, 40 do DS2.store.observe(r2, DS2.db.settings, { name = "Qj" .. i, level = 60 }, S2.now - 3600) end
  local b2 = DS2.scan.watchBatch(r2, DS2.db.settings, S2.now)
  eq(b2[1] and b2[1].name, "Qj", "no affordable part: full-name check")
  eq(DS2.scan.whoText(b2[1]), 'c-"Warlock" n-"Qj"', "full-name text")
  SlashCmdList.DREADSTEEDERS("match prefix")
  eq(DS2.db.settings.nameMatch, "prefix", "/ds match prefix")
  SlashCmdList.DREADSTEEDERS("match nonsense")
  eq(DS2.db.settings.nameMatch, "prefix", "bad match mode refused")
  SlashCmdList.DREADSTEEDERS("checks 0")
  eq(#DS2.scan.watchBatch(r2, DS2.db.settings, S2.now), 0, "checks 0 turns name checks off")
  local nq = DS2.scan.nextQuery(r2, DS2.db.settings, S2.now, false)
  check(nq ~= nil and nq.sub == nil, "an empty stage is skipped, not a dead end")
end

-- ================================================================ adaptive gap
do
  local S, DS = boot(nil)
  login(S)
  eq(DS.scan.gap(), 3, "auto gap starts at 3s")
  SlashCmdList.DREADSTEEDERS("scan")
  S.runAfter()                 -- no reply: the timeout runs
  eq(DS.scan.gap(), 4, "a timeout adds 1s")
  eq(DS.realm().meta.timeouts, 1, "timeout counted")
  -- the slow reply arrives within 10s: still ours, not a typed /who
  S.now = S.now + 7
  S.whoReply({ S.lock("Slow Lock", 59) })
  eq(DS.realm().locks["Slow Lock"].src, "scan", "late reply counted as our scan")
  eq(DS.scan.last.latency, 7, "latency recorded")
  -- 30 good replies step it back down, floor 2
  for _ = 1, 30 do
    S.now = S.now + 10
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    S.whoReply({})
  end
  eq(DS.scan.gap(), 3, "30 replies in a row: 1s less")
  for _ = 1, 90 do
    S.now = S.now + 10
    S.runAfter()
    SlashCmdList.DREADSTEEDERS("scan")
    S.whoReply({})
  end
  eq(DS.scan.gap(), 2, "never below 2s")
  -- a click inside the gap does nothing
  S.now = S.now + 10
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")
  local sends = #S.whoSent
  S.whoReply({})
  S.now = S.now + 1
  SlashCmdList.DREADSTEEDERS("scan")
  eq(#S.whoSent, sends, "no send 1s after the last one")
  S.now = S.now + 1
  SlashCmdList.DREADSTEEDERS("scan")
  eq(#S.whoSent, sends + 1, "sends once the 2s gap is over")
  S.whoReply({})
  -- fixed gap
  SlashCmdList.DREADSTEEDERS("gap 5")
  eq(DS.scan.gap(), 5, "/ds gap 5 fixes it")
  S.now = S.now + 6
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")
  S.runAfter()
  eq(DS.scan.gap(), 5, "a fixed gap ignores timeouts")
  SlashCmdList.DREADSTEEDERS("gap 1")
  eq(DS.scan.gap(), 5, "gap under 2 refused")
  SlashCmdList.DREADSTEEDERS("gap auto")
  eq(DS.scan.gapIsAuto(), true, "/ds gap auto")
  SlashCmdList.DREADSTEEDERS("stats")
  check(S.printedText():find("gap 2s (auto)", 1, true), "stats show the gap: ")
  check(S.printedText():find("avg reply", 1, true), "stats show reply time")
  -- a typed /who after a timeout is not taken for ours
  S.now = S.now + 10
  S.runAfter()
  SlashCmdList.DREADSTEEDERS("scan")
  S.runAfter()
  C_FriendList.SendWho("Felwood", 2)
  S.whoReply({ S.lock("Typed After", 59) })
  eq(DS.realm().locks["Typed After"].src, "who", "a typed /who clears the late window")
end

-- ================================================================ migration v3
do
  local S, DS = boot({ version = 2, settings = { checks = 5, watchMin = 59 } })
  login(S)
  eq(DS.db.settings.checks, 8, "v0.4.0 default checks 5 moves to 8")
  eq(DS.db.settings.nameMatch, "contains", "match mode default")
end

-- ================================================================ look (flat Dracula style)
do
  local S, DS = boot(nil)
  login(S)
  local C = DS.ui.C
  local function same(c1, c2) return c1 and c2 and math.abs(c1[1] - c2[1]) < 0.01 and math.abs(c1[2] - c2[2]) < 0.01 and math.abs(c1[3] - c2[3]) < 0.01 end
  local b = DreadsteedersScanButton
  check(same(rawget(b.bg, "_color"), C.purple), "armed scan button is purple")
  check(same(rawget(b.label, "_tc"), C.bg), "with dark text")
  eq(b.glow:IsShown(), true, "and a soft pulse")
  SlashCmdList.DREADSTEEDERS("scan")
  check(same(rawget(b.bg, "_color"), C.dim), "scanning: dimmed")
  check(same(rawget(b.label, "_tc"), C.comment), "with muted text")
  eq(b.glow:IsShown(), false, "no pulse while scanning")
  S.whoReply({ S.lock("Look Lock", 59) })
  S.now = S.now + 10
  DS.ui.refreshButton()
  check(same(rawget(b.bg, "_color"), C.line), "ready but not armed: neutral")
  eq(b.pill:IsShown(), false, "no badge pill with nothing new")
  SlashCmdList.DREADSTEEDERS("inject 60 Look Lock")
  eq(b.pill:IsShown(), true, "badge pill for a fresh 60")
  eq(b.badge:GetText(), "1 new", "badge text")

  SlashCmdList.DREADSTEEDERS("")
  local f = DreadsteedersFrame
  eq(f.Tabs[1].under:IsShown(), true, "selected tab underlined")
  eq(f.Tabs[2].under:IsShown(), false, "others not")
  eq(f.Tabs[1].count:GetText(), "1", "fresh tab count")
  eq(f.Tabs[3].count:GetText(), "1", "all 60s tab count")
  check(same(rawget(f.Tabs[1].label, "_tc"), C.fg), "selected tab text bright")
  check(same(rawget(f.Tabs[2].label, "_tc"), C.comment), "other tab text muted")
  check(same(rawget(f.rows[1].cells[5], "_tc"), C.green), "fresh ding text green")
  check(same(rawget(f.rows[1].cells[3], "_tc"), C.purple), "level 60 purple")
  check(f.chip.label:GetText():find("^ANY ZONE %d/%d$") ~= nil, "stage chip: " .. tostring(f.chip.label:GetText()))
  check(same(rawget(f.chip.bg, "_color"), C.cyan), "broad pass chip cyan")
  check(f.barFill:GetWidth() >= 1, "progress bar drawn")
  DS.ui.selectTab(2)
  eq(f.Tabs[2].under:IsShown(), true, "underline follows the tab")
  check(same(rawget(f.Tabs[1].label, "_tc"), C.comment), "old tab muted again")
  f.close:GetScript("OnClick")()
  eq(f:IsShown(), false, "close button hides the window")
end

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
