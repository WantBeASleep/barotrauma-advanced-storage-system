-- Проверка загрузки мода и изоляции профиля; поведение хранилищ проверяется отдельно.
local console = LuaUserData.CreateStatic("Barotrauma.DebugConsole")
local packages = LuaUserData.CreateStatic("Barotrauma.ContentPackageManager")
local game_settings = LuaUserData.CreateStatic("Barotrauma.GameSettings")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")
local menu_prototype = require("limanchel.advance_storage_system.menu_prototype.menu_prototype")
local names = {}
local found_mod = false
-- require возвращает модуль и после ошибки его start: проверяем также ошибки autorun.
for message in console.Messages do
   local text = tostring(message.Text)
   assert(
      not (text:find("advance_storage_system", 1, true) and text:find(".lua:", 1, true)),
      "Ошибка выполнения мода: " .. text
   )
end
for package in packages.EnabledPackages.Regular do
   names[#names + 1] = tostring(package.Name)
   if tostring(package.Name) == "DEV-ass-project" then
      found_mod = true
   end
end
assert(#names == 2 and found_mod, "Ожидались только LuaCs и DEV-ass-project")
assert(
   type(portable_case.is_case) == "function",
   "Модуль переносного кейса не загружен"
)
assert(type(storage_take.start) == "function", "Модуль выдачи предметов не загружен")
assert(type(menu_prototype.start) == "function", "Модуль меню не загружен")
assert(
   string.find(Game.SaveFolder, "/barotrauma-harness/", 1, true)
      or string.find(Game.SaveFolder, "\\barotrauma-harness\\", 1, true),
   "Профиль не изолирован"
)
console.IsOpen = false
local marker = tostring(game_settings.CurrentConfig.Language) .. ":" .. Game.SaveFolder
File.Write(Game.SaveFolder .. "/ModFiles/harness-marker.txt", marker)
return {
   language = tostring(game_settings.CurrentConfig.Language),
   packages = names,
   save_folder = Game.SaveFolder,
   modules_loaded = true,
   marker = marker,
}
