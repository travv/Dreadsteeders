"""Checks for Dreadsteeders.

    python3 -m unittest discover tests -v

1. The luajit scenario tests in tests/lua/run.lua pass, and every file compiles.
2. API contract: every WoW API the addon calls, and every event it registers, exists in the
   cached Forever API (tests/fixtures/forever_api/). The /who facts the design rests on are
   checked against Blizzard's own Forever source.
3. Red lines (CLAUDE.md): read-only. The only thing the addon sends is a /who, and only from a
   click, key binding or typed slash command. No chat, whispers, invites or keypress piggyback.
4. The TOC loads every .lua file, core.lua last; no em-dash anywhere we write.
"""

import re
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ADDON = REPO / "Dreadsteeders"
CACHE = REPO / "tests" / "fixtures" / "forever_api"
EMDASH = "\u2014"

LUA_BUILTINS = {"assert", "error", "ipairs", "pairs", "pcall", "print", "select", "setmetatable",
                "tonumber", "tostring", "type", "unpack", "next", "rawget", "rawset", "date", "time"}


def lua_without_comments(text):
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def lua_without_strings(text):
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', text)


def names_in(cache_file):
    return set(re.findall(r'"([A-Za-z_][\w.]*)"', (CACHE / cache_file).read_text()))


def our_lua():
    return sorted(ADDON.glob("*.lua"))


def code_of(path):
    return lua_without_strings(lua_without_comments(path.read_text()))


def function_bodies(code):
    """Map 'function NAME(' headers to their body text (up to the next top-level function)."""
    out = {}
    parts = re.split(r"(?m)^(?=function |local function )", code)
    for p in parts:
        m = re.match(r"(?:local )?function ([\w.:]+)\s*\(", p)
        if m:
            out[m.group(1)] = p
    return out


