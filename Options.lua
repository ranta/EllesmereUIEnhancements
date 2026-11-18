-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Options: registers the feature modules collected
--  in ns.optionModules as one "Enhancements" section in the EllesmereUI panel.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if EUI_CLIENT_BLOCKED or not (EUI and EUI.RegisterPlugin) then return end
if #ns.optionModules == 0 then return end

EUI.RegisterPlugin(ADDON_NAME, {
    label = "Enhancements",
    modules = ns.optionModules,
})
