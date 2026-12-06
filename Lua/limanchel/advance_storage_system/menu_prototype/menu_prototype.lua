local menu_prototype = {}
local favorites = require("limanchel.advance_storage_system.favorites.favorites")
local menu_view = require("limanchel.advance_storage_system.menu_view.menu_view")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")

local HOOK_ID = "limanchel.advance_storage_system.menu_prototype"
local REFRESH_INTERVAL = 0.2
local HOVER_GRACE = 0.45

---Возвращает выбранный шкаф со штатной панелью слотов.
---@return Barotrauma.Items.Components.ItemContainer?
local function selected_cabinet()
   local inventory = storage_take.cabinet_inventory(Character.Controlled)
   if inventory and inventory.Container.GuiFrame.Visible then
      return inventory.Container
   end
end

---В шкафу разворачивает вложенные хранилища. В кейсе показывает прямое содержимое.
---@param inventory Barotrauma.ItemInventory
---@param direct boolean
---@param is_favorite fun(identifier: string): boolean
---@return menu_prototype.Row[]
local function collect_rows(inventory, direct, is_favorite)
   local rows, by_key = {}, {}

   storage_take.visit_items(inventory, direct, function(item, _, mobile_storage)
      local nested = item.OwnInventory
      local key = storage_take.row_key(item, inventory)
      local row = by_key[key]
      if row then
         row.count = row.count + 1
      else
         local slots, slot_ids = {}, {}
         local condition
         -- Условия показа собственного состояния из штатного Inventory.DrawSlot.
         if
            not item.IsFullCondition
            and not item.Prefab.HideConditionBar
            and (not nested or not nested.Container.ShowConditionInContainedStateIndicator)
         then
            condition = math.floor(math.min(100, math.max(0, item.ConditionPercentage)) + 0.5)
         end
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
            sort_name = menu_view.fold_name(item.Name),
            favorite = is_favorite(tostring(item.Prefab.Identifier)),
            count = 1,
            condition = condition,
            quality = item.Quality,
            slots = slots,
            slots_key = table.concat(slot_ids, ","),
         }
         by_key[key] = row
         rows[#rows + 1] = row
      end
   end)
   table.sort(rows, function(left, right)
      if left.favorite ~= right.favorite then
         return left.favorite
      end
      if left.sort_name == right.sort_name then
         return left.key < right.key
      end
      return left.sort_name < right.sort_name
   end)
   return rows
end

---@param rows menu_prototype.Row[]
---@param query string
---@param matches_categories fun(prefab: Barotrauma.ItemPrefab): boolean
---@return menu_prototype.Row[]
local function matching_rows(rows, query, matches_categories)
   local matches = {}
   query = menu_view.fold_name(query:match("^%s*(.-)%s*$"))
   for _, row in ipairs(rows) do
      if row.sort_name:find(query, 1, true) and matches_categories(row.item.Prefab) then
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
   local step = height + list.Spacing
   local old_range = math.max(0, list.TotalSize - list.Content.Rect.Height)
   local offset = list.BarScroll * old_range
   local index = math.floor(offset / step) + 1
   local anchor = previous[index]
   menu_view.replace_rows(view, rows)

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
         or row.favorite ~= old.favorite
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
---@param menu_id integer
---@param case_item Barotrauma.Item?
---@param side string?
---@param preferences menu_prototype.Preferences
local function open(inventory, icons, anchor, menu_id, case_item, side, preferences)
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
   local width = math.min(460, math.max(280, space))
   local view = menu_view.new(canvas, width, icons)
   view.is_favorite = preferences.is_favorite
   view.list_favorites = preferences.list_favorites
   view.set_favorite = preferences.set_favorite
   local parent = view.frame.RectTransform
   local visible_rows, rows = {}, {}
   local refresh_at = 0
   view.on_take = function(key, quantity)
      local character = Character.Controlled
      if character and storage_take.request(character, inventory.Owner, key, quantity, menu_id) then
         menu_view.flash_row(view, key)
      end
      refresh_at = 0
   end
   local function show_matches(query, reset)
      local matches = matching_rows(rows, query, view.matches_categories)
      if reset or has_changed(visible_rows, matches) then
         render(view, visible_rows, matches, reset)
         visible_rows = matches
      end
   end
   view.search.OnTextChangedDelegate = function(_, query)
      view.search_hint.Visible = query == ""
      show_matches(query, true)
      return true
   end
   view.on_categories_changed = function()
      show_matches(view.search.Text, true)
   end

   local function refresh()
      rows = collect_rows(inventory, case_item ~= nil, preferences.is_favorite)
      local present = {}
      for _, row in ipairs(rows) do
         present[row.key] = true
      end
      for key in pairs(view.quantities) do
         if not present[key] then
            view.quantities[key] = nil
            view.failures[key] = nil
         end
      end
      show_matches(view.search.Text, false)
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
         refresh()
      end
      menu_view.update_quantities(view)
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
      id = menu_id,
      refresh_favorites = function()
         refresh()
         menu_view.refresh_favorites(view)
      end,
      flash_row = function(key)
         menu_view.flash_row(view, key)
         refresh_at = 0
      end,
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
   local next_menu_id = 0
   local model
   local function refresh_open_menus()
      if cabinet_menu then
         cabinet_menu.refresh_favorites()
      end
      if active_case then
         active_case.menu.refresh_favorites()
      end
   end

   local function load_favorites()
      local err
      model, err = favorites.open()
      if err then
         print("[Advance Storage System] " .. err:error())
      else
         refresh_open_menus()
      end
   end
   local preferences = {}
   function preferences.is_favorite(id)
      return model ~= nil and model:is_favorite(id)
   end
   function preferences.list_favorites()
      return model and model:list() or {}
   end
   function preferences.set_favorite(id, enabled)
      if not model then
         load_favorites()
         if not model then
            return
         end
      end
      local ok, err = model:set_favorite(id, enabled)
      if not ok then
         print("[Advance Storage System] " .. err:error())
         return
      end
      refresh_open_menus()
   end

   local function open_menu(inventory, anchor, case_item, side)
      if not model then
         load_favorites()
      end
      next_menu_id = next_menu_id + 1
      return open(inventory, icons, anchor, next_menu_id, case_item, side, preferences)
   end

   storage_take.receive_blocked(function(menu_id, key)
      if cabinet_menu and cabinet_menu.id == menu_id then
         cabinet_menu.flash_row(key)
      elseif active_case and active_case.menu.id == menu_id then
         active_case.menu.flash_row(key)
      end
   end)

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
            hovered.ParentInventory == character.Inventory
            or (cabinet and hovered.ParentInventory == cabinet.Inventory)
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
               current.menu = open_menu(item.OwnInventory, anchor, item, side)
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
            cabinet_menu = open_menu(selected.Inventory, function()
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
