using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("워드바로 설치")]
[assembly: AssemblyProduct("워드바로")]
[assembly: AssemblyVersion("1.1.0.0")]

namespace WordBaroSetup
{
    // Install only for this Windows account. Never set UserChoice or a file type's default value.
    internal class Installer
    {
        const string Name = "워드바로";
        const string Classes = @"Software\Classes\";
        const string Capabilities = @"Software\WordBaro\Capabilities";
        const string Products = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\WordBaro";
        static readonly string[] Types = { ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".ppt", ".pptx", ".hwp", ".hwpx" };
        static readonly string Self = Assembly.GetExecutingAssembly().Location;
        readonly string folder, app, setup, link;
        readonly List<Action> rollback = new List<Action>();

        Installer(string programs, string menu)
        {
            if (!Path.IsPathRooted(programs) || !Path.IsPathRooted(menu))
                throw new IOException("사용자 폴더를 찾을 수 없습니다.");
            folder = Path.Combine(programs, "WordBaro");
            app = Path.Combine(folder, Name + ".exe");
            setup = Path.Combine(folder, "Uninstall.exe");
            link = Path.Combine(menu, Name + ".lnk");
        }

#if INSTALLER_TEST
        // The test build has no HKCU writes and does not notify Explorer.
        readonly Dictionary<string,object> values = new Dictionary<string,object>(StringComparer.OrdinalIgnoreCase);
        object Read(string key, string name) {
            object value;
            return values.TryGetValue(key + "|" + name, out value) ? value : null;
        }
        void Write(string key, string name, object value) {
            if (value == null) values.Remove(key + "|" + name);
            else values[key + "|" + name] = value;
        }
        static void Notify() {}
#else
        object Read(string key, string name)
        {
            using (var k = Registry.CurrentUser.OpenSubKey(key))
                return k == null ? null : k.GetValue(name, null, RegistryValueOptions.DoNotExpandEnvironmentNames);
        }
        void Write(string key, string name, object value)
        {
            if (value != null) {
                using (var k = Registry.CurrentUser.CreateSubKey(key)) k.SetValue(name, value);
                return;
            }
            using (var k = Registry.CurrentUser.OpenSubKey(key, true))
                if (k != null) k.DeleteValue(name, false);
            // Only prune empty keys that belong to this app. Leave shared extension keys in place.
            while (key.StartsWith(Classes + "WordBaro.", StringComparison.OrdinalIgnoreCase)
                || key.StartsWith(Classes + @"Applications\워드바로.exe", StringComparison.OrdinalIgnoreCase)
                || key.StartsWith(@"Software\WordBaro", StringComparison.OrdinalIgnoreCase) || key == Products) {
                using (var k = Registry.CurrentUser.OpenSubKey(key))
                    if (k == null || k.ValueCount != 0 || k.SubKeyCount != 0) break;
                Registry.CurrentUser.DeleteSubKey(key, false);
                key = key.Substring(0, key.LastIndexOf('\\'));
            }
        }
        [DllImport("shell32.dll")]
        static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2);
        static void Notify() { SHChangeNotify(0x08000000, 0, IntPtr.Zero, IntPtr.Zero); }
#endif

        static string Hash(byte[] bytes)
        {
            using (var hash = SHA256.Create()) return Convert.ToBase64String(hash.ComputeHash(bytes));
        }
        static string Quote(string path) { return "\"" + path + "\""; }
        void Register(bool remove, bool update, string version, byte[] payload, byte[] installer)
        {
            Action<string,string,object> set = (key, name, value) => {
                object prior = Read(key, name);
                if (remove && !object.Equals(prior, value)) return;
                if (!remove && prior != null && !update && !object.Equals(prior, value))
                    throw new IOException("워드바로와 이름이 같은 다른 앱의 설정이 있어 설치를 중지했습니다.");
                if (!remove && object.Equals(prior, value)) return;
                Write(key, name, remove ? null : value);
                rollback.Add(() => Write(key, name, prior));
            };
            string icon = Quote(app) + ",0";
            string command = Quote(app) + " \"%1\"";
            string applications = Classes + @"Applications\워드바로.exe";
            set(applications, "FriendlyAppName", Name);
            set(applications + @"\shell\open\command", "", command);
            set(applications + @"\DefaultIcon", "", icon);
            set(Capabilities, "ApplicationName", Name);
            set(Capabilities, "ApplicationIcon", icon);
            set(Capabilities, "ApplicationDescription", "PDF, 한글, Word, Excel, PowerPoint 문서 열기");
            foreach (string type in Types) {
                string id = "WordBaro" + type;
                set(applications + @"\SupportedTypes", type, "");
                set(Classes + id, "", Name + " " + type.Substring(1).ToUpperInvariant() + " 문서");
                set(Classes + id + @"\Application", "ApplicationName", Name);
                set(Classes + id + @"\DefaultIcon", "", icon);
                set(Classes + id + @"\shell\open\command", "", command);
                set(Classes + type + @"\OpenWithProgids", id, "");
                set(Capabilities + @"\FileAssociations", type, id);
            }
            set(@"Software\RegisteredApplications", "WordBaro", Capabilities);
            set(Products, "DisplayName", Name);
            set(Products, "DisplayVersion", version);
            set(Products, "DisplayIcon", icon);
            set(Products, "InstallLocation", folder);
            set(Products, "NoModify", 1);
            set(Products, "NoRepair", 1);
            set(Products, "UninstallString", Quote(setup) + " --uninstall");
            set(Products, "QuietUninstallString", Quote(setup) + " --uninstall --quiet");
            set(Products, "AppHash", Hash(payload));
            set(Products, "SetupHash", Hash(installer));
        }

