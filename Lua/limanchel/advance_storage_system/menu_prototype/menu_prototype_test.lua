local busted = require("busted")
local assert = require("luassert")

-- selene: allow(global_usage)
local globals = _G
local MODULE = "limanchel.advance_storage_system.menu_prototype.menu_prototype"
local VIEW = "limanchel.advance_storage_system.menu_view.menu_view"
local FAVORITES = "limanchel.advance_storage_system.favorites.favorites"
local global_names = { "GUI", "Character", "Inventory", "Hook", "Networking", "Timer", "Point", "PlayerInput" }

busted.describe("Состояние предметов в меню хранилища", function()
   local saved = {}
   local now, items, inventory, view, views, update
   local old_module, old_view, old_favorites
   busted.after_each(function()
      package.loaded[MODULE], package.loaded[VIEW] = old_module, old_view
      package.loaded[FAVORITES] = old_favorites
      for _, name in ipairs(global_names) do
         globals[name] = saved[name]
      end
   end)

   busted.before_each(function()
      for _, name in ipairs(global_names) do
         saved[name] = globals[name]
      end
      old_module, old_view = package.loaded[MODULE], package.loaded[VIEW]
      old_favorites = package.loaded[FAVORITES]

      inventory = {}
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
      items = {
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
         GuiFrame = { Visible = true, Rect = { X = 100, Left = 100, Right = 400, Top = 100 } },
         Inventory = inventory,
      }
      inventory.GetItemAt = function(index)
         return items[index + 1]
      end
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
      now = 0
      views = {}
      globals.PlayerInput = { MousePosition = {} }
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
      local selected = {}
      package.loaded[FAVORITES] = {
         open = function()
            return {
               is_favorite = function(_, id)
                  return selected[id] == true
               end,
               set_favorite = function(_, id, enabled)
                  selected[id] = enabled
                  return true
               end,
               list = function()
                  return {}
               end,
            }
         end,
      }
      package.loaded[VIEW] = {
         fold_name = string.lower,
         refresh_favorites = function(current_view)
            current_view.refreshed = true
         end,
         load_icons = function()
            return {}
         end,
         new = function()
            view = {
               row_height = 64,
               frame = {
                  Rect = {
                     X = 720,
                     Height = 408,
                     Contains = function()
                        return false
                     end,
                  },
                  RectTransform = {},
               },
               list = {
                  Spacing = 4,
                  TotalSize = 0,
                  BarScroll = 0,
                  Content = { Rect = { Height = 300 } },
                  UpdateScrollBarSize = function() end,
               },
               search = { Text = "" },
               search_hint = {},
               dialogs = {},
               quantities = {},
               matches_categories = function()
                  return true
               end,
            }
            views[#views + 1] = view
            return view
         end,
         replace_rows = function(current_view, current)
            current_view.rows = current
         end,
         update_quantities = function() end,
         draw = function() end,
      }
      package.loaded[MODULE] = nil
      local menu_prototype = require(MODULE)
      menu_prototype.start("тест")
   end)

   busted.it(
      "повторяет штатные условия показа и обновляет строку при полном состоянии",
      function()
         update()
         assert.equals(5, #view.rows)
         assert.is_nil(view.rows[1].condition)
         assert.equals(42, view.rows[2].condition)
         assert.is_nil(view.rows[3].condition)
         assert.is_nil(view.rows[4].condition)
         assert.equals(0, view.rows[5].condition)

         items[2].IsFullCondition = true
         items[2].ConditionPercentage = 100
         now = 1
         update()
         assert.is_nil(view.rows[2].condition)
      end
   )

   busted.it(
      "сразу обновляет порядок и выделение с учётом поиска и категорий",
      function()
         update()
         view.set_favorite("5", true)
         assert.equals("5", view.rows[1].name)
         assert.is_true(view.rows[1].favorite)
         assert.equals(5, #view.rows)
         view.set_favorite("5", false)
         assert.equals("5", view.rows[5].name)
         assert.is_false(view.rows[5].favorite)

         view.search.Text = "3"
         view.search.OnTextChangedDelegate(nil, "3")
         view.set_favorite("3", true)
         assert.equals(1, #view.rows)
         assert.is_true(view.rows[1].favorite)
         view.matches_categories = function()
            return false
         end
         view.on_categories_changed()
         assert.equals(0, #view.rows)
      end
   )

   local function open_case()
      local case_inventory = {}
      local inner_item = items[5]
      inner_item.ParentInventory = case_inventory
      case_inventory.AllItems = function(_, previous)
         if not previous then
            return inner_item
         end
      end
      local case_item = {
         ID = 5,
         Prefab = { Identifier = "ass_portable_case" },
         OwnInventory = case_inventory,
         ParentInventory = inventory,
         HasTag = function(tag)
            return tag == "mobilecontainer"
         end,
      }
      case_inventory.Owner = case_item
      items[5] = case_item
      globals.Inventory.SelectedSlot = {
         Slot = {
            MouseOn = function()
               return true
            end,
         },
         ParentInventory = inventory,
         SlotIndex = 4,
      }
      now = 1
      update()
   end

   busted.it(
      "перестраивает оба открытых меню при изменении из кейса",
      function()
         update()
         local cabinet_view = views[1]
         open_case()
         assert.equals(2, #views)
         local case_view = views[2]
         case_view.set_favorite("5", true)
         assert.is_true(cabinet_view.rows[1].favorite)
         assert.equals("5", cabinet_view.rows[1].name)
         assert.is_true(case_view.rows[1].favorite)
         assert.is_true(cabinet_view.refreshed)
         assert.is_true(case_view.refreshed)
      end
   )
   busted.it(
      "обновляет открытый шкаф после восстановления доступа к файлу",
      function()
         local favorites = package.loaded[FAVORITES]
         local open = favorites.open
         favorites.open = function()
            return nil,
               {
                  error = function()
                     return "Файл временно недоступен"
                  end,
               }
         end
         update()
         local cabinet_view = views[1]
         assert.is_false(cabinet_view.rows[1].favorite)

         favorites.open = function()
            local model = open()
            model:set_favorite("5", true)
            return model
         end
         open_case()
         assert.is_true(cabinet_view.refreshed)
         assert.is_true(cabinet_view.rows[1].favorite)
         assert.equals("5", cabinet_view.rows[1].name)
      end
   )
end)
