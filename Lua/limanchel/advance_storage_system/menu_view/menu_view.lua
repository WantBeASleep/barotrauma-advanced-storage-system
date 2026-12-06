local menu_view = {}
local preserve_case = LuaUserData.CreateEnumTable("Barotrauma.ForceUpperCase").No
local item_category = LuaUserData.CreateEnumTable("Barotrauma.MapEntityCategory")

local function rgb(red, green, blue)
   return Color(Int32(red), Int32(green), Int32(blue), Int32(255))
end

local palette = {
   text = rgb(228, 217, 177),
   muted = rgb(151, 162, 133),
   gold = rgb(221, 197, 115),
   shell = rgb(24, 32, 22),
   toolbar = rgb(44, 52, 31),
   row = rgb(29, 43, 31),
   row_favorite = rgb(83, 68, 34),
   favorite_border = rgb(161, 139, 70),
   favorite_header = rgb(67, 59, 32),
   dialog = rgb(28, 37, 25),
   filter_header = rgb(48, 58, 34),
   line = rgb(55, 68, 43),
   border = rgb(70, 83, 54),
   well = rgb(13, 24, 16),
   search = rgb(10, 19, 13),
   button = rgb(42, 55, 34),
   button_border = rgb(91, 106, 68),
   hover = rgb(64, 79, 46),
   selected = rgb(77, 86, 46),
   selected_border = rgb(172, 180, 117),
   button_tint = rgb(235, 231, 198),
   hover_tint = rgb(255, 255, 230),
   selected_tint = rgb(202, 211, 147),
   arrow = rgb(83, 96, 68),
   filter_off = rgb(138, 151, 122),
   filter_allow = rgb(143, 198, 162),
   filter_deny = rgb(213, 140, 117),
   stock = rgb(10, 18, 12),
}

local categories = {
   "Материалы",
   "Инструменты",
   "Оружие",
   "Снаряжение",
   "Медицина",
   "Боеприпасы",
   "Электроника",
   "Топливо",
   "Прочее",
}
local picker_examples = {
   "batterycell",
   "aluminium",
   "oxygentank",
   "smgmagazine",
   "smg",
   "plasmacutter",
   "weldingfueltank",
   "fuelrod",
   "exosuit",
}
local quality_names = {
   [-1] = "Плохое качество",
   [1] = "Хорошее качество",
   [2] = "Отличное качество",
   [3] = "Превосходное качество",
}
local modes = {
   {
      label = "Выключен",
      width = 99,
      hint = "Собственный фильтр не ограничивает приём.",
      color = palette.filter_off,
   },
   {
      label = "Белый список",
      width = 121,
      hint = "Принимаются только предметы из списка.",
      color = palette.filter_allow,
   },
   {
      label = "Чёрный список",
      width = 127,
      hint = "Предметы из списка запрещены к приёму.",
      color = palette.filter_deny,
   },
}
local condition_colors = { { 245, 105, 105 }, { 243, 162, 50 }, { 96, 222, 146 } }

local function rect(parent, x, y, width, height)
   local transform = GUI.RectTransform(Point(width, height), parent)
   transform.IsFixedSize = true
   transform.AbsoluteOffset = Point(x, y)
   return transform
end

local function panel(parent, x, y, width, height, color)
   local frame = GUI.Frame(rect(parent, x, y, width, height), nil, color)
   frame.CanBeFocused = false
   return frame
end

local function well(parent, x, y, width, height, color, border)
   local frame = panel(parent, x, y, width, height, border)
   local background = panel(frame.RectTransform, 1, 1, width - 2, height - 2, color)
   return frame, background
end

local function shell(parent, x, y, width, height, color)
   local frame = GUI.Frame(rect(parent, x, y, width, height), "GUIFrame", rgb(240, 232, 197))
   panel(frame.RectTransform, 8, 8, width - 16, height - 16, color)
   return frame
end

local function label(parent, x, y, width, height, text, color, alignment, scale)
   local block = GUI.TextBlock(
      rect(parent, x, y, width, height),
      text,
      color or palette.text,
      nil,
      alignment or GUI.Alignment.Left,
      false,
      nil
   )
   block.CanBeFocused = false
   block.TextScale = scale or 1
   block.AutoScaleHorizontal = true
   return block
end

