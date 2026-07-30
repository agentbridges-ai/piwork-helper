import Foundation
import XCTest
@testable import PiworkHelper

final class ProtocolTests: XCTestCase {
    func testDecoderHandlesSplitAndCoalescedFrames() throws {
        let decoder = StrictLineDecoder(maximumFrameBytes: 128)
        XCTAssertEqual(try decoder.push(Data(#"{"a":1}"#.utf8)), [])
        let frames = try decoder.push(Data("\n{\"b\":2}\n".utf8))
        XCTAssertEqual(frames.map { String(decoding: $0, as: UTF8.self) }, [
            #"{"a":1}"#,
            #"{"b":2}"#,
        ])
        try decoder.finish()
    }

    func testDecoderRejectsOversizedFrame() {
        let decoder = StrictLineDecoder(maximumFrameBytes: 4)
        XCTAssertThrowsError(try decoder.push(Data("12345".utf8)))
    }

    func testParsesHelloAndTypedAction() throws {
        let hello = try parseHelperRequest(
            Data(#"{"type":"hello","id":"h1","version":1}"#.utf8)
        )
        guard case let .hello(id) = hello else {
            return XCTFail("Expected hello")
        }
        XCTAssertEqual(id, "h1")

        let action = try parseHelperRequest(
            Data(
                #"""
                {"type":"action","id":"a1","version":1,"action":"file.open","filePath":"/tmp/x","displayName":"x"}
                """#.utf8
            )
        )
        guard case let .action(id, name, path, displayName, _, _) = action else {
            return XCTFail("Expected action")
        }
        XCTAssertEqual([id, name, path, displayName], ["a1", "file.open", "/tmp/x", "x"])
    }

    func testRejectsUnknownActionAndVersion() {
        XCTAssertThrowsError(
            try parseHelperRequest(
                Data(
                    #"""
                    {"type":"action","id":"a1","version":1,"action":"shell.exec","filePath":"/tmp/x","displayName":"x"}
                    """#.utf8
                )
            )
        )
        XCTAssertThrowsError(
            try parseHelperRequest(
                Data(#"{"type":"hello","id":"h1","version":2}"#.utf8)
            )
        )
    }
}
