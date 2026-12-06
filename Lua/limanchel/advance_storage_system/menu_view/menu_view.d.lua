---@meta

---@class menu_view.View
---@field frame Barotrauma.GUIFrame
---@field search Barotrauma.GUITextBox
---@field search_hint Barotrauma.GUITextBlock
---@field list Barotrauma.GUIListBox
---@field quantities table<string, string>
---@field row_controls table<string, {amount: Barotrauma.GUITextBox, commit: fun(): integer, background: Barotrauma.GUIFrame, border: Barotrauma.GUIFrame}>
---@field failures table<string, number>
---@field on_take (fun(key: string, quantity: integer))?
---@field is_favorite (fun(identifier: string): boolean)?
---@field list_favorites (fun(): string[])?
---@field set_favorite (fun(identifier: string, enabled: boolean))?
---@field update_favorites (fun())?
---@field on_categories_changed (fun())?
---@field matches_categories fun(prefab: Barotrauma.ItemPrefab): boolean
---@field icons table<string, Barotrauma.Sprite>
---@field dialogs table<string, Barotrauma.GUIFrame>
---@field foreground string?
---@field compact boolean Уменьшенные иконки и действия при ширине окна меньше 400 px.
---@field row_height integer Постоянная высота строки: 64 px.
---@field mode integer
---@field propagate boolean
---@field filter_icon Barotrauma.GUIImage
---@field down_icon Barotrauma.GUIImage

---@class menu_view.Module
---@field fold_name fun(text: string): string Приводит латинские и русские заглавные буквы к нижнему регистру.
---@field refresh_favorites fun(view: menu_view.View) Обновляет открытое окно личного избранного.
---@field load_icons fun(path: string): table<string, Barotrauma.Sprite> Загружает пиктограммы.
---@field new fun(parent: Barotrauma.RectTransform, width: integer, icons: table<string, Barotrauma.Sprite>): menu_view.View Создаёт интерфейс.
---@field add_row fun(view: menu_view.View, row: menu_prototype.Row, existing: table?) Добавляет строку предмета.
---@field replace_rows fun(view: menu_view.View, rows: menu_prototype.Row[]) Обновляет строки с сохранением ввода.
---@field update_quantities fun(view: menu_view.View) Проверяет завершённый ввод.
---@field flash_row fun(view: menu_view.View, key: string) Подсвечивает отказ размещения.
---@field draw fun(view: menu_view.View) Регистрирует видимые элементы на текущем кадре.
---@field close fun(view: menu_view.View) Закрывает интерфейс и его окна.
local menu_view = {}

return menu_view
