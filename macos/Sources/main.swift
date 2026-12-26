import AppKit

if CommandLine.arguments.contains("--version") {
    print("Prev Tabs 2.5.0 Beta 3 (macOS)")
    exit(0)
}

// Finder normally reuses the existing process. A direct invocation from
// a terminal must target the same running bundle as well.
#if !READER_TEST
if let id = Bundle.main.bundleIdentifier,
   let existing = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
       $0.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
       $0.bundleURL?.resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath()
   }) {
    let files = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") && FileManager.default.fileExists(atPath: $0) }
    if files.isEmpty {
        existing.activate(options: [])
        exit(0)
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = false
    configuration.activates = true
    NSWorkspace.shared.open(files.map { URL(fileURLWithPath: $0) }, withApplicationAt: Bundle.main.bundleURL,
                            configuration: configuration) { _, error in
        if let error = error { fputs(error.localizedDescription + "\n", stderr); exit(1) }
        exit(0)
    }
    RunLoop.main.run()
}
#endif

let application = NSApplication.shared
application.setActivationPolicy(.regular)
#if READER_TEST
let reader = Reader(defaults: UserDefaults(suiteName: "test.prev-tabs." + UUID().uuidString)!)
reader.inTest = true
#else
let reader = Reader()
#endif
application.delegate = reader
application.run()
