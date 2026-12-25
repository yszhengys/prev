// Offline update for an existing per-user Preview build of Prev Tabs.
// This program never opens a PDF, changes a file association or stops a process.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;

[assembly: AssemblyTitle("Preview Update")]
[assembly: AssemblyProduct("Prev Tabs")]
[assembly: AssemblyVersion("2.5.0.2")]

internal static class PreviewUpdate
{
    const string Title = "Preview Update";
    const string Version = "2.5.0 Beta 2";
    const string TargetHash = "VIEWER_SHA256";

    static string Digest(string path)
    {
        using (var file = File.OpenRead(path))
        using (var hash = SHA256.Create())
            return BitConverter.ToString(hash.ComputeHash(file)).Replace("-", "");
    }

    static void CheckInstallation(string target)
    {
        string dir = Path.GetDirectoryName(target);
        if (!File.Exists(target) || !File.Exists(Path.Combine(dir, "heif.dll")))
            throw new IOException("No existing Preview installation was found here.\n\n" +
                target + "\n\nUse the complete portable ZIP for a new copy.");
        var info = FileVersionInfo.GetVersionInfo(target);
        string product = (info.ProductName ?? "").Trim().ToLowerInvariant();
        if (product != "prev" && product != "preview" && product != "prev tabs")
            throw new IOException("This copy of Preview is not recognized. No files were changed.");
        if ((File.GetAttributes(target) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("The application path is a link. No files were changed.");
        foreach (var process in Process.GetProcessesByName("Preview"))
        {
            using (process)
                if (process.SessionId == Process.GetCurrentProcess().SessionId)
                    throw new IOException("Save your work, exit Preview and run this update again.");
        }
    }

    static string Install(string target)
    {
        string dir = Path.GetDirectoryName(target);
        string staged = Path.Combine(dir, "Preview-" + Guid.NewGuid().ToString("N") + ".tmp");
        string backup = Path.Combine(dir, "Preview-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") +
                                     "-" + Guid.NewGuid().ToString("N").Substring(0, 6) + ".bak");
        try
        {
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Preview.zip"))
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Read))
            using (var viewer = zip.GetEntry("Preview.exe").Open())
            using (var file = new FileStream(staged, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                viewer.CopyTo(file);

            if (Digest(staged) != TargetHash)
                throw new InvalidDataException("The update is damaged. Download a fresh copy.");

            // Keep an existing local Explorer icon out of the public package.
            PreviewIcon.Copy(target, staged);
            CheckInstallation(target);
            if (Digest(target) == Digest(staged))
                return "This copy of Preview is already up to date.";

            File.Replace(staged, target, backup);
            return "Preview was updated to " + Version + ". Open a PDF to use it.\n\n" +
                   "Your previous copy is saved here.\n" + backup;
        }
        finally
        {
            if (File.Exists(staged))
                File.Delete(staged);
        }
    }

    [STAThread]
    static int Main()
    {
        Application.EnableVisualStyles();
        try
        {
            string target = Path.Combine(Environment.GetFolderPath(
                Environment.SpecialFolder.LocalApplicationData), "Programs", "Preview", "Preview.exe");
            CheckInstallation(target);
            string message = "Update Preview to " + Version + "?\n\n" + target +
                "\n\nThe update backs up the current application and keeps your PDF defaults.";
            if (MessageBox.Show(message, Title, MessageBoxButtons.OKCancel,
                                MessageBoxIcon.Question) != DialogResult.OK)
                return 2;
            MessageBox.Show(Install(target), Title, MessageBoxButtons.OK, MessageBoxIcon.Information);
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show("Preview could not be updated.\n\n" + error.Message,
                            Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 1;
        }
    }
}
