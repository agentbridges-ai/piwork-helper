import AppKit
import Foundation

let helperVersion =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"

@MainActor
final class HelperApplicationDelegate: NSObject, NSApplicationDelegate {
    private let paths = HelperPaths.current()
    private var server: UnixSocketServer?
    private var coordinator: NativeActionCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        do {
            try paths.prepare()
            let coordinator = NativeActionCoordinator(paths: paths)
            self.coordinator = coordinator
            let server = UnixSocketServer(socketPath: paths.socketPath) { request, reply in
                Task { @MainActor in
                    coordinator.handle(request, reply: reply)
                }
            }
            try server.start()
            self.server = server
        } catch {
            FileHandle.standardError.write(
                Data("piwork-helper failed to start: \(error.localizedDescription)\n".utf8)
            )
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
    }
}

@main
struct PiworkHelperMain {
    @MainActor
    static func main() throws {
        if CommandLine.arguments.contains("--version") {
            print(helperVersion)
            return
        }

        if CommandLine.arguments.contains("--probe") {
            let fields: [String: Any] = [
                "available": true,
                "helperVersion": helperVersion,
                "protocolVersion": helperProtocolVersion,
                "capabilities": helperCapabilities,
            ]
            let data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            print(String(decoding: data, as: UTF8.self))
            return
        }

        let application = NSApplication.shared
        let delegate = HelperApplicationDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
