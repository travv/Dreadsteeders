# Dreadsteeders

A WoW: Forever addon that finds warlocks who just reached level 60. It keeps a saved database of warlocks seen at 59 (watch level setting, 57-59; from /who scans and from units you see) and flags them when a later sighting shows them at 60. Public repo, github.com/travv/Dreadsteeders.

## Red lines
- Read-only. The only thing the addon sends is a /who, and only from a hardware event: the scan button's OnClick (mouse or the CLICK key binding) or the typed `/ds scan` (`/dread` is an alias). `C_FriendList.SendWho` is `HasRestrictions` on Forever, so a timer cannot send it anyway; the 60s ticker only ARMS the next scan.
- Never add: chat sends, whispers, invites, addon messages, mail, `SetPropagateKeyboardInput` or any keypress piggyback, macros, or a timer path to `DS.cmd.scan` / `DS.scan.fire` / `SendWho`.
- `tests/test_addon.py` RedLines enforces this (banned names, exactly one `SendWho` inside `M.fire`, callers of `DS.cmd.scan` limited to OnClick and the slash branch, no timer reaching a scan). Extend it, don't loosen it.
- Row clicks put `/who Name` in the chat box; the player presses Enter. Keep it that way.
- Public repo: no personal details, and no real player names in code, docs or test fixtures (use made-up two-word names).

## Forever facts (checked against Blizzard's Forever source in tests/fixtures/forever_api/)
- Modern API, `## Interface: 16001`. Check every new name against `tests/fixtures/forever_api/` (ApiContract does this).
- **Send plain /who text only: `SendWho('c-"Warlock" 59 r-"Human"', origin)`.** The optional `{ classIDs, raceIDs }` filters table is an EXCLUDE list on Forever (Blizzard's Who window sends the UNchecked classes). v0.1.0 sent `classIDs = {9}` and got everyone but warlocks. The class name comes from `GetClassInfo` and the tags from `WHO_TAG_CLASS` / `WHO_TAG_RACE`, so it works on any locale. Tests enforce two arguments, and the stub server applies the exclude semantics.
- `GetNumWhoResults()` returns `numWhos, totalCount`; `totalCount > numWhos` means the 50 cap was hit. Capped queries split: range -> single levels -> one per race.
- Scan cycle: the broad pass (60, then the watch level), then `@watch` name checks: a greedy set cover of name parts (`c-"Warlock" 60 n-"ogg"`, at most `SUB_LIMIT` known 60s each, up to `checks` queries, batch frozen on entering the stage), then each zone from `M.zoneList` (seeds + own-faction cities + zones learned from 59-60 warlock rows, sorted by name, empty zones skipped 6h), at 60 and then 59. Position is kept by stage key (zone name), not by index, so learning or skipping a zone doesn't scramble the cycle.
- The Who list on Forever is `LFGWhoListFrame` (tab 3 of the vanilla-style LFG window, load-on-demand). It calls `ShowUIPanel` on every `WHO_LIST_UPDATE`, so our own query unregisters it and re-registers on the next frame (or on timeout, or when someone else sends a /who).
- Forever names can be two words ("First Last"). Never split names on spaces. Own-realm suffix is stripped, other realms keep theirs.
- The /who gap is measured (`M.gap()`, auto 3s, +1 per timeout, -1 per 30 replies, 2-8), not a constant.
- Combat log is restricted on Forever. Don't build on CLEU.
- New addon folders need a full client restart; `/reload` only re-reads existing files.
- SavedVariables are written at reload/logout. Read-back was flaky in the beta, so confirm in game.

## Style
- Flat dark look (v0.6.0, Travis: "sleeker, not crazy glass"): solid Dracula panels (`#282a36` body, `#21222c` header/cards, `#44475a` 1px borders), purple `#bd93f9` as the one accent (armed Scan button, tab underline, level 60), Geist / Geist SemiBold / Geist Mono from `media/` (OFL). No Blizzard frame templates and no translucency. Hue meaning: green = fresh ding, orange = probably-new 60, cyan = 59 / broad pass, pink = name checks, purple = zones, comment `#6272a4` = secondary text. GameTooltip and the right-click menu stay stock.
- The stub returns a function for any missing field, so guard optional children with `type(x) == "table"`.
- Plain-English labels, a tooltip on every button, tab and column header, and an empty state per tab.
- No em-dashes (U+2014) anywhere, code comments included. US spelling. Times in Central Time.
- No libraries.

## Tests
`python3 -m unittest discover tests` (needs `luajit`). Scenarios live in `tests/lua/run.lua` against `tests/lua/stub.lua`.

## Releases
Bump `## Version:` in the TOC, commit, then `tools/release.sh X.Y.Z "notes"`. The script gates on tests and on the extracted zip. Never publish around it. Update `STATUS.md` every session.
