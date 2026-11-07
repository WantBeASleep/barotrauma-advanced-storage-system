local busted = require("busted")
local assert = require("luassert")
local portable_case = require("limanchel.advance_storage_system.portable_case.portable_case")

local describe, it = busted.describe, busted.it

describe("Переносной кейс", function()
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