class LuaTests(unittest.TestCase):
    def setUp(self):
        self.luajit = shutil.which("luajit")
        if not self.luajit:
            self.skipTest("luajit not installed (brew install luajit)")

    def test_scenarios(self):
        r = subprocess.run([self.luajit, str(REPO / "tests" / "lua" / "run.lua")],
                           env={"ADDON_DIR": str(ADDON), "PATH": "/usr/bin:/bin"},
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn(" 0 failed", r.stdout)

    def test_every_file_compiles(self):
        for f in our_lua():
            r = subprocess.run([self.luajit, "-bl", str(f)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, f"{f.name}: {r.stderr}")


class ApiContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.api = names_in("GlobalAPI.lua.txt") | names_in("FrameXML.lua.txt")
        cls.events = names_in("Events.lua.txt")
        cls.code = {f.name: code_of(f) for f in our_lua()}

    def test_global_calls_exist_on_forever(self):
        missing = set()
        for name, code in self.code.items():
            defined = set(re.findall(r"\bfunction\s+([A-Za-z_]\w*)\s*\(", code))
            defined |= set(re.findall(r"\blocal\s+([A-Za-z_]\w*)\s*=", code))
            for call in re.findall(r"(?<![\w.:])([A-Z]\w*)\s*\(", code):
                if call in LUA_BUILTINS or call in defined:
                    continue
                if call not in self.api:
                    missing.add(f"{name}: {call}")
            for ns_call in re.findall(r"\b((?:C_\w+|\w+Util)\.\w+)\s*\(", code):
                if ns_call not in self.api:
                    missing.add(f"{name}: {ns_call}")
            if "hooksecurefunc(" in code and "hooksecurefunc" not in self.api:
                missing.add(f"{name}: hooksecurefunc")
        self.assertEqual(sorted(missing), [], "not in the Forever API cache")

    def test_events_exist_on_forever(self):
        events = set(re.findall(r"\bhandlers\.([A-Z_]+)\b", self.code["core.lua"]))
        self.assertTrue({"WHO_LIST_UPDATE", "ADDON_LOADED", "PLAYER_LOGIN"} <= events)
        self.assertEqual(sorted(e for e in events if e not in self.events), [])

    def test_who_facts_from_forever_source(self):
        doc = (CACHE / "FriendListDocumentation.lua.txt").read_text()
        send = doc[doc.index('Name = "SendWho"'):]
        send = send[:send.index("},\n\t\t{")]
        self.assertIn("HasRestrictions = true", send, "SendWho needs a hardware event")
        self.assertIn('Name = "filters", Type = "SendWhoFilters"', send)
        filters = doc[doc.index('Name = "SendWhoFilters"'):doc.index('Name = "WhoFilter"')]
        for field in ("classIDs", "raceIDs", "uiMapIDs"):
            self.assertIn(f'Name = "{field}"', filters)
        info = doc[doc.index('Name = "WhoInfo"'):]
        info = info[:info.index("},\n\t},")]
        scan = (ADDON / "scan.lua").read_text()
        for field in re.findall(r"\binfo\.(\w+)", scan):
            self.assertIn(f'Name = "{field}"', info, f"WhoInfo has no field {field}")
        who = (CACHE / "WhoList.lua.txt").read_text()
        self.assertIn("MAX_WHOS_FROM_SERVER = 50", who)
        self.assertIn('self:RegisterEvent("WHO_LIST_UPDATE")', who)
        self.assertIn("ShowUIPanel(LFGParentFrame)", who, "the Who window pops itself open on results")
        # The structured filters are an EXCLUDE list: the Who window sends the UNchecked classes.
        self.assertIn("return not LFGWhoListFilterUtil.classesFiltered[classID];", who)
        self.assertIn("for classID in pairs(LFGWhoListFilterUtil.classesFiltered) do", who)
        enum = (CACHE / "LuaEnum.lua.txt").read_text()
        self.assertRegex(enum, r"SocialWhoOrigin = \{[^}]*Social = 1")

    def test_names_this_design_depends_on(self):
        for n in ("C_FriendList.SendWho", "C_FriendList.GetNumWhoResults", "C_FriendList.GetWhoInfo",
                  "C_FriendList.SetWhoToUi", "C_FriendList.GetWhoRaceFilters", "GetClassInfo",
                  "UnitClassBase", "GetGuildRosterInfo", "C_Timer.NewTicker", "C_Timer.After",
                  "MenuUtil.CreateContextMenu", "ChatFrameUtil.OpenChat", "C_CVar.GetCVarBool"):
            self.assertIn(n, self.api, n)


class RedLines(unittest.TestCase):
    BANNED = ["SendChatMessage", "C_ChatInfo", "C_BattleNet.SendWhisper", "C_Club.SendMessage",
              "SendAddonMessage", "InviteUnit", "C_PartyInfo", "SetPropagateKeyboardInput",
              "EnableKeyboard", "OnKeyDown", "RunMacro", "CastSpell", "TargetUnit", "UseAction",
              ":Click(", "InteractUnit", "AcceptGroup", "C_ChatInfo.SendChatMessage",
              "ChatEdit_SendText", "ChatFrame_SendTell", "SendMail", "C_Mail"]

    def test_read_only(self):
        for f in our_lua():
            code = lua_without_comments(f.read_text())
            for b in self.BANNED:
                self.assertNotIn(b, code, f"{f.name} uses {b}")

    def test_sendwho_only_in_fire(self):
        hits = {f.name: len(re.findall(r"\bSendWho\s*\(", code_of(f))) for f in our_lua()}
        self.assertEqual({k: v for k, v in hits.items() if v}, {"scan.lua": 1})
        fire = function_bodies(code_of(ADDON / "scan.lua"))["M.fire"]
        self.assertIn("SendWho(", fire, "the one SendWho lives in M.fire")
        call = re.search(r"SendWho\(([^)]*)\)", fire).group(1)
        self.assertEqual(call.count(","), 1, "SendWho(text, origin) only: its filters table EXCLUDES classes on Forever")

    def test_fire_only_from_hardware_paths(self):
        """scan.fire runs only from DS.cmd.scan; DS.cmd.scan only from OnClick handlers and the slash command."""
        fire_callers = {}
        for f in our_lua():
            for fn, body in function_bodies(code_of(f)).items():
                if re.search(r"\bscan\.fire\s*\(", body):
                    fire_callers[f"{f.name}:{fn}"] = True
        self.assertEqual(sorted(fire_callers), ["core.lua:DS.cmd.scan"])
        for f in our_lua():
            code = lua_without_comments(f.read_text())
            for m in re.finditer(r"DS\.cmd\.scan\s*\(", code):
                before = code[:m.start()]
                line_start = before.rfind("\n") + 1
                stmt = code[line_start:m.end()]
                if stmt.lstrip().startswith("function "):
                    continue
                # Allowed: an OnClick script, or the slash dispatcher's 'scan' branch.
                ctx = code[max(0, m.start() - 240):m.start()]
                ok = 'SetScript("OnClick"' in ctx or 'elseif cmd == "scan" then' in stmt
                self.assertTrue(ok, f"{f.name}: DS.cmd.scan called outside a click or slash path: {stmt.strip()}")

    def test_timers_never_scan(self):
        for f in our_lua():
            code = lua_without_comments(f.read_text())
            for m in re.finditer(r"C_Timer\.(?:NewTicker|After|NewTimer)\s*\(", code):
                tail = code[m.end():m.end() + 200]
                self.assertNotRegex(tail.split("end)")[0], r"cmd\.scan|scan\.fire|SendWho",
                                    f"{f.name}: a timer reaches a scan")

    def test_no_emdash(self):
        paths = our_lua() + [ADDON / "Dreadsteeders.toc", ADDON / "Bindings.xml",
                             REPO / "README.md", REPO / "CLAUDE.md", REPO / "STATUS.md"]
        paths += list((REPO / "tests").rglob("*.py")) + list((REPO / "tests" / "lua").glob("*.lua"))
        paths += [REPO / "tools" / "release.sh"]
        for p in paths:
            if p.exists():
                self.assertNotIn(EMDASH, p.read_text(), str(p))

    def test_us_spelling(self):
        brit = re.compile(r"\b(colour|centre|organis|behaviour|favourite|recognis|analys(e|ing)|licence|catalogue)\w*", re.I)
        for p in our_lua() + [REPO / "README.md", REPO / "CLAUDE.md", REPO / "STATUS.md"]:
            if p.exists():
                self.assertIsNone(brit.search(p.read_text()), str(p))


class Manifest(unittest.TestCase):
    def test_toc(self):
        toc = (ADDON / "Dreadsteeders.toc").read_text()
        self.assertIn("## Interface: 16001", toc)
        self.assertIn("## SavedVariables: DreadsteedersDB", toc)
        self.assertRegex(toc, r"## Version: \d+\.\d+\.\d+")
        listed = re.findall(r"^(\w+\.lua)\s*$", toc, flags=re.M)
        self.assertEqual(sorted(listed), sorted(p.name for p in our_lua()))
        self.assertEqual(listed[0], "db.lua")
        self.assertEqual(listed[-1], "core.lua")

    def test_media_shipped(self):
        ui = (ADDON / "ui.lua").read_text()
        for n in ("Geist-Regular.ttf", "Geist-SemiBold.ttf", "GeistMono-Regular.ttf"):
            self.assertTrue((ADDON / "media" / n).stat().st_size > 10000, n)
            self.assertIn(f'"{n}"', ui, f"ui.lua references {n}")
        self.assertIn("SIL Open Font License", (ADDON / "media" / "OFL.txt").read_text())

    def test_binding_matches_button(self):
        xml = (ADDON / "Bindings.xml").read_text()
        self.assertIn('name="CLICK DreadsteedersScanButton:LeftButton"', xml)
        self.assertIn('category="ADDONS"', xml)
        self.assertIn('"DreadsteedersScanButton"', (ADDON / "ui.lua").read_text())
        self.assertIn('BINDING_NAME_CLICK DreadsteedersScanButton:LeftButton', (ADDON / "core.lua").read_text())


if __name__ == "__main__":
    unittest.main()
