---@meta limanchel.advance_storage_system.favorites.local_store

---Локальное хранение личного избранного через API File LuaCs.
---@class favorites.LocalStore
---@field load fun(): table<string, true>?, goerrors.Error? Загружает множество по идентификаторам.
---@field save fun(ids: string[]): true?, goerrors.Error? Записывает список идентификаторов.
local local_store = {}

return local_store
