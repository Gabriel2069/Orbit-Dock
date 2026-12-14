import AppKit
import Darwin

let appDelegate = AppDelegate()
if CommandLine.arguments == [CommandLine.arguments[0], "--orbit-launch-smoke-test"] {
    print("Orbit Dock: executable and app delegate initialized")
    exit(EXIT_SUCCESS)
}
NSApplication.shared.delegate = appDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
