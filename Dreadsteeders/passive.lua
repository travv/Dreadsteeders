-- Dreadsteeders: free sightings. Warlocks you mouse over, target, see on a nameplate, group with
-- or share a guild with are recorded without spending a /who.
local _, DS = ...
local M = {}
DS.passive = M

-- Returns an observation table for a same-faction warlock unit, or nil.
function M.fromUnit(unit)
  if not UnitIsPlayer(unit) or UnitIsUnit(unit, "player") then return nil end
  if UnitClassBase(unit) ~= "WARLOCK" then return nil end
  if UnitFactionGroup(unit) ~= UnitFactionGroup("player") then return nil end
  local level = UnitLevel(unit)
  if not level or level <= 0 then return nil end
  local name, realm = UnitName(unit)
  if not name then return nil end
  if realm and realm ~= "" then name = name .. "-" .. realm end
  return {
    name = DS.scan.normName(name), level = level, race = UnitRace(unit),
    guild = GetGuildInfo(unit) or "", zone = GetZoneText(), src = "seen",
  }
end

function M.unit(unit)
  local obs = M.fromUnit(unit)
  if obs then DS.record(obs) end
end

function M.group()
  local n = GetNumGroupMembers()
  if n == 0 then return end
  local prefix = IsInRaid() and "raid" or "party"
  local count = IsInRaid() and n or (n - 1)
  for i = 1, count do M.unit(prefix .. i) end
end

-- Online guild members only: an offline line can be days old.
function M.guild()
  local guild = GetGuildInfo("player")
  if not guild then return end
  for i = 1, GetNumGuildMembers() do
    local name, _, _, level, _, zone, _, _, online, _, class = GetGuildRosterInfo(i)
    if name and online and class == "WARLOCK" then
      DS.record({ name = DS.scan.normName(name), level = level, guild = guild, zone = zone, src = "guild" })
    end
  end
end
