-- The fake game's class colours, for the Settings page's tests (the Characters panel's class colours, UI-51); its text
-- settings (the setup check, OTHER-16) are fakefarm.lua's fake.cvars through C_CVar.GetCVar and SetCVar, kept as they are.
-- Loaded after fakegame.lua; it adds to the fake and never changes what the other fakes' tests rely on.
if not C_CVar.GetCVar then
    C_CVar.GetCVar = function(k) local v = fake.cvars[k]; if v == nil then return nil end return tostring(v) end
end
if not C_CVar.SetCVar then C_CVar.SetCVar = function(k, v) fake.cvars[k] = tostring(v) end end
RAID_CLASS_COLORS = {MAGE = {r = 0.25, g = 0.78, b = 0.92}, HUNTER = {r = 0.67, g = 0.83, b = 0.45},
                     ROGUE = {r = 1, g = 0.96, b = 0.41}, WARRIOR = {r = 0.78, g = 0.61, b = 0.43}}
