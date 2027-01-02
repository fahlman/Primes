// Edit PrimeSieve.swift.in for the sieve and the Handler definitions here for
// the factor ranges. The package compiles the committed output directly.
// For each factor p, one aligned group of p chunks of width w covers w marks.
// Its next group has the same offsets because the group spans p * w bits.
// A start reaches that alignment from p². A tail uses part of the same group.
// Run from the PrimeSwift_1bitStriped_u8 package directory:
//   swift Tools/generate-dense.swift --check Sources/PrimeSieveSwift/PrimeSieve.swift
//   swift Tools/generate-dense.swift --write Sources/PrimeSieveSwift/PrimeSieve.swift
// With no arguments, print the eight blocks in source order for the schedule checks.
import Foundation

/// Generated lines between two markers, which replace one insertion line of the template.
struct GeneratedBlock {
    let name: String
    let lines: [String]

    var beginMarker: String { "        // BEGIN GENERATED \(name)" }
    var endMarker: String { "        // END GENERATED \(name)" }
    var insertion: String { "        // INSERT GENERATED \(name)\n" }
    var text: String { ([beginMarker] + lines + [endMarker]).joined(separator: "\n") + "\n" }
}

struct Handler {
    /// Dense groups visit every chunk. Spaced groups visit only the words with a mark.
    enum Kind: String { case dense = "DENSE", spaced = "SPACED" }

    let kind: Kind
    let stem: String
    let width: Int
    let factors: ClosedRange<Int>
    let helper: String
    let diagnostic: String
    let contract: [String]

    var name: String { "\(kind.rawValue) \(width)" }
    var label: String { "\(width)-bit \(factors)" }
    var boundToken: String { "{{\(stem.uppercased())_DISPATCH_UPPER_BOUND}}" }
    var widthToken: String { "{{\(stem.uppercased())_CHUNK_BITS}}" }
    var schedule: String { ".\(stem.lowercased())" }
    var upperBound: String { String(factors.upperBound + 1) }

    var dispatch: String {
        "markDenseMultiples(of: p, from: square, using: \(schedule))"
    }

    /// Every phase emitted for a handler covers its whole range, including composites.
    /// Only the runtime sieve decides whether to call a handler.
    private func makeSwitch(_ block: String, body: (Int) -> [String]) -> GeneratedBlock {
        var lines = ["        switch p {"]
        for factor in stride(from: factors.lowerBound, through: factors.upperBound, by: 2) {
            lines.append("        case \(factor):")
            lines += body(factor)
        }
        lines.append("        default:")
        let message = "\(diagnostic) marking requires an odd factor from \(factors.lowerBound) to \(factors.upperBound)"
        lines.append("            preconditionFailure(\"\(message)\")")
        lines.append("        }")
        return GeneratedBlock(name: block, lines: lines)
    }

    var groups: GeneratedBlock {
        makeSwitch(name) { factor in
            let marks = kind == .dense ? denseMarks(factor) : spacedMarks(factor)
            return [
                "            while offset != sweep.stop {",
                "                let group = bytes + offset",
            ] + marks + [
                "                offset &+= sweep.stride",
                "            }",
            ]
        }
    }

    /// Advance from p² to the first aligned multiple. An odd stride visits every
    /// residue modulo the power-of-two width, so this takes fewer than width steps.
    var start: GeneratedBlock {
        makeSwitch("START \(width)") { factor in
            let square = (factor * factor - 3) / 2
            var boundary = square
            while !boundary.isMultiple(of: width) { boundary += factor }
            let chunks = square / width..<boundary / width
            return chunks.map { "            " + chunkMarks(factor, $0, from: square) }
                + ["            return \(boundary)"]
        }
    }

