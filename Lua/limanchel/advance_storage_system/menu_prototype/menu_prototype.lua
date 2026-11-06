local menu_prototype = {}
local menu_view = require("limanchel.advance_storage_system.menu_view.menu_view")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")

local HOOK_ID = "limanchel.advance_storage_system.menu_prototype"
local REFRESH_INTERVAL = 0.2
local HOVER_GRACE = 0.45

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

local function is_mobile_storage(item)
   return item.HasTag("mobilecontainer") or item.HasTag("crate") or item.HasTag("cargocontainer")
end

---В шкафу разворачивает вложенные хранилища. В кейсе показывает прямое содержимое.
---@param inventory Barotrauma.ItemInventory
---@param direct boolean
---@return menu_prototype.Row[], integer
local function collect_rows(inventory, direct)
   local rows, by_key, count = {}, {}, 0

   ---@param storage Barotrauma.ItemInventory
   local function collect(storage)
      for item in storage.AllItems do
         count = count + 1
         local nested = item.OwnInventory
         local mobile_storage = nested and is_mobile_storage(item)
         if mobile_storage and not direct then
            collect(nested)
         else
            local key = portable_case.row_key(item, inventory)
            local row = by_key[key]
            if row then
               row.count = row.count + 1
            else
               local slots, slot_ids = {}, {}
               if nested and not mobile_storage then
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
   return rows, count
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

---@param inventory Barotrauma.ItemInventory
---@param icons table<string, Barotrauma.Sprite>
---@param anchor fun(): Microsoft.Xna.Framework.Rectangle
---@param case_item Barotrauma.Item?
---@param side string?
local function open(inventory, icons, anchor, case_item, side)
   local canvas = GUI.Canvas.Instance
   local slots = anchor()
   local gap = 8
   local right_space = canvas.Rect.Right - slots.Right - gap * 2
   local left_space = slots.Left - canvas.Rect.Left - gap * 2
   local space = math.max(right_space, left_space)
   if side == "left" then
      space = left_space
   elseif side == "right" then
      space = right_space
   elseif side == "above" then
      space = canvas.Rect.Width - 2 * gap
   end
   local width = math.min(case_item and 460 or 680, math.max(280, space))
   local view = menu_view.new(canvas, width, icons)
   local parent = view.frame.RectTransform
   local visible_rows, rows = {}, {}
   local refresh_at = 0
   if case_item then
      view.on_take = function(key, quantity)
         local character = Character.Controlled
         if portable_case.can_open(character, case_item) then
            portable_case.request_take(character, case_item, key, quantity)
            refresh_at = 0
         end
      end
   end
   view.search.OnTextChangedDelegate = function(_, query)
      view.search_hint.Visible = query == ""
      local matches = matching_rows(rows, query)
      render(view, visible_rows, matches, true)
      visible_rows = matches
      return true
   end

   local function update(draw)
      local current_slots = anchor()
      local height = view.frame.Rect.Height
      local x, y = current_slots.Right + gap, current_slots.Top
      if side == "above" then
         x = current_slots.Center.X - math.floor(width / 2)
         y = current_slots.Top - gap - height
      elseif side == "left" or (not side and x + width + gap > canvas.Rect.Right) then
         x = current_slots.Left - gap - width
      end
      x = math.min(x, canvas.Rect.Right - width - gap)
      y = math.min(y, canvas.Rect.Bottom - height - gap)
      parent.AbsoluteOffset = Point(math.max(gap, x - canvas.Rect.Left), math.max(gap, y - canvas.Rect.Top))

      local now = Timer.GetTime()
      if now >= refresh_at then
         refresh_at = now + REFRESH_INTERVAL
         local count
         rows, count = collect_rows(inventory, case_item ~= nil)
         if case_item then
            view.capacity.Text = ("Занято: %d / %d"):format(count, portable_case.limit)
         end
         local matches = matching_rows(rows, view.search.Text)
         if has_changed(visible_rows, matches) then
            render(view, visible_rows, matches, false)
            visible_rows = matches
         end
      end
      if draw then
         menu_view.draw(view)
      end
   end

   local function close()
      menu_view.close(view)
   end

   local function contains(position)
      if view.frame.Rect.Contains(position) then
         return true
      end
      for _, dialog in pairs(view.dialogs) do
         if dialog.Rect.Contains(position) then
            return true
         end
      end
      return false
   end

   return {
      update = update,
      close = close,
      contains = contains,
      rect = function()
         return view.frame.Rect
      end,
   }
