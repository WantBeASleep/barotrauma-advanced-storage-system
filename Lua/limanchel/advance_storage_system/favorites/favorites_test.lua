local busted = require("busted")
local assert = require("luassert")

local module_name = "limanchel.advance_storage_system.favorites.favorites"

-- selene: allow(global_usage)
busted.describe("Личное избранное", function()
   local previous_game, previous_file, files, backend
   local path = "saves/ModFiles/advance-storage-system/favorites-v1.txt"

   busted.before_each(function()
      previous_game = _G.Game
      previous_file = _G.File
      _G.Game = { SaveFolder = "saves" }
      files = {}
      backend = {
         Exists = function(file)
            return files[file] ~= nil
         end,
         Read = function(file)
            return files[file]
         end,
         CreateDirectory = function()
            return true
         end,
         Write = function(file, content)
            files[file] = content
         end,
         Move = function(source, target)
            files[target], files[source] = files[source], nil
         end,
         Delete = function(file)
            files[file] = nil
         end,
      }
      _G.File = backend
   end)

   busted.after_each(function()
      _G.Game = previous_game
      _G.File = previous_file
   end)

   busted.it(
      "сохраняет добавление и удаление при повторном открытии",
      function()
         local favorites = require(module_name)
         local model = assert(favorites.open())
         assert.same({}, model:list())
         assert.is_false(model:is_favorite("weldingtool"))
         assert.is_true(model:set_favorite("weldingtool", true))
         assert.is_true(model:set_favorite("item.тест%", true))

         local reopened = assert(favorites.open())
         assert.same({ "item.тест%", "weldingtool" }, reopened:list())
         assert.is_not_nil(files[path])
         assert.is_true(reopened:is_favorite("weldingtool"))
         assert.is_true(reopened:set_favorite("weldingtool", false))
         assert.is_true(reopened:set_favorite("item.тест%", false))
         assert.same({}, assert(favorites.open()):list())
      end
   )

   busted.it("возвращает независимую копию списка", function()
      local model = assert(require(module_name).open())
      assert.is_true(model:set_favorite("weldingtool", true))
      local ids = model:list()
      ids[1] = "divingmask"
      assert.same({ "weldingtool" }, model:list())
   end)

   busted.it("пропускает запись, если состояние уже совпадает", function()
      local model = assert(require(module_name).open())
      assert.is_true(model:set_favorite("weldingtool", true))
      backend.Write = function()
         error("Сбой записи")
      end
      assert.is_true(model:set_favorite("weldingtool", true))
      assert.is_true(model:set_favorite("divingmask", false))
   end)

   busted.it("сохраняет прежний список после сбоя замены файла", function()
      local favorites = require(module_name)
      local model = assert(favorites.open())
      assert.is_true(model:set_favorite("weldingtool", true))
      local move = backend.Move
      backend.Move = function()
         error("Сбой замены")
      end

      local ok, err = model:set_favorite("weldingtool", false)
      assert.is_nil(ok)
      assert.is_string(err:error())
      assert.is_true(model:is_favorite("weldingtool"))
      assert.is_true(assert(favorites.open()):is_favorite("weldingtool"))

      backend.Move = move
      assert.is_true(model:set_favorite("weldingtool", false))
      assert.is_false(assert(favorites.open()):is_favorite("weldingtool"))
   end)

   busted.it("сообщает об ошибке чтения существующего файла", function()
      files[path] = "favorites-v1\nweldingtool\n"
      backend.Read = function()
         error("Сбой чтения")
      end
      local model, err = require(module_name).open()
      assert.is_nil(model)
      assert.is_string(err:error())
   end)

   busted.it("сообщает об оборванной записи", function()
      files[path] = "favorites-v1\nweldingtool"
      local model, err = require(module_name).open()
      assert.is_nil(model)
      assert.is_string(err:error())
      assert.same("favorites-v1\nweldingtool", files[path])
   end)

   busted.it("отклоняет идентификатор с переводом строки", function()
      local model = assert(require(module_name).open())
      assert.has_error(function()
         model:set_favorite("weldingtool\nplasmacutter", true)
      end)
      assert.same({}, model:list())
   end)
end)
