-- Требует quickstart, enablecheats и spawnitem ass_portable_case/steel inventory.
-- Меняет только мир изолированного стенда; оставляет шкаф открытым для снимка.
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")
local character = assert(Character.Controlled, "Нет управляемого персонажа")
local console = LuaUserData.CreateStatic("Barotrauma.DebugConsole")
console.IsOpen = false
local case_item, steel
for item in character.Inventory.AllItems do
   if portable_case.is_case(item) then
      case_item = item
   elseif tostring(item.Prefab.Identifier) == "steel" then
      steel = item
   end
end
assert(case_item and steel, "Не созданы кейс и сталь")
assert(case_item.OwnInventory.Capacity == 255, "Изменилась вместимость кейса")
assert(case_item.OwnInventory.TryPutItem(steel, character), "Сталь не помещается в кейс")
assert(portable_case.can_open(character, case_item), "Кейс в инвентаре недоступен")
local taken, blocked = storage_take.take(character, case_item, storage_take.row_key(steel, case_item.OwnInventory), 1)
assert(
   taken == 1 and not blocked and steel.ParentInventory == character.Inventory,
   "Выдача из кейса не работает"
)

local cabinet
for item in Item.ItemList do
   local identifier = tostring(item.Prefab.Identifier)
   if identifier == "steelcabinet" or identifier == "suppliescabinet" or identifier == "mediumsteelcabinet" then
      cabinet = item
      break
   end
end
assert(cabinet, "На подлодке нет тестового шкафа")
character.TeleportTo(cabinet.WorldPosition)
character.SelectedItem = cabinet

assert(storage_take.cabinet_inventory(character) == cabinet.OwnInventory, "Шкаф недоступен")
-- Создание и вёрстку меню проверяет следующий GPU-снимок, после обновления GUI.
return { case_capacity = 255, case_transfer = true, cabinet_selected = true }
