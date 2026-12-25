import XCTest
@testable import DockCore

// PortableSHA256 is only *used* on non-Apple platforms, but it is compiled and
// tested everywhere so a mistake surfaces on a developer's Mac instead of on a
// user's Linux or Windows machine, where it would silently corrupt lockfiles
// and transaction checks.
final class HashTests: XCTestCase {
    private func portable(_ text: String, chunk: Int? = nil) -> String {
        var hasher = PortableSHA256()
        let bytes = Data(text.utf8)
        if let chunk {
            var offset = 0
            while offset < bytes.count {
                hasher.update(data: bytes[offset..<min(offset + chunk, bytes.count)])
                offset += chunk
            }
        } else {
            hasher.update(data: bytes)
        }
        return hex(hasher.finalize())
    }

    func testKnownVectorsFromFIPS180() {
        XCTAssertEqual(portable(""),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(portable("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(portable("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    // One million 'a' exercises multi-block padding with a length that needs
    // more than one extra block.
    func testOneMillionA() {
        XCTAssertEqual(portable(String(repeating: "a", count: 1_000_000)),
                       "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    // Every padding boundary: 55/56 and 63/64 bytes straddle the block edge
    // where the length field no longer fits in the current block.
    func testPaddingBoundaries() {
        for length in [54, 55, 56, 57, 62, 63, 64, 65, 119, 120, 127, 128] {
            let text = String(repeating: "x", count: length)
            XCTAssertEqual(portable(text), DockCore.hash(Data(text.utf8)),
                           "长度 \(length) 时可移植实现与平台实现不一致")
        }
    }

    // Chunked updates must equal a single update, since directory snapshots
    // stream files in pieces.
    func testChunkedUpdateMatchesSingleShot() {
        let text = String(repeating: "skilldock-", count: 500)
        let whole = portable(text)
        for chunk in [1, 7, 63, 64, 65, 4096] {
            XCTAssertEqual(portable(text, chunk: chunk), whole, "分块大小 \(chunk) 时结果不一致")
        }
    }

    // The portable path must agree with whatever `hash()` resolves to on this
    // platform, across binary (non-UTF-8) payloads too.
    func testPortableMatchesPlatformImplementation() {
        var bytes = Data()
        for value in UInt8.min...UInt8.max { bytes.append(value) }
        var hasher = PortableSHA256()
        hasher.update(data: bytes)
        XCTAssertEqual(hex(hasher.finalize()), DockCore.hash(bytes))

        var empty = PortableSHA256()
        XCTAssertEqual(hex(empty.finalize()), DockCore.hash(Data()))
    }

    func testEmptyDataIsStable() {
        XCTAssertEqual(DockCore.hash(Data()),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    // `hash` and `SHA256Hasher` are two entry points to the same digest; a
    // mismatch would break callers that mix them.
    func testHashMatchesIncrementalHasher() {
        let data = Data("跨 Agent Skill 治理".utf8)
        var hasher = SHA256Hasher()
        hasher.update(data: data)
        XCTAssertEqual(hex(hasher.finalize()), DockCore.hash(data))
    }
}
