-- Проверяем следующий игровой кадр; свой hook снимаем и при таймауте.
local probe = assert(BT_HARNESS, "Нужен request lua-file")
local hook_id = "barotrauma-harness.deferred-example"
probe.defer()
probe.on_cleanup(function()
   Hook.Remove("think", hook_id)
end)
Hook.Add("think", hook_id, function()
   if probe.is_active() then
      probe.finish({ next_frame = true, folder = Game.SaveFolder })
   end
end)
