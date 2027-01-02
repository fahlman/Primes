// Reusable CLI regression checks for the striped package's dense generator,
// kept in the fork's tools because they test the generator, not the entry.
// Run from any directory, while the caller owns the project's timing lock:
//   swift fork/swift/check-dense-generator.swift
// All mutations use disposable fixtures. The final JSON records every command;
// this does not compile or run the sieve, or replace its correctness checks.
import Foundation

struct CheckFailure: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw CheckFailure(message: message) }
}

func replacingOnce(_ text: String, _ old: String, _ new: String) throws -> String {
    try require(text.components(separatedBy: old).count == 2, "Fixture anchor is not unique: \(old)")
    return text.replacingOccurrences(of: old, with: new)
}

func markedBlock(_ source: String, _ name: String) throws -> String {
    let begin = "        // BEGIN GENERATED \(name)\n"
    let end = "        // END GENERATED \(name)\n"
    try require(source.components(separatedBy: begin).count == 2 &&
                source.components(separatedBy: end).count == 2, "Expected one marker pair for \(name)")
    guard let start = source.range(of: begin),
          let finish = source.range(of: end, range: start.upperBound..<source.endIndex) else {
        throw CheckFailure(message: "Reversed \(name) marker pair")
    }
    return String(source[start.lowerBound..<finish.upperBound])
}

func captures(_ pattern: String, in text: String) throws -> [[String]] {
    let regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
        (1..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }
}

func integer(_ text: String) throws -> Int {
    guard let value = Int(text) else { throw CheckFailure(message: "Invalid generated integer: \(text)") }
    return value
}

/// Read one top-level case at a time. A malformed case must fail here, without
/// trapping or borrowing a later factor's marks. Nested tail cases are indented.
func factorCases(_ output: String, _ name: String, _ range: ClosedRange<Int>) throws -> [(factor: Int, body: String)] {
    let block = try markedBlock(output, name)
    let cases = try captures("^        case ([0-9]+):$", in: block).map { try integer($0[0]) }
    try require(cases == Array(stride(from: range.lowerBound, through: range.upperBound, by: 2)),
                "Missing or extra odd cases in \(name)")
    var remaining = block[...]
    return try cases.map { factor in
        guard let header = remaining.range(of: "\n        case \(factor):\n") else {
            throw CheckFailure(message: "Missing case \(factor) in \(name)")
        }
        remaining = remaining[header.upperBound...]
        guard let end = remaining.range(of: "\n        case ") ?? remaining.range(of: "\n        default:") else {
            throw CheckFailure(message: "Unterminated case \(factor) in \(name)")
        }
        let body = String(remaining[...end.lowerBound])
        remaining = remaining[end.lowerBound...]
        return (factor, body)
    }
}

// The expected ranges here are intentionally independent of the generator.
typealias ExpectedHandler = (width: Int, factors: ClosedRange<Int>, helper: String)
let wide: ExpectedHandler = (256, 3...31, "markWideWord")
let denseHandlers: [ExpectedHandler] = [
    wide,
    (64, 33...63, "markWord"),
    (128, 65...111, "markVectorWord"),
]
let groups = denseHandlers.map { ("DENSE \($0.width)", $0.width, $0.factors, $0.helper) }
    + [("SPACED 64", 64, 113...255, "markSpacedWord")]

