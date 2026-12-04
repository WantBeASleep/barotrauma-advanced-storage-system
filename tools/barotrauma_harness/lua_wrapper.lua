-- Только тестовая копия: результат и очистка принадлежат одному запросу.
local request_id = "__REQUEST_ID__"
local result_path = Game.SaveFolder .. "/ModFiles/harness-ipc/" .. request_id .. ".json"
File.CreateDirectory(Game.SaveFolder .. "/ModFiles/harness-ipc")
BT_HARNESS_JOBS = BT_HARNESS_JOBS or {}
local previous = BT_HARNESS
local finished = false
local deferred = false
local cleanups = {}
local api = {}

local function finish(ok, value)
   if finished then
      return
   end
   finished = true
   for index = #cleanups, 1, -1 do
      local cleaned, err = pcall(cleanups[index])
      if not cleaned then
         ok = false
         value = "Ошибка очистки: " .. tostring(err)
      end
   end
   BT_HARNESS_JOBS[request_id] = nil
   if BT_HARNESS == api then
      BT_HARNESS = previous
   end
   local encoded, text = pcall(json.serialize, { ok = ok, result = value })
   if not encoded then
      text = json.serialize({
         ok = false,
         result = "Результат не сериализуется: " .. tostring(text),
      })
   end
   File.Write(result_path, text)
end

function api.defer()
   deferred = true
end

function api.on_cleanup(callback)
   assert(type(callback) == "function", "on_cleanup требует функцию")
   cleanups[#cleanups + 1] = callback
end

function api.finish(value)
   finish(true, value)
end

function api.fail(message)
   finish(false, tostring(message))
end

function api.is_active()
   return not finished
end

function api.cancel()
   finish(false, "Проверка отменена по таймауту")
end

BT_HARNESS = api
BT_HARNESS_JOBS[request_id] = api
local ok, value = xpcall(function()
   return dofile("__SOURCE_PATH__")
end, debug.traceback)
if not ok or not deferred then
   finish(ok, value)
end
