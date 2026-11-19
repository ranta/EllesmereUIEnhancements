-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Init
--  Personal enhancements to EllesmereUI, one folder per feature:
--    DualChat/  right chat panel + data bars (was the EllesmereUIDualChat addon)
--    Bags/      EllesmereUI Bags tweaks (merge the reagent bag, bank grouped by
--               main category only)
--    Tooltip/   unit tooltips grow wider instead of taller for long lines
--    Nameplates/ the target's nameplate drawn above chat and other windows
--  Each feature adds its options module to ns.optionModules; Options.lua
--  (loaded last) registers them all as one EllesmereUI plugin.
-------------------------------------------------------------------------------
local _, ns = ...
ns.optionModules = {}
