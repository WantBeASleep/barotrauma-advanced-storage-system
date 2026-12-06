using System;
using System.IO;
using System.Text;
using Barotrauma.LuaCs;
using MoonSharp.Interpreter;

namespace Limanchel.Pkg.Filestore.V0_1_0
{
    // Пути, проверка ключей и порядок операций принадлежат Lua-пакету filestore.
    public static class FileBackend
    {
        public static string GetFullPath(string path) => Path.GetFullPath(path);

        public static bool Exists(string path) => File.Exists(GetFullPath(path));

        public static string Read(string path) => File.ReadAllText(GetFullPath(path), Encoding.UTF8);

        public static bool CreateDirectory(string path)
        {
            Directory.CreateDirectory(GetFullPath(path));
            return true;
        }

        public static void Write(string path, string text)
        {
            if (text == null) throw new ArgumentNullException(nameof(text));
            using (var stream = new FileStream(GetFullPath(path), FileMode.Create, FileAccess.Write, FileShare.None))
            using (var writer = new StreamWriter(stream, new UTF8Encoding(false)))
            {
                writer.Write(text);
                writer.Flush();
                stream.Flush(true);
            }
        }

        public static void Move(string source, string target) => File.Move(GetFullPath(source), GetFullPath(target), true);

        public static void Delete(string path) => File.Delete(GetFullPath(path));

        public static void Remove(string path)
        {
            var fullPath = GetFullPath(path);
            try
            {
                var attributes = File.GetAttributes(fullPath);
                if ((attributes & FileAttributes.Directory) != 0)
                    Directory.Delete(fullPath, true);
                else
                    File.Delete(fullPath);
            }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
        }
    }

    // Экспорт до запуска Autorun позволяет использовать пакет при включённом Lua sandbox.
    public sealed class FilestorePlugin : IAssemblyPlugin
    {
        public void Initialize() => UserData.RegisterType(typeof(FileBackend));
        public void PreInitPatching() { }
        public void OnLoadCompleted() { }
        public void Dispose() => UserData.UnregisterType(typeof(FileBackend), true);
    }
}
