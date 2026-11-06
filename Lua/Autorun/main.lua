local mod_path = ...
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")

portable_case.start()
if CLIENT then
   local menu_prototype = require("limanchel.advance_storage_system.menu_prototype.menu_prototype")
   menu_prototype.start(mod_path)
end
