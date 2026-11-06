local menu_prototype = {}
local menu_view = require("limanchel.advance_storage_system.menu_view.menu_view")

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
---@field slots (Barotrauma.Item|false)[]
---@field slots_key string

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
               local slots, slot_ids = {}, {}
               if nested then
                  for index = 0, nested.Capacity - 1 do
                     local slot = nested.GetItemAt(index)
                     slots[#slots + 1] = slot or false
                     slot_ids[#slot_ids + 1] = slot and tostring(slot.ID) or "-"
                  end
               end
               row = {
                  key = key,
                  item = item,
                  name = item.Name,
                  count = 1,
                  condition = math.floor(math.min(100, math.max(0, item.ConditionPercentage)) + 0.5),
                  quality = item.Quality,
                  slots = slots,
                  slots_key = table.concat(slot_ids, ","),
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

---@param view menu_view.View
---@param previous menu_prototype.Row[]
---@param rows menu_prototype.Row[]
---@param reset boolean
local function render(view, previous, rows, reset)
   local list, height = view.list, view.row_height
   local subscriber = GUI.KeyboardDispatcher.Subscriber
   if subscriber and list.IsParentOf(subscriber) then
      subscriber.Deselect()
   end
   local step = height + list.Spacing
   local old_range = math.max(0, list.TotalSize - list.Content.Rect.Height)
   local offset = list.BarScroll * old_range
   local index = math.floor(offset / step) + 1
   local anchor = previous[index]
   list.ClearChildren()
   for _, row in ipairs(rows) do
      menu_view.add_row(view, row)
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
         or row.slots_key ~= old.slots_key
      then
         return true
      end
   end
   return false
end

---@param cabinet Barotrauma.Items.Components.ItemContainer
---@param icons table<string, Barotrauma.Sprite>
local function open(cabinet, icons)
   local canvas = GUI.Canvas.Instance
   local slots = cabinet.GuiFrame.Rect
   local gap = 8
   local right_space = canvas.Rect.Right - slots.Right - gap * 2
   local left_space = slots.Left - canvas.Rect.Left - gap * 2
   local width = math.min(680, math.max(280, right_space, left_space))
   local view = menu_view.new(canvas, width, icons)
   local parent = view.frame.RectTransform
   local visible_rows, rows = {}, {}
   local refresh_at = 0
   view.search.OnTextChangedDelegate = function(_, query)
      view.search_hint.Visible = query == ""
      local matches = matching_rows(rows, query)
      render(view, visible_rows, matches, true)
      visible_rows = matches
      return true
   end

   local function update()
      local current_slots = cabinet.GuiFrame.Rect
      local x = current_slots.Right + gap
      if x + width + gap > canvas.Rect.Right then
         x = current_slots.Left - gap - width
      end
      x = math.min(x, canvas.Rect.Right - width - gap)
      local y = math.min(current_slots.Top, canvas.Rect.Bottom - view.frame.Rect.Height - gap)
      parent.AbsoluteOffset = Point(math.max(gap, x - canvas.Rect.Left), math.max(gap, y - canvas.Rect.Top))

      local now = Timer.GetTime()
      if now >= refresh_at then
         refresh_at = now + REFRESH_INTERVAL
         rows = collect_rows(cabinet.Inventory)
         local matches = matching_rows(rows, view.search.Text)
         if has_changed(visible_rows, matches) then
            render(view, visible_rows, matches, false)
            visible_rows = matches
         end
      end
      menu_view.draw(view)
   end

   local function close()
      menu_view.close(view)
   end

   return { update = update, close = close }
end

---Подключает клиентскую панель к жизненному циклу игрового экрана.
---@param mod_path string
function menu_prototype.start(mod_path)
   local icons = menu_view.load_icons(mod_path)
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
            menu = open(selected, icons)
            cabinet = selected
         end
      end
      if menu then
         menu.update()
      end
   end, Hook.HookMethodType.After)
   Hook.Add("roundEnd", HOOK_ID, close)
   Hook.Add("stop", HOOK_ID, function()
      close()
      for _, sprite in pairs(icons) do
         sprite.Remove()
      end
   end)
end

return menu_prototype
