// Prints the marking handlers WidthBench.swift compares: one case for each prime from
// 3 to 251, in chunks of 64, 128 and 256 bits. A diagnosis, so only primes get a case.
//   swift Generate.swift > Handlers.swift
let primes = (3...251).filter { n in n % 2 == 1 && !(3..<n).prefix { $0 * $0 <= n }.contains { n % $0 == 0 } }

print("typealias Raw = UnsafeMutableRawPointer")
for width in [64, 128, 256] {
    print("@inline(never)\nfunc wide\(width)(_ bytes: Raw, _ sweep: PrimeSieve.Sweep, _ p: Int) {")
    print("    var offset = sweep.start\n    switch p {")
    for p in primes {
        print("    case \(p):\n        while offset != sweep.stop {\n            let group = bytes + offset")
        for chunk in 0..<p {
            // Each 64-bit lane's first multiple, counted from the lane's first bit.
            let firsts = (0..<width / 64).map { lane in
                String((p - (width * chunk + 64 * lane) % p) % p)
            }
            print("            mark\(width)(group, \(chunk), \(firsts.joined(separator: ", ")), \(p))")
        }
        print("            offset &+= sweep.stride\n        }")
    }
    print("    default: preconditionFailure(\"No case\")\n    }\n}")
}
