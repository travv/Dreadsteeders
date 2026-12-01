# Forever API cache

These files are DATA. The tests read them as text and never run them.

- `GlobalAPI.lua.txt`, `FrameXML.lua.txt`, `Events.lua.txt`: copied from GrindClock, originally the `forever` branch of Ketho/BlizzardInterfaceResources (fetched 2026-10-27).
- `FriendListDocumentation.lua.txt` and `WhoList.lua.txt`: Gethe/wow-ui-source commit ca8368f2 (the Forever client), fetched 2026-12-01:
  - `Interface/AddOns/Blizzard_APIDocumentationGenerated/FriendListDocumentation.lua`
  - `Interface/AddOns/Blizzard_GroupFinder_VanillaStyle/Mainline/WhoList.lua`

What the addon relies on from them:
- `C_FriendList.SendWho(filter, origin, filters)` is `HasRestrictions` (needs a hardware event). `filters` = `{ classIDs, raceIDs, uiMapIDs }`.
- `WhoInfo` fields: `fullName, fullGuildName, level, raceStr, classStr, area, filename`.
- `MAX_WHOS_FROM_SERVER = 50`. `GetNumWhoResults()` returns `numWhos, totalCount`, so `totalCount > numWhos` means the query hit the cap.
- On Forever the Who list is `LFGWhoListFrame` (tab 3 of `LFGParentFrame`, load-on-demand). It registers `WHO_LIST_UPDATE` and calls `ShowUIPanel(LFGParentFrame)` on every result, and it sets `SetWhoToUi(true)` only while shown.
