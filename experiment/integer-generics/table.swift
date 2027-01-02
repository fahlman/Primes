import Foundation
// Each pass owns a fresh odd-only Eratosthenes sieve. Bit i represents 2i + 3,
// so the next odd multiple of p is p bits away. A set bit means composite.
final class PrimeSieve {
    private let limit: Int
    private let oddCount: Int
    private let byteCount: Int
    private let storage: UnsafeMutablePointer<UInt8>

    /// Logical counts only; an empty sieve still allocates one physical byte.
    struct StorageLayout {
        let oddCount: Int

        var byteCount: Int {
            @inline(always) get {
                oddCount / 8 + (oddCount % 8 == 0 ? 0 : 1)
            }
        }
    }

    @inline(always)
    static func storageLayout(for limit: Int) -> StorageLayout {
        StorageLayout(oddCount: limit >= 3 ? (limit - 1) / 2 : 0)
    }

    init(limit: Int) {
        let layout = Self.storageLayout(for: limit)
        self.limit = limit
        oddCount = layout.oddCount
        byteCount = layout.byteCount
        // Empty sieves expose zero bytes but still need a valid allocation.
        // At 64-byte alignment every full chunk fits in one 64-byte cache line.
        let capacity = max(1, byteCount)
        storage = UnsafeMutableRawPointer
            .allocate(byteCount: capacity, alignment: 64)
            .bindMemory(to: UInt8.self, capacity: capacity)
        storage.initialize(repeating: 0, count: byteCount)
    }

    deinit {
        storage.deinitialize(count: byteCount)
        storage.deallocate()
    }

