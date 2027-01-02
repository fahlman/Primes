// Untimed observer replacement for a separately linked diagnostic copy only.
// Record the first eight offsets, then passes 256 and 1024. Never print pointers.
import Glibc

public func observe(_ pointer: UnsafeRawPointer?, at offset: Int) -> UInt64 {
    guard let pointer else { _exit(2) }
    if offset < 8 || offset == 255 || offset == 1023 {
        var residue = UInt16(UInt(bitPattern: pointer) % 4096)
        guard residue % 64 == 0, write(STDOUT_FILENO, &residue, 2) == 2 else { _exit(3) }
        if offset == 1023 { _exit(0) }
    }
    return UInt64(pointer.load(fromByteOffset: offset, as: UInt8.self))
}
