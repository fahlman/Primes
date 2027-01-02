// Exercise the compiled striped CLI. A zero duration still runs one complete
// pass per worker, making the pass and observer totals deterministic.
import Foundation

func check(_ condition: Bool, _ message: String) {
    guard condition else {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

func run(_ arguments: [String], succeeds: Bool = true) throws -> (output: String, diagnostic: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
    process.arguments = arguments
    let output = Pipe(), diagnostic = Pipe()
    process.standardOutput = output
    process.standardError = diagnostic
    try process.run()
    // These fixtures produce one record and at most four listed primes.
    process.waitUntilExit()
    let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let log = String(decoding: diagnostic.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    check(process.terminationReason == .exit && (process.terminationStatus == 0) == succeeds,
          "Unexpected exit for \(arguments): \(log)")
    return (result, log)
}

check(CommandLine.arguments.count == 2, "Usage: swift check-striped-runner.swift PATH_TO_STRIPED_EXECUTABLE")
for threads in [1, 3] {
    // Bit 3 marks 9 in the first byte (value 8). The exclusive CLI bound omits 11.
    let (output, log) = try run(["--threads", String(threads), "--time", "0", "-n", "11", "-l", "true"])
    let fields = output.split(separator: ";")
    let label = "yellowcub_fahlman_striped_UInt8" + (threads == 1 ? "" : "_threaded")
    check(fields.count == 5 && fields[0] == label && fields[1] == String(threads)
          && fields[3] == String(threads) && fields[4] == "algorithm=base,faithful=yes,bits=1\n",
          "Unexpected benchmark record: \(output)")
    check(log.hasPrefix("2, 3, 5, 7\nPasses: \(threads), Time: \(fields[2]), ")
          && log.hasSuffix("Threads: \(threads), Limit: 11, Count: 4, Valid: unknown, Checksum: \(8 * threads)\n"),
          "Unexpected list or worker totals: \(log)")
}
let empty = try run(["-n", "0", "-t", "0"])
check(empty.diagnostic.hasSuffix("Threads: 1, Limit: 0, Count: 0, Valid: unknown, Checksum: 0\n"),
      "Unexpected empty sieve: \(empty.diagnostic)")
for flag in ["--upper-limit", "--threads", "--time"] {
    let invalid = try run(["\(flag)=-1"], succeeds: false)
    check(invalid.output.isEmpty && !invalid.diagnostic.isEmpty, "Unexpected output for invalid \(flag)")
}
print("Passed striped CLI checks for one and three workers, empty storage and invalid options.")