    /// The tail is a prefix of a group. Skip the first absent chunk and
    /// everything after it, without reversing the order of the marks.
    var tail: GeneratedBlock {
        makeSwitch("TAIL \(width)") { factor in
            (0..<(factor - 1)).map { chunk in
                "            if chunks > \(chunk) { \(chunkMarks(factor, chunk, from: 0)) }"
            }
        }
    }

    /// One call for each chunk. A group begins at an aligned multiple.
    private func denseMarks(_ factor: Int) -> [String] {
        (0..<factor).map { "                " + chunkMarks(factor, $0, from: 0) }
    }

    /// Find the first mark at or beyond each lane's beginning. An offset beyond the
    /// lane means no mark in it. Only the wide helper takes four independent offsets.
    private func chunkMarks(_ factor: Int, _ chunk: Int, from start: Int) -> String {
        let lanes = width == 256 ? 4 : 1
        let firsts = (0..<lanes).map { lane in
            let bit = width * chunk + 64 * lane
            let skipped = bit > start ? (bit - start + factor - 1) / factor : 0
            return String(start + skipped * factor - bit)
        }
        return "\(helper)(group, \(chunk), first: \(firsts.joined(separator: ", ")), step: \(factor))"
    }

    /// One call for each of a group's multiples, four to a line: its word and its bit.
    private func spacedMarks(_ factor: Int) -> [String] {
        stride(from: 0, to: width, by: 4).map { start in
            "                " + (start..<start + 4).map { index in
                "\(helper)(group, \(index * factor / width), \(index * factor % width))"
            }.joined(separator: "; ")
        }
    }
}

// One schedule drives every emitted case, its dispatch cutoff and its width checks.
// The order here is also the order in which runSieve selects a handler.
let wide = Handler(kind: .dense, stem: "Wide", width: 256, factors: 3...31,
                   helper: "markWideWord", diagnostic: "Wide-dense",
                   contract: ["let offset = chunk * 32",
                              "loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)",
                              "toByteOffset: offset, as: SIMD4<UInt64>.self)"])
let word = Handler(kind: .dense, stem: "Word", width: 64, factors: 33...63,
                   helper: "markWord", diagnostic: "Word-dense",
                   contract: ["let offset = word * 8",
                              "loadUnaligned(fromByteOffset: offset, as: UInt64.self)",
                              "toByteOffset: offset, as: UInt64.self)"])
let vector = Handler(kind: .dense, stem: "Vector", width: 128, factors: 65...111,
                     helper: "markVectorWord", diagnostic: "Vector-dense",
                     contract: ["let offset = word * 16", "while bit < 128 {",
                                "loadUnaligned(fromByteOffset: offset, as: SIMD2<UInt64>.self)",
                                "toByteOffset: offset, as: SIMD2<UInt64>.self)"])
let spaced = Handler(kind: .spaced, stem: "Spaced", width: 64, factors: 113...255,
                     helper: "markSpacedWord", diagnostic: "Spaced",
                     contract: ["let marked = value | 1 << bit",
                                "loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)",
                                "toByteOffset: word * 8, as: UInt64.self)"])

let dense = [wide, word, vector]
let handlers = dense + [spaced]

