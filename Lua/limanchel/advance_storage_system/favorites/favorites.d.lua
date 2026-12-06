---@meta limanchel.advance_storage_system.favorites.favorites

---Личный список типов предметов одного клиента.
---@class favorites.Model
---@field private entries table<string, true>
---@field is_favorite fun(self: favorites.Model, id: string): boolean Проверяет принадлежность идентификатора списку.
---@field list fun(self: favorites.Model): string[] Возвращает независимый массив идентификаторов, отсортированный по возрастанию.
---@field set_favorite fun(self: favorites.Model, id: string, enabled: boolean): true?, goerrors.Error? Сохраняет изменение на диске. При сбое оставляет прежний список и возвращает ошибку.

---Клиентская модель личного избранного. Идентификатор передаётся строкой из ItemPrefab.Identifier.
---@class favorites.Lib
---@field open fun(): favorites.Model?, goerrors.Error? Загружает локальный список. Отсутствующий файл даёт пустой список, ошибка чтения или формата возвращается вызывающему коду.
local favorites = {}

return favorites
