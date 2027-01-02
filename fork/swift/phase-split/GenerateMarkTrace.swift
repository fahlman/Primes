// Generate an instrumented copy, never a submission or timing input.
// See fork/swift/README.md for the command. Check every mark, including
// repeated marks of the same composite by different factors.
import Foundation

guard CommandLine.arguments.count == 3 else {
    fatalError("Usage: swift GenerateMarkTrace.swift PrimeSieve.swift NEW_TRACE.swift")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
var code = try String(contentsOf: source, encoding: .utf8)

func replace(_ original: String, with replacement: String, count: Int = 1) {
    let parts = code.components(separatedBy: original)
    precondition(parts.count == count + 1, "Review the trace anchor: \(original)")
    code = parts.joined(separator: replacement)
}

// Only the hand-written helpers perform ORs. A new marking site needs a hook.
precondition(code.components(separatedBy: "|").count - 1 == 14)
let candidate = "if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {"
replace(candidate, with: candidate + "\n                trace.begin(p)")
let single = "storage[bit >> 3] |= UInt8(1) << (bit & 7)"
replace(single, with: "trace.mark(bit); " + single, count: 2)

// Use the actual byte index and mask, including each of the eight sparse lanes.
for lane in 0..<8 {
    let byte = lane == 0 ? "byte" : "byte &+ r\(lane)"
    let update = "bytes[\(byte)] |= m\(lane)"
    replace(update, with: "trace.byte(\(byte), m\(lane)); " + update)
}
let sparse = "let marked = value | 1 &<< UInt64(truncatingIfNeeded: bit)"
replace(sparse, with: "trace.mark(wordOffset * 8 + (bit & 63)); " + sparse)

// The word helper is also used by all four lanes of a wide chunk. Pass the
// absolute first bit of the actual destination lane into the traced copy.
let base = "UnsafeMutableRawPointer(storage).distance(to: group)"
let word = "private func marked(_ word: UInt64, first: Int, step p: Int)"
replace(word, with: "private func marked(_ word: UInt64, first: Int, step p: Int, base: Int)")
let call = "marked(value, first: first, step: p)"
replace(call, with: "marked(value, first: first, step: p, base: (\(base) + offset) * 8)")
for (lane, first) in ["a", "b", "c", "d"].enumerated() {
    let prefix = "marked(value[\(lane)], first: \(first), step: p"
    replace(prefix + ")", with: prefix + ", base: (\(base) + offset) * 8 + \(lane * 64))")
}
replace("value |= 1 << bit", with: "trace.mark(base + bit); value |= 1 << bit")
let vector = "value[bit >> 6] |= UInt64(1) << (bit & 63)"
replace(vector, with: "trace.mark((\(base) + offset) * 8 + bit); " + vector)
let spaced = "let marked = value | 1 << bit"
replace(spaced, with: "trace.mark((\(base) + word * 8) * 8 + bit); " + spaced)

// Confirm the actual dispatch for primes on both sides of the new cutoff.
let wideCall = "markDenseMultiples(of: p, from: square, using: .wide)"
let wordCall = "markDenseMultiples(of: p, from: square, using: .word)"
replace(wideCall, with: "trace.wideFactors.append(p); " + wideCall)
replace(wordCall, with: "trace.wordFactors.append(p); " + wordCall)

// Require actual coverage of the two formerly out-of-order local paths.
let armGroup = "markSparseWord(containing: bit)"
replace(armGroup, with: "trace.armGroups += 1; " + armGroup)
let wideTail = "markWideTail(of: p, at: tail >> 3, chunks: chunks)"
replace(wideTail, with: "if chunks >= 2 { trace.wideTails += 1 }; " + wideTail)

code += #"""

private struct MarkTrace {
    let limit: Int
    var wideFactors: [Int] = []
    var wordFactors: [Int] = []
    var factor = 1
    var expected = 0
    var end = 0
    var count = 0
    var armGroups = 0
    var wideTails = 0
    var factorsOf45 = [Int]()

    // Trial division keeps this independent of the sieve's candidate bits.
    func nextPrime() -> Int {
        var p = factor + 2
        while true {
            var d = 3
            while d * d <= p && p % d != 0 { d += 2 }
            if d * d > p { return p }
            p += 2
        }
    }

    mutating func begin(_ p: Int) {
        precondition(expected >= end && p == nextPrime() && p * p <= limit,
                     "Missing marks or unexpected factor \(p) at \(limit)")
        factor = p
        expected = (p * p - 3) / 2
        let odds = (limit - 1) / 2
        end = p < 64 ? odds : ((odds + 7) / 8) * 8
    }

    mutating func mark(_ bit: Int) {
        precondition(bit == expected && bit < end,
                     "At limit \(limit), factor \(factor): expected bit \(expected), got \(bit)")
        expected += factor
        if bit == 21 { factorsOf45.append(factor) }
        count += 1
    }

    mutating func byte(_ index: Int, _ mask: UInt8) {
        precondition(mask.nonzeroBitCount == 1)
        mark(index * 8 + mask.trailingZeroBitCount)
    }

    func finish() {
        let next = nextPrime()
        precondition(expected >= end && next * next > limit, "Incomplete sweep at \(limit)")
    }
}

private var trace = MarkTrace(limit: 0)
var totalMarks = 0
var limits = Set(-2...512)
// Exercise word, lane, chunk and group boundaries, including short tails,
// all sparse mask residues and the transition to arm64's four-word loop.
for p in stride(from: 3, through: 271, by: 2) {
    for width in [64, 128, 256] {
        let boundary = ((p * p - 3) / 2 / width + p) * width
        for delta in [-1, 0, 1] { limits.insert(2 * (boundary + delta) + 3) }
    }
}
limits.formUnion([65_535, 65_536, 66_049, 99_991, 1_000_000, 1_000_003])
for limit in limits.sorted() {
    trace = MarkTrace(limit: limit)
    PrimeSieve(limit: limit).runSieve()
    trace.finish()
    if limit >= 45 { precondition(trace.factorsOf45 == [3, 5]) }
    if limit == 1_000_000 {
        precondition(trace.wideFactors.suffix(4).elementsEqual([37, 41, 43, 47]))
        precondition(trace.wordFactors.first == 53)
        print("Observed wide through 47 and word from 53.")
        #if arch(arm64)
        precondition(trace.armGroups > 0)
        print("Arm four-word groups checked at one million: \(trace.armGroups)")
        #else
        precondition(trace.wideTails > 0)
        print("Multi-chunk wide tails checked at one million: \(trace.wideTails)")
        #endif
        print("45 marked by \(trace.factorsOf45)")
    }
    totalMarks += trace.count
}
print("Verified ascending factor and mark order at \(limits.count) limits, \(totalMarks) marks.")
"""#
try Data(code.utf8).write(to: destination, options: .withoutOverwriting)
