---@meta

---@class menu_prototype.Row
---@field key string
---@field item Barotrauma.Item
---@field name string
---@field count integer
---@field condition integer? Процент, когда штатный слот показывает собственное состояние.
---@field quality integer
---@field slots (Barotrauma.Item|false)[]
---@field slots_key string

---@class menu_prototype.Module
---@field start fun(mod_path: string) Подключает клиентский прототип к интерфейсу ванильных шкафов.
local menu_prototype = {}

return menu_prototype
