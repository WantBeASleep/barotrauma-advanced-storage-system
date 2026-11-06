local portable_case = {}

local ITEM_ID = "ass_portable_case"
local TAKE_MESSAGE = "limanchel.advance_storage_system.portable_case.take"
local HOOK_ID = "limanchel.advance_storage_system.portable_case"

portable_case.limit = 1024

---Проверяет тип конкретного предмета.
function portable_case.is_case(item)
   return item ~= nil and not item.Removed and tostring(item.Prefab.Identifier) == ITEM_ID
end

---Считает непосредственно лежащие в кейсе экземпляры.
function portable_case.count(inventory)
   local count = 0
   for _ in inventory.AllItems do
      count = count + 1
   end
   return count
end

---Перемещение внутри кейса не расходует дополнительное место.
function portable_case.can_add(inventory, item)
   return item ~= nil and (item.ParentInventory == inventory or portable_case.count(inventory) < portable_case.limit)
end

---Объединяет совместимые предметы независимо от числа физических стаков.
function portable_case.row_key(item, inventory)
   if item.Prefab.GetMaxStackSize(inventory) > 1 then
      local condition = item.IsFullCondition and "full" or (math.abs(item.Condition) < 0.0001 and "empty")
      if condition then
         return tostring(item.Prefab.Identifier) .. ":" .. item.Quality .. ":" .. condition
      end
   end
   return tostring(item.ID)
end

---Доступен только кейс у самого персонажа или в открытом им хранилище.
function portable_case.can_open(character, item)
   if not character or not portable_case.is_case(item) then
      return false
   end
   local parent, inventory = item.ParentInventory, item.OwnInventory
   return parent ~= nil
      and (parent == character.Inventory or (character.SelectedItem ~= nil and parent.Owner == character.SelectedItem))
      and inventory ~= nil
      and character.CanAccessInventory(parent)
      and character.CanAccessInventory(inventory)
end

---Забирает доступную часть запрошенной строки из актуального инвентаря.
function portable_case.take(character, item, key, count)
   if type(count) ~= "number" or count < 1 or count % 1 ~= 0 or not portable_case.can_open(character, item) then
      return 0
   end
   local inventory = item.OwnInventory
   local candidates = {}
   for candidate in inventory.AllItems do
      if
         not candidate.Removed
         and candidate.ParentInventory == inventory
         and portable_case.row_key(candidate, inventory) == key
      then
         candidates[#candidates + 1] = candidate
      end
   end

   -- Перенос меняет исходный инвентарь, поэтому обходим снимок строки.
   local taken = 0
   local destination = character.Inventory
   for _, candidate in ipairs(candidates) do
      if taken >= count then
         break
      end
      if not candidate.Removed and candidate.ParentInventory == inventory and candidate.IsInteractable(character) then
         -- HashSet в MoonSharp возвращается как итератор. Таблица преобразуется в IEnumerable.
         local slots = {}
         for slot in candidate.AllowedSlots do
            slots[#slots + 1] = slot
         end
         if destination.TryPutItem(candidate, character, slots) and candidate.ParentInventory == destination then
            taken = taken + 1
         end
      end
   end
   return taken
end

function portable_case.request_take(character, item, key, count)
   if Game.IsMultiplayer then
      local message = Networking.Start(TAKE_MESSAGE)
      message.WriteUInt16(item.ID)
      message.WriteUInt16(count)
      message.WriteString(key)
      Networking.Send(message)
   else
      portable_case.take(character, item, key, count)
   end
end

---Принимает снимок от клиента как добавления и сохраняет фактические позиции старых предметов.
function portable_case.preserve_items(inventory, received, can_receive)
   local current_slots = {}
   for index = 0, inventory.Capacity - 1 do
      for _, item in ipairs(inventory.GetItemsAt(index)) do
         current_slots[item.ID] = index + 1
      end
   end

   local included = {}
   for index, slot in ipairs(received) do
      for position = slot.Count - 1, 0, -1 do
         local id = slot[position]
         local current = current_slots[id]
         if included[id] or (current and current ~= index) or (not current and not can_receive(id)) then
            slot.RemoveAt(position)
         else
            included[id] = true
         end
      end
   end
   for id, index in pairs(current_slots) do
      if not included[id] then
         received[index].Add(id)
      end
   end
end

local function start_server()
   local inventory_type = "Barotrauma.Inventory"
   local list_type = "System.Collections.Generic.List`1[System.UInt16]"
   if not LuaUserData.IsRegistered(list_type) then
      LuaUserData.RegisterType(list_type)
   end

   local sender
   Hook.Patch(HOOK_ID, inventory_type, "ServerEventRead", function(inventory, args)
      local owner = inventory.Owner
      if owner and LuaUserData.IsTargetType(owner, "Barotrauma.Item") and portable_case.is_case(owner) then
         sender = args["sender"]
      end
   end, Hook.HookMethodType.Before)
   Hook.Patch(HOOK_ID, inventory_type, "ServerEventRead", function()
      sender = nil
   end, Hook.HookMethodType.After)

   -- После сборки всех фрагментов, до применения снимка. Изъятие идёт через отдельный запрос.
   Hook.Patch(HOOK_ID, inventory_type, "SharedRead", function(inventory, args)
      if sender and args["readyToApply"] then
         portable_case.preserve_items(inventory, args["receivedItemIds"], function(id)
            local item = Entity.FindEntityByID(id)
            return item and LuaUserData.IsTargetType(item, "Barotrauma.Item") and item.CanClientAccess(sender)
         end)
      end
   end, Hook.HookMethodType.After)

   Networking.Receive(TAKE_MESSAGE, function(message, client)
      local item = Entity.FindEntityByID(message.ReadUInt16())
      local count = message.ReadUInt16()
      local key = message.ReadString()
      if client and item and LuaUserData.IsTargetType(item, "Barotrauma.Item") and count <= portable_case.limit then
         portable_case.take(client.Character, item, key, count)
      end
   end)
end

function portable_case.start()
   local inventory_type = "Barotrauma.ItemInventory"
   Hook.Patch(
      HOOK_ID,
      inventory_type,
      "FindAllowedSlot",
      { "Barotrauma.Item", "System.Boolean" },
      function(inventory, args)
         if portable_case.is_case(inventory.Owner) and not portable_case.can_add(inventory, args["item"]) then
            args.PreventExecution = true
            return -1
         end
      end,
      Hook.HookMethodType.Before
   )

   -- Серверная синхронизация ванильного перетаскивания передаёт точный индекс слота.
   Hook.Patch(HOOK_ID, inventory_type, "TryPutItem", {
      "Barotrauma.Item",
      "System.Int32",
      "System.Boolean",
      "System.Boolean",
      "Barotrauma.Character",
      "System.Boolean",
      "System.Boolean",
      "System.Boolean",
   }, function(inventory, args)
      if portable_case.is_case(inventory.Owner) and not portable_case.can_add(inventory, args["item"]) then
         args.PreventExecution = true
         return false
      end
   end, Hook.HookMethodType.Before)

   if SERVER then
      start_server()
   end
end

return portable_case
