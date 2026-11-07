local busted = require("busted")
local assert = require("luassert")
local storage_take = require("limanchel.advance_storage_system.storage_take.storage_take")

local function inventory(items)
   return {
      AllItems = function(_, previous)
         return items[previous and previous.index + 1 or 1]
      end,
      Container = { CanBeSelected = true, DrawInventory = true },
   }
end

local function make_storage(identifier, items, mobile)
   local storage = {
      Prefab = { Identifier = identifier },
      OwnInventory = inventory(items),
      HasTag = function(tag)
         return mobile and tag == "mobilecontainer"
      end,
   }
   storage.OwnInventory.Owner = storage
   for index, item in ipairs(items) do
      item.index = index
      item.ParentInventory = storage.OwnInventory
   end
   return storage
end

local function iron(id)
   local item
   item = {
      ID = id,
      IsOwnedBy = function(owner)
         local source = item.ParentInventory
         while source and source.Owner ~= owner do
            source = source.Owner and source.Owner.ParentInventory
         end
         return source ~= nil
      end,
      Prefab = {
         Identifier = "iron",
         GetMaxStackSize = function()
            return 63
         end,
      },
      Quality = 0,
      IsFullCondition = true,
      IsInteractable = function()
         return true
      end,
      AllowedSlots = function(_, previous)
         if not previous then
            return "Any"
         end
      end,
   }
   return item
end