    func runSieve() {
        var p = 3

        // The bit of p * p. Consecutive odd squares differ by 4p + 4, so their bits by 2p + 2.
        var square = 3
        while square < oddCount {
            let candidate = (p - 3) / 2
            if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                // Finish p², p² + 2p, … in ascending order before testing the next p.
                markMultiples(of: p, from: square)
            }
            square += 2 * p + 2
            p += 2
        }
    }

    /// Every odd factor in the range has a case, composites such as 9 included, so
    /// this is no list of primes. Only the sieve decides which cases run.
    private func markMultiples(of p: Int, from square: Int) {
        // Small factors stop at the last candidate. Larger ones also mark the padding in
        // the last byte, which enumeration ignores.
        let bits = byteCount << 3
        switch p {
        case 3: Small<3>.mark(storage, to: oddCount)
        case 5: Small<5>.mark(storage, to: oddCount)
        case 7: Small<7>.mark(storage, to: oddCount)
        case 9: Small<9>.mark(storage, to: oddCount)
        case 11: Small<11>.mark(storage, to: oddCount)
        case 13: Small<13>.mark(storage, to: oddCount)
        case 15: Small<15>.mark(storage, to: oddCount)
        case 17: Small<17>.mark(storage, to: oddCount)
        case 19: Small<19>.mark(storage, to: oddCount)
        case 21: Small<21>.mark(storage, to: oddCount)
        case 23: Small<23>.mark(storage, to: oddCount)
        case 25: Small<25>.mark(storage, to: oddCount)
        case 27: Small<27>.mark(storage, to: oddCount)
        case 29: Small<29>.mark(storage, to: oddCount)
        case 31: Small<31>.mark(storage, to: oddCount)
        case 33: Middle<33>.mark(storage, to: oddCount)
        case 35: Middle<35>.mark(storage, to: oddCount)
        case 37: Middle<37>.mark(storage, to: oddCount)
        case 39: Middle<39>.mark(storage, to: oddCount)
        case 41: Middle<41>.mark(storage, to: oddCount)
        case 43: Middle<43>.mark(storage, to: oddCount)
        case 45: Middle<45>.mark(storage, to: oddCount)
        case 47: Middle<47>.mark(storage, to: oddCount)
        case 49: Middle<49>.mark(storage, to: oddCount)
        case 51: Middle<51>.mark(storage, to: oddCount)
        case 53: Middle<53>.mark(storage, to: oddCount)
        case 55: Middle<55>.mark(storage, to: oddCount)
        case 57: Middle<57>.mark(storage, to: oddCount)
        case 59: Middle<59>.mark(storage, to: oddCount)
        case 61: Middle<61>.mark(storage, to: oddCount)
        case 63: Middle<63>.mark(storage, to: oddCount)
        case 65: Large<65>.mark(storage, to: bits)
        case 67: Large<67>.mark(storage, to: bits)
        case 69: Large<69>.mark(storage, to: bits)
        case 71: Large<71>.mark(storage, to: bits)
        case 73: Large<73>.mark(storage, to: bits)
        case 75: Large<75>.mark(storage, to: bits)
        case 77: Large<77>.mark(storage, to: bits)
        case 79: Large<79>.mark(storage, to: bits)
        case 81: Large<81>.mark(storage, to: bits)
        case 83: Large<83>.mark(storage, to: bits)
        case 85: Large<85>.mark(storage, to: bits)
        case 87: Large<87>.mark(storage, to: bits)
        case 89: Large<89>.mark(storage, to: bits)
        case 91: Large<91>.mark(storage, to: bits)
        case 93: Large<93>.mark(storage, to: bits)
        case 95: Large<95>.mark(storage, to: bits)
        case 97: Large<97>.mark(storage, to: bits)
        case 99: Large<99>.mark(storage, to: bits)
        case 101: Large<101>.mark(storage, to: bits)
        case 103: Large<103>.mark(storage, to: bits)
        case 105: Large<105>.mark(storage, to: bits)
        case 107: Large<107>.mark(storage, to: bits)
        case 109: Large<109>.mark(storage, to: bits)
        case 111: Large<111>.mark(storage, to: bits)
        #if arch(arm64)
        case 113: Spaced<113>.mark(storage, to: bits)
        case 115: Spaced<115>.mark(storage, to: bits)
        case 117: Spaced<117>.mark(storage, to: bits)
        case 119: Spaced<119>.mark(storage, to: bits)
        case 121: Spaced<121>.mark(storage, to: bits)
        case 123: Spaced<123>.mark(storage, to: bits)
        case 125: Spaced<125>.mark(storage, to: bits)
        case 127: Spaced<127>.mark(storage, to: bits)
        case 129: Spaced<129>.mark(storage, to: bits)
        case 131: Spaced<131>.mark(storage, to: bits)
        case 133: Spaced<133>.mark(storage, to: bits)
        case 135: Spaced<135>.mark(storage, to: bits)
        case 137: Spaced<137>.mark(storage, to: bits)
        case 139: Spaced<139>.mark(storage, to: bits)
        case 141: Spaced<141>.mark(storage, to: bits)
        case 143: Spaced<143>.mark(storage, to: bits)
        case 145: Spaced<145>.mark(storage, to: bits)
        case 147: Spaced<147>.mark(storage, to: bits)
        case 149: Spaced<149>.mark(storage, to: bits)
        case 151: Spaced<151>.mark(storage, to: bits)
        case 153: Spaced<153>.mark(storage, to: bits)
        case 155: Spaced<155>.mark(storage, to: bits)
        case 157: Spaced<157>.mark(storage, to: bits)
        case 159: Spaced<159>.mark(storage, to: bits)
        case 161: Spaced<161>.mark(storage, to: bits)
        case 163: Spaced<163>.mark(storage, to: bits)
        case 165: Spaced<165>.mark(storage, to: bits)
        case 167: Spaced<167>.mark(storage, to: bits)
        case 169: Spaced<169>.mark(storage, to: bits)
        case 171: Spaced<171>.mark(storage, to: bits)
        case 173: Spaced<173>.mark(storage, to: bits)
        case 175: Spaced<175>.mark(storage, to: bits)
        case 177: Spaced<177>.mark(storage, to: bits)
        case 179: Spaced<179>.mark(storage, to: bits)
        case 181: Spaced<181>.mark(storage, to: bits)
        case 183: Spaced<183>.mark(storage, to: bits)
        case 185: Spaced<185>.mark(storage, to: bits)
        case 187: Spaced<187>.mark(storage, to: bits)
        case 189: Spaced<189>.mark(storage, to: bits)
        case 191: Spaced<191>.mark(storage, to: bits)
        case 193: Spaced<193>.mark(storage, to: bits)
        case 195: Spaced<195>.mark(storage, to: bits)
        case 197: Spaced<197>.mark(storage, to: bits)
        case 199: Spaced<199>.mark(storage, to: bits)
        case 201: Spaced<201>.mark(storage, to: bits)
        case 203: Spaced<203>.mark(storage, to: bits)
        case 205: Spaced<205>.mark(storage, to: bits)
        case 207: Spaced<207>.mark(storage, to: bits)
        case 209: Spaced<209>.mark(storage, to: bits)
        case 211: Spaced<211>.mark(storage, to: bits)
        case 213: Spaced<213>.mark(storage, to: bits)
        case 215: Spaced<215>.mark(storage, to: bits)
        case 217: Spaced<217>.mark(storage, to: bits)
        case 219: Spaced<219>.mark(storage, to: bits)
        case 221: Spaced<221>.mark(storage, to: bits)
        case 223: Spaced<223>.mark(storage, to: bits)
        case 225: Spaced<225>.mark(storage, to: bits)
        case 227: Spaced<227>.mark(storage, to: bits)
        case 229: Spaced<229>.mark(storage, to: bits)
        case 231: Spaced<231>.mark(storage, to: bits)
        case 233: Spaced<233>.mark(storage, to: bits)
        case 235: Spaced<235>.mark(storage, to: bits)
        case 237: Spaced<237>.mark(storage, to: bits)
        case 239: Spaced<239>.mark(storage, to: bits)
        case 241: Spaced<241>.mark(storage, to: bits)
        case 243: Spaced<243>.mark(storage, to: bits)
        case 245: Spaced<245>.mark(storage, to: bits)
        case 247: Spaced<247>.mark(storage, to: bits)
        case 249: Spaced<249>.mark(storage, to: bits)
        case 251: Spaced<251>.mark(storage, to: bits)
        case 253: Spaced<253>.mark(storage, to: bits)
        case 255: Spaced<255>.mark(storage, to: bits)
        #endif
        default: markSparseMultiples(of: p, from: square)
        }
    }

    // The marking code for one odd factor. Swift compiles a separate copy for each `p`,
    // in which everything that follows from `p` alone is a constant. The types differ
    // only in the size of their chunks, and use the sizes that measured fastest. `most`
    // is the most chunks in a group, which keeps the code to copy small.

    /// Factors 3 to 31, in chunks of 256 bits.
    private enum Small<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweep(storage, of: p, to: end, width: 256, most: 32)
        }
    }

    /// Factors 33 to 63. Plain words suit arm64 better. On x86-64 the compiler would turn
    /// a loop over them into gathers and scatters, which some processors run slowly.
    private enum Middle<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            #if arch(arm64)
            sweep(storage, of: p, to: end, width: 64, most: 64)
            #else
            sweep(storage, of: p, to: end, width: 256, most: 64)
            #endif
        }
    }

    /// Factors 65 to 111, in chunks of 128 bits.
    private enum Large<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            sweep(storage, of: p, to: end, width: 128, most: 112)
        }
    }

    #if arch(arm64)
    /// The marking code for one factor from 113 to 255, whose multiples each have a
    /// 64-bit word of their own. A group is 64 multiples in p words.
    private enum Spaced<let p: Int> {
        @inline(never)
        static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
            // From p² to the first multiple that starts a word.
            var bit = (p * p - 3) / 2
            while bit < end && bit & 63 != 0 {
                storage[bit >> 3] |= UInt8(1) << (bit & 7)
                bit += p
            }
            guard bit < end else { return }

            let groups = (end / 64 - bit / 64) / p
            var group = UnsafeMutableRawPointer(storage) + bit / 8
            for _ in 0..<groups {
                writeOut(64, most: 64) { markWord(group, $0 * p / 64, $0 * p % 64) }
                group += 8 * p
            }
            markSingles(storage, of: p, from: bit + groups * 64 * p, to: end)
        }

        /// Marks one multiple, the only one in its 64-bit word.
        @inline(always)
        static func markWord(_ group: UnsafeMutableRawPointer, _ word: Int, _ bit: Int) {
            let value = UInt64(littleEndian: group.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self))
            let marked = value | 1 << bit
            group.storeBytes(of: marked.littleEndian, toByteOffset: word * 8, as: UInt64.self)
        }
    }

    /// On arm64, updating 64-bit words measured faster than updating bytes.
    /// Beyond the dense range each group marks four distinct full words.
    /// Only single-byte marks can touch the partial word at the end.
    private func markSparseMultiples(of p: Int, from square: Int) {
        // Groups of four multiples that lie in complete words.
        let first = square
        let wordEnd = (byteCount >> 3) << 6
        let groups = first < wordEnd ? (wordEnd - first + p - 1) / p / 4 : 0
        let length = 4 * p
        let tail = first + groups * length

        // Each group fits in the complete words before wordEnd.
        var bit = first
        while bit < tail {
            markSparseWord(containing: bit)
            markSparseWord(containing: bit &+ p)
            markSparseWord(containing: bit &+ 2 &* p)
            markSparseWord(containing: bit &+ 3 &* p)
            bit &+= length
        }
        markSingles(storage, of: p, from: tail, to: byteCount << 3)
    }

    /// Marks one multiple through the 64-bit word that holds it.
    @inline(always)
    private func markSparseWord(containing bit: Int) {
        let bytes = UnsafeMutableRawPointer(storage)
        let wordOffset = (bit >> 6) &<< 3
        let value = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: wordOffset, as: UInt64.self))
        let marked = value | 1 &<< UInt64(truncatingIfNeeded: bit)
        bytes.storeBytes(of: marked.littleEndian, toByteOffset: wordOffset, as: UInt64.self)
    }
    #else
    /// Eight consecutive multiples fall on all eight bit offsets
    /// within a byte, and their byte offsets repeat every p bytes, so one loop marks
    /// a group of eight per iteration, each with its own single-bit mask. The first
    /// multiple, p², falls at bit offset 7 when p ≡ 1 or 7 (mod 8) and at 3 when
    /// p ≡ 3 or 5, which fixes the masks; these four cases cover every odd factor.
    private func markSparseMultiples(of p: Int, from square: Int) {
        switch p & 7 {
        case 1:
            markSparseGroups(of: p, from: square, 0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40)
        case 3:
            markSparseGroups(of: p, from: square, 0x08, 0x40, 0x02, 0x10, 0x80, 0x04, 0x20, 0x01)
        case 5:
            markSparseGroups(of: p, from: square, 0x08, 0x01, 0x20, 0x04, 0x80, 0x10, 0x02, 0x40)
        default: // p & 7 == 7
            markSparseGroups(of: p, from: square, 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01)
        }
    }

    /// Mark groups of eight in ascending order, then up to seven remaining
    /// multiples. Enumeration ignores any padding bits in the last byte.
    @inline(always)
    private func markSparseGroups(
        of p: Int, from first: Int,
        _ m0: UInt8, _ m1: UInt8, _ m2: UInt8, _ m3: UInt8,
        _ m4: UInt8, _ m5: UInt8, _ m6: UInt8, _ m7: UInt8
    ) {
        let bytes = storage
        let bit = first & 7
        let r1 = (bit + p) >> 3
        let r2 = (bit + 2 * p) >> 3
        let r3 = (bit + 3 * p) >> 3
        let r4 = (bit + 4 * p) >> 3
        let r5 = (bit + 5 * p) >> 3
        let r6 = (bit + 6 * p) >> 3
        let r7 = (bit + 7 * p) >> 3

        // A group fits while its last multiple, r7 bytes on, is inside the sieve.
        let room = byteCount - r7 - (first >> 3)
        let groups = room > 0 ? (room + p - 1) / p : 0
        let tail = first + groups * 8 * p

        // Wrapping additions change no result here; they only drop overflow checks.
        var byte = first >> 3
        let stop = byte + groups * p
        while byte != stop {
            bytes[byte] |= m0
            bytes[byte &+ r1] |= m1
            bytes[byte &+ r2] |= m2
            bytes[byte &+ r3] |= m3
            bytes[byte &+ r4] |= m4
            bytes[byte &+ r5] |= m5
            bytes[byte &+ r6] |= m6
            bytes[byte &+ r7] |= m7
            byte &+= p
        }
        markSingles(storage, of: p, from: tail, to: byteCount << 3)
    }
    #endif

    func primes() -> [Int] {
        guard limit >= 2 else { return [] }
        var result = [2]
        for byte in 0..<byteCount {
            var candidates = ~storage[byte]
            if byte == byteCount - 1, oddCount & 7 != 0 {
                candidates &= (UInt8(1) << (oddCount & 7)) - 1
            }
            while candidates != 0 {
                let index = byte * 8 + candidates.trailingZeroBitCount
                result.append(index * 2 + 3)
                candidates &= candidates - 1
            }
        }
        return result
    }

    func withStorage<R>(_ body: (UnsafeRawPointer?) -> R) -> R {
        body(byteCount == 0 ? nil : UnsafeRawPointer(storage))
    }
}

