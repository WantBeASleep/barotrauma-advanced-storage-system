local mod_path = ...
if CLIENT then
   local menu_prototype = require("limanchel.advance_storage_system.menu_prototype.menu_prototype")
   menu_prototype.start(mod_path)
end
