-- Запускается после quickstart в новом процессе того же стенда.
local favorites = require("limanchel.advance_storage_system.favorites.favorites")
local model, err = favorites.open()
assert(model, tostring(err))
local entries = model:list()
assert(
   #entries == 2 and model:is_favorite("steel") and model:is_favorite("cargoscooter"),
   "После перезапуска изменился итоговый список избранного"
)
assert(
   not model:is_favorite("handheldstatusmonitor"),
   "Удаление из избранного не пережило перезапуск"
)
return { restart = true, entries = entries, save_folder = Game.SaveFolder }