/// Marks single multiples of p from bit `start` up to bit `end`.
@inline(always)
private func markSingles(_ storage: UnsafeMutablePointer<UInt8>, of p: Int, from start: Int, to end: Int) {
    var bit = start
    while bit < end {
        storage[bit >> 3] |= UInt8(1) << (bit & 7)
        bit &+= p
    }
}

/// Marks every multiple of p from p² up to bit `end`, in ascending order.
///
/// They are marked in chunks of `width` bits, each loaded and stored once. From a
/// multiple on a chunk boundary, the next `width` multiples span p chunks, and the one
/// after them starts an identical group.
@inline(always)
private func sweep(
    _ storage: UnsafeMutablePointer<UInt8>, of p: Int, to end: Int, width: Int, most: Int
) {
    /// Marks `count` chunks, at most p, whose multiples are counted from bit `start`.
    @inline(always)
    func markChunks(_ base: UnsafeMutableRawPointer, _ first: Int, count: Int, from start: Int) {
        writeOut(p, most: most) {
            if $0 < count { markChunk(base, first &+ $0, from: start, of: p, width: width) }
        }
    }
    let bytes = UnsafeMutableRawPointer(storage)

    // The first multiple from p² on a chunk boundary, fewer than `width` steps on.
    // p is its own inverse modulo 8. Each step doubles the number of correct bits.
    let square = (p * p - 3) / 2
    var inverse = p
    inverse = inverse * (2 - p * inverse) & 1023
    inverse = inverse * (2 - p * inverse) & 1023
    let boundary = square + (-square * inverse & (width - 1)) * p

    // From p² to the boundary: in chunks, if all of them are in the sieve.
    if square + (width - 1) * p < end {
        markChunks(bytes, square / width, count: boundary / width - square / width, from: square)
    } else {
        markSingles(storage, of: p, from: square, to: min(boundary, end))
        guard boundary < end else { return }
    }

    // Whole groups of p chunks.
    let groups = (end / width - boundary / width) / p
    var tail = boundary + groups * width * p
    var group = bytes + boundary / 8
    for _ in 0..<groups {
        markChunks(group, 0, count: p, from: 0)
        group += width / 8 * p
    }

    // Fewer than p whole chunks remain, plus any partial one.
    if width >= 256 {
        let chunks = end / width - tail / width
        markChunks(group, 0, count: chunks, from: 0)
        tail += (width * chunks + p - 1) / p * p
    }
    markSingles(storage, of: p, from: tail, to: end)
}

