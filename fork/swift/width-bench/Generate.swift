// Writes the marking handlers WidthBench.swift compares: one function for each prime,
// in chunks of 128 bits up to 251 and of 256 bits up to 109, the latter as one vector
// (256) and as four words (4064). A diagnosis, so only primes get one. Small functions in
// several files keep the build short.
//   swift Generate.swift <directory>
import Foundation

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let primes = (3...251).filter { n in n % 2 == 1 && !(3..<n).prefix { $0 * $0 <= n }.contains { n % $0 == 0 } }

func handlers(_ width: Int, _ primes: [Int]) -> String {
    let bits = width == 4064 ? 256 : width
    return primes.map { p in
        let marks = (0..<p).map { chunk in
            // Each 64-bit lane's first multiple, counted from the lane's first bit.
            let firsts = (0..<bits / 64).map { String((p - (bits * chunk + 64 * $0) % p) % p) }
            return "        mark\(width)(group, \(chunk), \(firsts.joined(separator: ", ")), \(p))\n"
        }
        return """
        @inline(never)
        func wide\(width)_\(p)(_ bytes: Raw, _ sweep: PrimeSieve.Sweep) {
            var offset = sweep.start
            while offset != sweep.stop {
                let group = bytes + offset
        \(marks.joined())        offset &+= sweep.stride
            }
        }

        """
    }.joined()
}

func dispatch(_ width: Int, _ primes: [Int]) -> String {
    "func wide\(width)(_ bytes: Raw, _ sweep: PrimeSieve.Sweep, _ p: Int) {\n    switch p {\n"
        + primes.map { "    case \($0): wide\(width)_\($0)(bytes, sweep)\n" }.joined()
        + "    default: preconditionFailure(\"No handler\")\n    }\n}\n"
}

var table = ""
for (width, last) in [(128, 251), (256, 109), (4064, 109)] {
    let covered = primes.filter { $0 <= last }
    table += dispatch(width, covered)
    // Files of about 1,000 marking calls each.
    var part: [Int] = [], number = 0
    for p in covered {
        part.append(p)
        if part.reduce(0, +) > 1_000 || p == covered.last {
            try handlers(width, part).write(to: directory.appendingPathComponent("Wide\(width)_\(number).swift"),
                                            atomically: true, encoding: .utf8)
            part = []
            number += 1
        }
    }
}
try table.write(to: directory.appendingPathComponent("Dispatch.swift"), atomically: true, encoding: .utf8)
