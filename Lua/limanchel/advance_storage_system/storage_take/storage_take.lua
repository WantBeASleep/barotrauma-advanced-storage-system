local storage_take = {}
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")

local TAKE_MESSAGE = "limanchel.advance_storage_system.storage_take.take"
local BLOCKED_MESSAGE = "limanchel.advance_storage_system.storage_take.blocked"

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

---Возвращает доступный инвентарь выбранного шкафа.
---@param character Barotrauma.Character?
---@return Barotrauma.ItemInventory?
function storage_take.cabinet_inventory(character)
   local item = character and character.SelectedItem
   if not item or item.Removed or not CABINETS[tostring(item.Prefab.Identifier)] then
      return nil
   end
   local inventory = item.OwnInventory
   if not inventory then
      return nil
   end
   local container = inventory.Container
   if
      container.DrawInventory
      and container.CanBeSelected
      and character.CanInteractWith(item)
      and character.CanAccessInventory(inventory)
   then
      return inventory
   end
end

---Объединяет совместимые предметы независимо от числа физических стаков.
function storage_take.row_key(item, inventory)
   if item.Prefab.GetMaxStackSize(inventory) > 1 then
      local condition = item.IsFullCondition and "full" or (math.abs(item.Condition) < 0.0001 and "empty")
      if condition then
         return tostring(item.Prefab.Identifier) .. ":" .. item.Quality .. ":" .. condition
      end
   end
   return tostring(item.ID)
end

local function is_mobile_storage(item)
   return item.HasTag("mobilecontainer") or item.HasTag("crate") or item.HasTag("cargocontainer")
end

---Обходит прямое содержимое кейса или раскрывает вложенные хранилища шкафа.
---@param inventory Barotrauma.ItemInventory
---@param direct boolean
---@param visit fun(item: Barotrauma.Item, source: Barotrauma.ItemInventory, mobile_storage: boolean)
function storage_take.visit_items(inventory, direct, visit)
   for item in inventory.AllItems do
      if not item.Removed and item.ParentInventory == inventory then
         local nested = item.OwnInventory
         local mobile_storage = nested ~= nil and is_mobile_storage(item)
         if mobile_storage and not direct then
            storage_take.visit_items(nested, false, visit)
         else
            visit(item, inventory, mobile_storage)
         end
      end
   end
end

---Переносит доступную часть строки и сообщает об отказе размещения.
function storage_take.take(character, item, key, count)
   if
      not character
      or not character.Inventory
      or not item
      or item.Removed
      or type(count) ~= "number"
      or count < 1
      or count % 1 ~= 0
   then
      return 0, false
   end

   local inventory = item.OwnInventory
   local direct = portable_case.is_case(item)
   if direct then
      if not portable_case.can_open(character, item) then
         return 0, false
      end
   elseif not inventory or character.SelectedItem ~= item or storage_take.cabinet_inventory(character) ~= inventory then
      return 0, false
   end

   -- Перенос меняет исходный инвентарь, поэтому обходим снимок строки.
   local candidates = {}
   storage_take.visit_items(inventory, direct, function(candidate, source)
      if storage_take.row_key(candidate, inventory) == key then
         candidates[#candidates + 1] = { item = candidate, source = source }
      end
   end)

   local taken, blocked = 0, false
   local destination = character.Inventory
   for _, entry in ipairs(candidates) do
      if taken >= count then
         break
      end
      local candidate = entry.item
      if
         not candidate.Removed
         and candidate.ParentInventory == entry.source
         and candidate.IsOwnedBy(item)
         and character.CanAccessInventory(entry.source)
         and candidate.IsInteractable(character)
         and storage_take.row_key(candidate, inventory) == key
      then
         -- HashSet в MoonSharp возвращается как итератор. Таблица преобразуется в IEnumerable.
         local slots = {}
         for slot in candidate.AllowedSlots do
            slots[#slots + 1] = slot
         end
         if destination.TryPutItem(candidate, character, slots) and candidate.ParentInventory == destination then
            taken = taken + 1
         else
            blocked = true
         end
      end
   end
   return taken, blocked and taken < count
end

function storage_take.request(character, item, key, count, menu_id)
   if Game.IsMultiplayer then
      local message = Networking.Start(TAKE_MESSAGE)
      message.WriteUInt16(item.ID)
      message.WriteUInt16(count)
      message.WriteString(key)
      message.WriteInt32(menu_id)
      Networking.Send(message)
      return false
   end

   local _, blocked = storage_take.take(character, item, key, count)
   return blocked
end

function storage_take.receive_blocked(on_blocked)
   Networking.Receive(BLOCKED_MESSAGE, function(message)
      on_blocked(message.ReadInt32(), message.ReadString())
   end)
end

function storage_take.start()
   if not SERVER then
      return
   end

   Networking.Receive(TAKE_MESSAGE, function(message, client)
      local item = Entity.FindEntityByID(message.ReadUInt16())
      local count = message.ReadUInt16()
      local key = message.ReadString()
      local menu_id = message.ReadInt32()
      if not client or not item or not LuaUserData.IsTargetType(item, "Barotrauma.Item") then
         return
      end

      local _, blocked = storage_take.take(client.Character, item, key, count)
      if blocked then
         local response = Networking.Start(BLOCKED_MESSAGE)
         response.WriteInt32(menu_id)
         response.WriteString(key)
         Networking.Send(response, client.Connection)
      end
   end)
end

return storage_take
