# Практики взаимодействия Lua и C#

Первые два примера можно выполнить в [изолированном host](../examples/README.md). Для остальных используй указанные исходники платформы и проверяй применимость в целевой среде.

## 1. Собственные вложенные DTO и фабрики

**Пример:** [bridge-demo](../examples/bridge-demo) регистрирует `Request`, `Address`, `Line` и возвращаемый `Result`. Lua заполняет вложенный адрес и строки запроса, вызывает `Api.Process` и читает свойства результата. [Исходник Lua](../examples/bridge-demo/Lua/Autorun/main.lua), [контракты C#](../examples/bridge-demo/CSharp/Contracts.cs).

Конструкторы и статические фабрики вызываются через зарегистрированные типы. Названия фабрик определяет C#-код. Регистрируй также типы вложенных и возвращаемых значений, к членам которых обращается Lua. [P1](sources.md#p1), [M3](sources.md#m3), [M7](sources.md#m7).

## 2. Массивы с явным CLR-типом

[Проверка массива](../examples/probes/probes.lua) берёт CLR-тип элемента из дескриптора и передаёт Lua-таблицу в `LuaUserData.CreateUserDataFromType` с `descriptor.Type:MakeArrayType()`. Готовый CLR-массив можно передать в `params`. Для конкретного обычного параметра `Line[]` в демонстрационном моде достаточно плотной Lua-таблицы из зарегистрированных DTO. При `object` и `params` выбор представления меняет работу binder. [P1](sources.md#p1), [M8](sources.md#m8).

## 3. Делегат игрового GUI и обход IEnumerable

**Пример:** клиентский код присваивает обработчик существующей кнопке `button` и перебирает коллекцию дочерних компонентов `frame`.

```lua
local children = {}
for child in frame.GetAllChildren() do
   children[#children + 1] = child
end

button.OnClicked = function(clicked_button, user_data)
   print("Button clicked")
   return true
end
```

`GUIButton.OnClickedHandler` принимает кнопку и пользовательские данные. LuaCs регистрирует конвертер для точного типа делегата и приводит результат Lua к bool. Поле кнопки удерживает callback до замены или очистки. [G1](sources.md#g1), [P5](sources.md#p5), [M7](sources.md#m7).

## 4. Доступ к закрытому полю и CLR-индексация

**Пример:** для диагностики прочитай первое ограничение слота у известного `container` с непустым массивом ограничений.

```lua
local container_type = LuaUserData.RegisterType("Barotrauma.Items.Components.ItemContainer")
LuaUserData.MakeFieldAccessible(container_type, "slotRestrictions")
local restriction = container.slotRestrictions[0]
```

`slotRestrictions` — закрытое `readonly ImmutableArray<SlotRestrictions>`. Для CLR-индексации может потребоваться регистрация конкретного закрытого generic-типа и вложенного типа элемента; получи их из сигнатуры поля в сборке целевой стороны. Индексы CLR начинаются с нуля. Доступ зависит от сигнатур, режима LuaCs и сборки. [G3](sources.md#g3), [M13](sources.md#m13), [M15](sources.md#m15). Исполняемый пример чтения закрытого члена — в [probes.lua](../examples/probes/probes.lua).

## 5. Закрытый статический метод с необязательным параметром

**Пример:** при полном доступе LuaUserData открой метод ванильного типа. Переменные координат задаёт вызывающий код.

```lua
local explosion_type = LuaUserData.RegisterType("Barotrauma.Explosion")
LuaUserData.MakeMethodAccessible(explosion_type, "GetObstacleDamageMultiplier")
local Explosion = LuaUserData.CreateStatic("Barotrauma.Explosion")
local multiplier = Explosion.GetObstacleDamageMultiplier(sim_position, world_position, target_sim_position)
```

Четвёртый C#-параметр `ignoredCover` имеет значение по умолчанию `null`. Если сборка содержит несколько перегрузок, передай точный список типов параметров в `MakeMethodAccessible`, чтобы открыть нужный reflection-метод. Сверь единицы координат и сигнатуру для целевой версии. [G2](sources.md#g2), [M4](sources.md#m4).

## 6. Extension method за экземплярным вызовом

**Пример:** связать два существующих объекта `MapEntity` в текущем процессе.

```lua
target.AddLinked(other_target)
other_target.AddLinked(target)
```

`MapEntityExtensions.AddLinked(this MapEntity entity, MapEntity other)` добавляет объект в `entity.linkedTo`. LuaCs регистрирует тип расширения, и binder передаёт экземпляр первым аргументом. Двусторонность обеспечивает вызывающий код, а сетевую репликацию проверяй отдельно. [P4](sources.md#p4), [M4](sources.md#m4), [M5](sources.md#m5). [Исходник расширения](https://github.com/evilfactory/LuaCsForBarotrauma/blob/c6e8829143c98162ed376aee33eb9799602365ac/Barotrauma/BarotraumaShared/SharedSource/LuaCs/BarotraumaExtensions.cs#L12).

## 7. Обмен через файл настроек

**Пример:** Lua и C# используют согласованный путь `settings_path` / `settingsPath` и поле JSON `Enabled`.

```lua
File.Write(settings_path, json.serialize({ Enabled = true }))
```

```csharp
using var settings = System.Text.Json.JsonDocument.Parse(System.IO.File.ReadAllText(settingsPath));
bool enabled = settings.RootElement.GetProperty("Enabled").GetBoolean();
```

Определи формат, допустимые значения, версию и обработку отсутствующего или частично записанного файла. Стратегия публикации файла и повторного чтения зависит от среды и требований к задержке. Здесь связь подтверждается общим форматом и путём. Само наличие C#, Lua, поля `GUIComponent.UserData` или обработчика `Networking.Receive` не устанавливает межъязыковой контракт.
