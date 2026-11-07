local mod_path = ...
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")

portable_case.start()
storage_take.start()
if CLIENT then
   local menu_prototype = require("limanchel.advance_storage_system.menu_prototype.menu_prototype")
   menu_prototype.start(mod_path)
end
