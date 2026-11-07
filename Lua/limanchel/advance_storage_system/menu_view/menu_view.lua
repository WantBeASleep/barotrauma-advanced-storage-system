local menu_view = {}
local preserve_case = LuaUserData.CreateEnumTable("Barotrauma.ForceUpperCase").No

local function rgb(red, green, blue)
   return Color(Int32(red), Int32(green), Int32(blue), Int32(255))
end

local palette = {
   text = rgb(224, 229, 223),
   muted = rgb(185, 198, 199),
   gold = rgb(241, 211, 119),
   shell = rgb(25, 34, 38),
   toolbar = rgb(38, 50, 54),
   row = rgb(34, 44, 48),
   row_favorite = rgb(73, 63, 40),
   favorite_border = rgb(161, 138, 81),
   favorite_header = rgb(57, 55, 40),
   dialog = rgb(32, 43, 47),
   filter_header = rgb(48, 64, 68),
   line = rgb(69, 87, 91),
   border = rgb(102, 117, 120),
   well = rgb(24, 33, 37),
   search = rgb(18, 28, 32),
   button = rgb(43, 55, 58),
   button_border = rgb(132, 144, 142),
   hover = rgb(58, 72, 73),
   selected = rgb(58, 80, 86),
   selected_border = rgb(182, 210, 217),
   arrow = rgb(88, 102, 106),
   filter_off = rgb(138, 150, 153),
   filter_allow = rgb(143, 198, 162),
   filter_deny = rgb(213, 140, 117),
   stock = rgb(17, 25, 30),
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
local favorite_examples = { "batterycell", "aluminium", "weldingfueltank" }
local favorite_by_id = { batterycell = true, aluminium = true, weldingfueltank = true }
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
      nil,
      palette.button
   )
   control.HoverColor = palette.hover
   control.PressedColor = palette.selected
   control.TextColor = palette.text
   control.HoverTextColor = palette.text
   control.SelectedTextColor = palette.text
   control.TextBlock.AutoScaleHorizontal = true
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
   box.TextBlock.Padding = Vector4(9, 0, 9, 0)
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

local function checkbox_list(parent, x, y, width, height, choices, icons)
   well(parent, x, y, width, height, palette.row, palette.line)
   local list = listbox(parent, x + 6, y + 5, width - 12, height - 10, 2)
   for _, name in ipairs(choices) do
      checkbox(list.Content.RectTransform, 0, 0, list.Content.Rect.Width, 32, name, icons, false)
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

local function show_slots(parent, row, x, y, width)
   if #row.slots == 0 then
      return
   end
   local slot_width = #row.slots * 50 - 6
   local target = parent
   if slot_width > width then
      local list = listbox(parent, x, y, width, 54, 6, true)
      target = list.Content.RectTransform
      x, y = 0, 0
   end
   for index, slot in ipairs(row.slots) do
      local position = target == parent and x + (index - 1) * 50 or 0
      local frame = well(target, position, y, 44, 44, palette.well, palette.border)
      if slot then
         image(
            frame.RectTransform,
            3,
            3,
            38,
            38,
            slot.Prefab.InventoryIcon or slot.Sprite,
            slot.GetInventoryIconColor()
         )
      end
   end
end