local function player(cabinet, capacity)
   local received = {}
   local destination = {}
   destination.TryPutItem = function(item, _, slots)
      assert.same({ "Any" }, slots)
      if #received >= capacity then
         return false
      end
      received[#received + 1] = item.ID
      item.ParentInventory = destination
      return true
   end
   return {
      Inventory = destination,
      SelectedItem = cabinet,
      CanInteractWith = function()
         return true
      end,
      CanAccessInventory = function(source)
         return not source.Locked
      end,
   },
      received
end

busted.describe("Получение из хранилища", function()
   busted.it(
      "выдаёт из шкафа и вложенного контейнера по порядку и сообщает о нехватке места",
      function()
         local first, second, third = iron(1), iron(2), iron(3)
         local nested = make_storage("ass_portable_case", { second, third }, true)
         local cabinet = make_storage("steelcabinet", { first, nested })
         local character, received = player(cabinet, 2)
         local key = storage_take.row_key(first, cabinet.OwnInventory)

         local taken, blocked = storage_take.take(character, cabinet, key, 3)
         assert.equals(2, taken)
         assert.is_true(blocked)
         assert.same({ 1, 2 }, received)
         assert.equals(nested.OwnInventory, third.ParentInventory)
      end
   )

   busted.it(
      "сообщает о полном отказе, когда нет места даже для одного предмета",
      function()
         local item = iron(1)
         local cabinet = make_storage("steelcabinet", { item })
         local character = player(cabinet, 0)

         local taken, blocked =
            storage_take.take(character, cabinet, storage_take.row_key(item, cabinet.OwnInventory), 1)
         assert.equals(0, taken)
         assert.is_true(blocked)
         assert.equals(cabinet.OwnInventory, item.ParentInventory)
      end
   )

   busted.it(
      "выдаёт фактический остаток без сигнала о нехватке места",
      function()
         local item = iron(1)
         local case = make_storage("ass_portable_case", { item }, true)
         local character = player(nil, 1)
         case.ParentInventory = character.Inventory

         local taken, blocked = storage_take.take(character, case, storage_take.row_key(item, case.OwnInventory), 2)
         assert.equals(1, taken)
         assert.is_false(blocked)
      end
   )

   busted.it(
      "пропускает закрытое вложение и отклоняет запрос к невыбранному шкафу",
      function()
         local item = iron(1)
         local nested = make_storage("crate", { item }, true)
         local cabinet = make_storage("steelcabinet", { nested })
         local character = player(cabinet, 0)
         local key = storage_take.row_key(item, cabinet.OwnInventory)
         nested.OwnInventory.Locked = true

         assert.same({ 0, false }, { storage_take.take(character, cabinet, key, 1) })
         nested.OwnInventory.Locked = false
         character.SelectedItem = nil
         assert.same({ 0, false }, { storage_take.take(character, cabinet, key, 1) })
         assert.equals(nested.OwnInventory, item.ParentInventory)
      end
   )
   busted.it("не выдаёт повторно уже забранный предмет", function()
      local item = iron(1)
      local cabinet = make_storage("steelcabinet", { item })
      local character, received = player(cabinet, 2)
      local key = storage_take.row_key(item, cabinet.OwnInventory)
      assert.same({ 1, false }, { storage_take.take(character, cabinet, key, 1) })
      assert.same({ 0, false }, { storage_take.take(character, cabinet, key, 1) })
      assert.same({ 1 }, received)
   end)

   busted.it(
      "перепроверяет принадлежность и строку перед переносом каждого предмета",
      function()
         local first, second = iron(1), iron(2)
         local cabinet = make_storage("steelcabinet", { first, second })
         local character, received = player(cabinet, 2)
         local put = character.Inventory.TryPutItem
         character.Inventory.TryPutItem = function(...)
            second.Quality = 1
            return put(...)
         end
         assert.same(
            { 1, false },
            { storage_take.take(character, cabinet, storage_take.row_key(first, cabinet.OwnInventory), 2) }
         )
         assert.same({ 1 }, received)
      end
   )

   busted.it(
      "выдаёт больше ванильного стака и отклоняет недопустимое количество",
      function()
         local items = {}
         for id = 1, 64 do
            items[id] = iron(id)
         end
         local cabinet = make_storage("steelcabinet", items)
         local character, received = player(cabinet, 64)
         local key = storage_take.row_key(items[1], cabinet.OwnInventory)
         for _, count in ipairs({ 0, -1, 1.5, math.huge, "2" }) do
            assert.same({ 0, false }, { storage_take.take(character, cabinet, key, count) })
         end
         assert.same({ 64, false }, { storage_take.take(character, cabinet, key, 64) })
         assert.equals(64, #received)
      end
   )

end)
-- selene: allow(global_usage)
local globals = _G

busted.describe("Сетевой запрос получения", function()
   local saved, receivers, sent

   local function packet(values)
      local position = 0
      local result = { values = values or {} }
      local function write(value)
         result.values[#result.values + 1] = value
      end
      local function read()
         position = position + 1
         return result.values[position]
      end
      result.WriteUInt16, result.WriteInt32, result.WriteString = write, write, write
      result.ReadUInt16, result.ReadInt32, result.ReadString = read, read, read
      return result
   end

   busted.before_each(function()
      saved = {
         Game = globals.Game,
         Networking = globals.Networking,
         SERVER = globals.SERVER,
         Entity = globals.Entity,
         LuaUserData = globals.LuaUserData,
      }
      receivers, sent = {}, {}
      globals.Game = { IsMultiplayer = true }
      globals.SERVER = true
      globals.LuaUserData = {
         IsTargetType = function()
            return true
         end,
      }
      globals.Networking = {
         Start = function(name)
            local message = packet()
            message.name = name
            return message
         end,
         Send = function(message, connection)
            sent[#sent + 1] = { message = message, connection = connection }
         end,
         Receive = function(name, callback)
            receivers[name] = callback
         end,
      }
   end)

   busted.after_each(function()
      for _, name in ipairs({ "Game", "Networking", "SERVER", "Entity", "LuaUserData" }) do
         globals[name] = saved[name]
      end
   end)

   busted.it(
      "возвращает отказ конкретному клиенту и исходному окну меню",
      function()
         local item = iron(1)
         local cabinet = make_storage("steelcabinet", { item })
         cabinet.ID = 42
         globals.Entity = {
            FindEntityByID = function(id)
               assert.equals(42, id)
               return cabinet
            end,
         }
         local character, received = player(cabinet, 0)
         local connection = {}
         local key = storage_take.row_key(item, cabinet.OwnInventory)
         storage_take.start()
         assert.is_false(storage_take.request(character, cabinet, key, 1, 91))
         assert.same({ 42, 1, key, 91 }, sent[1].message.values)
         receivers[sent[1].message.name](sent[1].message, { Character = character, Connection = connection })
         assert.equals(2, #sent)
         assert.equals(connection, sent[2].connection)

         local failure
         storage_take.receive_blocked(function(menu_id, row_key)
            failure = { menu_id, row_key }
         end)
         receivers[sent[2].message.name](sent[2].message)
         assert.same({ 91, key }, failure)
         assert.same({}, received)
      end
   )

   busted.it("проверяет доступ от имени персонажа отправителя", function()
      local item = iron(1)
      local cabinet = make_storage("steelcabinet", { item })
      cabinet.ID = 42
      globals.Entity = {
         FindEntityByID = function()
            return cabinet
         end,
      }
      local character, received = player(nil, 1)
      local key = storage_take.row_key(item, cabinet.OwnInventory)
      storage_take.start()
      storage_take.request(character, cabinet, key, 1, 91)
      receivers[sent[1].message.name](sent[1].message, { Character = character })
      assert.equals(1, #sent)
      assert.same({}, received)
      assert.equals(cabinet.OwnInventory, item.ParentInventory)
   end)
end)
