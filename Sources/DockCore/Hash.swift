import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

// SHA-256 is the integrity backbone of SkillDock: skill digests, lockfile
// revisions, directory-tree snapshots and registry fingerprints all depend on it.
// CryptoKit only exists on Apple platforms, so DockCore must not import it
// directly. Everything goes through the two entry points below instead.

// MARK: - Public entry points

/// One-shot digest of a complete buffer, as lowercase hex.
func hash(_ data: Data) -> String {
    var hasher = SHA256Hasher()
    hasher.update(data: data)
    return hex(hasher.finalize())
}

/// Incremental digest, for inputs that arrive in pieces or are too large to
/// hold in memory (directory-tree snapshots stream files in 128 KB chunks).
struct SHA256Hasher {
    #if canImport(CryptoKit)
    private var core = CryptoKit.SHA256()
    #else
    private var core = PortableSHA256()
    #endif

    // Labelled `data:` to match CryptoKit's API, so call sites read the same
    // on every platform.
    mutating func update(data: Data) {
        core.update(data: data)
    }

    mutating func finalize() -> [UInt8] {
        Array(core.finalize())
    }
}

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

// MARK: - Portable implementation

/// Dependency-free SHA-256 (FIPS 180-4) for platforms without CryptoKit.
/// Compiled on every platform so the unit tests cover it on macOS too — the
/// fallback path must never first run on a user's Linux or Windows machine.
struct PortableSHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    private var h: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    ]
    private var block = [UInt8](repeating: 0, count: 64)
    private var blockCount = 0
    private var totalBytes: UInt64 = 0

    mutating func update(data: Data) {
        let bytes = [UInt8](data)
        totalBytes &+= UInt64(bytes.count)
        var i = 0
        while i < bytes.count {
            let take = min(64 - blockCount, bytes.count - i)
            for j in 0..<take { block[blockCount + j] = bytes[i + j] }
            blockCount += take
            i += take
            if blockCount == 64 {
                compress()
                blockCount = 0
            }
        }
    }

    mutating func finalize() -> [UInt8] {
        // Append 0x80, pad with zeros to 56 bytes mod 64, then the bit length
        // as 8 big-endian bytes, so the total is a whole number of blocks.
        let bitLength = totalBytes &* 8
        let zeros = blockCount < 56 ? 55 - blockCount : 119 - blockCount
        var tail = [UInt8](repeating: 0, count: zeros + 9)
        tail[0] = 0x80
        for i in 0..<8 {
            tail[tail.count - 8 + i] = UInt8(truncatingIfNeeded: bitLength >> UInt64(56 - 8 * i))
        }
        for byte in tail {
            block[blockCount] = byte
            blockCount += 1
            if blockCount == 64 {
                compress()
                blockCount = 0
            }
        }
        var out = [UInt8]()
        out.reserveCapacity(32)
        for value in h {
            out.append(UInt8(truncatingIfNeeded: value >> 24))
            out.append(UInt8(truncatingIfNeeded: value >> 16))
            out.append(UInt8(truncatingIfNeeded: value >> 8))
            out.append(UInt8(truncatingIfNeeded: value))
        }
        return out
    }

    private static func rotr(_ value: UInt32, _ amount: UInt32) -> UInt32 {
        (value >> amount) | (value << (32 - amount))
    }

    private mutating func compress() {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0..<16 {
            let base = i * 4
            w[i] = (UInt32(block[base]) << 24) | (UInt32(block[base + 1]) << 16)
                | (UInt32(block[base + 2]) << 8) | UInt32(block[base + 3])
        }
        for i in 16..<64 {
            let s0 = Self.rotr(w[i - 15], 7) ^ Self.rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = Self.rotr(w[i - 2], 17) ^ Self.rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var a = h[0], b = h[1], c = h[2], d = h[3]
        var e = h[4], f = h[5], g = h[6], hh = h[7]
        for i in 0..<64 {
            let s1 = Self.rotr(e, 6) ^ Self.rotr(e, 11) ^ Self.rotr(e, 25)
            let ch = (e & f) ^ (~e & g)
            let t1 = hh &+ s1 &+ ch &+ Self.k[i] &+ w[i]
            let s0 = Self.rotr(a, 2) ^ Self.rotr(a, 13) ^ Self.rotr(a, 22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let t2 = s0 &+ maj
            hh = g; g = f; f = e
            e = d &+ t1
            d = c; c = b; b = a
            a = t1 &+ t2
        }
        h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
        h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
    }
}
