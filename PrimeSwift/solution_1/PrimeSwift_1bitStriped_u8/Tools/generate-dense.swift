// Render PrimeSieve.swift from PrimeSieve.swift.in and its four explicit switches. Every odd factor
// in each range receives a case; this does not test primality or construct masks.
// Run from the PrimeSwift_1bitStriped_u8 package directory:
//   swift Tools/generate-dense.swift --check Sources/PrimeSieveSwift/PrimeSieve.swift
//   swift Tools/generate-dense.swift --write Sources/PrimeSieveSwift/PrimeSieve.swift
// With no arguments, print the marked switches to stdout (legacy interface).
import Foundation

struct DenseSwitch {
    /// `dense` marks every chunk of a group; `spaced` marks one multiple per call.
    enum Kind: String { case dense = "DENSE", spaced = "SPACED" }

    let kind: Kind
    let width: Int
    let firstFactor: Int
    let lastFactor: Int
    let helper: String
    let diagnostic: String
    let token: String
    /// Text the helper must contain: its chunk size and how it reads and writes one.
    let contract: [String]

    var name: String { "\(kind.rawValue) \(width)" }
    var beginMarker: String { "        // BEGIN GENERATED \(name)" }
    var endMarker: String { "        // END GENERATED \(name)" }
    var label: String { "\(width)-bit \(firstFactor)...\(lastFactor)" }
    var insertion: String { "        // INSERT GENERATED \(name)\n" }
    var boundToken: String { "{{\(token)_DISPATCH_UPPER_BOUND}}" }

    func generated() -> String {
        var lines = [beginMarker, "        switch p {"]
        for factor in stride(from: firstFactor, through: lastFactor, by: 2) {
            lines.append("        case \(factor):")
            lines.append("            while offset != sweep.stop {")
            lines.append("                let group = bytes + offset")
            lines += kind == .dense ? denseMarks(factor) : spacedMarks(factor)
            lines.append("                offset &+= sweep.stride")
            lines.append("            }")
        }
        lines.append("        default:")
        lines.append("            preconditionFailure(\"\(diagnostic) marking requires an odd factor from \(firstFactor) to \(lastFactor)\")")
        lines.append("        }")
        lines.append(endMarker)
        return lines.joined(separator: "\n") + "\n"
    }

    /// One call for each chunk. A group begins at an aligned multiple. At bit b of the
    /// group the next multiple is (-b) mod factor bits on; the helper then marks
    /// individual multiples by adding factor. 256-bit chunks give this for each lane.
    private func denseMarks(_ factor: Int) -> [String] {
        (0..<factor).map { chunk in
            let lanes = width == 256 ? 4 : 1
            let firsts = (0..<lanes).map { lane in
                String((factor - (width * chunk + 64 * lane) % factor) % factor)
            }
            return "                \(helper)(group, \(chunk), first: \(firsts.joined(separator: ", ")), step: \(factor))"
        }
    }

    /// One call for each of a group's multiples, four to a line: its word and its bit.
    private func spacedMarks(_ factor: Int) -> [String] {
        stride(from: 0, to: width, by: 4).map { start in
            "                " + (start..<start + 4).map { index in
                "\(helper)(group, \(index * factor / width), \(index * factor % width))"
            }.joined(separator: "; ")
        }
    }

    func markedRange(in source: String) throws -> Range<String.Index> {
        let begin = beginMarker + "\n"
        let end = endMarker + "\n"
        guard source.components(separatedBy: begin).count == 2,
              source.components(separatedBy: end).count == 2,
              let start = source.range(of: begin),
              let finish = source.range(of: end, range: start.upperBound..<source.endIndex) else {
            throw NSError(domain: "GenerateDense", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Missing, duplicated, or reversed \(name) generated-block markers"
            ])
        }
        return start.lowerBound..<finish.upperBound
    }
}

