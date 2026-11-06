local menu_prototype = {}

local HOOK_ID = "limanchel.advance_storage_system.menu_prototype"
local REFRESH_INTERVAL = 0.2

local CABINETS = {
   suppliescabinet = true,
   mediumsteelcabinet = true,
   mediumwindowedsteelcabinet = true,
   steelcabinet = true,
   securesteelcabinet = true,
   medcabinet = true,
   toxcabinet = true,
   divingsuitlocker = true,
   divingsuitlocker2 = true,
}

---@class menu_prototype.Row
---@field key string
---@field item Barotrauma.Item
---@field name string
---@field count integer
---@field condition integer
---@field quality integer

---Возвращает выбранный шкаф со штатной панелью слотов.
---@return Barotrauma.Items.Components.ItemContainer?
local function selected_cabinet()
   local character = Character.Controlled
   local item = character and character.SelectedItem
   if not item or item.Removed or not CABINETS[tostring(item.Prefab.Identifier)] then
      return nil
   end
   if not character.CanInteractWith(item) then
      return nil
   end
   local container = item.OwnInventory.Container
   if container.DrawInventory and container.CanBeSelected and container.GuiFrame.Visible then
      return container
   end
end

---Группирует предметы по ванильной совместимости без ограничения количества в строке.
---@param item Barotrauma.Item
---@param inventory Barotrauma.ItemInventory Инвентарь шкафа, в котором сравниваются предметы.
---@return string
local function row_key(item, inventory)
   if item.Prefab.GetMaxStackSize(inventory) > 1 then
      local condition = item.IsFullCondition and "full" or (math.abs(item.Condition) < 0.0001 and "empty")
      if condition then
         return tostring(item.Prefab.Identifier) .. ":" .. item.Quality .. ":" .. condition
      end
   end
   return tostring(item.ID)
end