end

---Убирает клиентскую сетку кейса, оставляя его штатный инвентарь доступным игре.
local function patch_case_slots()
   local function skip_case(inventory, args)
      if portable_case.is_case(inventory.GetItemAt(args["slotIndex"])) then
         args.PreventExecution = true
      end
   end

   local inventory_type = "Barotrauma.Inventory"
   local before = Hook.HookMethodType.Before
   Hook.Patch(HOOK_ID, inventory_type, "GetSubInventory", { "System.Int32" }, skip_case, before)
   Hook.Patch(
      HOOK_ID,
      inventory_type,
      "UpdateSubInventory",
      { "System.Single", "System.Int32", "Barotrauma.Camera" },
      skip_case,
      before
   )
   Hook.Patch(
      HOOK_ID,
      inventory_type,
      "DrawSubInventory",
      { "Microsoft.Xna.Framework.Graphics.SpriteBatch", "System.Int32" },
      skip_case,
      before
   )

   -- Ванильный перенос сначала пытается поместить предмет внутрь и при отказе пробует обмен.
   Hook.Patch(HOOK_ID, inventory_type, "TrySwapping", {
      "System.Int32",
      "Barotrauma.Item",
      "Barotrauma.Character",
      "System.Boolean",
      "System.Boolean",
   }, function(inventory, args)
      if args["user"] == Character.Controlled and portable_case.is_case(inventory.GetItemAt(args["index"])) then
         for _, item in ipairs(Inventory.DraggingItems) do
            if item == args["item"] then
               args.PreventExecution = true
               return false
            end
         end
      end
   end, before)

   -- При броске на кейс в мире TryPutItem проверяет место и сохраняет остаток в источнике.
   local world_drop
   Hook.Patch(HOOK_ID, inventory_type, "UpdateDragging", {}, function()
      if Inventory.DraggingItemToWorld and not Inventory.SelectedSlot and PlayerInput.PrimaryMouseButtonReleased() then
         local character = Character.Controlled
         local item = character.FocusedItem
         if portable_case.is_case(item) and character.CanAccessInventory(item.OwnInventory) then
            world_drop = item.OwnInventory
         end
      end
   end, before)
   Hook.Patch(HOOK_ID, inventory_type, "UpdateDragging", {}, function()
      world_drop = nil
   end, Hook.HookMethodType.After)
   local quick_use = 0
   local function mark_quick_use()
      quick_use = quick_use + 1
   end
   local function unmark_quick_use()
      quick_use = quick_use - 1
   end
   for _, method in ipairs({ "GetQuickUseAction", "QuickUseItem" }) do
      Hook.Patch(HOOK_ID, "Barotrauma.CharacterInventory", method, mark_quick_use, before)
      Hook.Patch(HOOK_ID, "Barotrauma.CharacterInventory", method, unmark_quick_use, Hook.HookMethodType.After)
   end

   -- Быстрое использование оставляет кейс за пределами выбора экипированных получателей.
   Hook.Patch(HOOK_ID, inventory_type, "CanBePut", { "Barotrauma.Item" }, function(inventory, args)
      if inventory == world_drop then
         args.PreventExecution = true
         return true
      end
      local owner = inventory.Owner
      if
         quick_use > 0
         and owner
         and LuaUserData.IsTargetType(owner, "Barotrauma.Item")
         and portable_case.is_case(owner)
      then
         args.PreventExecution = true
         return false
      end
   end, before)
   Hook.Patch(
      HOOK_ID,
      "Barotrauma.ItemInventory",
      "FindAllowedSlot",
      { "Barotrauma.Item", "System.Boolean" },
      function(inventory, args)
         if quick_use > 0 and portable_case.is_case(inventory.Owner) then
            args.PreventExecution = true
            return -1
         end
      end,
      before
   )
