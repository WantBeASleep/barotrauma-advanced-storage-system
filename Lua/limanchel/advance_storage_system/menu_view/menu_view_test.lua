local busted = require("busted")
local assert = require("luassert")

local MODULE = "limanchel.advance_storage_system.menu_view.menu_view"
local menu_view, view, buttons, now
local saved = {}
-- selene: allow(global_usage)
local globals = _G
local global_names = { "GUI", "LuaUserData", "Color", "Int32", "Point", "Vector4", "Timer" }

local function row(count)
   return {
      key = "iron:0:full",
      item = {
         Prefab = { Identifier = "iron" },
         GetInventoryIconColor = function()
            return {}
         end,
      },
      name = "Железо",
      count = count,
      condition = 100,
      quality = 0,
      slots = {},
   }
end

local function component(transform)
   local control = {
      RectTransform = transform,
      Rect = transform.Rect,
      Frame = {},
      TextBlock = {},
      flashes = {},
   }
   control.Flash = function(color, duration)
      control.flashes[#control.flashes + 1] = { color, duration }
   end
   return control
end

busted.describe("Количество и отказ выдачи в меню", function()
   busted.before_each(function()
      for _, name in ipairs(global_names) do
         saved[name] = globals[name]
      end
      saved.module = package.loaded[MODULE]
      buttons, now = {}, 10
      globals.Int32 = function(value)
         return value
      end
      globals.Point = function(x, y)
         return { X = x, Y = y }
      end
      globals.Vector4 = function()
         return {}
      end
      globals.Color = setmetatable({ Transparent = {}, Red = {} }, {
         __call = function(_, ...)
            return { ... }
         end,
      })
      globals.LuaUserData = {
         CreateEnumTable = function()
            return { No = 0 }
         end,
      }
      globals.Timer = {
         GetTime = function()
            return now
         end,
      }
      globals.GUI = {
         Alignment = { Left = 0, Center = 1 },
         KeyboardDispatcher = {},
         RectTransform = function(size, parent)
            return { Rect = { Width = size.X, Height = size.Y }, Parent = parent }
         end,
         Frame = component,
         TextBlock = component,
         Button = function(transform, text)
            local button = component(transform)
            button.text = text
            buttons[#buttons + 1] = button
            return button
         end,
         TextBox = function(transform, text)
            local box = component(transform)
            box.Select = function(caret)
               box.select_count = (box.select_count or 0) + 1
               box.Selected = true
               box.CaretIndex = caret
               GUI.KeyboardDispatcher.Subscriber = box
            end
            box.Deselect = function()
               box.Selected = false
               GUI.KeyboardDispatcher.Subscriber = nil
            end
            local current = text
            return setmetatable(box, {
               __index = function(_, key)
                  if key == "Text" then
                     return current
                  end
               end,
               __newindex = function(target, key, value)
                  if key == "Text" then
                     current = value
                     target.CaretIndex = #value
                     if target.OnTextChangedDelegate then
                        target.OnTextChangedDelegate(target, value)
                     end
                  else
                     rawset(target, key, value)
                  end
               end,
            })
         end,
      }
      package.loaded[MODULE] = nil
      menu_view = require(MODULE)
      view = {
         list = {
            Content = { Rect = { Width = 650 }, RectTransform = {} },
            ClearChildren = function() end,
            IsParentOf = function(box)
               for _, control in pairs(view.row_controls) do
                  if control.amount == box then
                     return true
                  end
               end
               return false
            end,
         },
         row_height = 120,
         quantities = {},
         row_controls = {},
         failures = {},
         icons = {},
      }
      menu_view.add_row(view, row(12))
   end)

   busted.after_each(function()
      package.loaded[MODULE] = saved.module
      for _, name in ipairs(global_names) do
         globals[name] = saved[name]
      end
   end)

   busted.it(
      "убирает нецифровые символы, сохраняя допустимые цифры",
      function()
         local amount = view.row_controls["iron:0:full"].amount
         amount.Text = "а-1.2e+3"
         assert.equals("123", amount.Text)
      end
   )

   busted.it(
      "ограничивает запасом только завершённый ввод, включая очень длинные числа",
      function()
         local amount = view.row_controls["iron:0:full"].amount
         amount.Select(0)
         amount.Text = "100"
         menu_view.update_quantities(view)
         assert.equals("100", amount.Text)
         amount.Deselect()
         menu_view.update_quantities(view)
         assert.equals("12", amount.Text)
         amount.Text = string.rep("9", 400)
         menu_view.update_quantities(view)
         assert.equals("12", amount.Text)
      end
   )

   busted.it("заменяет пустой ввод и ноль единицей", function()
      local amount = view.row_controls["iron:0:full"].amount
      amount.Text = ""
      menu_view.update_quantities(view)
      assert.equals("1", amount.Text)
      amount.Text = "0"
      menu_view.update_quantities(view)
      assert.equals("1", amount.Text)
   end)

   busted.it(
      "сохраняет ввод и курсор при обновлении строки и проверяет новый запас после выхода",
      function()
         local amount = view.row_controls["iron:0:full"].amount
         amount.Select(0)
         amount.Text = "100"
         amount.CaretIndex = 2
         local original = amount

         menu_view.replace_rows(view, { row(2) })
         amount = view.row_controls["iron:0:full"].amount
         assert.equals(original, amount)
         assert.equals(1, amount.select_count)
         assert.equals("100", amount.Text)
         assert.equals(amount, GUI.KeyboardDispatcher.Subscriber)
         assert.equals(2, amount.CaretIndex)
         amount.OnEnterPressed()
         assert.is_nil(GUI.KeyboardDispatcher.Subscriber)
         assert.equals("2", amount.Text)
      end
   )

   busted.it(
      "снимает фокус при исчезновении редактируемой строки",
      function()
         local amount = view.row_controls["iron:0:full"].amount
         amount.Select(0)
         menu_view.replace_rows(view, {})
         assert.is_nil(GUI.KeyboardDispatcher.Subscriber)
         assert.is_false(amount.Selected)
      end
   )

   busted.it(
      "передаёт кнопке целое количество в пределах запаса",
      function()
         local received
         view.on_take = function(key, count)
            received = { key, count }
         end
         local amount = view.row_controls["iron:0:full"].amount
         amount.Select(0)
         amount.Text = "100"
         buttons[#buttons].OnClicked()
         assert.same({ "iron:0:full", 12 }, received)
         assert.equals("12", amount.Text)
      end
   )

   busted.it(
      "сохраняет красную вспышку при обновлении строки и завершает её по времени",
      function()
         menu_view.flash_row(view, "iron:0:full")
         assert.equals(Color.Red, view.row_controls["iron:0:full"].background.flashes[1][1])
         now = now + 0.2
         menu_view.replace_rows(view, { row(11) })
         assert.equals(1, #view.row_controls["iron:0:full"].background.flashes)
         now = now + 2
         menu_view.replace_rows(view, { row(10) })
         assert.equals(0, #view.row_controls["iron:0:full"].background.flashes)
      end
   )
end)