---Разворачивает вложенные хранилища в плоский список. Встроенные слоты оборудования остаются за его строкой.
---@param inventory Barotrauma.ItemInventory
---@return menu_prototype.Row[]
local function collect_rows(inventory)
   local rows, by_key = {}, {}

   ---@param storage Barotrauma.ItemInventory
   local function collect(storage)
      for item in storage.AllItems do
         local nested = item.OwnInventory
         if nested and (item.HasTag("mobilecontainer") or item.HasTag("crate") or item.HasTag("cargocontainer")) then
            collect(nested)
         else
            local key = row_key(item, inventory)
            local row = by_key[key]
            if row then
               row.count = row.count + 1
            else
               row = {
                  key = key,
                  item = item,
                  name = item.Name,
                  count = 1,
                  condition = math.floor(math.min(100, math.max(0, item.ConditionPercentage)) + 0.5),
                  quality = item.Quality,
               }
               by_key[key] = row
               rows[#rows + 1] = row
            end
         end
      end
   end

   collect(inventory)
   table.sort(rows, function(left, right)
      local left_name, right_name = left.name:lower(), right.name:lower()
      if left_name == right_name then
         return left.key < right.key
      end
      return left_name < right_name
   end)
   return rows
end

---@param rows menu_prototype.Row[]
---@param query string
---@return menu_prototype.Row[]
local function matching_rows(rows, query)
   local matches = {}
   query = query:match("^%s*(.-)%s*$"):lower()
   for _, row in ipairs(rows) do
      if row.name:lower():find(query, 1, true) then
         matches[#matches + 1] = row
      end
   end
   return matches
end

---@param parent Barotrauma.RectTransform
---@param width integer
---@param height integer
---@param x integer
---@param y integer
---@return Barotrauma.RectTransform
local function rect(parent, width, height, x, y)
   local transform = GUI.RectTransform(Point(width, height), parent)
   transform.AbsoluteOffset = Point(x, y)
   return transform
end

---@param parent Barotrauma.RectTransform
---@param width integer
---@param height integer
---@param x integer
---@param y integer
---@param text string
---@return Barotrauma.GUITextBlock
local function label(parent, width, height, x, y, text)
   local block = GUI.TextBlock(rect(parent, width, height, x, y), text)
   block.CanBeFocused = false
   return block
end

---@param list Barotrauma.GUIListBox
---@param row menu_prototype.Row
---@param height integer
local function add_row(list, row, height)
   local width = list.Content.Rect.Width
   local frame = GUI.Frame(rect(list.Content.RectTransform, width, height, 0, 0), nil)
   frame.CanBeFocused = false
   frame.Color = Color(Int32(37), Int32(50), Int32(54), Int32(255))
   local parent = frame.RectTransform
   local item = row.item
   local sprite = item.Prefab.InventoryIcon or item.Sprite
   if sprite then
      local icon = GUI.Image(rect(parent, height - 6, height - 6, 3, 3), sprite, true)
      icon.CanBeFocused = false
      icon.Color = item.GetInventoryIconColor()
   end
   local amount = label(parent, height, height - 4, 0, 3, tostring(row.count))
   amount.TextAlignment = GUI.Alignment.BottomRight
   amount.TextScale = 0.8

   local name = label(parent, width - height - 65, height, height + 4, 0, row.name)
   name.AutoScaleHorizontal = true
   local details = ("%d%%"):format(row.condition)
   if row.quality > 0 then
      details = ("%d%% · %d"):format(row.condition, row.quality)
   end
   local status = label(parent, 60, height, width - 65, 0, details)
   status.TextAlignment = GUI.Alignment.Right
   local color_step = row.condition * 2.55
   local red = math.floor(math.min(255, 510 - 2 * color_step))
   local green = math.floor(math.min(255, 2 * color_step))
   status.TextColor = Color(Int32(red), Int32(green), Int32(60), Int32(255))
end

---@param list Barotrauma.GUIListBox
---@param previous menu_prototype.Row[]
---@param rows menu_prototype.Row[]
---@param height integer
---@param reset boolean
local function render(list, previous, rows, height, reset)
   local step = height + list.Spacing
   local old_range = math.max(0, list.TotalSize - list.Content.Rect.Height)
   local offset = list.BarScroll * old_range
   local index = math.floor(offset / step) + 1
   local anchor = previous[index]
   list.ClearChildren()
   for _, row in ipairs(rows) do
      add_row(list, row, height)
   end

   list.UpdateScrollBarSize()
   local range = math.max(0, list.TotalSize - list.Content.Rect.Height)
   if reset or range == 0 then
      list.BarScroll = 0
      return
   end
   if anchor then
      for new_index, row in ipairs(rows) do
         if row.key == anchor.key then
            offset = offset + (new_index - index) * step
            break
         end
      end
   end
   list.BarScroll = math.min(1, offset / range)
end

---@param previous menu_prototype.Row[]
---@param rows menu_prototype.Row[]
---@return boolean
local function has_changed(previous, rows)
   if #previous ~= #rows then
      return true
   end
   for index, row in ipairs(rows) do
      local old = previous[index]
      if
         row.key ~= old.key
         or row.count ~= old.count
         or row.condition ~= old.condition
         or row.name ~= old.name
         or row.quality ~= old.quality
      then
         return true
      end
   end
   return false
end

---@param cabinet Barotrauma.Items.Components.ItemContainer
local function open(cabinet)
   local canvas = GUI.Canvas.Instance
   local slots = cabinet.GuiFrame.Rect
   local gap = 8
   local right_space = canvas.Rect.Right - slots.Right - gap * 2
   local left_space = slots.Left - canvas.Rect.Left - gap * 2
   local width = math.min(370, math.max(right_space, left_space))
   local height = math.min(360, canvas.Rect.Height - 2 * gap)
   local frame = GUI.Frame(rect(canvas, width, height, 0, 0), "ItemUI")
   local parent = frame.RectTransform
   label(parent, width - 20, 24, 10, 6, "Поиск по названию")
   local search = GUI.TextBox(rect(parent, width - 20, 30, 10, 30))
   local list = GUI.ListBox(rect(parent, width - 20, height - 78, 10, 68))
   list.CanTakeKeyBoardFocus = false
   list.KeepSpaceForScrollBar = true
   list.Spacing = 3
   list.UpdateDimensions()

   local row_height = 36
   local visible_rows = {}
   local rows = {}
   local refresh_at = 0
   search.OnTextChangedDelegate = function(_, query)
      local matches = matching_rows(rows, query)
      render(list, visible_rows, matches, row_height, true)
      visible_rows = matches
      return true
   end

   local function update()
      local current_slots = cabinet.GuiFrame.Rect
      local x = current_slots.Right + gap
      if x + width + gap > canvas.Rect.Right then
         x = current_slots.Left - gap - width
      end
      local y = math.min(current_slots.Top, canvas.Rect.Bottom - height - gap)
      parent.AbsoluteOffset = Point(math.max(gap, x - canvas.Rect.Left), math.max(gap, y - canvas.Rect.Top))

      local now = Timer.GetTime()
      if now >= refresh_at then
         refresh_at = now + REFRESH_INTERVAL
         rows = collect_rows(cabinet.Inventory)
         local matches = matching_rows(rows, search.Text)
         if has_changed(visible_rows, matches) then
            render(list, visible_rows, matches, row_height, false)
            visible_rows = matches
         end
      end
      frame.AddToGUIUpdateList()
   end

   local function close()
      search.Deselect()
      frame.RemoveFromGUIUpdateList(true)
      parent.Parent = nil
   end

   return { update = update, close = close }
end

---Подключает клиентскую панель к жизненному циклу игрового экрана.
function menu_prototype.start()
   local cabinet, menu

   local function close()
      if menu then
         menu.close()
         menu, cabinet = nil, nil
      end
   end

   Hook.Patch(HOOK_ID, "Barotrauma.GameScreen", "AddToGUIUpdateList", {}, function()
      local selected = selected_cabinet()
      if selected ~= cabinet then
         close()
         if selected then
            menu = open(selected)
            cabinet = selected
         end
      end
      if menu then
         menu.update()
      end
   end, Hook.HookMethodType.After)
   Hook.Add("roundEnd", HOOK_ID, close)
   Hook.Add("stop", HOOK_ID, close)
end

return menu_prototype