// Expand individual calls into absolute positions, independently of the generator.
func checkSchedules(_ output: String) throws -> [String: Int] {
    var factors = 0, calls = 0, marks = 0
    for (name, width, range, helper) in groups {
        for (factor, body) in try factorCases(output, name, range) {
            try require(body.hasPrefix("            while offset != sweep.stop {\n                let group = bytes + offset\n") &&
                        body.hasSuffix("                offset &+= sweep.stride\n            }\n"),
                        "Unexpected chunk loop at factor \(factor)")
            let (positions, count) = try name.hasPrefix("DENSE")
                ? densePositions(body, factor: factor, width: width, helper: helper)
                : spacedPositions(body, factor: factor, helper: helper)
            try require(body.components(separatedBy: "mark").count - 1 == count,
                        "Unparsed marking call at factor \(factor)")
            try require(positions == Array(stride(from: 0, through: (width - 1) * factor, by: factor)),
                        "Missing, duplicate or misplaced marks for factor \(factor)")
            factors += 1; calls += count; marks += positions.count
        }
    }
    let starts = try checkStarts(output)
    return ["odd_factors": factors, "helper_calls": calls, "individual_marks": marks,
            "start_calls": starts.calls, "start_marks": starts.marks,
            "tail_calls": try checkTails(output)]
}

/// Each tail lists its group's chunks but the last, from the highest down, and falls
/// through to the first. Each chunk must be marked as in the whole group.
func checkTails(_ output: String) throws -> Int {
    let tails = try factorCases(output, "TAIL \(wide.width)", wide.factors)
    let wholeGroups = try factorCases(output, "DENSE \(wide.width)", wide.factors)
    var calls = 0
    for (tail, group) in zip(tails, wholeGroups) {
        let factor = tail.factor
        let whole = try captures("^                (\(wide.helper)\\(.*\\))$", in: group.body).map { $0[0] }
        let cases = whole.dropLast().enumerated().reversed().map { chunk, call in
            "            case \(chunk + 1): \(call)\(chunk > 0 ? "; fallthrough" : "")\n"
        }.joined()
        let expected = "            switch chunks {\n" + cases + "            default: break\n            }\n"
        try require(whole.count == factor && tail.body == expected,
                    "Tail \(factor) differs from its group's chunks")
        calls += factor - 1
    }
    return calls
}

/// Each start marks its factor's multiples from the square up to the first on a chunk
/// boundary, in every chunk between them, and returns that boundary.
func checkStarts(_ output: String) throws -> (calls: Int, marks: Int) {
    var calls = 0, marks = 0
    for (width, range, helper) in denseHandlers {
        for (factor, body) in try factorCases(output, "START \(width)", range) {
            let returned = try captures("^            return ([0-9]+)$", in: body).map { try integer($0[0]) }
            try require(returned.count == 1 && body.hasSuffix("            return \(returned[0])\n"),
                        "Expected one final return at start \(factor)")
            let square = (factor * factor - 3) / 2, boundary = returned[0]
            try require(boundary > square && boundary % width == 0 && (boundary - square) % factor == 0,
                        "Start \(factor) does not end on a multiple at a chunk boundary")
            let (positions, count) = try densePositions(body, factor: factor, width: width, helper: helper,
                                                        chunks: square / width..<boundary / width, start: square)
            try require(body.components(separatedBy: "\n").count == count + 2, "Unparsed line at start \(factor)")
            try require(positions == Array(stride(from: square, to: boundary, by: factor)) &&
                        positions.allSatisfy { $0 % width != 0 },
                        "Missing, duplicate or misplaced first marks for factor \(factor)")
            calls += count; marks += positions.count
        }
    }
    return (calls, marks)
}

/// Every chunk once, in order, with one first multiple for each lane. Without `chunks`,
/// the chunks are those of one group; otherwise those of a start, from bit `start`.
func densePositions(_ body: String, factor: Int, width: Int, helper: String,
                    chunks: Range<Int>? = nil, start: Int = 0) throws -> ([Int], Int) {
    let indent = chunks == nil ? "                " : "            "
    let rows = try captures("^\(indent)\(helper)\\(group, ([0-9]+), first: ([0-9, ]+), step: ([0-9]+)\\)$", in: body)
    let chunks = chunks ?? 0..<factor
    try require(rows.count == chunks.count, "Wrong chunk count for factor \(factor)")
    let lanes = width == 256 ? 4 : 1
    var positions: [Int] = []
    for (chunk, row) in zip(chunks, rows) {
        let index = try integer(row[0]), step = try integer(row[2])
        let firsts = try row[1].components(separatedBy: ", ").map(integer)
        // Only the lanes at or before `start` may begin more than a factor away.
        try require(index == chunk && step == factor && firsts.count == lanes &&
                    firsts.enumerated().allSatisfy { lane, first in
                        first >= 0 && first < factor + max(0, start - width * chunk - width / lanes * lane)
                    },
                    "Invalid emitted call at factor \(factor), chunk \(chunk)")
        for (lane, first) in firsts.enumerated() {
            var bit = first
            while bit < width / lanes {
                positions.append(width * chunk + width / lanes * lane + bit)
                bit += factor
            }
        }
    }
    return (positions, rows.count)
}

