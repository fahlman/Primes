// Exercise the compiled striped CLI. A zero duration still runs one complete
// pass, making the pass and observer totals deterministic.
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

func checkPass(_ arguments: [String], expected: String, list: String = "") throws {
    let (output, log) = try run(arguments + ["--time", "0"])
    let fields = output.split(separator: ";", omittingEmptySubsequences: false)
    guard fields.count == 5, fields[0] == "yellowcub_fahlman_striped_UInt8",
          fields[1] == "1", let seconds = Double(fields[2]), seconds.isFinite, seconds > 0,
          fields[3] == "1", fields[4] == "algorithm=base,faithful=yes,bits=1\n" else {
        check(false, "Unexpected benchmark record: \(output)")
        return
    }
    check(log == "\(list)Passes: 1, Time: \(fields[2]), Avg: \(fields[2]), Threads: 1, \(expected)\n",
          "Unexpected list or diagnostic: \(log)")
}

// Bit 3 marks 9 in the first byte (value 8). The exclusive CLI bound omits 11.
try checkPass(["-n", "11", "-l", "true"], expected: "Limit: 11, Count: 4, Valid: unknown, Checksum: 8",
              list: "2, 3, 5, 7\n")
try checkPass(["-n", "0"], expected: "Limit: 0, Count: 0, Valid: unknown, Checksum: 0")
try checkPass([], expected: "Limit: 1000000, Count: 78498, Valid: true, Checksum: 72")
let help = try run(["--help"])
check(!help.output.contains("--threads"), "Thread option still advertised")
for argument in ["--threads=0", "--threads=1", "--threads=3", "--threads=-1",
                 "--upper-limit=-1", "--time=-1", "--time=nan", "--time=inf", "--time=1e30"] {
    let invalid = try run([argument], succeeds: false)
    check(invalid.output.isEmpty && !invalid.diagnostic.isEmpty, "Unexpected output for invalid \(argument)")
}
print("Passed single-threaded CLI, observer, empty storage, validation and invalid option checks.")