---Создаёт строку предмета по обычному или компактному макету.
---@param view menu_view.View
---@param row menu_prototype.Row
function menu_view.add_row(view, row, existing)
   local list, compact = view.list, view.compact
   local width, height = list.Content.Rect.Width, view.row_height
   local item = row.item
   local favorite = favorite_by_id[tostring(item.Prefab.Identifier)]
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
   local size = compact and 76 or 100
   local quality_color = row.quality ~= 0 and GUI.Style.GetQualityColor(row.quality) or nil
   local icon =
      well(parent, 9, math.floor((height - size) / 2), size, size, palette.well, quality_color or palette.border)
   local icon_parent = icon.RectTransform
   image(
      icon_parent,
      6,
      6,
      size - 12,
      size - 12,
      item.Prefab.InventoryIcon or item.Sprite,
      item.GetInventoryIconColor()
   )
   local stock = "×" .. row.count
   local stock_width = 8 * #tostring(row.count) + 14
   panel(icon_parent, size - stock_width - 3, size - 21, stock_width, 18, palette.stock)
   label(icon_parent, size - stock_width - 3, size - 21, stock_width, 18, stock, nil, GUI.Alignment.Center, 0.85)

   local text_x = size + (compact and 19 or 21)
   local text_width = width - text_x - 49
   label(parent, text_x, 8, text_width, 22, row.name)
   local condition_x = text_x
   if quality_color then
      local quality_width = math.min(126, text_width - 26)
      label(parent, text_x, 31, quality_width, 20, quality_names[row.quality], quality_color, nil, 0.82)
      condition_x = text_x + quality_width + 3
   end
   label(parent, condition_x, 31, 43, 20, ("%d%%"):format(row.condition), condition_color(row.condition), nil, 0.85)

   local star = button(parent, width - 43, 9, 34, 34, "")
   star.ToolTip = "В избранное"
   image(
      star.RectTransform,
      7,
      7,
      18,
      18,
      favorite and view.icons.star or view.icons.star_outline,
      favorite and palette.gold
   )
   local take_y = compact and height - 45 or 66
   show_slots(parent, row, text_x, compact and 104 or 60, width - text_x - (compact and 9 or 151))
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
      local created, _, border = input(parent, width - 141, take_y, 52, 36, quantity, nil, GUI.Alignment.Center)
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
   button(parent, width - 81, take_y, 72, 36, "Взять", function()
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

local function entry(parent, width, y, text, prefab, height, remove)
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
   if remove then
      button(transform, width - 38, math.floor((height - 30) / 2), 30, 30, "×")
   end
   return frame
end

local function option(parent, width, height, text, prefab, selected)
   local control = button(parent, 0, 0, width, height, "")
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

local function picker(parent, width, y, favorite, resize)
   label(parent, 0, y, width, 20, "Поиск по всем типам предметов", palette.muted, nil, 0.85)
   local search, hint = input(parent, 0, y + 24, width, 38, "", "Название предмета")
   local prompt =
      label(parent, 0, y + 69, width, 22, "Введите название предмета", palette.muted, nil, 0.85)
   local list = listbox(parent, 0, y + 69, width, 148, 4)
   list.Visible = false
   search.OnTextChangedDelegate = function(_, text)
      hint.Visible = text == ""
      local query = text:match("^%s*(.-)%s*$"):lower()
      list.ClearChildren()
      local matches = {}
      if query ~= "" then
         for _, identifier in ipairs(picker_examples) do
            local prefab = ItemPrefab.GetItemPrefab(identifier)
            if tostring(prefab.Name):lower():find(query, 1, true) then
               matches[#matches + 1] = { identifier = identifier, prefab = prefab }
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
      list.UpdateDimensions()
      for _, match in ipairs(matches) do
         local identifier, prefab = match.identifier, match.prefab
         local selected = favorite and favorite_by_id[identifier] or not favorite and identifier == "plasmacutter"
         local name = tostring(prefab.Name)
         local caption = selected and name .. (favorite and " ★" or " ✓") or name
         option(list.Content.RectTransform, list.Content.Rect.Width, 44, caption, prefab, selected)
      end
      list.BarScroll = 0
      return true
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
   local width = math.min(favorite and 420 or 480, canvas.Rect.Width - 24)
   local height = math.min(content_height + 52, canvas.Rect.Height - 24)
   local x = math.max(12, math.min(previous and previous.X or root.X + 24, canvas.Rect.Right - width - 12))
   local y = math.max(12, math.min(previous and previous.Y or root.Y + 48, canvas.Rect.Bottom - height - 12))
   local border_color = favorite and palette.favorite_border or palette.border
   local frame = well(canvas, x, y, width, height, palette.dialog, border_color)
   frame.CanBeFocused = true
   view.dialogs[kind] = frame
   view.foreground = kind
   local parent = frame.RectTransform
   local header = panel(parent, 1, 1, width - 2, 50, favorite and palette.favorite_header or palette.filter_header)
   panel(parent, 1, 51, width - 2, 1, favorite and palette.favorite_border or palette.border)
   local drag = GUI.DragHandle(rect(header.RectTransform, 0, 0, width - 52, 50), parent, nil)
   drag.Color = Color.Transparent
   if favorite then
      image(header.RectTransform, 12, 18, 13, 13, view.icons.star, palette.gold)
   end
   label(
      header.RectTransform,
      favorite and 33 or 12,
      0,
      width - 67,
      50,
      favorite and "Избранное" or "Фильтры приёма"
   )
   button(header.RectTransform, width - 44, 11, 30, 30, "×", function()
      dismiss(frame)
      view.dialogs[kind] = nil
   end)

   local content_width = width - 26
   local scroll
   local body
   if content_height + max_extra + 52 > canvas.Rect.Height - 24 then
      scroll = listbox(parent, 12, 52, width - 24, height - 53, 0)
      content_width = scroll.Content.Rect.Width
      body = rect(scroll.Content.RectTransform, 0, 0, content_width, content_height)
   else
      body = rect(parent, 13, 52, content_width, height - 53)
   end
   GUI.Frame(body, nil, Color.Transparent).CanBeFocused = false

   local function resize(extra)
      local new_height = math.min(content_height + 52 + extra, canvas.Rect.Height - 24)
      parent.Resize(Point(width, new_height), false)
      parent.GetChild(0).Resize(Point(width - 2, new_height - 2), false)
      if scroll then
         scroll.RectTransform.Resize(Point(width - 24, new_height - 53))
         body.Resize(Point(content_width, content_height + extra), false)
         scroll.UpdateDimensions()
      else
         body.Resize(Point(content_width, new_height - 53), false)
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
      local examples = well(body, 0, 13, content_width, 176, palette.line, palette.border)
      for index, identifier in ipairs(favorite_examples) do
         local prefab = ItemPrefab.GetItemPrefab(identifier)
         entry(examples.RectTransform, content_width - 2, 1 + (index - 1) * 58, tostring(prefab.Name), prefab, 57, true)
      end
      button(body, 0, 201, 99, 34, "Добавить", function()
         open_dialog(view, kind, not expanded)
      end)
      if expanded then
         panel(body, 0, 247, content_width, 1, palette.line)
         picker(body, content_width, 253, true, resize)
      end
      return
   end

   label(body, 0, 9, content_width, 22, "Режим", palette.muted, nil, 0.85)
   local mode_hint = label(body, 0, 73, content_width, 26, modes[view.mode].hint, palette.muted, nil, 0.85)
   local x_pos, controls, marks = 0, {}, {}
   local function update_mode()
      for index, control in ipairs(controls) do
         local active = index == view.mode
         control.Color = active and palette.selected or palette.button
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
      picker(body, content_width, item_y + 146, false, resize)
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
   local compact = width <= 620
   local pad = compact and 10 or 12
   local toolbar_height = 60
   local search_y = toolbar_height + pad
   local list_y = search_y + 38 + pad + 11
   local height = math.min(list_y + 450, parent.Rect.Height - 24)
   local frame = well(parent, 0, 0, width, height, palette.shell, palette.border)
   frame.CanBeFocused = true
   local root = frame.RectTransform
   local background = frame.RectTransform.GetChild(0)
   panel(root, 1, 1, width - 2, toolbar_height - 1, palette.toolbar)
   panel(root, 1, toolbar_height, width - 2, 1, palette.line)
   local view = {
      frame = frame,
      icons = icons,
      dialogs = {},
      compact = compact,
      row_height = compact and 204 or 120,
      mode = 1,
      propagate = false,
      quantities = {},
      row_controls = {},
      failures = {},
   }
   local favorites = button(root, pad + 1, pad + 1, 34, 34, "", function()
      if view.dialogs.favorites then
         view.foreground = "favorites"
      else
         open_dialog(view, "favorites")
      end
   end)
   favorites.ToolTip = "Избранное"
   image(favorites.RectTransform, 7, 7, 18, 18, icons.star, palette.gold)
   local filters = button(root, pad + 43, pad + 1, 52, 34, "", function()
      if view.dialogs.filters then
         view.foreground = "filters"
      else
         open_dialog(view, "filters")
      end
   end)
   filters.ToolTip = "Фильтры приёма"
   image(filters.RectTransform, 4, 3, 10, 12, icons.up, palette.arrow)
   view.down_icon = image(filters.RectTransform, 4, 17, 10, 12, icons.down, palette.arrow)
   panel(filters.RectTransform, 16, 4, 1, 24, palette.line)
   view.filter_icon = image(filters.RectTransform, 19, 3, 27, 27, icons.tray, palette.filter_off)

   view.search, view.search_hint = input(root, pad + 1, search_y, width - 2 * pad - 48, 38, "", "Поиск…")
   local categories_open = false
   local category_height = 180
   local category_list = panel(root, pad + 1, search_y + 50, width - 2 * pad - 2, category_height, palette.line)
   checkbox_list(
      category_list.RectTransform,
      1,
      1,
      category_list.Rect.Width - 2,
      category_height - 2,
      categories,
      icons
   )
   category_list.Visible = false
   local separator = panel(root, 1, list_y - 10, width - 2, 1, palette.line)
   view.list = listbox(root, pad, list_y, width - 2 * pad, height - list_y - pad, 8)
   local category_button
   category_button = button(root, width - pad - 39, search_y, 38, 38, "", function()
      categories_open = not categories_open
      category_list.Visible = categories_open
      local extra = categories_open and category_height + 12 or 0
      local new_height = math.min(height + extra, parent.Rect.Height - 24)
      root.Resize(Point(width, new_height), false)
      background.Resize(Point(width - 2, new_height - 2), false)
      separator.RectTransform.AbsoluteOffset = Point(1, list_y - 10 + extra)
      view.list.RectTransform.AbsoluteOffset = Point(pad, list_y + extra)
      view.list.RectTransform.Resize(Point(width - 2 * pad, new_height - list_y - extra - pad))
      view.list.UpdateDimensions()
      category_button.Color = categories_open and palette.selected or palette.button
   end)
   category_button.ToolTip = "Категории"
   image(category_button.RectTransform, 8, 8, 20, 20, icons.funnel)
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
   for _, frame in pairs(view.dialogs) do
      dismiss(frame)
   end
   dismiss(view.frame)
end

return menu_view