/// Every multiple once, in order, by its word and its bit in that word.
func spacedPositions(_ body: String, factor: Int, helper: String) throws -> ([Int], Int) {
    let rows = try captures("\(helper)\\(group, ([0-9]+), ([0-9]+)\\)", in: body)
    let positions = try rows.map { row in
        let word = try integer(row[0]), bit = try integer(row[1])
        try require(word < factor && bit < 64, "Invalid emitted call at factor \(factor)")
        return 64 * word + bit
    }
    return (positions, rows.count)
}

final class GeneratorChecks {
    let files = FileManager.default
    // This file lives in fork/swift; the generator and template live in the package's Tools.
    let tools = URL(fileURLWithPath: #filePath).standardizedFileURL.deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8/Tools", isDirectory: true)
    let temporary: URL
    var commands: [[String: Any]] = []
    var schedules: [String: Int] = [:]

    init() throws {
        temporary = files.temporaryDirectory.appendingPathComponent("dense-generator-check-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: temporary, withIntermediateDirectories: false)
    }

    func invoke(_ tool: String, _ arguments: [String], name: String, expected: Int32 = 0) throws -> String {
        let prefix = temporary.appendingPathComponent("command-\(commands.count)")
        let outURL = prefix.appendingPathExtension("stdout"), errURL = prefix.appendingPathExtension("stderr")
        try Data().write(to: outURL, options: .withoutOverwriting)
        try Data().write(to: errURL, options: .withoutOverwriting)
        let out = try FileHandle(forWritingTo: outURL), err = try FileHandle(forWritingTo: errURL)
        defer { try? out.close(); try? err.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift", tools.appendingPathComponent(tool).path] + arguments
        process.currentDirectoryURL = temporary
        process.standardOutput = out; process.standardError = err
        let recordIndex = commands.count
        commands.append(["tool": tool, "case": name, "argv": ["/usr/bin/env"] + process.arguments!,
                         "exit_code": NSNull(), "expected_exit_code": expected])
        try process.run()
        process.waitUntilExit()
        let stdout = try Data(contentsOf: outURL), stderr = try String(contentsOf: errURL, encoding: .utf8)
        commands[recordIndex]["exit_code"] = process.terminationStatus
        commands[recordIndex]["termination_reason"] = process.terminationReason == .exit ? "exit" : "uncaught_signal"
        commands[recordIndex]["stdout_bytes"] = stdout.count
        commands[recordIndex]["stderr"] = stderr
        try require(process.terminationReason == .exit && process.terminationStatus == expected,
                    "\(tool) \(name): expected exit \(expected), got \(process.terminationStatus); \(stderr)")
        if expected == 0 {
            try require(stderr.isEmpty, "Unexpected successful-command stderr: \(stderr)")
        } else {
            try require(stdout.isEmpty && !stderr.isEmpty && !stderr.contains("Stack dump") && !stderr.contains("Fatal error"),
                        "Failure did not produce the concise stderr-only diagnostic: \(name)")
        }
        guard let text = String(data: stdout, encoding: .utf8) else { throw CheckFailure(message: "Non-UTF8 stdout") }
        return text
    }

    func fixture(_ text: String, _ name: String) throws -> URL {
        let url = temporary.appendingPathComponent(name)
        try Data(text.utf8).write(to: url, options: .withoutOverwriting)
        return url
    }

    func run() throws {
        let sourceURL = tools.deletingLastPathComponent().appendingPathComponent("Sources/PrimeSieveSwift/PrimeSieve.swift")
        let templateURL = tools.appendingPathComponent("PrimeSieve.swift.in")
        let original = try Data(contentsOf: sourceURL), templateData = try Data(contentsOf: templateURL)
        guard let source = String(data: original, encoding: .utf8),
              let template = String(data: templateData, encoding: .utf8) else {
            throw CheckFailure(message: "Source/template is not UTF8")
        }
        // This is a file/CLI check, so current source identity is the expected
        // render. Separate admission checks prove identity to the adopted commit.
        let names = denseHandlers.map { "START \($0.width)" } + ["TAIL \(wide.width)"] + groups.map { $0.0 }
        let expectedBlocks = try names.map { try markedBlock(source, $0) }.joined()
        let goodTemplate = try fixture(template, "template with spaces.swift.in")
        let begin64 = "        // BEGIN GENERATED DENSE 64\n", end64 = "        // END GENERATED DENSE 64\n"
        let begin128 = "        // BEGIN GENERATED DENSE 128\n", end128 = "        // END GENERATED DENSE 128\n"
        let missing = try replacingOnce(source, end128, "")
        let duplicate = try replacingOnce(source, begin64, begin64 + begin64)
        let reversed = try replacingOnce(try replacingOnce(source, begin64, "REVERSE-BEGIN\n"), end64, begin64)
            .replacingOccurrences(of: "REVERSE-BEGIN\n", with: end64)
        let overlap = try replacingOnce(try replacingOnce(source, end64, ""), begin128, begin128 + end64)
        let corruptBoth = try replacingOnce(
            try replacingOnce(source, "first: 1, step: 33)", "first: 2, step: 33)"),
            "first: 2, step: 65)", "first: 3, step: 65)")
        let insert64 = "        // INSERT GENERATED DENSE 64\n", insert128 = "        // INSERT GENERATED DENSE 128\n"
        let swapped = try replacingOnce(try replacingOnce(template, insert64, "REVERSE-INSERT\n"), insert128, insert64)
            .replacingOccurrences(of: "REVERSE-INSERT\n", with: insert128)
        let swappedDispatch = try replacingOnce(
            try replacingOnce(template, "markWordGroups(of: p,", "SWAPPED-DISPATCH"),
            "markVectorGroups(of: p,", "markWordGroups(of: p,")
            .replacingOccurrences(of: "SWAPPED-DISPATCH", with: "markVectorGroups(of: p,")
        let badTemplates = [
            ("missing-insertion", try replacingOnce(template, insert64, "")),
            ("duplicate-insertion", try replacingOnce(template, insert128, insert128 + insert128)),
            ("reversed-insertions", swapped),
            ("square-step-shape", try replacingOnce(template, "square += 2 * p + 2", "square += 2 * p + 4")),
            ("missing-start-insertion", try replacingOnce(template, "        // INSERT GENERATED START 128\n", "")),
            ("missing-start-token", try replacingOnce(template, "{{START_UPPER_BOUND}}", "112")),
            ("missing-tail-insertion", try replacingOnce(template, "        // INSERT GENERATED TAIL 256\n", "")),
            ("tail-shape", try replacingOnce(template, "let chunks = bitEnd / 256 - tail / 256", "let chunks = bitEnd / 256 - tail / 128")),
            ("start-fit-shape", try replacingOnce(template, "bit + (chunkBits - 1) * p < bitEnd", "bit + (chunkBits - 2) * p < bitEnd")),
            ("missing-dispatch-token", try replacingOnce(template, "{{WORD_DISPATCH_UPPER_BOUND}}", "64")),
            ("duplicate-dispatch-token", template + "// {{VECTOR_DISPATCH_UPPER_BOUND}}\n"),
            ("unknown-token", template + "// {{UNSUPPORTED_GENERATOR_TOKEN}}\n"),
            ("dispatch-shape", try replacingOnce(template, "if p < {{VECTOR_DISPATCH_UPPER_BOUND}}", "if p <= {{VECTOR_DISPATCH_UPPER_BOUND}}")),
            ("swapped-dispatch-handlers", swappedDispatch),
            ("spaced-dispatch-shape", try replacingOnce(template, "if p < {{SPACED_DISPATCH_UPPER_BOUND}}", "if p <= {{SPACED_DISPATCH_UPPER_BOUND}}")),
            ("wide-helper-chunk", try replacingOnce(template, "let offset = chunk * 32", "let offset = chunk * 16")),
            ("spaced-helper-mark", try replacingOnce(template, "let marked = value | 1 << bit", "let marked = value | 3 << bit")),
            ("word-helper-width", try replacingOnce(template, "while bit < 64 {", "while bit < 63 {")),
            ("vector-helper-width", try replacingOnce(template, "while bit < 128 {", "while bit < 127 {")),
            ("word-storage-type", try replacingOnce(template,
                "loadUnaligned(fromByteOffset: offset, as: UInt64.self)",
                "loadUnaligned(fromByteOffset: offset, as: UInt32.self)")),
            ("vector-storage-type", try replacingOnce(template,
                "loadUnaligned(fromByteOffset: offset, as: SIMD2<UInt64>.self)",
                "loadUnaligned(fromByteOffset: offset, as: SIMD4<UInt64>.self)")),
        ]
        do {
            let tool = "generate-dense.swift"
            let stem = "canonical"
            let printed = try invoke(tool, [], name: "stdout-blocks")
            try require(printed.utf8.elementsEqual(expectedBlocks.utf8), "\(tool) stdout differs from the current marked blocks")
            schedules = try checkSchedules(printed)
            let good = try fixture(source, "\(stem)-source with spaces.swift")
            _ = try invoke(tool, ["--check", good.path], name: "check-current")
            _ = try invoke(tool, ["--template", goodTemplate.path, "--check", good.path], name: "template-before-mode")
            _ = try invoke(tool, ["--write", good.path, "--template", goodTemplate.path], name: "template-after-path")
            try require(try Data(contentsOf: good) == original, "Writing a correct fixture changed its bytes")
            for (name, corrupted) in [
                ("corrupt-wide", try replacingOnce(source, "                markWideWord(group, 0, first: 0, 2, 1, 0, step: 3)",
                                                   "                markWideWord(group, 0, first: 0, 2, 1, 1, step: 3)")),
                ("corrupt-word", try replacingOnce(source, "first: 1, step: 33)", "first: 2, step: 33)")),
                ("corrupt-spaced", try replacingOnce(source, "(group, 1, 49)", "(group, 1, 48)")),
                ("corrupt-vector", try replacingOnce(source, "first: 2, step: 65)", "first: 3, step: 65)")),
                ("corrupt-both-blocks", corruptBoth),
                ("corrupt-start", try replacingOnce(source, "first: 11, 2, 3, 4, step: 5)", "first: 6, 2, 3, 4, step: 5)")),
                ("start-boundary", try replacingOnce(source, "first: 11, 2, 3, 4, step: 5)\n            return 256\n",
                                                     "first: 11, 2, 3, 4, step: 5)\n            return 261\n")),
                ("corrupt-tail", try replacingOnce(source, "            case 1: markWideWord(group, 0, first: 0, 1, 2, 3, step: 5)",
                                                   "            case 1: markWideWord(group, 0, first: 0, 1, 2, 4, step: 5)")),
                ("tail-fallthrough", try replacingOnce(source, "first: 2, 1, 0, 2, step: 3); fallthrough", "first: 2, 1, 0, 2, step: 3)")),
                ("start-cutoff", try replacingOnce(source, "&& p < 112 {", "&& p < 114 {")),
                ("corrupt-handwritten", try replacingOnce(source, "private let limit: Int", "private let limit: Int // disposable corruption")),
                ("word-dispatch-cutoff", try replacingOnce(source, "if p < 64 {", "if p < 62 {")),
                ("vector-dispatch-cutoff", try replacingOnce(source, "if p < 112 {", "if p < 114 {")),
                ("wide-dispatch-cutoff", try replacingOnce(source, "if p < 32 {", "if p < 34 {")),
                ("spaced-dispatch-cutoff", try replacingOnce(source, "if p < 256 {", "if p < 254 {")),
                ("source-utf8-bom", "\u{FEFF}" + source),
            ] {
                let file = try fixture(corrupted, "\(stem)-\(name).swift")
                _ = try invoke(tool, ["--check", file.path], name: name + "-check", expected: 1)
                try require(try Data(contentsOf: file) == Data(corrupted.utf8), "Failed check changed source")
                _ = try invoke(tool, ["--write", file.path], name: name + "-repair")
                try require(try Data(contentsOf: file) == original, "Whole-file regeneration did not restore source")
            }
            func rejectMarkers(_ corrupted: String, name: String) throws {
                let file = try fixture(corrupted, "\(stem)-\(name).swift")
                for mode in ["--check", "--write"] {
                    _ = try invoke(tool, [mode, file.path], name: name + mode, expected: 1)
                    try require(try Data(contentsOf: file) == Data(corrupted.utf8), "Invalid marker operation modified its file")
                }
            }
            func rejectTemplate(_ badTemplate: String, name: String) throws {
                let input = try fixture(badTemplate, "\(stem)-\(name).swift.in")
                let target = try fixture(source, "\(stem)-\(name)-target.swift")
                _ = try invoke(tool, ["--write", target.path, "--template", input.path], name: name, expected: 1)
                try require(try Data(contentsOf: target) == original, "Invalid template partially wrote source")
                try require(try Data(contentsOf: input) == Data(badTemplate.utf8), "Generator changed template")
            }
            for (name, corrupted) in [("missing-marker", missing), ("duplicate-marker", duplicate),
                                      ("reversed-markers", reversed), ("overlapping-markers", overlap)] {
                try rejectMarkers(corrupted, name: name)
            }
            for (name, badTemplate) in badTemplates {
                try rejectTemplate(badTemplate, name: name)
            }
            for (name, args) in [("unknown-mode", ["--unknown", good.path]), ("missing-path", ["--check"]),
                                 ("extra-argument", ["--check", good.path, "extra"]), ("missing-template-path", ["--template"]),
                                 ("template-without-mode", ["--template", goodTemplate.path]),
                                 ("duplicate-modes", ["--check", good.path, "--write", good.path]),
                                 ("duplicate-template-options", ["--check", good.path, "--template", goodTemplate.path,
                                                                 "--template", goodTemplate.path])] {
                _ = try invoke(tool, args, name: name, expected: 1)
                try require(try Data(contentsOf: good) == original, "Invalid arguments modified source")
            }
            // Swift String equality treats these comments as equal. The source
            // contract is exact UTF8, so only explicit --write may replace them.
            let composed = "// Unicode byte-identity fixture: caf\u{00E9}\n"
            let decomposed = "// Unicode byte-identity fixture: cafe\u{0301}\n"
            try require(composed == decomposed && !composed.utf8.elementsEqual(decomposed.utf8),
                        "Unicode fixture must have canonically equal text but different bytes")
            let unicodeSource = try fixture(source + composed, "\(stem)-unicode.swift")
            let unicodeTemplate = try fixture(template + decomposed, "\(stem)-unicode.swift.in")
            let unicodeArguments = [unicodeSource.path, "--template", unicodeTemplate.path]
            _ = try invoke(tool, ["--check"] + unicodeArguments, name: "unicode-byte-mismatch", expected: 1)
            try require(try Data(contentsOf: unicodeSource) == Data((source + composed).utf8),
                        "Unicode mismatch check changed source bytes")
            _ = try invoke(tool, ["--write"] + unicodeArguments, name: "unicode-byte-repair")
            try require(try Data(contentsOf: unicodeSource) == Data((source + decomposed).utf8),
                        "Unicode regeneration did not preserve exact template bytes")
            _ = try invoke(tool, ["--check"] + unicodeArguments, name: "unicode-repaired-check")
            try require(try Data(contentsOf: unicodeTemplate) == Data((template + decomposed).utf8),
                        "Unicode operations changed template bytes")
            let absent = temporary.appendingPathComponent("\(stem)-does-not-exist.swift")
            _ = try invoke(tool, ["--write", absent.path], name: "missing-source", expected: 1)
            try require(!files.fileExists(atPath: absent.path), "Missing source was unexpectedly created")

            // The schedule and CLI checks above also apply to historical generators.
            // These cases exercise the stricter source guards.
            try rejectMarkers(source + "        // BEGIN GENERATED EXTRA\n", name: "unexpected-marker")
            for (name, corrupted) in [
                ("wrong-schedule-width", try replacingOnce(template, "case .wide: return {{WIDE_CHUNK_BITS}}", "case .wide: return 64")),
                ("wrong-schedule", try replacingOnce(template, "using: .word,", "using: .wide,")),
                ("wrong-first-direction", try replacingOnce(template, "var descending = false", "var descending = true")),
                ("wrong-square-origin", try replacingOnce(template, "var square = 3", "var square = 9")),
                ("wrong-candidate-test", try replacingOnce(template, "(candidate & 7)) == 0", "(candidate & 7)) != 0")),
                ("duplicate-start-token", template + "// {{START_UPPER_BOUND}}\n"),
                ("commented-wide-offset", try replacingOnce(template, "let offset = chunk * 32", "// let offset = chunk * 32")),
            ] {
                try rejectTemplate(corrupted, name: name)
            }

            // A change to the explanation must survive regeneration without
            // requiring a duplicate edit in the generator's dispatch checks.
            let step = "            square += 2 * p + 2"
            let commented = "            // Advance even when p was composite.\n" + step
            let edited = try fixture(replacingOnce(template, step, commented), "edited-comment.swift.in")
            let editedSource = try fixture(source, "edited-comment.swift")
            _ = try invoke(tool, ["--write", editedSource.path, "--template", edited.path], name: "dispatch-comment")
            let expected = try replacingOnce(source, step, commented)
            try require(try Data(contentsOf: editedSource) == Data(expected.utf8), "Comment edit changed other bytes")
        }
        let finalSource = try Data(contentsOf: sourceURL), finalTemplate = try Data(contentsOf: templateURL)
        try require(finalSource == original && finalTemplate == templateData,
                    "Production source or authoring template changed")
    }
}

var checks: GeneratorChecks?
var summary: [String: Any] = ["purpose": "Generator CLI and independent schedule checks only; no sieve execution."]
do {
    try require(CommandLine.arguments.count == 1, "Usage: check-dense-generator.swift (caller must own the timing lock)")
    let run = try GeneratorChecks(); checks = run
    try run.run()
    summary["status"] = "passed"
} catch {
    summary["status"] = "failed"
    summary["error"] = error.localizedDescription
}
if let checks {
    summary["commands"] = checks.commands
    summary["command_count"] = checks.commands.count
    summary["schedule"] = checks.schedules
    do {
        try checks.files.removeItem(at: checks.temporary)
        summary["temporary_fixtures_removed"] = true
    } catch {
        summary["status"] = "failed"
        summary["cleanup_error"] = error.localizedDescription
    }
}
let result = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(result)
FileHandle.standardOutput.write(Data("\n".utf8))
exit(summary["status"] as? String == "passed" ? 0 : 1)