/// Marks one chunk, in 64-bit lanes.
@inline(always)
private func markChunk(_ base: UnsafeMutableRawPointer, _ index: Int, from start: Int, of p: Int, width: Int) {
    if width == 512 {
        var chunk = base.loadUnaligned(fromByteOffset: index &* 64, as: SIMD8<UInt64>.self)
        chunk[0] = marked(chunk[0], word: index &* 8, from: start, of: p)
        chunk[1] = marked(chunk[1], word: index &* 8 &+ 1, from: start, of: p)
        chunk[2] = marked(chunk[2], word: index &* 8 &+ 2, from: start, of: p)
        chunk[3] = marked(chunk[3], word: index &* 8 &+ 3, from: start, of: p)
        chunk[4] = marked(chunk[4], word: index &* 8 &+ 4, from: start, of: p)
        chunk[5] = marked(chunk[5], word: index &* 8 &+ 5, from: start, of: p)
        chunk[6] = marked(chunk[6], word: index &* 8 &+ 6, from: start, of: p)
        chunk[7] = marked(chunk[7], word: index &* 8 &+ 7, from: start, of: p)
        base.storeBytes(of: chunk, toByteOffset: index &* 64, as: SIMD8<UInt64>.self)
    } else if width == 256 {
        var chunk = base.loadUnaligned(fromByteOffset: index &* 32, as: SIMD4<UInt64>.self)
        chunk[0] = marked(chunk[0], word: index &* 4, from: start, of: p)
        chunk[1] = marked(chunk[1], word: index &* 4 &+ 1, from: start, of: p)
        chunk[2] = marked(chunk[2], word: index &* 4 &+ 2, from: start, of: p)
        chunk[3] = marked(chunk[3], word: index &* 4 &+ 3, from: start, of: p)
        base.storeBytes(of: chunk, toByteOffset: index &* 32, as: SIMD4<UInt64>.self)
    } else if width == 128 {
        var chunk = base.loadUnaligned(fromByteOffset: index &* 16, as: SIMD2<UInt64>.self)
        chunk[0] = marked(chunk[0], word: index &* 2, from: start, of: p)
        chunk[1] = marked(chunk[1], word: index &* 2 &+ 1, from: start, of: p)
        base.storeBytes(of: chunk, toByteOffset: index &* 16, as: SIMD2<UInt64>.self)
    } else {
        let word = base.loadUnaligned(fromByteOffset: index &* 8, as: UInt64.self)
        base.storeBytes(of: marked(word, word: index, from: start, of: p), toByteOffset: index &* 8, as: UInt64.self)
    }
}

