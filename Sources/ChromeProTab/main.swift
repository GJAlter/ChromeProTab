import AppKit

let arguments = CommandLine.arguments.dropFirst()

if arguments.contains("--favicons") {
    DevTools.favicons()
    exit(0)
}
if arguments.contains("--dump") {
    DevTools.dump()
    exit(0)
}
if arguments.contains("--close-test") {
    DevTools.closeTest()
    exit(0)
}
if arguments.contains("--bounds-test") {
    DevTools.boundsTest()
    exit(0)
}
if arguments.contains("--watch") {
    DevTools.watch()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(alwaysVisible: arguments.contains("--always-visible"))
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
