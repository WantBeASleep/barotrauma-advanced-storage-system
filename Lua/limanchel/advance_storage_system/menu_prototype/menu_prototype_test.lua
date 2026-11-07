local busted = require("busted")
local assert = require("luassert")

-- selene: allow(global_usage)
local globals = _G
local MODULE = "limanchel.advance_storage_system.menu_prototype.menu_prototype"
local VIEW = "limanchel.advance_storage_system.menu_view.menu_view"
local global_names = { "GUI", "Character", "Inventory", "Hook", "Networking", "Timer", "Point" }

busted.describe("Состояние предметов в меню хранилища", function()
   local saved = {}
   local old_module, old_view
   busted.after_each(function()
      package.loaded[MODULE], package.loaded[VIEW] = old_module, old_view
      for _, name in ipairs(global_names) do
         globals[name] = saved[name]
      end
   end)

   busted.it(
      "повторяет штатные условия показа и обновляет строку при полном состоянии",
      function()
         for _, name in ipairs(global_names) do
            saved[name] = globals[name]
         end
         old_module, old_view = package.loaded[MODULE], package.loaded[VIEW]

         local inventory = {}
         local function item(id, condition, full, hidden, contained_indicator)
            local result = {
               ID = id,
               Name = tostring(id),
               Prefab = {
                  Identifier = tostring(id),
                  HideConditionBar = hidden,
                  GetMaxStackSize = function()
                     return 1
                  end,
               },
               ParentInventory = inventory,
               ConditionPercentage = condition,
               IsFullCondition = full,
               Quality = 0,
               HasTag = function()
                  return false
               end,
            }
            if contained_indicator then
               result.OwnInventory = { Capacity = 0, Container = { ShowConditionInContainedStateIndicator = true } }
            end
            return result
         end
         local items = {
            item(1, 100, true, false),
            item(2, 42, false, false),
            item(3, 23, false, true),
            item(4, 60, false, false, true),
            item(5, 0, false, false),
         }
         inventory.AllItems = function(_, previous)
            return items[previous and previous.ID + 1 or 1]
         end
         inventory.Container = {
            DrawInventory = true,
            CanBeSelected = true,
            GuiFrame = { Visible = true, Rect = { Left = 100, Right = 400, Top = 100 } },
            Inventory = inventory,
         }
         local cabinet = { Prefab = { Identifier = "steelcabinet" }, OwnInventory = inventory }
         inventory.Owner = cabinet
         globals.Character = {
            Controlled = {
               SelectedItem = cabinet,
               CanInteractWith = function()
                  return true
               end,
               CanAccessInventory = function()
                  return true
               end,
            },
         }
         globals.Inventory = { DraggingItems = {} }
         globals.GUI = { Canvas = { Instance = { Rect = { Left = 0, Top = 0, Right = 1280, Bottom = 720 } } } }
         globals.Point = function(x, y)
            return { X = x, Y = y }
         end
         local now = 0
         local update, rows
         globals.Timer = {
            GetTime = function()
               return now
            end,
         }
         globals.Hook = {
            HookMethodType = { Before = 0, After = 1 },
            Add = function() end,
            Patch = function(_, _, method, _, callback)
               if method == "AddToGUIUpdateList" then
                  update = callback
               end
            end,
         }
         globals.Networking = { Receive = function() end }
         package.loaded[VIEW] = {
            load_icons = function()
               return {}
            end,
            new = function()
               return {
                  row_height = 64,
                  frame = { Rect = { Height = 408 }, RectTransform = {} },
                  list = {
                     Spacing = 4,
                     TotalSize = 0,
                     BarScroll = 0,
                     Content = { Rect = { Height = 300 } },
                     UpdateScrollBarSize = function() end,
                  },
                  search = { Text = "" },
                  search_hint = {},
                  quantities = {},
               }
            end,
            replace_rows = function(_, current)
               rows = current
            end,
            update_quantities = function() end,
            draw = function() end,
         }
         package.loaded[MODULE] = nil
         local menu_prototype = require(MODULE)
         menu_prototype.start("тест")
         update()

         assert.equals(5, #rows)
         assert.is_nil(rows[1].condition)
         assert.equals(42, rows[2].condition)
         assert.is_nil(rows[3].condition)
         assert.is_nil(rows[4].condition)
         assert.equals(0, rows[5].condition)

         items[2].IsFullCondition = true
         items[2].ConditionPercentage = 100
         now = 1
         update()
         assert.is_nil(rows[2].condition)
      end
   )
end)
