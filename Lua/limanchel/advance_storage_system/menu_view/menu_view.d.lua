---@meta

---@class menu_view.View
---@field frame Barotrauma.GUIFrame
---@field search Barotrauma.GUITextBox
---@field search_hint Barotrauma.GUITextBlock
---@field list Barotrauma.GUIListBox
---@field capacity Barotrauma.GUITextBlock
---@field quantities table<string, string>
---@field on_take (fun(key: string, quantity: integer))?
---@field icons table<string, Barotrauma.Sprite>
---@field dialogs table<string, Barotrauma.GUIFrame>
---@field foreground string?
---@field compact boolean
---@field row_height integer
---@field mode integer
---@field propagate boolean
---@field filter_icon Barotrauma.GUIImage
---@field down_icon Barotrauma.GUIImage

---@class menu_view.Module
---@field load_icons fun(path: string): table<string, Barotrauma.Sprite> Загружает пиктограммы.
---@field new fun(parent: Barotrauma.RectTransform, width: integer, icons: table<string, Barotrauma.Sprite>): menu_view.View Создаёт интерфейс.
---@field add_row fun(view: menu_view.View, row: menu_prototype.Row) Добавляет строку предмета.
---@field draw fun(view: menu_view.View) Регистрирует видимые элементы на текущем кадре.
---@field close fun(view: menu_view.View) Закрывает интерфейс и его окна.
local menu_view = {}

return menu_view
