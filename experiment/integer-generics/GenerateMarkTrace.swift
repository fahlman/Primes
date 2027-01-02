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

// Only the hand-written helpers perform ORs. A new marking site needs a hook. One `|` is
// in a comment and two are in a condition; the vector ORs are calls.
precondition(code.components(separatedBy: "|").count - 1 == 15)
precondition(code.components(separatedBy: "Builtin.or_").count - 1 == 2)
let candidate = "if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {"
replace(candidate, with: candidate + "\n                trace.begin(p)\n                traced = UnsafeMutableRawPointer(storage)")
let single = "storage[bit >> 3] |= UInt8(1) << (bit & 7)"
replace(single, with: "trace.mark(bit, .single); " + single)

// Use the actual byte index and mask, including each of the eight sparse lanes.
for lane in 0..<8 {
    let byte = lane == 0 ? "byte" : "byte &+ r\(lane)"
    let update = "bytes[\(byte)] |= m\(lane)"
    replace(update, with: "trace.byte(\(byte), m\(lane)); " + update)
}

// Chunks are marked through a pointer to their group, so record the bit in the allocation
// that their offsets count from.
for load in ["var chunk = base.loadUnaligned(fromByteOffset: index &* 32",
             "let word = base.loadUnaligned(fromByteOffset: index &* 8"] {
    let path = load.hasPrefix("var") ? ".lane" : ".word"
    replace(load, with: "tracedBit = traced.distance(to: base) * 8; tracedPath = \(path)\n        " + load)
}
replace("value |= 1 &<< bit", with: "trace.mark(tracedBit + 64 * word + bit, tracedPath); value |= 1 &<< bit")
let whole = "var chunk = base.loadUnaligned(fromByteOffset: index &* (width / 8)"
replace(whole, with: "tracedBit = (traced.distance(to: base) + index * (width / 8)) * 8\n        " + whole)
// Read a vector mark's one bit, and the result of its OR, from the vectors themselves.
let vector = "chunk = unsafeBitCast(marked, to: Vector.self)"
replace(vector, with: "trace.vector(tracedBit, mark, onto: chunk, unsafeBitCast(marked, to: Vector.self)); " + vector)
let spacedWord = "let marked = value | 1 &<< (bit & 63)"
replace(spacedWord, with: "trace.mark((traced.distance(to: group) + (bit >> 6) * 8) * 8 + (bit & 63), .spaced); " + spacedWord)
let spacedByte = "group[bit &>> 3] |= 1 &<< (bit & 7)"
replace(spacedByte, with: "trace.mark((traced.distance(to: UnsafeMutableRawPointer(group)) + (bit >> 3)) * 8 + (bit & 7), .spaced); " + spacedByte)

code += #"""

private enum Path: Int, CaseIterable { case single, lane, word, vector, spaced, sparse }

private struct MarkTrace {
    let limit: Int
    var factor = 1
    var expected = 0
    var end = 0
    var count = 0
    var paths = [Int](repeating: 0, count: Path.allCases.count)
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

    // The hooks stay calls, or hundreds of copies of them would be compiled.
    @inline(never)
    mutating func mark(_ bit: Int, _ path: Path) {
        precondition(bit == expected && bit < end,
                     "At limit \(limit), factor \(factor): expected bit \(expected), got \(bit)")
        expected += factor
        if bit == 21 { factorsOf45.append(factor) }
        count += 1
        paths[path.rawValue] += 1
    }

    @inline(never)
    mutating func byte(_ index: Int, _ mask: UInt8) {
        precondition(mask.nonzeroBitCount == 1)
        mark(index * 8 + mask.trailingZeroBitCount, .sparse)
    }

    @inline(never)
    mutating func vector<V: SIMD>(_ start: Int, _ mark: V, onto chunk: V, _ marked: V) where V.Scalar == UInt64 {
        let lanes = mark.indices.filter { mark[$0] != 0 }
        precondition(lanes.count == 1 && mark[lanes[0]].nonzeroBitCount == 1 && marked == chunk | mark)
        self.mark(start + 64 * lanes[0] + UInt64(littleEndian: mark[lanes[0]]).trailingZeroBitCount, .vector)
    }

    func finish() {
        let next = nextPrime()
        precondition(expected >= end && next * next > limit, "Incomplete sweep at \(limit)")
    }
}

private var trace = MarkTrace(limit: 0)
private nonisolated(unsafe) var traced = UnsafeMutableRawPointer(bitPattern: 1)!
private nonisolated(unsafe) var tracedBit = 0
private nonisolated(unsafe) var tracedPath = Path.lane
var totalPaths = [Int](repeating: 0, count: Path.allCases.count)
var totalMarks = 0
var limits = Set(-2...512)
// Exercise word, chunk and group boundaries, including short tails.
for p in stride(from: 3, through: 271, by: 2) {
    for width in [8, 64, 256, 512] {
        let boundary = ((p * p - 3) / 2 / width + p) * width
        for delta in [-1, 0, 1] { limits.insert(2 * (boundary + delta) + 3) }
    }
}
for p in stride(from: 273, through: 997, by: 2) {
    for width in [8, 64] {
        let boundary = ((p * p - 3) / 2 / width + p) * width
        for delta in [-1, 0, 1] { limits.insert(2 * (boundary + delta) + 3) }
    }
}
// The factors above 997 start at limit 1,018,081.
limits.formUnion([65_535, 65_536, 66_049, 99_991, 1_000_000, 1_000_003, 1_018_080, 1_018_081, 1_100_003, 2_000_003, 10_000_019])
for limit in limits.sorted() {
    trace = MarkTrace(limit: limit)
    PrimeSieve(limit: limit).runSieve()
    trace.finish()
    if limit >= 45 { precondition(trace.factorsOf45 == [3, 5]) }
    if limit == 1_000_000 {
        print("Marks at one million by path: \(Path.allCases.map { "\($0) \(trace.paths[$0.rawValue])" }.joined(separator: ", "))")
        print("45 marked by \(trace.factorsOf45)")
    }
    totalMarks += trace.count
    for path in Path.allCases { totalPaths[path.rawValue] += trace.paths[path.rawValue] }
}
// Every way to mark that this processor uses must have run, and no other.
#if arch(arm64)
private let unused = Path.vector
#else
private let unused = Path.word
#endif
for path in Path.allCases { precondition((totalPaths[path.rawValue] == 0) == (path == unused), "Unexpected use of \(path)") }
print("Verified ascending factor and mark order at \(limits.count) limits, \(totalMarks) marks.")
"""#
try Data(code.utf8).write(to: destination, options: .withoutOverwriting)
