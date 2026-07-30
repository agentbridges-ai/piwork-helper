@preconcurrency import AppKit
import Foundation
@preconcurrency import QuickLookUI
import UniformTypeIdentifiers

@MainActor
final class NativeActionCoordinator: NSObject {
    private let paths: HelperPaths
    private var sessions: [String: AnyObject] = [:]

    init(paths: HelperPaths) {
        self.paths = paths
    }

    func handle(_ request: HelperRequest, reply: @escaping HelperReply) {
        switch request {
        case .hello:
            reply([
                "type": "hello",
                "helperVersion": helperVersion,
                "protocolVersion": helperProtocolVersion,
                "capabilities": helperCapabilities,
                "pid": ProcessInfo.processInfo.processIdentifier,
                "platformVersion": ProcessInfo.processInfo.operatingSystemVersionString,
            ])
        case let .cancel(_, operationId):
            cancel(operationId: operationId)
            reply(["type": "result", "ok": true, "state": "cancelled"])
        case let .action(id, action, filePath, displayName, anchor, applicationPath):
            do {
                let fileURL = try paths.validateManagedFile(filePath)
                reply([
                    "type": "progress",
                    "operationId": id,
                    "stage": "presenting",
                ])
                perform(
                    id: id,
                    action: action,
                    fileURL: fileURL,
                    displayName: displayName,
                    anchor: anchor,
                    applicationPath: applicationPath,
                    reply: reply
                )
            } catch {
                reply([
                    "type": "result",
                    "ok": false,
                    "code": "invalid_managed_file",
                    "error": error.localizedDescription,
                ])
            }
        }
    }

    private func perform(
        id: String,
        action: String,
        fileURL: URL,
        displayName: String,
        anchor: NativeAnchor?,
        applicationPath: String?,
        reply: @escaping HelperReply
    ) {
        switch action {
        case "file.open", "file.nativeEdit":
            if let applicationPath, !applicationPath.isEmpty {
                open(fileURL, withApplicationAt: URL(fileURLWithPath: applicationPath)) { opened in
                    reply([
                        "type": "result",
                        "ok": opened,
                        "state": action == "file.nativeEdit" ? "editing" : "opened",
                        "operationId": id,
                        "error": opened
                            ? NSNull()
                            : "The selected application could not open the file.",
                    ])
                }
            } else {
                let opened = NSWorkspace.shared.open(fileURL)
                reply([
                    "type": "result",
                    "ok": opened,
                    "state": action == "file.nativeEdit" ? "editing" : "opened",
                    "operationId": id,
                    "error": opened
                        ? NSNull()
                        : "The selected application could not open the file.",
                ])
            }
        case "file.openWith":
            chooseApplication(id: id, fileURL: fileURL, reply: reply)
        case "file.quickLook":
            let session = QuickLookSession(fileURL: fileURL) { [weak self] in
                self?.sessions.removeValue(forKey: id)
            }
            sessions[id] = session
            session.show()
            reply([
                "type": "result",
                "ok": true,
                "state": "shown",
                "operationId": id,
            ])
        case "file.print":
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.promptsUserIfNeeded = true
            configuration.isForPrinting = true
            NSWorkspace.shared.open(fileURL, configuration: configuration) { _, error in
                reply([
                    "type": "result",
                    "ok": error == nil,
                    "state": error == nil ? "shown" : "failed",
                    "operationId": id,
                    "code": error == nil ? NSNull() : "print_failed",
                    "error": error?.localizedDescription ?? NSNull(),
                ])
            }
        case "file.saveAs", "file.revealExport":
            saveAs(
                fileURL: fileURL,
                displayName: displayName,
                revealAfterSave: action == "file.revealExport",
                reply: reply
            )
        case "file.share":
            let session = ShareSession(
                fileURL: fileURL,
                anchor: anchor,
                onFinish: { [weak self] in self?.sessions.removeValue(forKey: id) }
            )
            sessions[id] = session
            session.show()
            reply(["type": "result", "ok": true, "state": "shown", "operationId": id])
        default:
            reply([
                "type": "result",
                "ok": false,
                "code": "unsupported_action",
                "error": "Native helper action is not supported.",
            ])
        }
    }

    private func cancel(operationId: String) {
        if let cancellable = sessions.removeValue(forKey: operationId) as? NativeActionSession {
            cancellable.cancel()
        }
    }