/// Marks each multiple of p in one 64-bit word individually, counting from bit `start`.
/// Words are little-endian, so bit i is bit i & 7 of byte i >> 3.
@inline(always)
private func marked(_ value: UInt64, word: Int, from start: Int, of p: Int) -> UInt64 {
    var value = UInt64(littleEndian: value)
    // From the first multiple at or after this word, as an offset in the word.
    let gap = word &* 64 &- start
    var bit = gap > 0 ? p &- 1 &- Int(UInt(bitPattern: gap &- 1) % UInt(bitPattern: p)) : 0 &- gap
    while bit < 64 {
        value |= 1 &<< bit
        bit &+= p
    }
    return value.littleEndian
}

/// Calls `body` with 0, 1, 2, … below `count`, as separate calls instead of a loop. The
/// compiler then knows the number in each call. It leaves a long loop as it is, and would
/// work out every position at run time. `most` is 32, 64 or 112, and at least `count`.
///
/// `@inline(always)` matters here and above: without it some of these functions stay
/// separate, and the sieve takes several times as long.
@inline(always)
private func writeOut(_ count: Int, most: Int, _ body: (Int) -> Void) {
    @inline(always)
    func one(_ i: Int) { if i < count { body(i) } }
    @inline(always)
    func eight(_ i: Int) {
        one(i); one(i &+ 1); one(i &+ 2); one(i &+ 3)
        one(i &+ 4); one(i &+ 5); one(i &+ 6); one(i &+ 7)
    }
    eight(0); eight(8); eight(16); eight(24)
    if most > 32 { eight(32); eight(40); eight(48); eight(56) }
    if most > 64 { eight(64); eight(72); eight(80); eight(88); eight(96); eight(104) }
    if most > 112 {
        eight(112); eight(120); eight(128); eight(136); eight(144); eight(152); eight(160); eight(168); eight(176)
        eight(184); eight(192); eight(200); eight(208); eight(216); eight(224); eight(232); eight(240); eight(248)
    }
}

