---@type favorites.LocalStore
local local_store = {}

local goerrors = require("limanchel.pkg.goerrors.v0_1_0.goerrors")

local header = "favorites-v1\n"
local filename = "favorites-v1.txt"

---Возвращает каталог избранного в профиле игры.
---@return string
local function directory()
   local root = Game.SaveFolder
   assert(type(root) == "string" and root ~= "", "Недоступен каталог сохранений")
   local separator = root:sub(-1) == "/" and "" or "/"
   return root .. separator .. "ModFiles/advance-storage-system"
end

function local_store.load()
   local read, text = pcall(function()
      local path = directory() .. "/" .. filename
      if File.Exists(path) then
         return File.Read(path)
      end
   end)
   if not read then
      return nil,
         goerrors.new("Не удалось прочитать личное избранное: " .. tostring(text))
   end
   if not text then
      return {}
   end

   if text:sub(1, #header) ~= header or text:sub(-1) ~= "\n" then
      return nil,
         goerrors.new(
            "Не удалось прочитать личное избранное: неверный формат файла"
         )
   end

   local entries = {}
   for id in text:sub(#header + 1):gmatch("([^\n]*)\n") do
      if id == "" or id:find("%c") then
         return nil,
            goerrors.new(
               "Не удалось прочитать личное избранное: неверный идентификатор типа предмета"
            )
      end
      entries[id] = true
   end
   return entries
end

function local_store.save(ids)
   local content = { header }
   for _, id in ipairs(ids) do
      content[#content + 1] = id .. "\n"
   end
   local temporary
   local saved, failure = pcall(function()
      local folder = directory()
      assert(File.CreateDirectory(folder), "Не удалось создать каталог избранного")
      local path = folder .. "/" .. filename
      temporary = path .. ".tmp"
      File.Write(temporary, table.concat(content))
      File.Move(temporary, path)
   end)
   if saved then
      return true
   end

   local err =
      goerrors.new("Не удалось сохранить личное избранное: " .. tostring(failure))
   if temporary then
      local removed, cleanup_error = pcall(File.Delete, temporary)
      if not removed then
         err = goerrors.wrap(
            "Не удалось удалить временный файл",
            err,
            goerrors.new(tostring(cleanup_error))
         )
      end
   end
   return nil, err
end

return local_store