    private func chooseApplication(id: String, fileURL: URL, reply: @escaping HelperReply) {
        let panel = NSOpenPanel()
        panel.title = "Open With"
        panel.message = "Choose an application to open \(fileURL.lastPathComponent)."
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let applicationURL = panel.url else {
                reply(["type": "result", "ok": true, "state": "cancelled", "operationId": id])
                return
            }
            guard let self else { return }
            self.open(fileURL, withApplicationAt: applicationURL) { opened in
                reply([
                    "type": "result",
                    "ok": opened,
                    "state": opened ? "opened" : "failed",
                    "operationId": id,
                    "error": opened
                        ? NSNull()
                        : "The selected application could not open the file.",
                ])
            }
        }
    }

    private func open(
        _ fileURL: URL,
        withApplicationAt applicationURL: URL,
        completion: @escaping (Bool) -> Void
    ) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [fileURL],
            withApplicationAt: applicationURL,
            configuration: configuration
        ) { _, error in
            completion(error == nil)
        }
    }

    private func saveAs(
        fileURL: URL,
        displayName: String,
        revealAfterSave: Bool,
        reply: @escaping HelperReply
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = displayName
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let destination = panel.url else {
                reply(["type": "result", "ok": true, "state": "cancelled"])
                return
            }
            do {
                let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
                try data.write(to: destination, options: [.atomic])
                if revealAfterSave {
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                }
                reply([
                    "type": "result",
                    "ok": true,
                    "state": revealAfterSave ? "revealed" : "saved",
                    "destinationName": destination.lastPathComponent,
                ])
            } catch {
                reply([
                    "type": "result",
                    "ok": false,
                    "code": "save_failed",
                    "error": error.localizedDescription,
                ])
            }
        }
    }
}

@MainActor
private protocol NativeActionSession: AnyObject {
    func cancel()
}

@MainActor
private final class QuickLookSession: NSObject, @preconcurrency QLPreviewPanelDataSource,
    QLPreviewPanelDelegate, NativeActionSession
{
    private let fileURL: URL
    private let onFinish: () -> Void
    private weak var panel: QLPreviewPanel?

    init(fileURL: URL, onFinish: @escaping () -> Void) {
        self.fileURL = fileURL
        self.onFinish = onFinish
    }

    func show() {
        guard let panel = QLPreviewPanel.shared() else {
            onFinish()
            return
        }
        self.panel = panel
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
    }

    func cancel() {
        panel?.orderOut(nil)
        onFinish()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        fileURL as NSURL
    }

    func previewPanelWillClose(_ panel: QLPreviewPanel!) {
        onFinish()
    }
}

@MainActor
private final class ShareSession: NSObject, @preconcurrency NSSharingServicePickerDelegate,
    NSSharingServiceDelegate, NativeActionSession
{
    private let fileURL: URL
    private let anchor: NativeAnchor?
    private let onFinish: () -> Void
    private var window: NSWindow?
    private var picker: NSSharingServicePicker?
    private var finished = false

    init(fileURL: URL, anchor: NativeAnchor?, onFinish: @escaping () -> Void) {
        self.fileURL = fileURL
        self.anchor = anchor
        self.onFinish = onFinish
    }

    func show() {
        let rect = cocoaAnchorRect(anchor)
        let window = NSWindow(
            contentRect: rect,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .popUpMenu
        window.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = NSView(frame: NSRect(origin: .zero, size: rect.size))
        window.orderFrontRegardless()
        self.window = window

        let picker = NSSharingServicePicker(items: [fileURL])
        picker.delegate = self
        self.picker = picker
        if let view = window.contentView {
            picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minX)
        }
    }

    func cancel() {
        finish()
    }

    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        if service == nil { finish() }
    }

    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        delegateFor sharingService: NSSharingService
    ) -> (any NSSharingServiceDelegate)? {
        self
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish()
    }

    func sharingService(
        _ sharingService: NSSharingService,
        didFailToShareItems items: [Any],
        error: any Error
    ) {
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        picker?.close()
        window?.orderOut(nil)
        onFinish()
    }
}

@MainActor
private func cocoaAnchorRect(_ anchor: NativeAnchor?) -> NSRect {
    let fallback = NSRect(x: 40, y: 40, width: 1, height: 1)
    guard let anchor else { return fallback }
    let primaryTop = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0
    return NSRect(
        x: anchor.x,
        y: primaryTop - anchor.y - anchor.height,
        width: anchor.width,
        height: anchor.height
    )
}
