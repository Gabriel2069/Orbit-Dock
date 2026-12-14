import AppKit
import Darwin

let appDelegate = AppDelegate()
if CommandLine.arguments == [CommandLine.arguments[0], "--orbit-launch-smoke-test"] {
    guard OrbitMediaBridgeDiagnostics.smokeTest() else {
        fputs("Orbit Dock: media bridge integrity or protocol test failed\n", stderr)
        exit(EXIT_FAILURE)
    }
    print("Orbit Dock: executable, app delegate and media bridge verified")
    exit(EXIT_SUCCESS)
}
NSApplication.shared.delegate = appDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