        void Save(string path, byte[] data, bool owned)
        {
            bool exists = File.Exists(path);
            if (exists && !owned) throw new IOException("같은 이름의 파일을 보호하기 위해 중지했습니다.\n" + path);
            byte[] old = exists ? File.ReadAllBytes(path) : null;
            if (old != null && data != null && Hash(old) == Hash(data)) return;
            if (data == null && !exists) return;
            if (data == null) File.Delete(path);
            else if (!exists) {
                using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write)) {
                    rollback.Add(() => File.Delete(path));
                    output.Write(data, 0, data.Length);
                }
                return;
            } else {
                string temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
                try {
                    File.WriteAllBytes(temp, data);
                    File.Replace(temp, path, null);
                } finally { if (File.Exists(temp)) File.Delete(temp); }
            }
            rollback.Add(() => File.WriteAllBytes(path, old));
        }
        void Shortcut(bool remove, bool owned)
        {
            if (!File.Exists(link) && remove) return;
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true));
            dynamic shortcut = shell.CreateShortcut(link);
            try {
                if (File.Exists(link)) {
                    if (!owned || !String.Equals((string)shortcut.TargetPath, app, StringComparison.OrdinalIgnoreCase)) {
                        if (!remove) throw new IOException("시작 메뉴에 이름이 같은 다른 바로 가기가 있습니다.");
                    } else if (remove) Save(link, null, true);
                    return;
                }
                shortcut.TargetPath = app;
                shortcut.WorkingDirectory = folder;
                shortcut.IconLocation = app + ",0";
                shortcut.Description = Name;
                shortcut.Save();
                rollback.Add(() => File.Delete(link));
            } finally {
                Marshal.FinalReleaseComObject(shortcut);
                Marshal.FinalReleaseComObject(shell);
            }
        }
        [StructLayout(LayoutKind.Sequential)]
        struct ShellOperation
        {
            public IntPtr window;
            public uint operation;
            public IntPtr source, destination;
            public ushort flags;
            public int aborted;
            public IntPtr mappings, title;
        }
        [DllImport("shell32.dll", EntryPoint="SHFileOperationW", ExactSpelling=true)]
        static extern int Recycle(ref ShellOperation op);
        void RemoveSetup()
        {
            if (!File.Exists(setup)) return;
            if (!String.Equals(Self, setup, StringComparison.OrdinalIgnoreCase)) {
                Save(setup, null, true);
                return;
            }
            // Recycle just the running uninstaller. Don't prompt a second time, even if recycling fails.
            var op = new ShellOperation {
                operation = 3, // FO_DELETE
                flags = 0x40 | 0x04 | 0x10 | 0x400, // ALLOWUNDO, SILENT, NOCONFIRMATION, NOERRORUI
                source = Marshal.StringToHGlobalUni(setup + "\0") // Shell requires a double terminator.
            };
            try {
                Recycle(ref op);
            } finally { Marshal.FreeHGlobal(op.source); }
            if (File.Exists(setup))
                File.Move(setup, Path.Combine(Path.GetTempPath(), "WordBaro-" + Guid.NewGuid().ToString("N") + ".tmp"));
        }
        void Run(bool remove)
        {
            bool owned = object.Equals(Read(Products, "InstallLocation"), folder);
            if (remove && !owned) throw new IOException("이 계정에 설치된 워드바로를 찾을 수 없습니다.");
            if (Directory.Exists(folder) && (File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("설치 폴더가 다른 경로에 연결되어 있습니다.");
            byte[] payload;
            using (var input = Assembly.GetExecutingAssembly().GetManifestResourceStream("WordBaro.exe"))
            using (var memory = new MemoryStream()) {
                input.CopyTo(memory);
                payload = memory.ToArray();
            }
            byte[] installer = File.ReadAllBytes(Self);
            if (remove && !object.Equals(Read(Products, "SetupHash"), Hash(installer)))
                throw new IOException("Windows 설정의 설치된 앱 목록에서 워드바로를 제거하세요.");
            foreach (string path in new [] { app, setup }) {
                if (!File.Exists(path)) continue;
                if (!owned || !object.Equals(Read(Products, path == app ? "AppHash" : "SetupHash"), Hash(File.ReadAllBytes(path))))
                    throw new IOException("다른 파일을 보호하기 위해 중지했습니다.\n" + path);
            }
            bool existed = Directory.Exists(folder);
            if (remove && String.Equals(Self, setup, StringComparison.OrdinalIgnoreCase))
                Environment.CurrentDirectory = Path.GetDirectoryName(folder);
            try {
                if (!remove) Directory.CreateDirectory(folder);
                Save(app, remove ? null : payload, owned);
                if (!remove) Save(setup, installer, owned);
                Shortcut(remove, owned);
                Register(remove, owned, Assembly.GetExecutingAssembly().GetName().Version.ToString(3), payload, installer);
                if (remove) RemoveSetup();
            } catch {
                rollback.Reverse();
                foreach (var undo in rollback) { try { undo(); } catch (IOException) {} }
                throw;
            } finally {
                rollback.Clear();
                if (remove || !existed) {
                    try { if (Directory.Exists(folder)) Directory.Delete(folder, false); }
                    catch (IOException) {} // Keep any other files in this directory.
                }
            }
            Notify();
        }

#if INSTALLER_TEST
        [STAThread]
        static void Main()
        {
            string root = Path.GetDirectoryName(Self);
            var test = new Installer(root, root);
            test.Write(Classes + ".pdf", "", "OtherPDF");
            test.Write(Classes + @".pdf\OpenWithProgids", "OtherPDF", "");
            test.Run(false);
            test.Run(false);
            if (!File.Exists(test.link) || !File.Exists(test.setup) ||
                AssemblyName.GetAssemblyName(test.app).Name != "WordBaro") throw new Exception("Payload or link");
            foreach (string type in Types) {
                if (!object.Equals(test.Read(Classes + type + @"\OpenWithProgids", "WordBaro" + type), "")
                  || !object.Equals(test.Read(Classes + "WordBaro" + type + @"\shell\open\command", ""), Quote(test.app) + " \"%1\"")
                  || !object.Equals(test.Read(Capabilities + @"\FileAssociations", type), "WordBaro" + type))
                    throw new Exception(type);
            }
            test.Run(true);
            if (File.Exists(test.link) || Directory.Exists(test.folder) || test.values.Count != 2 ||
                !object.Equals(test.Read(Classes + ".pdf", ""), "OtherPDF")) throw new Exception("Uninstall");
            test.Write(@"Software\RegisteredApplications", "WordBaro", "OtherApplication");
            try {
                test.Run(false);
                throw new Exception("Conflict should have stopped setup");
            } catch (IOException) { }
            if (File.Exists(test.link) || Directory.Exists(test.folder) || test.values.Count != 3 ||
                !object.Equals(test.Read(@"Software\RegisteredApplications", "WordBaro"), "OtherApplication"))
                throw new Exception("Rollback");
            Console.WriteLine("Installer checks passed (local files, shortcut, 9 Open With entries, update, uninstall, defaults preserved, conflict rollback).");
        }
#else
        [STAThread]
        static int Main(string[] args)
        {
            bool quiet = Array.IndexOf(args, "--quiet") >= 0;
            bool remove = Array.IndexOf(args, "--uninstall") >= 0;
            string title = Name + (remove ? " 제거" : " 설치");
            string prompt = remove
                ? "워드바로를 제거할까요?\n문서와 최근 목록은 그대로 유지됩니다."
                : "이 계정에 워드바로를 설치할까요?\n\n시작 메뉴와 문서의 ‘연결 프로그램’에 추가됩니다.\n기본 앱은 그대로 유지됩니다.";
            if (!quiet && MessageBox.Show(prompt, title, MessageBoxButtons.OKCancel,
                MessageBoxIcon.Question) != DialogResult.OK) return 1;
            try {
                var instance = new Installer(Path.Combine(Environment.GetFolderPath(
                    Environment.SpecialFolder.LocalApplicationData), "Programs"),
                    Environment.GetFolderPath(Environment.SpecialFolder.Programs));
                instance.Run(remove);
                if (!quiet) MessageBox.Show(remove ? "워드바로를 제거했습니다." :
                    "설치가 끝났습니다.\n문서를 우클릭하고 ‘연결 프로그램’에서 워드바로를 선택하세요.",
                    title, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return 0;
            } catch (Exception ex) {
                if (!quiet) MessageBox.Show("작업을 마치지 못했습니다. 워드바로를 닫은 후 다시 시도하세요.\n\n" +
                    ex.Message, title, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 2;
            }
        }
#endif
    }
}
