local portable_case = {}

local ITEM_ID = "ass_portable_case"
local HOOK_ID = "limanchel.advance_storage_system.portable_case"

---Проверяет тип конкретного предмета.
function portable_case.is_case(item)
   return item ~= nil and not item.Removed and tostring(item.Prefab.Identifier) == ITEM_ID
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

function portable_case.start()
   if not SERVER then
      return
   end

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

end

return portable_case
