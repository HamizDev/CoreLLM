import Foundation

/// Accumulates raw token bytes and emits only complete UTF-8 sequences.
/// Qwen tokenizers can split a multi-byte CJK glyph across two tokens; emitting
/// each piece directly would show replacement characters.
final class UTF8StreamDecoder {
    private var pending: [UInt8] = []
    private let lock = NSLock()

    func push(_ data: Data) -> String {
        lock.lock()
        defer { lock.unlock() }
        pending.append(contentsOf: data)

        var out: [UInt8] = []
        var i = 0
        while i < pending.count {
            let b = pending[i]
            let length: Int
            if b < 0x80 {
                length = 1
            } else if b & 0xE0 == 0xC0 {
                length = 2
            } else if b & 0xF0 == 0xE0 {
                length = 3
            } else if b & 0xF8 == 0xF0 {
                length = 4
            } else {
                i += 1
                continue
            }
            if i + length > pending.count { break }

            var valid = true
            if length > 1 {
                for j in 1..<length {
                    if pending[i + j] & 0xC0 != 0x80 { valid = false; break }
                }
            }
            if !valid {
                i += 1
                continue
            }
            out.append(contentsOf: pending[i..<(i + length)])
            i += length
        }
        pending.removeFirst(i)
        return String(decoding: out, as: UTF8.self)
    }

    func flush() -> String {
        lock.lock()
        defer { lock.unlock() }
        let text = String(decoding: pending, as: UTF8.self)
        pending.removeAll()
        return text
    }

    func reset() {
        lock.lock()
        pending.removeAll()
        lock.unlock()
    }
}