// Runtime dispatch must cover exactly these odd ranges after testing each factor.
// Factors above 111, and above 255 on arm64, keep the sparse loops.
let switches = [
    DenseSwitch(kind: .dense, width: 256, firstFactor: 3, lastFactor: 31,
                helper: "markWideWord", diagnostic: "Wide-dense", token: "WIDE",
                contract: ["let offset = chunk * 32",
                           "loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)",
                           "toByteOffset: offset, as: SIMD4<UInt64>.self)"]),
    DenseSwitch(kind: .dense, width: 64, firstFactor: 33, lastFactor: 63,
                helper: "markWord", diagnostic: "Word-dense", token: "WORD",
                contract: ["let offset = word * 8",
                           "loadUnaligned(fromByteOffset: offset, as: UInt64.self)",
                           "toByteOffset: offset, as: UInt64.self)"]),
    DenseSwitch(kind: .dense, width: 128, firstFactor: 65, lastFactor: 111,
                helper: "markVectorWord", diagnostic: "Vector-dense", token: "VECTOR",
                contract: ["let offset = word * 16", "while bit < 128 {",
                           "loadUnaligned(fromByteOffset: offset, as: SIMD2<UInt64>.self)",
                           "toByteOffset: offset, as: SIMD2<UInt64>.self)"]),
    DenseSwitch(kind: .spaced, width: 64, firstFactor: 113, lastFactor: 255,
                helper: "markSpacedWord", diagnostic: "Spaced", token: "SPACED",
                contract: ["let marked = value | 1 << bit",
                           "loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)",
                           "toByteOffset: word * 8, as: UInt64.self)"]),
]