// A measuring program only: the time of each prime factor with each chunk size.
private enum W64<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
        sweep(storage, of: p, to: end, width: 64, most: 256)
    }
}
private enum W128<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
        sweep(storage, of: p, to: end, width: 128, most: 256)
    }
}
private enum W256<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
        sweep(storage, of: p, to: end, width: 256, most: 256)
    }
}
private enum W512<let p: Int> {
    @inline(never)
    static func mark(_ storage: UnsafeMutablePointer<UInt8>, to end: Int) {
        sweep(storage, of: p, to: end, width: 512, most: 256)
    }
}

extension PrimeSieve {
    static func table(passes: Int) {
        typealias Mark = (UnsafeMutablePointer<UInt8>, Int) -> Void
        let primes = [3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197, 199, 211, 223, 227, 229, 233, 239, 241, 251, 257, 263, 269, 271, 277, 281, 283, 293, 307, 311, 313, 317, 331, 337, 347, 349, 353, 359, 367, 373, 379, 383, 389, 397, 401, 409, 419, 421, 431, 433, 439, 443, 449, 457, 461, 463, 467, 479, 487, 491, 499, 503, 509, 521, 523, 541, 547, 557, 563, 569, 571, 577, 587, 593, 599, 601, 607, 613, 617, 619, 631, 641, 643, 647, 653, 659, 661, 673, 677, 683, 691, 701, 709, 719, 727, 733, 739, 743, 751, 757, 761, 769, 773, 787, 797, 809, 811, 821, 823, 827, 829, 839, 853, 857, 859, 863, 877, 881, 883, 887, 907, 911, 919, 929, 937, 941, 947, 953, 967, 971, 977, 983, 991, 997]
        let w64: [Mark] = [
            { W64<3>.mark($0, to: $1) },
            { W64<5>.mark($0, to: $1) },
            { W64<7>.mark($0, to: $1) },
            { W64<11>.mark($0, to: $1) },
            { W64<13>.mark($0, to: $1) },
            { W64<17>.mark($0, to: $1) },
            { W64<19>.mark($0, to: $1) },
            { W64<23>.mark($0, to: $1) },
            { W64<29>.mark($0, to: $1) },
            { W64<31>.mark($0, to: $1) },
            { W64<37>.mark($0, to: $1) },
            { W64<41>.mark($0, to: $1) },
            { W64<43>.mark($0, to: $1) },
            { W64<47>.mark($0, to: $1) },
            { W64<53>.mark($0, to: $1) },
            { W64<59>.mark($0, to: $1) },
            { W64<61>.mark($0, to: $1) },
            { W64<67>.mark($0, to: $1) },
            { W64<71>.mark($0, to: $1) },
            { W64<73>.mark($0, to: $1) },
            { W64<79>.mark($0, to: $1) },
            { W64<83>.mark($0, to: $1) },
            { W64<89>.mark($0, to: $1) },
            { W64<97>.mark($0, to: $1) },
            { W64<101>.mark($0, to: $1) },
            { W64<103>.mark($0, to: $1) },
            { W64<107>.mark($0, to: $1) },
            { W64<109>.mark($0, to: $1) },
            { W64<113>.mark($0, to: $1) },
            { W64<127>.mark($0, to: $1) },
            { W64<131>.mark($0, to: $1) },
            { W64<137>.mark($0, to: $1) },
            { W64<139>.mark($0, to: $1) },
            { W64<149>.mark($0, to: $1) },
            { W64<151>.mark($0, to: $1) },
            { W64<157>.mark($0, to: $1) },
            { W64<163>.mark($0, to: $1) },
            { W64<167>.mark($0, to: $1) },
            { W64<173>.mark($0, to: $1) },
            { W64<179>.mark($0, to: $1) },
            { W64<181>.mark($0, to: $1) },
            { W64<191>.mark($0, to: $1) },
            { W64<193>.mark($0, to: $1) },
            { W64<197>.mark($0, to: $1) },
            { W64<199>.mark($0, to: $1) },
            { W64<211>.mark($0, to: $1) },
            { W64<223>.mark($0, to: $1) },
            { W64<227>.mark($0, to: $1) },
            { W64<229>.mark($0, to: $1) },
            { W64<233>.mark($0, to: $1) },
            { W64<239>.mark($0, to: $1) },
            { W64<241>.mark($0, to: $1) },
            { W64<251>.mark($0, to: $1) }
        ]
        let w128: [Mark] = [
            { W128<3>.mark($0, to: $1) },
            { W128<5>.mark($0, to: $1) },
            { W128<7>.mark($0, to: $1) },
            { W128<11>.mark($0, to: $1) },
            { W128<13>.mark($0, to: $1) },
            { W128<17>.mark($0, to: $1) },
            { W128<19>.mark($0, to: $1) },
            { W128<23>.mark($0, to: $1) },
            { W128<29>.mark($0, to: $1) },
            { W128<31>.mark($0, to: $1) },
            { W128<37>.mark($0, to: $1) },
            { W128<41>.mark($0, to: $1) },
            { W128<43>.mark($0, to: $1) },
            { W128<47>.mark($0, to: $1) },
            { W128<53>.mark($0, to: $1) },
            { W128<59>.mark($0, to: $1) },
            { W128<61>.mark($0, to: $1) },
            { W128<67>.mark($0, to: $1) },
            { W128<71>.mark($0, to: $1) },
            { W128<73>.mark($0, to: $1) },
            { W128<79>.mark($0, to: $1) },
            { W128<83>.mark($0, to: $1) },
            { W128<89>.mark($0, to: $1) },
            { W128<97>.mark($0, to: $1) },
            { W128<101>.mark($0, to: $1) },
            { W128<103>.mark($0, to: $1) },
            { W128<107>.mark($0, to: $1) },
            { W128<109>.mark($0, to: $1) },
            { W128<113>.mark($0, to: $1) },
            { W128<127>.mark($0, to: $1) },
            { W128<131>.mark($0, to: $1) },
            { W128<137>.mark($0, to: $1) },
            { W128<139>.mark($0, to: $1) },
            { W128<149>.mark($0, to: $1) },
            { W128<151>.mark($0, to: $1) },
            { W128<157>.mark($0, to: $1) },
            { W128<163>.mark($0, to: $1) },
            { W128<167>.mark($0, to: $1) },
            { W128<173>.mark($0, to: $1) },
            { W128<179>.mark($0, to: $1) },
            { W128<181>.mark($0, to: $1) },
            { W128<191>.mark($0, to: $1) },
            { W128<193>.mark($0, to: $1) },
            { W128<197>.mark($0, to: $1) },
            { W128<199>.mark($0, to: $1) },
            { W128<211>.mark($0, to: $1) },
            { W128<223>.mark($0, to: $1) },
            { W128<227>.mark($0, to: $1) },
            { W128<229>.mark($0, to: $1) },
            { W128<233>.mark($0, to: $1) },
            { W128<239>.mark($0, to: $1) },
            { W128<241>.mark($0, to: $1) },
            { W128<251>.mark($0, to: $1) }
        ]
        let w256: [Mark] = [
            { W256<3>.mark($0, to: $1) },
            { W256<5>.mark($0, to: $1) },
            { W256<7>.mark($0, to: $1) },
            { W256<11>.mark($0, to: $1) },
            { W256<13>.mark($0, to: $1) },
            { W256<17>.mark($0, to: $1) },
            { W256<19>.mark($0, to: $1) },
            { W256<23>.mark($0, to: $1) },
            { W256<29>.mark($0, to: $1) },
            { W256<31>.mark($0, to: $1) },
            { W256<37>.mark($0, to: $1) },
            { W256<41>.mark($0, to: $1) },
            { W256<43>.mark($0, to: $1) },
            { W256<47>.mark($0, to: $1) },
            { W256<53>.mark($0, to: $1) },
            { W256<59>.mark($0, to: $1) },
            { W256<61>.mark($0, to: $1) },
            { W256<67>.mark($0, to: $1) },
            { W256<71>.mark($0, to: $1) },
            { W256<73>.mark($0, to: $1) },
            { W256<79>.mark($0, to: $1) },
            { W256<83>.mark($0, to: $1) },
            { W256<89>.mark($0, to: $1) },
            { W256<97>.mark($0, to: $1) },
            { W256<101>.mark($0, to: $1) },
            { W256<103>.mark($0, to: $1) },
            { W256<107>.mark($0, to: $1) },
            { W256<109>.mark($0, to: $1) },
            { W256<113>.mark($0, to: $1) },
            { W256<127>.mark($0, to: $1) },
            { W256<131>.mark($0, to: $1) },
            { W256<137>.mark($0, to: $1) },
            { W256<139>.mark($0, to: $1) },
            { W256<149>.mark($0, to: $1) },
            { W256<151>.mark($0, to: $1) },
            { W256<157>.mark($0, to: $1) },
            { W256<163>.mark($0, to: $1) },
            { W256<167>.mark($0, to: $1) },
            { W256<173>.mark($0, to: $1) },
            { W256<179>.mark($0, to: $1) },
            { W256<181>.mark($0, to: $1) },
            { W256<191>.mark($0, to: $1) },
            { W256<193>.mark($0, to: $1) },
            { W256<197>.mark($0, to: $1) },
            { W256<199>.mark($0, to: $1) },
            { W256<211>.mark($0, to: $1) },
            { W256<223>.mark($0, to: $1) },
            { W256<227>.mark($0, to: $1) },
            { W256<229>.mark($0, to: $1) },
            { W256<233>.mark($0, to: $1) },
            { W256<239>.mark($0, to: $1) },
            { W256<241>.mark($0, to: $1) },
            { W256<251>.mark($0, to: $1) }
        ]
        let w512: [Mark] = [
            { W512<3>.mark($0, to: $1) },
            { W512<5>.mark($0, to: $1) },
            { W512<7>.mark($0, to: $1) },
            { W512<11>.mark($0, to: $1) },
            { W512<13>.mark($0, to: $1) },
            { W512<17>.mark($0, to: $1) },
            { W512<19>.mark($0, to: $1) },
            { W512<23>.mark($0, to: $1) },
            { W512<29>.mark($0, to: $1) },
            { W512<31>.mark($0, to: $1) },
            { W512<37>.mark($0, to: $1) },
            { W512<41>.mark($0, to: $1) },
            { W512<43>.mark($0, to: $1) },
            { W512<47>.mark($0, to: $1) },
            { W512<53>.mark($0, to: $1) },
            { W512<59>.mark($0, to: $1) },
            { W512<61>.mark($0, to: $1) },
            { W512<67>.mark($0, to: $1) },
            { W512<71>.mark($0, to: $1) },
            { W512<73>.mark($0, to: $1) },
            { W512<79>.mark($0, to: $1) },
            { W512<83>.mark($0, to: $1) },
            { W512<89>.mark($0, to: $1) },
            { W512<97>.mark($0, to: $1) },
            { W512<101>.mark($0, to: $1) },
            { W512<103>.mark($0, to: $1) },
            { W512<107>.mark($0, to: $1) },
            { W512<109>.mark($0, to: $1) },
            { W512<113>.mark($0, to: $1) },
            { W512<127>.mark($0, to: $1) },
            { W512<131>.mark($0, to: $1) },
            { W512<137>.mark($0, to: $1) },
            { W512<139>.mark($0, to: $1) },
            { W512<149>.mark($0, to: $1) },
            { W512<151>.mark($0, to: $1) },
            { W512<157>.mark($0, to: $1) },
            { W512<163>.mark($0, to: $1) },
            { W512<167>.mark($0, to: $1) },
            { W512<173>.mark($0, to: $1) },
            { W512<179>.mark($0, to: $1) },
            { W512<181>.mark($0, to: $1) },
            { W512<191>.mark($0, to: $1) },
            { W512<193>.mark($0, to: $1) },
            { W512<197>.mark($0, to: $1) },
            { W512<199>.mark($0, to: $1) },
            { W512<211>.mark($0, to: $1) },
            { W512<223>.mark($0, to: $1) },
            { W512<227>.mark($0, to: $1) },
            { W512<229>.mark($0, to: $1) },
            { W512<233>.mark($0, to: $1) },
            { W512<239>.mark($0, to: $1) },
            { W512<241>.mark($0, to: $1) },
            { W512<251>.mark($0, to: $1) }
        ]
        let sieve = PrimeSieve(limit: 1_000_000)
        func now() -> Int {
            var t = timespec()
            clock_gettime(CLOCK_MONOTONIC, &t)
            return t.tv_sec * 1_000_000_000 + t.tv_nsec
        }
        let bits = sieve.byteCount << 3
        for (name, marks) in [("single", []), ("w64", w64), ("w128", w128), ("w256", w256), ("w512", w512)] {
            var times = [[Int]](repeating: [], count: primes.count)
            var empty = [Int]()
            for _ in 0..<passes {
                memset(sieve.storage, 0, sieve.byteCount)
                for (i, p) in primes.enumerated() {
                    let end = p < 64 ? sieve.oddCount : bits
                    let start = now()
                    if i < marks.count { marks[i](sieve.storage, end) } else { sieve.markSparseMultiples(of: p, from: (p * p - 3) / 2) }
                    times[i].append(now() - start)
                }
                let start = now()
                empty.append(now() - start)
            }
            precondition(sieve.primes().count == 78_498)
            let clock = empty.sorted()[passes / 2]
            let medians = times.map { $0.sorted()[passes / 2] - clock }
            print("table", name, clock, medians.reduce(0, +), medians.map(String.init).joined(separator: " "))
        }
        print("primes", primes.map(String.init).joined(separator: " "))
    }
}