end

---Подключает два независимых меню к интерфейсу игрового экрана.
---@param mod_path string
function menu_prototype.start(mod_path)
   patch_case_slots()
   local icons = menu_view.load_icons(mod_path)
   local cabinet, cabinet_menu, active_case

   local function close_case()
      if active_case then
         active_case.menu.close()
         active_case = nil
      end
   end

   local function close_cabinet()
      if cabinet_menu then
         cabinet_menu.close()
         cabinet_menu, cabinet = nil, nil
      end
   end

   local function close()
      close_case()
      close_cabinet()
   end

   local function update_case(character)
      local dragging = #Inventory.DraggingItems > 0
      local now = Timer.GetTime()
      local hovered = Inventory.SelectedSlot
      if
         hovered
         and hovered.Slot.MouseOn()
         and (
            hovered.ParentInventory == character.Inventory or (cabinet and hovered.ParentInventory == cabinet.Inventory)
         )
      then
         local item = hovered.ParentInventory.GetItemAt(hovered.SlotIndex)
         if portable_case.can_open(character, item) then
            if active_case and active_case.item == item and active_case.parent == hovered.ParentInventory then
               active_case.slot = hovered
               active_case.expires_at = now + HOVER_GRACE
            elseif not dragging then
               close_case()
               local current = {
                  item = item,
                  parent = hovered.ParentInventory,
                  slot = hovered,
                  expires_at = now + HOVER_GRACE,
               }
               local function anchor()
                  local slot = current.slot.Slot
                  local bounds = slot.Rect
                  return Rectangle(
                     bounds.X + math.floor(slot.DrawOffset.X),
                     bounds.Y + math.floor(slot.DrawOffset.Y),
                     bounds.Width,
                     bounds.Height
                  )
               end
               local side = "above"
               if cabinet and current.parent == cabinet.Inventory then
                  local container = cabinet
                  anchor = function()
                     return container.GuiFrame.Rect
                  end
                  side = cabinet_menu.rect().X >= anchor().X and "left" or "right"
               end
               current.menu = open(item.OwnInventory, icons, anchor, item, side)
               active_case = current
            end
         end
      end

      if not active_case then
         return
      end
      local current = active_case
      if
         not portable_case.can_open(character, current.item)
         or current.item.ParentInventory ~= current.parent
         or current.parent.GetItemAt(current.slot.SlotIndex) ~= current.item
         or (current.parent ~= character.Inventory and (not cabinet or current.parent ~= cabinet.Inventory))
      then
         close_case()
         return
      end
      if current.menu.contains(PlayerInput.MousePosition) and not dragging then
         current.expires_at = now + HOVER_GRACE
      elseif now > current.expires_at then
         close_case()
         return
      end
      current.menu.update(not dragging)
   end

   Hook.Patch(HOOK_ID, "Barotrauma.GameScreen", "AddToGUIUpdateList", {}, function()
      local character = Character.Controlled
      if not character or GUI.PauseMenuOpen or GUI.SettingsMenuOpen then
         close()
         return
      end
      local selected = selected_cabinet()
      if selected ~= cabinet then
         close_cabinet()
         if selected then
            cabinet = selected
            cabinet_menu = open(selected.Inventory, icons, function()
               return selected.GuiFrame.Rect
            end)
         end
      end
      if cabinet_menu then
         cabinet_menu.update(true)
      end
      update_case(character)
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
