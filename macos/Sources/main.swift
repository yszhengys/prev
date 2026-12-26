import AppKit

if CommandLine.arguments.contains("--version") {
    print("Prev Tabs 2.5.0 Beta 3 (macOS)")
    exit(0)
}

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
