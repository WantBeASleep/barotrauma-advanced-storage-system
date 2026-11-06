local busted = require("busted")
local assert = require("luassert")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")

local describe, it = busted.describe, busted.it

local function make_item(id, inventory)
   return {
      ID = id,
      Prefab = {
         Identifier = "iron",
         GetMaxStackSize = function()
            return 63
         end,
      },
      Quality = 0,
      IsFullCondition = true,
      Condition = 100,
      ParentInventory = inventory,
      AllowedSlots = function(_, previous)
         if not previous then
            return "Any"
         end
      end,
      IsInteractable = function()
         return true
      end,
   }
end

local function make_case(size)
   local items = {}
   local inventory = {
      AllItems = function(_, index)
         return items[index and index.ID + 1 or 1]
      end,
   }
   for id = 1, size do
      items[id] = make_item(id, inventory)
   end
   local item = { Prefab = { Identifier = "ass_portable_case" }, OwnInventory = inventory }
   return item, items
end

describe("Переносной кейс", function()
   it(
      "ограничивает число непосредственных предметов, сохраняя возможность переместить свой предмет",
      function()
         local item, items = make_case(1024)
         items[1].OwnInventory = make_case(1024).OwnInventory
         assert.equals(1024, portable_case.count(item.OwnInventory))
         assert.is_false(portable_case.can_add(item.OwnInventory, make_item(1025)))
         assert.is_true(portable_case.can_add(item.OwnInventory, items[1]))
         local almost_full = make_case(1023)
         assert.is_true(portable_case.can_add(almost_full.OwnInventory, make_item(1024)))
      end
   )

   it(
      "выдаёт только подходящие и помещающиеся предметы из актуального инвентаря",
      function()
         local item, items = make_case(5)
         items[1].Quality = 1
         items[2].ParentInventory = {}
         items[3].Removed = true
         local received = {}
         local player_inventory = {}
         item.ParentInventory = player_inventory
         local character = {
            CanAccessInventory = function(inventory)
               return inventory == item.OwnInventory or inventory == player_inventory
            end,
            Inventory = player_inventory,
         }
         player_inventory.TryPutItem = function(candidate, _, slots)
            assert.same({ "Any" }, slots)
            if #received == 1 then
               return false
            end
            received[#received + 1] = candidate
            candidate.ParentInventory = player_inventory
            return true
         end
         local key = portable_case.row_key(items[4], item.OwnInventory)
         assert.equals(1, portable_case.take(character, item, key, 5))
         assert.same({ items[4] }, received)
         assert.equals(item.OwnInventory, items[5].ParentInventory)
         character.CanAccessInventory = function()
            return false
         end
         assert.equals(0, portable_case.take(character, item, key, 1))
      end
   )

   it(
      "сохраняет принятые предметы при обработке устаревшего снимка кейса",
      function()
         local function slot(initial)
            return setmetatable({
               Add = function(id)
                  initial[#initial + 1] = id
               end,
               RemoveAt = function(index)
                  table.remove(initial, index + 1)
               end,
            }, {
               __index = function(_, index)
                  if index == "Count" then
                     return #initial
                  end
                  return initial[index + 1]
               end,
            })
         end

         local first, second = { 30, 30, 40 }, { 20 }
         local accepted = { { ID = 20 } }
         local inventory = {
            Capacity = 2,
            GetItemsAt = function(index)
               return index == 0 and accepted or {}
            end,
         }

         portable_case.preserve_items(inventory, { slot(first), slot(second) }, function(id)
            return id == 30
         end)
         assert.same({ 30, 20 }, first)
         assert.same({}, second)
      end
   )
end)
