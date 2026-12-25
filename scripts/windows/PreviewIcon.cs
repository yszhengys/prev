// Preserve only the installed Explorer icon when upgrading a customized build.
// Both paths belong to this Preview installation. The old viewer is read as
// data only and all writes go to the new, verified staging file.
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

internal static class PreviewIcon
{
    const uint LoadAsDataFile = 0x02;
    const uint LoadAsImageResource = 0x20;
    const int Icon = 3;
    const int GroupIcon = 14;

    delegate bool NameCallback(IntPtr module, IntPtr type, IntPtr name, IntPtr context);
    delegate bool LanguageCallback(IntPtr module, IntPtr type, IntPtr name, ushort lang, IntPtr context);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);
    [DllImport("kernel32.dll")]
    static extern bool FreeLibrary(IntPtr module);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool EnumResourceNames(IntPtr module, IntPtr type, NameCallback callback, IntPtr context);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool EnumResourceLanguages(IntPtr module, IntPtr type, IntPtr name,
                                             LanguageCallback callback, IntPtr context);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindResourceEx(IntPtr module, IntPtr type, IntPtr name, ushort lang);
    [DllImport("kernel32.dll")]
    static extern IntPtr LoadResource(IntPtr module, IntPtr resource);
    [DllImport("kernel32.dll")]
    static extern IntPtr LockResource(IntPtr data);
    [DllImport("kernel32.dll")]
    static extern uint SizeofResource(IntPtr module, IntPtr resource);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr BeginUpdateResource(string file, bool deleteExisting);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool UpdateResource(IntPtr update, IntPtr type, IntPtr name, ushort lang,
                                      IntPtr data, uint size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool EndUpdateResource(IntPtr update, bool discard);

    static bool CopyImage(IntPtr module, IntPtr type, IntPtr name, ushort lang, IntPtr update)
    {
        var entry = FindResourceEx(module, type, name, lang);
        if (entry == IntPtr.Zero) return false;
        uint bytes = SizeofResource(module, entry);
        if (bytes == 0 || bytes > 16 * 1024 * 1024) return false;
        var data = LockResource(LoadResource(module, entry));
        return data != IntPtr.Zero && UpdateResource(update, type, name, lang, data, bytes);
    }

    static bool CopyLanguages(IntPtr module, IntPtr type, IntPtr name, IntPtr update)
    {
        return EnumResourceLanguages(module, type, name, CopyImage, update);
    }

    internal static void Copy(string current, string staged)
    {
        var old = LoadLibraryEx(current, IntPtr.Zero, LoadAsDataFile | LoadAsImageResource);
        if (old == IntPtr.Zero) throw new Win32Exception();
        try
        {
            var update = BeginUpdateResource(staged, false);
            if (update == IntPtr.Zero) throw new Win32Exception();
            bool ready = false;
            try
            {
                ready = EnumResourceNames(old, (IntPtr)Icon, CopyLanguages, update)
                     && EnumResourceNames(old, (IntPtr)GroupIcon, CopyLanguages, update);
                if (!ready)
                    throw new InvalidOperationException("Could not preserve the local Preview icon.");
            }
            finally
            {
                if (!EndUpdateResource(update, !ready) && ready) throw new Win32Exception();
            }
        }
        finally { FreeLibrary(old); }
    }
}
