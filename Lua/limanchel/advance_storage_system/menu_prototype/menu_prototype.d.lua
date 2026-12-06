---@meta

---@class menu_prototype.Row
---@field key string
---@field item Barotrauma.Item
---@field name string
---@field sort_name string
---@field favorite boolean
---@field count integer
---@field condition integer? Процент, когда штатный слот показывает собственное состояние.
---@field quality integer
---@field slots (Barotrauma.Item|false)[]
---@field slots_key string

---@class menu_prototype.Preferences
---@field is_favorite fun(id: string): boolean
---@field list_favorites fun(): string[]
---@field set_favorite fun(id: string, enabled: boolean)

---@class menu_prototype.Module
---@field start fun(mod_path: string) Подключает клиентский прототип к интерфейсу ванильных шкафов.
local menu_prototype = {}

return menu_prototype