func fail(_ message: String) -> NSError {
    NSError(domain: "GenerateDense", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

/// Validate before computing alignment or emitting even the stdout form.
func generatedBlocks() throws -> [GeneratedBlock] {
    var next = 3
    for handler in handlers {
        let range = handler.factors
        let fits = handler.kind == .dense ? range.upperBound < handler.width : range.lowerBound > handler.width
        guard range.lowerBound == next, !range.upperBound.isMultiple(of: 2),
              [64, 128, 256].contains(handler.width), fits else {
            throw fail("Invalid \(handler.label) schedule. Expected consecutive odd factors from \(next) within the supported widths.")
        }
        next = range.upperBound + 2
    }
    // Only the wide handler uses a generated tail. The other tails use single marks.
    return dense.map(\.start) + [wide.tail] + handlers.map(\.groups)
}

@discardableResult
func requireOnce(_ text: String, in source: String, label: String) throws -> Range<String.Index> {
    guard let match = source.range(of: text),
          source.range(of: text, range: match.upperBound..<source.endIndex) == nil else {
        throw fail("Missing, duplicated, or changed \(label)")
    }
    return match
}

/// Check all markers together. Extra, overlapping and reversed blocks all fail
/// before --write can overwrite the file.
func validateSourceMarkers(_ source: String, blocks: [GeneratedBlock]) throws {
    let markers = source.split(separator: "\n").filter {
        $0.contains("// BEGIN GENERATED") || $0.contains("// END GENERATED")
    }
    let expected = blocks.flatMap { [$0.beginMarker, $0.endMarker] }
    guard markers.map(String.init) == expected else {
        throw fail("Expected one pair of generated markers per block, in template order")
    }
}

/// Check the runtime test, handler selection and square step together.
func validateDispatch(_ code: String) throws {
    let discovery = """
        func runSieve() {
            var p = 3
            var square = 3
            while square < oddCount {
                let candidate = (p - 3) / 2
                #if CHECK_INITIALIZATION
                precondition(candidate >> 3 < checkedEnd)
                #endif
                if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                    if p < \(wide.boundToken) {
                        \(wide.dispatch)
                    } else if p < \(word.boundToken) {
                        \(word.dispatch)
                    } else if p < \(vector.boundToken) {
                        \(vector.dispatch)
                    } else {
                        markSparseMultiples(of: p, from: square)
                    }
                }
                square += 2 * p + 2
                #if CHECK_INITIALIZATION
                precondition(checkedEnd == byteCount)
                #endif
                p += 2
            }
            zeroThrough(byteCount)
        }
    """
    try requireOnce(discovery, in: code, label: "runtime-tested dispatch and square step")
    let spacedDispatch = """
            if p < \(spaced.boundToken) {
                \(spaced.dispatch)
                return
            }
    """
    try requireOnce(spacedDispatch, in: code, label: "arm64 spaced dispatch")
    for handler in handlers {
        try requireOnce("case \(handler.schedule): return \(handler.widthToken)\n",
                        in: code, label: "\(handler.name) chunk width")
        try requireOnce("case \(handler.schedule): mark\(handler.stem)Groups(of: p, sweep)\n",
                        in: code, label: "\(handler.name) group selection")
    }
    try requireOnce("let sweep = Sweep(start: bit >> 3, stop: tail >> 3, stride: chunkBits / 8 * p)",
                    in: code, label: "ascending sweep")
    // The last of a start's chunks ends before the (chunkBits - 1)th multiple after p².
    let startDispatch = """
            if bit + (chunkBits - 1) * p < bitEnd && p < {{START_UPPER_BOUND}} {
                bit = chunkBits == 256 ? markWideStart(of: p) : chunkBits == 64 ? markWordStart(of: p) : markVectorStart(of: p)
            } else {
    """
    try requireOnce(startDispatch, in: code, label: "generated starts")
    let tailDispatch = """
            guard chunkBits == \(wide.width) else { return markSingles(of: p, from: tail, to: bitEnd) }
            let chunks = bitEnd / \(wide.width) - tail / \(wide.width)
            markWideTail(of: p, at: tail >> 3, chunks: chunks)
            markSingles(of: p, from: tail + (\(wide.width) * chunks + p - 1) / p * p, to: bitEnd)
    """
    try requireOnce(tailDispatch, in: code, label: "generated tails")
}

func validateHelpers(_ template: String) throws {
    try requireOnce("while bit < 64 {", in: template, label: "64-bit lane width")
    for block in handlers {
        // Scope checks to the helper. Two swapped storage types would still
        // satisfy a file-wide search.
        let signature = "    private func \(block.helper)(\(block.width == 64 ? "_ group" : "\n")"
        let start = try requireOnce(signature, in: template, label: "\(block.helper) helper").upperBound
        guard let end = template.range(of: "\n    }", range: start..<template.endIndex) else {
            throw fail("Missing end of \(block.helper) helper")
        }
        let body = String(template[start..<end.lowerBound])
        for text in block.contract {
            try requireOnce(text, in: body, label: "\(block.helper) chunk size or storage width")
        }
    }
}

func render(_ template: String, blocks: [GeneratedBlock]) throws -> String {
    guard !template.contains("// BEGIN GENERATED"), !template.contains("// END GENERATED") else {
        throw fail("Template must contain insertion lines, not generated blocks")
    }
    // These narrow source checks ignore whole-line comments. Explanations can
    // change independently, and a commented-out helper cannot satisfy a check.
    let code = template.split(separator: "\n").filter {
        let line = $0.trimmingCharacters(in: .whitespaces)
        return !line.isEmpty && !line.hasPrefix("//")
    }.joined(separator: "\n")
    try validateDispatch(code)
    try validateHelpers(code)

    // Resolve widths and cutoffs before inserting thousands of lines.
    var source = template
    let parameters = handlers.flatMap { [($0.boundToken, $0.upperBound), ($0.widthToken, String($0.width))] }
    for (token, value) in parameters + [("{{START_UPPER_BOUND}}", vector.upperBound)] {
        let range = try requireOnce(token, in: source, label: token)
        source.replaceSubrange(range, with: value)
    }
    for block in blocks {
        let range = try requireOnce(block.insertion, in: source, label: "\(block.name) insertion line")
        source.replaceSubrange(range, with: block.text)
    }
    guard !source.contains("{{"), !source.contains("}}"), !source.contains("// INSERT GENERATED") else {
        throw fail("Unrecognized template token or insertion")
    }
    try validateSourceMarkers(source, blocks: blocks)
    return source
}

enum Mode: String {
    case check = "--check"
    case write = "--write"
}

func parseOptions(_ arguments: [String]) throws -> (mode: Mode, file: URL, template: URL) {
    let usage = "Usage: generate-dense.swift [--check|--write PrimeSieve.swift [--template PrimeSieve.swift.in]]"
    var target: (Mode, URL)?
    var template: URL?
    var options = arguments.makeIterator()
    while let flag = options.next() {
        guard let path = options.next(), !path.hasPrefix("--") else { throw fail(usage) }
        let url = URL(fileURLWithPath: path)
        if flag == "--template", template == nil {
            template = url
        } else if let mode = Mode(rawValue: flag), target == nil {
            target = (mode, url)
        } else {
            throw fail(usage)
        }
    }
    guard let (mode, file) = target else { throw fail(usage) }
    let tools = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    return (mode, file, template ?? tools.appendingPathComponent("PrimeSieve.swift.in"))
}

func run(_ arguments: [String]) throws {
    let blocks = try generatedBlocks()
    if arguments.isEmpty {
        for block in blocks { print(block.text, terminator: "") }
        return
    }

    let (mode, file, template) = try parseOptions(arguments)
    let original = try Data(contentsOf: file)
    guard let source = String(data: original, encoding: .utf8) else {
        throw fail("PrimeSieve.swift must be UTF-8")
    }
    try validateSourceMarkers(source, blocks: blocks)
    let rendered = try render(String(contentsOf: template, encoding: .utf8), blocks: blocks)
    switch mode {
    case .check:
        // Swift String equality would accept canonically equivalent but different bytes.
        guard original == Data(rendered.utf8) else {
            throw fail("PrimeSieve.swift differs from its complete template rendering")
        }
        print("Complete source and generated \(handlers.map(\.label).joined(separator: " and ")) switches match.")
    case .write:
        // The template owns the whole file. Replace it only after both inputs pass.
        try rendered.write(to: file, atomically: true, encoding: .utf8)
        print("Rendered complete PrimeSieve.swift from its template and dense metadata.")
    }
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
