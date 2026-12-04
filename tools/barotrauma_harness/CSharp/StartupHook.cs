using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using HarmonyLib;
#if CLIENT
using Microsoft.Xna.Framework;
using Microsoft.Xna.Framework.Graphics;
#endif

// Общий тестовый драйвер; игровая логика и код модов здесь не подменяются.
public static class StartupHook
{
    static readonly BindingFlags Flags = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.Instance;
    static readonly string Root = AppContext.BaseDirectory;
    static readonly string Ipc = Path.Combine(Root, "Ipc");
    static readonly Regex RequestId = new Regex("^[0-9]{20}-[a-f0-9]{32}$");
    static string instance, session, owner, kind;
    static Assembly assembly;
    static Type main, console;
    static Harmony patches;
    static JsonElement active;
    static string activeId;
    static DateTime deadline, nextLive, flushAt = DateTime.MaxValue;
    static int frames, ticks;
    static bool workshopBlocked;
    static bool pendingResponse, pendingOk, exitAfterResponse;
    static object pendingValue;

    static object Read(Type type, object target, string name) => type?.GetProperty(name, Flags)?.GetValue(target) ?? type?.GetField(name, Flags)?.GetValue(target);
    static object Read(object target, string name) => target == null ? null : Read(target.GetType(), target, name);
    static void ValidatePath(string path)
    {
        string current = Path.GetFullPath(path);
        while (current != null)
        {
            if ((File.Exists(current) || Directory.Exists(current)) && (File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                throw new InvalidOperationException("Junction/symlink запрещён: " + current);
            current = Path.GetDirectoryName(current);
        }
    }

    static void Log(string text)
    {
        string path = Path.Combine(Root, "hook.log");
        ValidatePath(path);
        try { File.AppendAllText(path, DateTime.UtcNow.ToString("O") + " " + text + Environment.NewLine); }
        catch (IOException) { /* Диагностический файл не должен останавливать игру. */ }
    }

    static void Write(string path, object value)
    {
        ValidatePath(path);
        string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        File.WriteAllText(temporary, JsonSerializer.Serialize(value));
        try
        {
            for (int attempt = 0; ; attempt++)
            {
                try { File.Move(temporary, path, true); break; }
                catch (IOException) when (attempt < 100) { Thread.Sleep(5); }
                catch (UnauthorizedAccessException) when (attempt < 100) { Thread.Sleep(5); }
            }
        }
        finally { if (File.Exists(temporary)) File.Delete(temporary); }
    }

    public static void Initialize()
    {
        // Встроенный запуск дочерних программ не должен наследовать наш драйвер.
        Environment.SetEnvironmentVariable("DOTNET_STARTUP_HOOKS", null);
        ValidatePath(Path.Combine(Root, "instance.json"));
        ValidatePath(Ipc);
        using var document = JsonDocument.Parse(File.ReadAllText(Path.Combine(Root, "instance.json")));
        var meta = document.RootElement;
        instance = meta.GetProperty("uuid").GetString(); session = meta.GetProperty("session").GetString(); owner = meta.GetProperty("owner").GetString();
        kind = meta.GetProperty("profile").GetProperty("kind").GetString();
        Directory.CreateDirectory(Ipc);
        AppDomain.CurrentDomain.UnhandledException += (_, args) => Write(Path.Combine(Root, "fault.json"), new { session, error = args.ExceptionObject.ToString() });
        AppDomain.CurrentDomain.ProcessExit += (_, __) => Write(Path.Combine(Root, "exited.json"), new { session, code = Environment.ExitCode, utc = DateTime.UtcNow.ToString("O") });
        try
        {
            assembly = Assembly.LoadFrom(Path.Combine(Root, kind == "server" ? "DedicatedServer.dll" : "Barotrauma.dll"));
            main = assembly.GetType("Barotrauma.GameMain", true);
            console = assembly.GetType("Barotrauma.DebugConsole", true);
            patches = new Harmony("barotrauma.harness." + instance);
#if CLIENT
            {
                if (kind != "client") throw new InvalidOperationException("Неверная сторона сборки hook.");
                var update = main.GetMethod("Update", Flags, null, new[] { typeof(GameTime) }, null) ?? throw new MissingMethodException("GameMain.Update(GameTime)");
                var draw = main.GetMethod("Draw", Flags, null, new[] { typeof(GameTime) }, null) ?? throw new MissingMethodException("GameMain.Draw(GameTime)");
                patches.Patch(update, postfix: new HarmonyMethod(typeof(StartupHook), nameof(Update)));
                patches.Patch(draw, postfix: new HarmonyMethod(typeof(StartupHook), nameof(Draw)));
                var workshop = assembly.GetType("Barotrauma.ContentPackageManager").GetMethod("EnqueueWorkshopUpdates", Flags);
                if (workshop == null || workshop.GetParameters().Length != 0 || !workshop.ReturnType.IsGenericType || workshop.ReturnType.GetGenericTypeDefinition() != typeof(Task<>))
                    throw new MissingMethodException("Контракт EnqueueWorkshopUpdates изменился; запуск снимка прекращён.");
                patches.Patch(workshop, prefix: new HarmonyMethod(typeof(StartupHook), nameof(SkipWorkshop)));
                workshopBlocked = true;
            }
#else
            {
                if (kind != "server") throw new InvalidOperationException("Неверная сторона сборки hook.");
                var update = console.GetMethod("Update", Flags, null, Type.EmptyTypes, null) ?? throw new MissingMethodException("DebugConsole.Update()");
                patches.Patch(update, postfix: new HarmonyMethod(typeof(StartupHook), nameof(Update)));
                var input = console.GetMethod("UpdateCommandLine", Flags, null, new[] { typeof(int) }, null) ?? throw new MissingMethodException("DebugConsole.UpdateCommandLine(int)");
                patches.Patch(input, prefix: new HarmonyMethod(typeof(StartupHook), nameof(SkipConsoleInput)));
            }
#endif
            Log("Драйвер установлен: " + kind + "; session=" + session);
        }
        catch (Exception ex)
        {
            Write(Path.Combine(Root, "live.json"), new { session, fatal = ex.ToString() });
            Log(ex.ToString());
            throw;
        }
    }

    public static bool SkipConsoleInput() => false;
    public static bool SkipWorkshop(MethodBase __originalMethod, ref object __result)
    {
        Type resultType = ((MethodInfo)__originalMethod).ReturnType.GetGenericArguments()[0];
        if (!resultType.IsGenericType || resultType.GetGenericTypeDefinition() != typeof(IEnumerable<>))
            throw new InvalidOperationException("Изменился результат Workshop updates.");
        object empty = Array.CreateInstance(resultType.GetGenericArguments()[0], 0);
        __result = typeof(Task).GetMethod(nameof(Task.FromResult)).MakeGenericMethod(resultType).Invoke(null, new[] { empty });
        Log("Автоматическое копирование подписок Workshop отключено для снимка.");
        return false;
    }

    static object LuaSetup()
    {
        foreach (var candidate in AppDomain.CurrentDomain.GetAssemblies())
        {
            var type = candidate.GetType("Barotrauma.LuaCsSetup");
            var value = type?.GetField("_luaCsSetup", Flags)?.GetValue(null);
            if (value != null) return value;
        }
        return null;
    }

    static string AssertPath(string path)
    {
        string absolute = Path.GetFullPath(path);
        ValidatePath(absolute);
        if (!absolute.StartsWith(Path.GetFullPath(Root).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Игровой профиль вышел за пределы runtime: " + absolute);
        return absolute;
    }

    static Dictionary<string, object> Status()
    {
        var game = Read(main, null, "Instance");
        var lua = LuaSetup();
        var luaState = Read(lua, "CurrentRunState")?.ToString();
        string save = AssertPath((string)Read(assembly.GetType("Barotrauma.SaveUtil"), null, "DefaultSaveFolder"));
        var config = Read(assembly.GetType("Barotrauma.GameSettings"), null, "CurrentConfig");
        var packages = new List<object>();
        var enabled = assembly.GetType("Barotrauma.ContentPackageManager+EnabledPackages");
        if (Read(enabled, null, "Regular") is IEnumerable list)
            foreach (object package in list) packages.Add(new { name = Read(package, "Name")?.ToString(), path = Read(package, "Path")?.ToString() });
        bool loading = kind == "client" && (game == null || Convert.ToBoolean(Read(main, game, "LoadingScreenOpen")));
        string screen = Read(assembly.GetType("Barotrauma.Screen"), null, "Selected")?.GetType().Name;
        var server = Read(main, null, "Server");
        var sender = Read(server, "ModSender");
        bool packagesReady = sender == null || Convert.ToBoolean(Read(sender, "Ready"));
        bool ready = kind == "server" ? server != null && packagesReady : !loading && screen != null;
        var result = new Dictionary<string, object> {
            ["session"] = session, ["utc"] = DateTime.UtcNow.ToString("O"), ["kind"] = kind,
            ["ready"] = ready, ["loading"] = loading, ["screen"] = screen, ["ticks"] = ticks,
            ["defaultSaveFolder"] = save, ["luaCsState"] = luaState, ["language"] = Read(config, "Language")?.ToString(),
            ["packages"] = packages, ["workshopUpdatesBlocked"] = workshopBlocked,
            ["serverPackagesReady"] = packagesReady,
            ["activeRequest"] = activeId, ["phase"] = !ready ? "Loading" : luaState == "Running" ? "Running" : "Loaded"
        };
        if (lua != null)
        {
            result["csRunPolicy"] = Read(lua, "CsRunPolicyValue")?.ToString();
            result["isCsEnabled"] = Read(lua, "IsCsEnabled");
            result["sandbox"] = !(bool)(Read(lua, "IsLuaSandboxDisabled") ?? false);
            var luaGame = Read(lua, "Game");
            if (Read(luaGame, "SaveFolder") is string folder) result["saveFolder"] = AssertPath(folder);
        }
        return result;
    }

    static void State(string id, string state, object result = null)
        => Write(Path.Combine(Ipc, id + ".state.json"), new { id, session, state, result, utc = DateTime.UtcNow.ToString("O") });

    static bool DeleteQueue(string path)
    {
        try { File.Delete(path); return true; }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    static void Finish(bool ok, object value)
    {
        if (!pendingResponse)
        {
            pendingResponse = true;
            pendingOk = ok;
            pendingValue = value;
        }
        FlushResponse();
    }

    static void FlushResponse()
    {
        try { State(activeId, pendingOk ? "succeeded" : "failed", pendingValue); }
        catch (IOException) { return; }
        catch (UnauthorizedAccessException) { return; }
        activeId = null;
        pendingResponse = false;
        pendingValue = null;
        flushAt = DateTime.UtcNow.AddMilliseconds(500);
        if (exitAfterResponse)
        {
            exitAfterResponse = false;
            var game = Read(main, null, "Instance");
            game.GetType().GetMethod("Exit", Flags, null, Type.EmptyTypes, null).Invoke(game, null);
        }
    }

    static void ExecuteConsole(string text)
    {
        console.GetMethod("ExecuteCommand", Flags, null, new[] { typeof(string) }, null).Invoke(null, new object[] { text });
    }

    static void ExecuteLua(string text)
    {
        string escaped = text.Replace("\\", "\\\\").Replace("\"", "\\\"");
        ExecuteConsole((kind == "client" ? "cl_lua" : "lua") + " \"" + escaped + "\"");
    }

    static void ExitGame()
    {
        exitAfterResponse = true;
        Finish(true, "Запрошен штатный выход.");
    }

    public static void Update()
    {
        ticks++;
        string queuedPath = null;
        try
        {
            if (pendingResponse)
            {
                FlushResponse();
                if (pendingResponse) return;
            }
            if (kind == "client")
            {
                var title = Read(main, null, "TitleScreen");
                if (title != null && Convert.ToSingle(Read(title, "LoadState")) >= 100f)
                    main.GetField("waitForKeyHit", Flags).SetValue(null, false);
            }
            if (DateTime.UtcNow >= flushAt)
            {
                flushAt = DateTime.MaxValue;
                console.GetMethod("SaveLogs", Flags, null, Type.EmptyTypes, null)?.Invoke(null, null);
            }
            if (DateTime.UtcNow >= nextLive)
            {
                nextLive = DateTime.UtcNow.AddMilliseconds(500);
                Write(Path.Combine(Root, "live.json"), Status());
            }
            if (activeId != null)
            {
                string command = active.GetProperty("command").GetString();
                if (command == "lua")
                {
                    string folder = (string)Status()["defaultSaveFolder"];
                    string path = Path.Combine(folder, "ModFiles", "harness-ipc", activeId + ".json");
                    if (File.Exists(path))
                    {
                        try
                        {
                            using var doc = JsonDocument.Parse(File.ReadAllText(path));
                            bool ok = doc.RootElement.GetProperty("ok").GetBoolean();
                            object value = doc.RootElement.TryGetProperty("result", out var item) ? item.Clone() : null;
                            Finish(ok, value);
                        }
                        catch (JsonException) { /* Lua ещё дописывает промежуточный файл. */ }
                    }
                }
                else if (command == "wait-frames" && --frames <= 0) Finish(true, new { ticks });
                else if (command == "exit" && (bool)Status()["serverPackagesReady"]) ExitGame();
                if (activeId != null && DateTime.UtcNow > deadline)
                {
                    if (command == "lua") ExecuteLua("if BT_HARNESS_JOBS and BT_HARNESS_JOBS[\"" + activeId + "\"] then BT_HARNESS_JOBS[\"" + activeId + "\"].cancel() end");
                    Finish(false, "Таймаут исполнения; очистка Lua вызвана, повтор действия не выполнялся.");
                }
            }
            if (activeId != null) return;
            string queued = Directory.GetFiles(Ipc, "*.request.json").OrderBy(p => p, StringComparer.Ordinal).FirstOrDefault();
            if (queued == null) return;
            queuedPath = queued;
            using var request = JsonDocument.Parse(File.ReadAllText(queued));
            active = request.RootElement.Clone();
            string id = active.GetProperty("id").GetString();
            if (!RequestId.IsMatch(id) || Path.GetFileName(queued) != id + ".request.json")
                throw new InvalidDataException("Некорректный ID запроса.");
            string statePath = Path.Combine(Ipc, id + ".state.json");
            if (File.Exists(statePath))
            {
                using var previous = JsonDocument.Parse(File.ReadAllText(statePath));
                string priorState = previous.RootElement.GetProperty("state").GetString();
                if (priorState == "succeeded" || priorState == "failed" || priorState == "expired" || priorState == "abandoned")
                {
                    DeleteQueue(queued);
                    return;
                }
            }
            if (active.GetProperty("schema").GetInt32() != 1) throw new InvalidDataException("Неизвестная версия IPC.");
            if (active.GetProperty("instance").GetString() != instance || active.GetProperty("session").GetString() != session || active.GetProperty("owner").GetString() != owner)
            {
                State(id, "abandoned", "Запрос принадлежит другому стенду, владельцу или запуску."); DeleteQueue(queued); return;
            }
            if (DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 > active.GetProperty("expires").GetDouble())
            {
                State(id, "expired", "Срок начала запроса истёк."); DeleteQueue(queued); return;
            }
            if (!DeleteQueue(queued)) return;
            activeId = id;
            State(id, "running");
            deadline = DateTime.UtcNow.AddSeconds(active.GetProperty("timeout").GetDouble());
            string valueText = active.GetProperty("value").GetString();
            switch (active.GetProperty("command").GetString())
            {
                case "status": Finish(true, Status()); break;
                case "console":
                    if (!(bool)Status()["ready"]) throw new InvalidOperationException("Игра ещё загружается.");
                    ExecuteConsole(valueText); Finish(true, new { dispatched = valueText }); break;
                case "lua":
                    if (Status()["luaCsState"]?.ToString() != "Running") throw new InvalidOperationException("LuaCs не в состоянии Running; войдите в игровой контекст.");
                    string source = AssertPath(Path.Combine(Root, valueText));
                    ExecuteLua("dofile(\"" + valueText.Replace("\\", "/") + "\")"); break;
                case "screenshot":
                    if (kind != "client") throw new InvalidOperationException("У сервера нет GPU кадра.");
                    frames = 2; break;
                case "wait-frames": frames = Math.Clamp(int.Parse(valueText), 1, 36000); break;
                case "exit":
                    if ((bool)Status()["serverPackagesReady"]) ExitGame();
                    break;
                default: throw new ArgumentException("Неизвестная команда.");
            }
        }
        catch (Exception ex)
        {
            Log(ex.ToString());
            if (activeId != null) Finish(false, ex.ToString());
            else if (queuedPath != null && File.Exists(queuedPath))
            {
                string id = Path.GetFileName(queuedPath).Replace(".request.json", "");
                File.Move(queuedPath, queuedPath + ".rejected", true);
                if (RequestId.IsMatch(id)) State(id, "failed", ex.ToString());
            }
            else Write(Path.Combine(Root, "live.json"), new { session, fatal = ex.ToString() });
        }
    }

#if CLIENT
    public static void Draw(object __instance)
    {
        if (pendingResponse || activeId == null || active.GetProperty("command").GetString() != "screenshot" || frames-- > 0) return;
        try
        {
            var device = ((Game)__instance).GraphicsDevice;
            int width = device.PresentationParameters.BackBufferWidth, height = device.PresentationParameters.BackBufferHeight;
            var pixels = new Color[width * height];
            device.GetBackBufferData(pixels);
            using var texture = new Texture2D(device, width, height);
            texture.SetData(pixels);
            string path = Path.Combine(Ipc, activeId + ".png");
            using (var stream = File.Create(path)) texture.SaveAsPng(stream, width, height);
            Finish(true, new { path, width, height, afterDrawFrames = 2 });
        }
        catch (Exception ex) { Finish(false, ex.ToString()); }
    }
#endif
}
