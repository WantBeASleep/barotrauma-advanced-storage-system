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
   for _, candidate in ipairs(candidates) do
      if taken >= count then
         break
      end
      if
         not candidate.Removed
         and candidate.ParentInventory == inventory
         and candidate.IsInteractable(character)
         and character.Inventory.TryPutItem(candidate, character, candidate.AllowedSlots)
         and candidate.ParentInventory == character.Inventory
      then
         taken = taken + 1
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
      Networking.Receive(TAKE_MESSAGE, function(message, client)
         local item = Entity.FindEntityByID(message.ReadUInt16())
         local count = message.ReadUInt16()
         local key = message.ReadString()
         if client and item and LuaUserData.IsTargetType(item, "Barotrauma.Item") and count <= portable_case.limit then
            portable_case.take(client.Character, item, key, count)
         end
      end)
   end
end

return portable_case