local function button(parent, x, y, width, height, text, action)
   local border = panel(parent, x, y, width, height, palette.button_border)
   local control = GUI.Button(
      rect(border.RectTransform, 1, 1, width - 2, height - 2),
      text,
      GUI.Alignment.Center,
      "GUIButtonSmallFreeScale",
      palette.button_tint
   )
   control.HoverColor = palette.hover_tint
   control.PressedColor = palette.selected_tint
   control.TextColor = palette.text
   control.HoverTextColor = palette.text
   control.SelectedTextColor = palette.text
   control.TextBlock.AutoScaleHorizontal = true
   control.TextBlock.Padding = Vector4(2, 0, 2, 0)
   control.TextBlock.ForceUpperCase = preserve_case
   control.OnClicked = function()
      if action then
         action()
      end
      return true
   end
   return control
end

local function input(parent, x, y, width, height, text, placeholder, alignment)
   local border = panel(parent, x, y, width, height, palette.button_border)
   local transform = border.RectTransform
   panel(transform, 1, 1, width - 2, height - 2, alignment and palette.button or palette.search)
   local box = GUI.TextBox(
      rect(transform, 1, 1, width - 2, height - 2),
      text,
      palette.text,
      nil,
      alignment or GUI.Alignment.Left,
      false,
      nil,
      palette.search,
      false,
      false
   )
   box.Frame.Color = Color.Transparent
   box.Frame.HoverColor = Color.Transparent
   box.Frame.SelectedColor = Color.Transparent
   box.Frame.PressedColor = Color.Transparent
   box.TextBlock.Padding = alignment and Vector4(2, 0, 2, 0) or Vector4(7, 0, 7, 0)
   box.TextBlock.TextScale = alignment and 0.85 or 0.9
   box.TextBlock.AutoScaleHorizontal = true
   local hint
   if placeholder then
      hint = label(transform, 10, 1, width - 20, height - 2, placeholder, palette.muted)
      hint.Visible = text == ""
   end
   return box, hint, border
end

local function image(parent, x, y, width, height, sprite, tint)
   if not sprite then
      return
   end
   local icon = GUI.Image(rect(parent, x, y, width, height), sprite, true)
   icon.CanBeFocused = false
   if tint then
      icon.Color = tint
      icon.HoverColor = tint
      icon.SelectedColor = tint
      icon.PressedColor = tint
   end
   return icon
end

local function item_slot(parent, x, y, size, sprite, border)
   local frame = panel(parent, x, y, size, size, Color.Transparent)
   if border then
      frame.OutlineColor = border
      frame.OutlineThickness = 1
   end
   local inset = border and 1 or 0
   image(frame.RectTransform, inset, inset, size - 2 * inset, size - 2 * inset, sprite)
   return frame
end

local function listbox(parent, x, y, width, height, spacing, horizontal)
   local list = GUI.ListBox(rect(parent, x, y, width, height), horizontal or false, nil, nil)
   list.KeepSpaceForScrollBar = not horizontal
   list.CanTakeKeyBoardFocus = false
   list.Spacing = spacing
   list.OnSelected = function()
      return false
   end
   list.UpdateDimensions()
   return list
end

local function checkbox(parent, x, y, width, height, name, icons, selected, on_changed)
   local control = GUI.Button(rect(parent, x, y, width, height), "", GUI.Alignment.Left, nil, Color.Transparent)
   control.HoverColor = palette.button
   control.PressedColor = palette.selected
   local transform = control.RectTransform
   local mark = image(transform, 6, math.floor((height - 14) / 2), 14, 14, selected and icons.checked or icons.check)
   label(transform, 28, 0, width - 32, height, name, nil, nil, 0.88)
   control.OnClicked = function()
      selected = not selected
      mark.Sprite = selected and icons.checked or icons.check
      if on_changed then
         on_changed(selected)
      end
      return true
   end
end

