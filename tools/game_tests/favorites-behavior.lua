-- Работает в чистом профиле; стенд оставляет окно избранного открытым для снимка.
local favorites = require("limanchel.advance_storage_system.favorites.favorites")
local menu_view = require("limanchel.advance_storage_system.menu_view.menu_view")
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")
-- selene: allow(undefined_variable)
local probe = assert(BT_HARNESS, "Нужен запрос lua-file")
local character = assert(Character.Controlled, "Нет управляемого персонажа")

local function is_type(component, name)
   return LuaUserData.IsTargetType(component, "Barotrauma." .. name)
end

local function find_child(parent, name, predicate)
   for component in parent.GetAllChildren() do
      if is_type(component, name) and predicate(component) then
         return component
      end
   end
end

local function click(control)
   assert(control, "Элемент интерфейса не найден")
   assert(control.OnClicked.Invoke(control, nil), "Нажатие не обработано")
end

local function button_by_text(parent, text)
   return find_child(parent, "GUIButton", function(button)
      return tostring(button.Text) == text
   end)
end

local function button_by_tip(parent, text)
   return find_child(parent, "GUIButton", function(button)
      return tostring(button.ToolTip) == text
   end)
end

local function named_button(parent, label)
   return find_child(parent, "GUIButton", function(button)
      return tostring(button.Text) == label
         or find_child(button, "GUITextBlock", function(text)
               return tostring(text.Text) == label
            end)
            ~= nil
   end)
end

local function item_name(id)
   return tostring(ItemPrefab.GetItemPrefab(id).Name)
end

local function assert_member(id, expected)
   local model, err = favorites.open()
   assert(model, tostring(err))
   assert(model:is_favorite(id) == expected, "Неожиданное состояние избранного: " .. id)
end

