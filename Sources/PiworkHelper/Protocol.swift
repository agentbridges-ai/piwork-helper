import Foundation

let helperProtocolVersion = 1
let helperMaximumFrameBytes = 1_048_576
let helperCapabilities = [
    "file.quickLook",
    "file.open",
    "file.openWith",
    "file.print",
    "file.saveAs",
    "file.revealExport",
    "file.share",
    "file.nativeEdit",
]

enum HelperProtocolError: Error, LocalizedError {
    case frameTooLarge
    case invalidJSON
    case invalidRequest(String)
    case unsupportedVersion
    case unsupportedAction

    var errorDescription: String? {
        switch self {
        case .frameTooLarge:
            "Native helper protocol frame exceeds its limit."
        case .invalidJSON:
            "Native helper protocol frame is not valid JSON."
        case let .invalidRequest(message):
            message
        case .unsupportedVersion:
            "Native helper protocol version is not supported."
        case .unsupportedAction:
            "Native helper action is not supported."
        }
    }
}

struct NativeAnchor: Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init?(json: Any?) {
        guard
            let value = json as? [String: Any],
            let x = value["x"] as? NSNumber,
            let y = value["y"] as? NSNumber,
            let width = value["width"] as? NSNumber,
            let height = value["height"] as? NSNumber,
            width.doubleValue > 0,
            height.doubleValue > 0
        else {
            return nil
        }
        self.x = x.doubleValue
        self.y = y.doubleValue
        self.width = width.doubleValue
        self.height = height.doubleValue
    }
}

enum HelperRequest: Sendable {
    case hello(id: String)
    case action(
        id: String,
        action: String,
        filePath: String,
        displayName: String,
        anchor: NativeAnchor?,
        applicationPath: String?
    )
    case cancel(id: String, operationId: String)

    var id: String {
        switch self {
        case let .hello(id), let .action(id, _, _, _, _, _), let .cancel(id, _):
            id
        }
    }
}

func parseHelperRequest(_ data: Data) throws -> HelperRequest {
    guard data.count <= helperMaximumFrameBytes else {
        throw HelperProtocolError.frameTooLarge
    }
    let json: Any
    do {
        json = try JSONSerialization.jsonObject(with: data)
    } catch {
        throw HelperProtocolError.invalidJSON
    }
    guard let value = json as? [String: Any] else {
        throw HelperProtocolError.invalidRequest("Native helper request must be an object.")
    }
    guard
        let type = value["type"] as? String,
        let id = value["id"] as? String,
        !id.isEmpty,
        id.utf8.count <= 256
    else {
        throw HelperProtocolError.invalidRequest("Native helper request is missing its type or id.")
    }
    guard (value["version"] as? NSNumber)?.intValue == helperProtocolVersion else {
        throw HelperProtocolError.unsupportedVersion
    }

    switch type {
    case "hello":
        return .hello(id: id)
    case "cancel":
        guard let operationId = value["operationId"] as? String, !operationId.isEmpty else {
            throw HelperProtocolError.invalidRequest("Native helper cancel request is incomplete.")
        }
        return .cancel(id: id, operationId: operationId)
    case "action":
        guard
            let action = value["action"] as? String,
            helperCapabilities.contains(action),
            let filePath = value["filePath"] as? String,
            !filePath.isEmpty,
            let displayName = value["displayName"] as? String,
            !displayName.isEmpty
        else {
            throw HelperProtocolError.unsupportedAction
        }
        let anchor = value["anchor"].flatMap(NativeAnchor.init(json:))
        return .action(
            id: id,
            action: action,
            filePath: filePath,
            displayName: displayName,
            anchor: anchor,
            applicationPath: value["applicationPath"] as? String
        )
    default:
        throw HelperProtocolError.invalidRequest("Native helper request type is not supported.")
    }
}

func encodeHelperFrame(_ fields: [String: Any]) -> Data {
    var output = fields
    output["version"] = helperProtocolVersion
    let payload = (try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])) ?? Data()
    var frame = payload
    frame.append(0x0A)
    return frame
}

final class StrictLineDecoder {
    private var buffer = Data()
    private let maximumFrameBytes: Int

    init(maximumFrameBytes: Int = helperMaximumFrameBytes) {
        self.maximumFrameBytes = maximumFrameBytes
    }

    func push(_ data: Data) throws -> [Data] {
        buffer.append(data)
        if buffer.count > maximumFrameBytes, !buffer.contains(0x0A) {
            throw HelperProtocolError.frameTooLarge
        }
        var frames: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let frame = buffer[..<newline]
            buffer.removeSubrange(...newline)
            guard frame.count <= maximumFrameBytes else {
                throw HelperProtocolError.frameTooLarge
            }
            guard !frame.isEmpty else { continue }
            frames.append(Data(frame))
        }
        if buffer.count > maximumFrameBytes {
            throw HelperProtocolError.frameTooLarge
        }
        return frames
    }

    func finish() throws {
        if !buffer.isEmpty {
            throw HelperProtocolError.invalidRequest("Native helper connection ended mid-frame.")
        }
    }
}
