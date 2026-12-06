local busted = require("busted")
local assert = require("luassert")

local MODULE = "limanchel.advance_storage_system.menu_view.menu_view"
local menu_view, view, buttons, labels, images, now
local saved = {}
-- selene: allow(global_usage)
local globals = _G
local global_names =
   { "GUI", "LuaUserData", "Color", "Int32", "Point", "Vector4", "Timer", "Inventory", "Sprite", "Rectangle" }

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
      buttons, labels, images, now = {}, {}, {}, 10
      globals.Inventory = {
         SlotSpriteSmall = {
            size = { X = 119 * 0.575, Y = 120 * 0.575 },
            SourceRect = { X = 10, Y = 6, Width = 119, Height = 120 },
            FilePath = { Value = "Content/UI/InventoryUIAtlas.png" },
         },
      }
      globals.Rectangle = function(x, y, width, height)
         return { X = x, Y = y, Width = width, Height = height }
      end
      globals.Sprite = function(path, source_rect)
         return {
            FilePath = { Value = path },
            SourceRect = source_rect,
            size = { X = source_rect.Width, Y = source_rect.Height },
         }
      end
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
         TextBlock = function(transform, text)
            labels[#labels + 1] = text
            return component(transform)
         end,
         Image = function(transform, sprite)
            images[#images + 1] = sprite
            return component(transform)
         end,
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
         row_height = 64,
         quantities = {},
         row_controls = {},
         failures = {},
         icons = { slot = menu_view.load_icons("тест").slot },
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
      "скрывает процент для строки без показателя состояния",
      function()
         local item_row = row(1)
         item_row.condition = nil
         labels = {}
         menu_view.add_row(view, item_row)
         for _, text in ipairs(labels) do
            assert.is_nil(text:find("%%"))
         end
      end
   )

   busted.it("сохраняет процент неполного состояния", function()
      local item_row = row(1)
      item_row.condition = 42
      labels = {}
      menu_view.add_row(view, item_row)
      assert.is_truthy(table.concat(labels, "\n"):find("42%", 1, true))
   end)

   busted.it(
      "использует штатный фон у основной и встроенных иконок",
      function()
         local item_row = row(1)
         item_row.slots = { false, false }
         images = {}
         menu_view.add_row(view, item_row)
         assert.same({ view.icons.slot, view.icons.slot, view.icons.slot }, images)
      end
   )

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

   busted.it(
      "центрирует фон по исходному размеру текстуры, сохраняя общий спрайт игры",
      function()
         assert.is_not_equal(Inventory.SlotSpriteSmall, view.icons.slot)
         assert.same(Inventory.SlotSpriteSmall.SourceRect, view.icons.slot.SourceRect)
         assert.same({ X = 119, Y = 120 }, view.icons.slot.size)
         assert.same({ X = 119 * 0.575, Y = 120 * 0.575 }, Inventory.SlotSpriteSmall.size)
      end
   )

   busted.it(
      "находит русские и латинские названия без учёта регистра",
      function()
         assert.equals("ёмкость аз щука tank", menu_view.fold_name("ЁМКОСТЬ АЗ ЩУКА TANK"))
      end
   )

   busted.it(
      "передаёт переключение звезды по идентификатору типа",
      function()
         local enabled = false
         view.is_favorite = function(identifier)
            assert.equals("iron", identifier)
            return enabled
         end
         view.set_favorite = function(identifier, value)
            assert.equals("iron", identifier)
            enabled = value
         end

         local item_row = row(12)
         menu_view.replace_rows(view, { item_row })
         local star = buttons[#buttons - 1]
         assert.equals("В избранное", star.ToolTip)
         star.OnClicked()
         assert.is_true(enabled)

         item_row.favorite = true
         menu_view.replace_rows(view, { item_row })
         star = buttons[#buttons - 1]
         assert.equals("Удалить из избранного", star.ToolTip)
         star.OnClicked()
         assert.is_false(enabled)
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