---Подключает фильтр строк по игровой маске категорий.
---@param view menu_view.View
---@param parent Barotrauma.RectTransform
---@param width integer
---@param height integer
local function display_category_filter(view, parent, width, height)
   well(parent, 1, 1, width, height, palette.row, palette.line)
   local list = listbox(parent, 7, 6, width - 12, height - 10, 2)
   local active = {}
   local choices = {}
   for name, category in pairs(item_category) do
      if category > 0 and bit32.band(category, category - 1) == 0 then
         choices[#choices + 1] = name
      end
   end
   table.sort(choices)
   for _, name in ipairs(choices) do
      local category = item_category[name]
      local caption = tostring(TextManager.Get("mapentitycategory." .. name:lower()))
      if caption == "" then
         caption = name
      end
      checkbox(
         list.Content.RectTransform,
         0,
         0,
         list.Content.Rect.Width,
         32,
         caption,
         view.icons,
         false,
         function(selected)
            active[category] = selected or nil
            if view.on_categories_changed then
               view.on_categories_changed()
            end
         end
      )
   end
   view.matches_categories = function(prefab)
      if next(active) == nil then
         return true
      end
      local mask = prefab.Category
      for category in pairs(active) do
         if math.floor(mask / category) % 2 == 1 then
            return true
         end
      end
      return false
   end
end

local function condition_color(value)
   local index = value < 50 and 1 or 2
   local first, last = condition_colors[index], condition_colors[index + 1]
   local amount = value / 50 - (index - 1)
   return rgb(
      math.floor(first[1] + (last[1] - first[1]) * amount),
      math.floor(first[2] + (last[2] - first[2]) * amount),
      math.floor(first[3] + (last[3] - first[3]) * amount)
   )
end

local function show_slots(parent, row, x, y, width, size, slot_sprite)
   if #row.slots == 0 then
      return
   end
   local spacing = 3
   local slot_width = #row.slots * (size + spacing) - spacing
   local target = parent
   local scroll
   if slot_width > width then
      -- GUIListBox отводит полосе до трети высоты при каждом пересчёте.
      scroll = listbox(parent, x, y, width, size + math.ceil(size / 2) + 2, spacing, true)
      scroll.ResizeContentToMakeSpaceForScrollBar = true
      target = scroll.Content.RectTransform
      x, y = 0, 0
   end
   for index, slot in ipairs(row.slots) do
      local position = target == parent and x + (index - 1) * (size + spacing) or 0
      local frame = item_slot(target, position, y, size, slot_sprite)
      if slot then
         image(
            frame.RectTransform,
            2,
            2,
            size - 4,
            size - 4,
            slot.Prefab.InventoryIcon or slot.Sprite,
            slot.GetInventoryIconColor()
         )
      end
   end
   if scroll then
      scroll.UpdateDimensions()
   end
end

---Создаёт строку постоянной высоты с полосой встроенных слотов.
---@param view menu_view.View
---@param row menu_prototype.Row
function menu_view.add_row(view, row, existing)
   local list, compact = view.list, view.compact
   local width, height = list.Content.Rect.Width, view.row_height
   local item = row.item
   local favorite = row.favorite
   local frame, background = well(
      list.Content.RectTransform,
      0,
      0,
      width,
      height,
      favorite and palette.row_favorite or palette.row,
      favorite and palette.favorite_border or palette.border
   )
   local parent = frame.RectTransform
   if favorite then
      panel(parent, 1, 3, 3, height - 6, palette.gold)
   end
   local size = compact and 36 or 44
   local quality_color = row.quality ~= 0 and GUI.Style.GetQualityColor(row.quality) or nil
   local icon = item_slot(parent, 7, math.floor((height - size) / 2), size, view.icons.slot, quality_color)
   if quality_color then
      icon.ToolTip = quality_names[row.quality]
   end
   local icon_parent = icon.RectTransform
   image(icon_parent, 3, 3, size - 6, size - 6, item.Prefab.InventoryIcon or item.Sprite, item.GetInventoryIconColor())
   local stock = "×" .. row.count
   local stock_width = math.min(size - 2, 7 * #tostring(row.count) + 10)
   panel(icon_parent, size - stock_width - 1, size - 15, stock_width, 14, palette.stock)
   label(icon_parent, size - stock_width - 1, size - 15, stock_width, 14, stock, nil, GUI.Alignment.Center, 0.72)

   local take_width, amount_width = compact and 56 or 62, compact and 30 or 34
   local take_x = width - take_width - 7
   local amount_x = take_x - amount_width - 5
   local text_x = size + 15
   local star_x = amount_x - 24
   local caption = label(parent, text_x, 6, star_x - text_x - 3, 22, row.name, nil, nil, 0.9)
   caption.ToolTip = row.name
   local slot_size = compact and 18 or 22
   local slots_width = slot_size * 2 + 3
   local slots_x = amount_x - slots_width - 8
   local meta_right = #row.slots > 0 and slots_x - 6 or amount_x - 8
   local condition_width = row.condition and (compact and 31 or 35) or 0
   local quality_width = math.min(118, meta_right - text_x - condition_width - 4)
   local condition_x = text_x
   if quality_color and quality_width > 12 then
      local quality = label(parent, text_x, 32, quality_width, 20, quality_names[row.quality], quality_color, nil, 0.75)
      quality.ToolTip = quality_names[row.quality]
      condition_x = text_x + quality_width + 4
   end
   if row.condition then
      label(
         parent,
         condition_x,
         32,
         condition_width,
         20,
         ("%d%%"):format(row.condition),
         condition_color(row.condition),
         nil,
         0.78
      )
   end

   local identifier = tostring(item.Prefab.Identifier)
   local star = button(parent, star_x, 6, 20, 20, "", function()
      if view.set_favorite then
         view.set_favorite(identifier, not view.is_favorite(identifier))
      end
   end)
   star.ToolTip = favorite and "Удалить из избранного" or "В избранное"
   image(
      star.RectTransform,
      2,
      2,
      14,
      14,
      favorite and view.icons.star or view.icons.star_outline,
      favorite and palette.gold
   )
   local take_y = math.floor((height - 28) / 2)
   show_slots(parent, row, slots_x, 28, slots_width, slot_size, view.icons.slot)
   local function normalized_quantity(text)
      local quantity = text and text:match("^[0-9]+$") and tonumber(text) or 1
      return tostring(math.min(row.count, math.max(1, quantity)))
   end

   local control = existing or {}
   local amount = control.amount
   if amount then
      control.border.RectTransform.Parent = parent
   else
      local quantity = normalized_quantity(view.quantities[row.key])
      local created, _, border = input(parent, amount_x, take_y, amount_width, 28, quantity, nil, GUI.Alignment.Center)
      amount = created
      control.amount, control.border = amount, border
      view.quantities[row.key] = quantity
      amount.OnTextChangedDelegate = function(_, text)
         local digits = text:gsub("[^0-9]", "")
         if digits ~= text then
            local prefix = text:sub(1, amount.CaretIndex):gsub("[^0-9]", "")
            -- Повторный обработчик получает уже отфильтрованный текст и не меняет его.
            amount.Text = digits
            amount.CaretIndex = #prefix
         else
            view.quantities[row.key] = text
         end
         return true
      end
   end

   local function commit_quantity()
      local current = normalized_quantity(amount.Text)
      view.quantities[row.key] = current
      if amount.Text ~= current then
         amount.Text = current
      end
      return tonumber(current)
   end

   amount.OnEnterPressed = function()
      commit_quantity()
      amount.Deselect()
      return true
   end
   control.commit, control.background = commit_quantity, background
   view.row_controls[row.key] = control
   local remaining = (view.failures[row.key] or 0) - Timer.GetTime()
   if remaining > 0 then
      background.Flash(Color.Red, remaining, true)
   else
      view.failures[row.key] = nil
   end
   button(parent, take_x, take_y, take_width, 28, "Взять", function()
      local current = commit_quantity()
      if view.on_take then
         view.on_take(row.key, current)
      end
   end)
end

---Перестраивает строки, сохраняя незавершённый ввод и положение курсора.
function menu_view.replace_rows(view, rows)
   local subscriber = GUI.KeyboardDispatcher.Subscriber
   local editing
   for _, row in ipairs(rows) do
      local control = view.row_controls[row.key]
      if control and control.amount == subscriber then
         editing = { key = row.key, control = control }
         -- Сохраняем сам GUITextBox, включая выделение и текущие события ввода.
         control.border.RectTransform.Parent = nil
         break
      end
   end
   if subscriber and not editing and view.list.IsParentOf(subscriber) then
      subscriber.Deselect()
   end

   view.list.ClearChildren()
   view.row_controls = {}
   for _, row in ipairs(rows) do
      local existing = editing and editing.key == row.key and editing.control or nil
      menu_view.add_row(view, row, existing)
   end
end

---Проверяет завершённый ввод после ухода из поля штатного GUITextBox.
function menu_view.update_quantities(view)
   local subscriber = GUI.KeyboardDispatcher.Subscriber
   for _, control in pairs(view.row_controls) do
      if control.amount ~= subscriber then
         control.commit()
      end
   end
end

---Запускает штатную красную вспышку на фоне строки.
function menu_view.flash_row(view, key)
   view.failures[key] = Timer.GetTime() + 1.5
   local control = view.row_controls[key]
   if control then
      control.background.Flash(Color.Red, 1.5, true)
   end
end

local function dismiss(frame)
   local subscriber = GUI.KeyboardDispatcher.Subscriber
   if subscriber and frame.IsParentOf(subscriber) then
      subscriber.Deselect()
   end
   frame.RemoveFromGUIUpdateList(true)
   frame.RectTransform.Parent = nil
end

local function entry(parent, width, y, text, prefab, height, removable, remove)
   local frame = panel(parent, 0, y, width, height, palette.well)
   local transform = frame.RectTransform
   if prefab then
      image(
         transform,
         9,
         math.floor((height - 32) / 2),
         32,
         32,
         prefab.InventoryIcon or prefab.Sprite,
         prefab.InventoryIconColor
      )
   end
   label(transform, prefab and 50 or 8, 0, width - (prefab and 92 or 50), height, text)
   if removable then
      button(transform, width - 38, math.floor((height - 30) / 2), 30, 30, "×", remove)
   end
   return frame
end

local function option(parent, width, height, text, prefab, selected, select)
   local control = button(parent, 0, 0, width, height, "", select)
   local transform = control.RectTransform
   if prefab then
      image(transform, 7, 6, 32, 32, prefab.InventoryIcon or prefab.Sprite, prefab.InventoryIconColor)
   end
   local offset = prefab and 47 or 8
   local caption = label(transform, offset, 0, width - offset - 10, height - 2, text)
   if selected then
      control.CanBeFocused = false
      control.Color = palette.toolbar
      caption.TextColor = palette.muted
   end
end

---Приводит латинские и русские заглавные буквы к нижнему регистру.
---@param text string
---@return string
function menu_view.fold_name(text)
   return (
      text:lower():gsub("Ё", "ё"):gsub("\208([\144-\175])", function(letter)
         local code = letter:byte()
         if code <= 159 then
            return string.char(208, code + 32)
         end
         return string.char(209, code - 32)
      end)
   )
end

---Собирает каталог установленных типов, включая отсутствующие в хранилище.
---@return table<string, Barotrauma.ItemPrefab>
local function item_catalog()
   local catalog = {}
   for prefab in ItemPrefab.Prefabs do
      catalog[tostring(prefab.Identifier)] = prefab
   end
   return catalog
end

local function picker(parent, width, y, resize, view, catalog)
   label(parent, 0, y, width, 20, "Поиск по всем типам предметов", palette.muted, nil, 0.85)
   local search, hint = input(parent, 0, y + 24, width, 38, "", "Название предмета")
   local prompt =
      label(parent, 0, y + 69, width, 22, "Введите название предмета", palette.muted, nil, 0.85)
   local list = listbox(parent, 0, y + 69, width, 148, 4)
   list.Visible = false
   local candidates = {}
   if catalog then
      for identifier, prefab in pairs(catalog) do
         candidates[#candidates + 1] = {
            identifier = identifier,
            prefab = prefab,
            name = tostring(prefab.Name),
         }
      end
      table.sort(candidates, function(left, right)
         if left.name == right.name then
            return left.identifier < right.identifier
         end
         return left.name < right.name
      end)
   else
      for _, identifier in ipairs(picker_examples) do
         local prefab = ItemPrefab.GetItemPrefab(identifier)
         candidates[#candidates + 1] = { identifier = identifier, prefab = prefab, name = tostring(prefab.Name) }
      end
   end
   for _, candidate in ipairs(candidates) do
      candidate.search_name = menu_view.fold_name(candidate.name)
   end

   local function update(text, scroll)
      hint.Visible = text == ""
      local query = menu_view.fold_name(text:match("^%s*(.-)%s*$"))
      list.ClearChildren()
      local matches = {}
      if query ~= "" then
         for _, candidate in ipairs(candidates) do
            if candidate.search_name:find(query, 1, true) then
               matches[#matches + 1] = candidate
            end
         end
      end
      local count = #matches
      prompt.Text = query == "" and "Введите название предмета"
         or "Ничего не найдено"
      prompt.Visible = count == 0
      list.Visible = count > 0
      resize(count > 0 and math.min(148, count * 48) - 22 or 0)
      list.RectTransform.Resize(Point(width, math.max(44, math.min(148, count * 48))))
      for _, match in ipairs(matches) do
         local identifier = match.identifier
         local selected, select
         if view then
            selected = view.is_favorite(identifier)
            if not selected then
               select = function()
                  view.set_favorite(identifier, true)
               end
            end
         else
            selected = identifier == "plasmacutter"
         end
         local caption = selected and match.name .. (view and " ★" or " ✓") or match.name
         option(list.Content.RectTransform, list.Content.Rect.Width, 44, caption, match.prefab, selected, select)
      end
      list.UpdateDimensions()
      list.BarScroll = scroll
   end

   search.OnTextChangedDelegate = function(_, text)
      update(text, 0)
      return true
   end
   return function()
      update(search.Text, list.BarScroll)
   end
end

local function dialog_shell(view, kind, content_height, max_extra)
   local favorite = kind == "favorites"
   local old = view.dialogs[kind]
   local previous = old and old.Rect
   if old then
      dismiss(old)
   end
   local root = view.frame.Rect
   local canvas = GUI.Canvas.Instance
   local width = math.min(favorite and 360 or 400, canvas.Rect.Width - 24)
   local height = math.min(content_height + 50, canvas.Rect.Height - 24)
   local x = math.max(12, math.min(previous and previous.X or root.X + 24, canvas.Rect.Right - width - 12))
   local required_height = favorite and previous and math.min(height, 100) or height
   local y = math.max(12, math.min(previous and previous.Y or root.Y + 48, canvas.Rect.Bottom - required_height - 12))
   local available_height = canvas.Rect.Bottom - y - 12
   height = math.min(height, available_height)
   local frame = shell(canvas, x, y, width, height, palette.dialog)
   frame.CanBeFocused = true
   view.dialogs[kind] = frame
   view.foreground = kind
   local parent = frame.RectTransform
   local header = panel(parent, 8, 8, width - 16, 33, favorite and palette.favorite_header or palette.filter_header)
   panel(parent, 8, 41, width - 16, 1, favorite and palette.favorite_border or palette.border)
   local drag = GUI.DragHandle(rect(header.RectTransform, 0, 0, width - 60, 33), parent, nil)
   drag.Color = Color.Transparent
   if favorite then
      image(header.RectTransform, 6, 10, 13, 13, view.icons.star, palette.gold)
   end
   label(
      header.RectTransform,
      favorite and 26 or 6,
      0,
      width - 67,
      33,
      favorite and "Избранное" or "Фильтры приёма"
   )
   button(header.RectTransform, width - 46, 3, 26, 26, "×", function()
      dismiss(frame)
      view.dialogs[kind] = nil
      if favorite then
         view.update_favorites = nil
      end
   end)

   local content_width = width - 26
   local scroll
   local body
   local max_height = favorite and available_height or canvas.Rect.Height - 24
   if content_height + max_extra + 50 > max_height then
      scroll = listbox(parent, 12, 42, width - 24, height - 50, 0)
      content_width = scroll.Content.Rect.Width
      body = rect(scroll.Content.RectTransform, 0, 0, content_width, content_height)
   else
      body = rect(parent, 13, 42, content_width, height - 50)
   end
   GUI.Frame(body, nil, Color.Transparent).CanBeFocused = false

   local function resize(extra)
      local room = favorite and scroll and canvas.Rect.Bottom - frame.Rect.Y - 12 or canvas.Rect.Height - 24
      local new_height = math.min(content_height + 50 + extra, math.max(100, room))
      parent.Resize(Point(width, new_height), false)
      parent.GetChild(0).Resize(Point(width - 16, new_height - 16), false)
      if scroll then
         scroll.RectTransform.Resize(Point(width - 24, new_height - 50))
         body.Resize(Point(content_width, content_height + extra), false)
         scroll.UpdateDimensions()
      else
         body.Resize(Point(content_width, new_height - 50), false)
      end
      local bottom_overflow = math.max(0, frame.Rect.Bottom - canvas.Rect.Bottom + 12)
      if bottom_overflow > 0 then
         local offset = parent.ScreenSpaceOffset
         parent.ScreenSpaceOffset = Point(offset.X, offset.Y - bottom_overflow)
      end
   end

   return body, content_width, resize
end

local function open_dialog(view, kind, expanded)
   local favorite = kind == "favorites"
   local content_height = favorite and (expanded and 337 or 248) or 426
   if expanded and not favorite then
      content_height = content_height + (expanded == "category" and 162 or 100)
   end
   local max_extra = (favorite and expanded or expanded == "item") and 126 or 0
   local body, content_width, resize = dialog_shell(view, kind, content_height, max_extra)
   if favorite then
      local catalog = item_catalog()
      local list = listbox(body, 0, 13, content_width, 176, 1)
      button(body, 0, 201, 99, 34, "Добавить", function()
         open_dialog(view, kind, not expanded)
      end)
      local update_picker
      if expanded then
         panel(body, 0, 247, content_width, 1, palette.line)
         update_picker = picker(body, content_width, 253, resize, view, catalog)
      end
      view.update_favorites = function()
         local scroll = list.BarScroll
         list.ClearChildren()
         for _, identifier in ipairs(view.list_favorites()) do
            local prefab = catalog[identifier]
            local name = prefab and tostring(prefab.Name) or identifier
            entry(list.Content.RectTransform, list.Content.Rect.Width, 0, name, prefab, 57, true, function()
               view.set_favorite(identifier, false)
            end)
         end
         list.UpdateDimensions()
         list.BarScroll = scroll
         if update_picker then
            update_picker()
         end
      end
      menu_view.refresh_favorites(view)
      return
   end

   label(body, 0, 9, content_width, 22, "Режим", palette.muted, nil, 0.85)
   local mode_hint = label(body, 0, 73, content_width, 26, modes[view.mode].hint, palette.muted, nil, 0.85)
   local x_pos, controls, marks = 0, {}, {}
   local function update_mode()
      for index, control in ipairs(controls) do
         local active = index == view.mode
         control.Color = active and palette.selected_tint or palette.button_tint
         control.Parent.Color = active and palette.selected_border or palette.border
         marks[index].Sprite = active and view.icons.radio_selected or view.icons.radio
      end
      mode_hint.Text = modes[view.mode].hint
      local tray_color = modes[view.mode].color
      view.filter_icon.Color = tray_color
      view.filter_icon.HoverColor = tray_color
      local arrow_color = view.mode ~= 1 and view.propagate and palette.text or palette.arrow
      view.down_icon.Color = arrow_color
      view.down_icon.HoverColor = arrow_color
   end
   for index, mode in ipairs(modes) do
      local size = math.floor(mode.width * math.min(1, (content_width - 12) / 347))
      local control = button(body, x_pos, 35, size, 33, "", function()
         view.mode = index
         update_mode()
      end)
      controls[index] = control
      marks[index] = image(control.RectTransform, 7, 8, 14, 14, view.icons.radio)
      label(control.RectTransform, 26, 0, size - 30, 31, mode.label, nil, nil, 0.88)
      x_pos = x_pos + size + 6
   end
   checkbox(
      body,
      0,
      104,
      content_width,
      30,
      "Применять к вложенным хранилищам",
      view.icons,
      view.propagate,
      function(selected)
         view.propagate = selected
         update_mode()
      end
   )
   update_mode()

   local category_y = 145
   panel(body, 0, category_y, content_width, 1, palette.line)
   label(body, 0, category_y + 8, content_width, 24, "Категории")
   local category_frame = well(body, 0, category_y + 37, content_width, 46, palette.well, palette.border)
   entry(category_frame.RectTransform, content_width - 2, 1, categories[1], nil, 44, true)
   button(body, 0, category_y + 91, 151, 34, "Добавить категорию", function()
      open_dialog(view, kind, expanded ~= "category" and "category" or nil)
   end)
   if expanded == "category" then
      well(body, 0, category_y + 137, content_width, 150, palette.row, palette.line)
      local choices = listbox(body, 1, category_y + 138, content_width - 2, 148, 0)
      for index, name in ipairs(categories) do
         option(
            choices.Content.RectTransform,
            choices.Content.Rect.Width,
            34,
            index == 1 and name .. " ✓" or name,
            nil,
            index == 1
         )
      end
   end

   local item_y = 286 + (expanded == "category" and 162 or 0)
   panel(body, 0, item_y, content_width, 1, palette.line)
   label(body, 0, item_y + 8, content_width, 24, "Предметы")
   local item_frame = well(body, 0, item_y + 37, content_width, 48, palette.well, palette.border)
   local prefab = ItemPrefab.GetItemPrefab("plasmacutter")
   entry(item_frame.RectTransform, content_width - 2, 1, tostring(prefab.Name), prefab, 46, true)
   button(body, 0, item_y + 93, 140, 34, "Добавить предмет", function()
      open_dialog(view, kind, expanded ~= "item" and "item" or nil)
   end)
   if expanded == "item" then
      panel(body, 0, item_y + 139, content_width, 1, palette.line)
      picker(body, content_width, item_y + 146, resize)
   end
end

---Обновляет открытое окно избранного, сохраняя положение, запрос и фокус.
---@param view menu_view.View
function menu_view.refresh_favorites(view)
   if view.update_favorites then
      view.update_favorites()
   end
end

---Загружает пиктограммы из атласа мода.
---@param path string
---@return table<string, Barotrauma.Sprite>
function menu_view.load_icons(path)
   local names =
      { "star", "star_outline", "tray", "up", "down", "funnel", "radio", "radio_selected", "check", "checked" }
   local sizes = { 24, 24, 28, 12, 12, 24, 14, 14, 14, 14 }
   local icons = {}
   -- У общего SlotSpriteSmall размер уменьшен игрой и смещает центр GUIImage.
   local slot = Inventory.SlotSpriteSmall
   icons.slot = Sprite(slot.FilePath.Value, slot.SourceRect)
   for index, name in ipairs(names) do
      local size = sizes[index]
      local padding = (32 - size) / 2
      icons[name] = Sprite(path .. "/assets/menu/icons.png", Rectangle((index - 1) * 32 + padding, padding, size, size))
   end
   return icons
end

---Собирает панель, поиск и список с предусмотренными макетом отступами.
---@param parent Barotrauma.RectTransform
---@param width integer
---@param icons table<string, Barotrauma.Sprite>
---@return menu_view.View
function menu_view.new(parent, width, icons)
   local compact = width < 400
   local pad = 10
   local toolbar_height = 44
   local search_y = 52
   local list_y = 90
   local height = math.min(408, parent.Rect.Height - 24)
   local frame = shell(parent, 0, 0, width, height, palette.shell)
   frame.CanBeFocused = true
   local root = frame.RectTransform
   panel(root, 8, 8, width - 16, toolbar_height - 8, palette.toolbar)
   panel(root, 8, toolbar_height, width - 16, 1, palette.line)
   local view = {
      frame = frame,
      icons = icons,
      dialogs = {},
      compact = compact,
      row_height = 64,
      mode = 1,
      propagate = false,
      quantities = {},
      row_controls = {},
      failures = {},
   }
   local favorites = button(root, pad + 1, pad + 1, 28, 28, "", function()
      if view.dialogs.favorites then
         view.foreground = "favorites"
      elseif view.list_favorites then
         open_dialog(view, "favorites")
      end
   end)
   favorites.ToolTip = "Избранное"
   image(favorites.RectTransform, 4, 4, 18, 18, icons.star, palette.gold)
   local filters = button(root, pad + 37, pad + 1, 44, 28, "", function()
      if view.dialogs.filters then
         view.foreground = "filters"
      else
         open_dialog(view, "filters")
      end
   end)
   filters.ToolTip = "Фильтры приёма"
   image(filters.RectTransform, 3, 2, 8, 10, icons.up, palette.arrow)
   view.down_icon = image(filters.RectTransform, 3, 15, 8, 10, icons.down, palette.arrow)
   panel(filters.RectTransform, 13, 3, 1, 20, palette.line)
   view.filter_icon = image(filters.RectTransform, 16, 2, 22, 22, icons.tray, palette.filter_off)

   view.search, view.search_hint = input(root, pad + 1, search_y, width - 2 * pad - 40, 30, "", "Поиск…")
   local categories_open = false
   local category_height = math.min(120, math.max(32, height - list_y - pad - 72))
   local category_list = panel(root, pad + 1, list_y, width - 2 * pad - 2, category_height, palette.line)
   display_category_filter(view, category_list.RectTransform, category_list.Rect.Width - 2, category_height - 2)
   category_list.Visible = false
   local separator = panel(root, 8, list_y - 4, width - 16, 1, palette.line)
   view.list = listbox(root, pad, list_y, width - 2 * pad, height - list_y - pad, 4)
   local category_button
   category_button = button(root, width - pad - 31, search_y, 30, 30, "", function()
      categories_open = not categories_open
      category_list.Visible = categories_open
      local extra = categories_open and category_height + 8 or 0
      separator.RectTransform.AbsoluteOffset = Point(8, list_y - 4 + extra)
      view.list.RectTransform.AbsoluteOffset = Point(pad, list_y + extra)
      view.list.RectTransform.Resize(Point(width - 2 * pad, math.max(1, height - list_y - extra - pad)))
      view.list.UpdateDimensions()
      category_button.Color = categories_open and palette.selected_tint or palette.button_tint
   end)
   category_button.ToolTip = "Категории"
   image(category_button.RectTransform, 6, 6, 16, 16, icons.funnel)
   return view
end

---@param view menu_view.View
function menu_view.draw(view)
   view.frame.AddToGUIUpdateList()
   for kind, frame in pairs(view.dialogs) do
      frame.AddToGUIUpdateList(false, kind == view.foreground and 2 or 1)
   end
end

---@param view menu_view.View
function menu_view.close(view)
   view.update_favorites = nil
   for _, frame in pairs(view.dialogs) do
      dismiss(frame)
   end
   dismiss(view.frame)
end

return menu_view