local cabinets = {}
for item in Item.ItemList do
   local id = tostring(item.Prefab.Identifier)
   if id == "steelcabinet" or id == "suppliescabinet" or id == "mediumsteelcabinet" then
      cabinets[#cabinets + 1] = item
   end
end
assert(#cabinets >= 2, "На подлодке нужны два тестовых шкафа")

local stock = {}
local case_item, case_steel
for item in character.Inventory.AllItems do
   local id = tostring(item.Prefab.Identifier)
   if id == "ass_portable_case" then
      case_item = item
   elseif id == "steel" and stock.steel then
      case_steel = item
   elseif id == "aluminium" or id == "steel" then
      stock[id] = item
   end
end
assert(
   stock.aluminium and stock.steel and case_item and case_steel,
   "Не создано тестовое содержимое"
)

local views, rows = {}, {}
local new, replace_rows = menu_view.new, menu_view.replace_rows
menu_view.new = function(...)
   local view = new(...)
   views[#views + 1] = view
   return view
end
menu_view.replace_rows = function(view, visible)
   replace_rows(view, visible)
   rows[view] = visible
end

local function select_cabinet(item)
   character.TeleportTo(item.WorldPosition)
   character.SelectedItem = item
   assert(storage_take.cabinet_inventory(character) == item.OwnInventory, "Шкаф недоступен")
end

local function row_index(view, id)
   for index, row in ipairs(rows[view]) do
      if tostring(row.item.Prefab.Identifier) == id then
         return index
      end
   end
end

local function row_star(view, id)
   local index = assert(row_index(view, id), "Нет строки: " .. id)
   local row_frame = view.list.Content.RectTransform.GetChild(index - 1).GUIComponent
   return assert(
      find_child(row_frame, "GUIButton", function(button)
         return tostring(button.ToolTip):find("избран", 1, true) ~= nil
      end),
      "Нет звёздочки в строке: " .. id
   )
end

local function open_favorites(view)
   click(button_by_tip(view.frame, "Избранное"))
   return assert(view.dialogs.favorites, "Окно избранного не открылось")
end

local function add_type(view, id)
   local dialog = assert(view.dialogs.favorites, "Окно избранного закрылось")
   local search = find_child(dialog, "GUITextBox", function()
      return true
   end)
   if not search then
      click(button_by_text(dialog, "Добавить"))
      dialog = assert(view.dialogs.favorites, "Окно избранного закрылось")
      search = assert(
         find_child(dialog, "GUITextBox", function()
            return true
         end),
         "Поиск всех типов не открылся"
      )
   end
   local name = item_name(id)
   search.Text = name
   click(named_button(view.dialogs.favorites, name))
   assert_member(id, true)
end

local function remove_type(view, id)
   local dialog = assert(view.dialogs.favorites, "Окно избранного закрылось")
   local caption = assert(
      find_child(dialog, "GUITextBlock", function(text)
         return tostring(text.Text) == item_name(id)
      end),
      "Нет записи для удаления: " .. id
   )
   local parent = caption.Parent
   local remove
   while parent and parent ~= dialog do
      remove = button_by_text(parent, "×")
      if remove then
         break
      end
      parent = parent.Parent
   end
   click(remove)
   assert_member(id, false)
end

local medical = tostring(TextManager.Get("mapentitycategory.medical"))
local stage = 1
local report = {}
local function check_first()
   local view = views[1]
   assert(view and rows[view], "Меню первого шкафа не появилось")
   local case_view = views[2]
   assert(
      case_view and rows[case_view],
      "Меню кейса не появилось одновременно со шкафом"
   )
   assert(row_index(view, "aluminium") < row_index(view, "steel"), "Неверный исходный порядок")
   click(row_star(view, "steel"))
   assert_member("steel", true)
   assert(row_index(view, "steel") == 1, "Звёздочка не подняла строку")
   assert(
      tostring(row_star(case_view, "steel").ToolTip) == "Удалить из избранного",
      "Звезда в уже открытом кейсе не обновилась"
   )
   click(row_star(case_view, "steel"))
   assert_member("steel", false)
   assert(
      row_index(view, "aluminium") < row_index(view, "steel"),
      "Шкаф не отреагировал на изменение из кейса"
   )
   click(row_star(case_view, "steel"))
   assert_member("steel", true)
   assert(
      row_index(view, "steel") == 1,
      "Шкаф не получил приоритет после изменения из кейса"
   )
   view.search.Text = item_name("aluminium")
   assert(
      #rows[view] > 0 and not row_index(view, "steel"),
      "Поиск пропускает несовпадающее избранное"
   )
   view.search.Text = ""
   assert(row_index(view, "steel") == 1, "Сброс поиска потерял приоритет")
   click(button_by_tip(view.frame, "Категории"))
   click(named_button(view.frame, medical))
   assert(not row_index(view, "steel"), "Категория не исключила избранную сталь")
   view.search.Text = item_name("steel")
   assert(#rows[view] == 0, "Поиск и выбранная категория не пересеклись")
   click(named_button(view.frame, medical))
   assert(row_index(view, "steel") == 1, "Сброс категории потерял избранное")
   view.search.Text = ""
   click(button_by_tip(view.frame, "Категории"))
   click(row_star(view, "steel"))
   assert_member("steel", false)
   assert(
      row_index(view, "aluminium") < row_index(view, "steel"),
      "Снятие звезды не восстановило порядок"
   )
   click(row_star(view, "steel"))
   assert_member("steel", true)
   open_favorites(view)
   open_favorites(case_view)
   add_type(view, "handheldstatusmonitor")
   assert(
      not row_index(view, "handheldstatusmonitor"),
      "Отсутствующий монитор появился в содержимом"
   )
   remove_type(view, "handheldstatusmonitor")
   add_type(view, "cargoscooter")
   assert(
      not row_index(view, "cargoscooter"),
      "Отсутствующий буксировщик появился в содержимом"
   )
   assert(
      find_child(case_view.dialogs.favorites, "GUITextBlock", function(text)
         return tostring(text.Text) == item_name("cargoscooter")
      end),
      "Окно избранного кейса не обновилось после выбора в шкафу"
   )
   report.first_cabinet = true
   report.parallel_case = true
   character.SelectedItem = nil
end

local function check_second()
   local view = views[#views]
   assert(view ~= views[1] and rows[view], "Меню второго шкафа не появилось")
   assert(row_index(view, "steel") == 1, "Во втором шкафу потерялся приоритет")
   local dialog = open_favorites(view)
   for _, id in ipairs({ "steel", "cargoscooter" }) do
      assert(
         find_child(dialog, "GUITextBlock", function(text)
            return tostring(text.Text) == item_name(id)
         end),
         "Во втором шкафу потерялось избранное: " .. id
      )
   end
   assert(
      not row_index(view, "cargoscooter"),
      "Отсутствующий тип продублирован в содержимом"
   )
   report.shared_list = true
end

local hook_id = "advance-storage-system.harness-favorites"
local before = Hook.HookMethodType.Before
local mouse_hook_active = false
local function release_mouse()
   if mouse_hook_active then
      Hook.RemovePatch(hook_id, "Barotrauma.PlayerInput", "get_MousePosition", {}, before)
      mouse_hook_active = false
   end
end
probe.defer()
probe.on_cleanup(function()
   Hook.Remove("think", hook_id)
   release_mouse()
   menu_view.new, menu_view.replace_rows = new, replace_rows
end)
assert_member("steel", false)
for _, item in pairs(stock) do
   assert(cabinets[1].OwnInventory.TryPutItem(item, character), "Не удалось наполнить шкаф")
end
assert(case_item.OwnInventory.TryPutItem(case_steel, character), "Не удалось наполнить кейс")
select_cabinet(cabinets[1])
-- Эмулируем позицию курсора средствами LuaCs только в игровом процессе стенда.
Hook.Patch(hook_id, "Barotrauma.PlayerInput", "get_MousePosition", {}, function(_, args)
   local inventory = character.Inventory
   local slot = inventory.visualSlots[inventory.FindIndex(case_item) + 1]
   if slot then
      local bounds = slot.Rect
      args.PreventExecution = true
      return Vector2(bounds.Center.X + slot.DrawOffset.X, bounds.Center.Y + slot.DrawOffset.Y)
   end
end, before)
mouse_hook_active = true
local next_at = Timer.GetTime() + 0.7
Hook.Add("think", hook_id, function()
   if not probe.is_active() or Timer.GetTime() < next_at then
      return
   end
   local ok, err = pcall(function()
      if stage == 1 then
         check_first()
         release_mouse()
      elseif stage == 2 then
         select_cabinet(cabinets[2])
         assert(
            cabinets[2].OwnInventory.TryPutItem(stock.steel, character),
            "Не удалось перенести сталь во второй шкаф"
         )
      else
         check_second()
         probe.finish(report)
      end
   end)
   if not ok then
      probe.fail(tostring(err))
   end
   stage = stage + 1
   next_at = Timer.GetTime() + 0.7
end)
