---@meta limanchel.pkg.filestore.v0_1_0.filestore

---Стабильные причины для поиска через goerrors.is; объекты не изменять.
---@class filestore.Errors
---@field not_found goerrors.Error C# FileBackend.Exists не обнаружил файл.
---@field read_failed goerrors.Error Сбой определения пути, проверки наличия или чтения.
---@field write_failed goerrors.Error Сбой сохранения.
---@field remove_failed goerrors.Error Сбой удаления файла или каталога.

---Локальное текстовое хранилище относительно Game.SaveFolder; подкаталоги задаёт ключ. Требует C# FileBackend. Неверные аргументы вызывают строковую ошибку Lua.
---@class filestore.Lib
---@field errors filestore.Errors Стабильные причины ожидаемых сбоев.
---@field load fun(key: string): string?, goerrors.Error? Читает файл без кеша; пустая строка допустима. При сбое возвращает nil, err.
---@field save fun(key: string, text: string): true?, goerrors.Error? Создаёт каталоги и заменяет файл через соседний временный; при сбое возвращает nil, err.
---@field remove fun(key: string): true?, goerrors.Error? Удаляет файл или каталог со всем содержимым; отсутствие пути — успех. При сбое возвращает nil, err.
local filestore = {}

return filestore