func fail(_ message: String) -> NSError {
    NSError(domain: "GenerateDense", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

func requireOnce(_ text: String, in source: String, label: String) throws {
    guard source.components(separatedBy: text).count == 2 else {
        throw fail("Missing, duplicated, or changed \(label)")
    }
}

func requireOrder(_ ranges: [Range<String.Index>], _ message: String) throws {
    guard zip(ranges, ranges.dropFirst()).allSatisfy({ $0.upperBound <= $1.lowerBound }) else {
        throw fail(message)
    }
}

func validateSourceMarkers(_ source: String) throws {
    try requireOrder(try switches.map { try $0.markedRange(in: source) },
                     "Generated blocks must be separate and in order")
}

func render(_ template: String) throws -> String {
    // This is an intentionally narrow source-shape contract, not a Swift parser.
    // A changed dispatch or storage mechanism needs an explicit generator review.
    guard switches.first?.firstFactor == 3,
          zip(switches, switches.dropFirst()).allSatisfy({ $1.firstFactor == $0.lastFactor + 2 }),
          switches.allSatisfy({ $0.firstFactor & 1 == 1 && $0.lastFactor & 1 == 1 &&
              $0.firstFactor <= $0.lastFactor &&
              ($0.kind == .dense ? $0.lastFactor < $0.width : $0.firstFactor > $0.width) }) else {
        throw fail("Metadata must describe consecutive odd ranges from factor 3, within the supported helper widths")
    }
    guard !template.contains("// BEGIN GENERATED"),
          !template.contains("// END GENERATED") else {
        throw fail("Template must contain insertion lines, not generated blocks")
    }
    for block in switches {
        try requireOnce(block.insertion, in: template, label: "\(block.name) insertion line")
        try requireOnce(block.boundToken, in: template, label: "\(block.name) dispatch token")
    }
    try requireOrder(switches.map { template.range(of: $0.insertion)! },
                     "Template insertions must follow the order of the metadata")
    let dispatch = """
            while p <= limit / p {
                let candidate = (p - 3) / 2
                if storage[candidate >> 3] & (UInt8(1) << (candidate & 7)) == 0 {
                    // Mark every multiple of p before looking for the next factor. The
                    // sieve is larger than most L1 data caches, so every second factor
                    // is marked from the end down: it starts on the bytes the previous
                    // factor marked last, which are still in the cache.
                    if p < {{WIDE_DISPATCH_UPPER_BOUND}} {
                        markDenseMultiples(of: p, chunkBits: 256, descending: descending) { markWideGroups(of: p, $0) }
                    } else if p < {{WORD_DISPATCH_UPPER_BOUND}} {
                        markDenseMultiples(of: p, chunkBits: 64, descending: descending) { markWordGroups(of: p, $0) }
                    } else if p < {{VECTOR_DISPATCH_UPPER_BOUND}} {
                        markDenseMultiples(of: p, chunkBits: 128, descending: descending) { markVectorGroups(of: p, $0) }
                    } else {
                        markSparseMultiples(of: p, descending: descending)
    """
    try requireOnce(dispatch, in: template, label: "runtime-tested dispatch")
    let spacedDispatch = """
            if p < {{SPACED_DISPATCH_UPPER_BOUND}} {
                markDenseMultiples(of: p, chunkBits: 64, descending: descending) { markSpacedGroups(of: p, $0) }
                return
    """
    try requireOnce(spacedDispatch, in: template, label: "arm64 spaced dispatch")
    try requireOnce("while bit < 64 {", in: template, label: "64-bit lane width")
    for block in switches {
        // Scope the checks to the corresponding helper, so swapping two otherwise
        // valid widths cannot accidentally satisfy a global search.
        let signature = "    private func \(block.helper)(\(block.width == 64 ? "_ group" : "\n")"
        try requireOnce(signature, in: template, label: "\(block.helper) helper")
        let start = template.range(of: signature)!.upperBound
        guard let end = template.range(of: "\n    }", range: start..<template.endIndex) else {
            throw fail("Missing end of \(block.helper) helper")
        }
        let body = String(template[start..<end.lowerBound])
        for text in block.contract {
            try requireOnce(text, in: body, label: "\(block.helper) chunk size or storage width")
        }
    }
    var source = template
    for block in switches {
        source = source.replacingOccurrences(of: block.insertion, with: block.generated())
        source = source.replacingOccurrences(of: block.boundToken, with: String(block.lastFactor + 1))
    }
    guard !source.contains("{{"), !source.contains("}}"),
          !source.contains("// INSERT GENERATED") else {
        throw fail("Unrecognized template token or insertion")
    }
    try validateSourceMarkers(source)
    return source
}



do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.isEmpty {
        for block in switches {
            print(block.generated(), terminator: "")
        }
    } else {
        let usage = "Usage: generate-dense.swift [--check|--write PrimeSieve.swift [--template PrimeSieve.swift.in]]"
        var mode: String?
        var path: String?
        var templatePath: String?
        var index = 0
        while index < arguments.count {
            let flag = arguments[index]
            guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else { throw fail(usage) }
            switch flag {
            case "--check", "--write":
                guard mode == nil else { throw fail(usage) }
                mode = flag
                path = arguments[index + 1]
            case "--template":
                guard templatePath == nil else { throw fail(usage) }
                templatePath = arguments[index + 1]
            default:
                throw fail(usage)
            }
            index += 2
        }
        guard let mode, let path else { throw fail(usage) }
        let file = URL(fileURLWithPath: path)
        let sourceBytes = try Data(contentsOf: file)
        guard let source = String(data: sourceBytes, encoding: .utf8) else {
            throw fail("PrimeSieve.swift must be UTF-8")
        }
        try validateSourceMarkers(source)
        let templateFile = templatePath.map { URL(fileURLWithPath: $0) } ??
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("PrimeSieve.swift.in")
        let rendered = try render(String(contentsOf: templateFile, encoding: .utf8))
        // Validate everything before one atomic write. The template owns the
        // complete file, including handwritten alignment peels and tails.
        if mode == "--write" {
            try rendered.write(to: file, atomically: true, encoding: .utf8)
            print("Rendered complete PrimeSieve.swift from its template and dense metadata.")
        } else {
            guard sourceBytes == Data(rendered.utf8) else { throw fail("PrimeSieve.swift differs from its complete template rendering") }
            print("Complete source and generated \(switches.map(\.label).joined(separator: " and ")) switches match.")
        }
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
