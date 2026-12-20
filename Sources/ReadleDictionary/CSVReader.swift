import Foundation

/// Reads RFC 4180 comma-separated records one at a time. A record's bytes stay valid until the next record is read.
final class CSVReader {
    private let stream: InputStream
    private let path: String
    private let fileSize: Int
    private var buffer: [UInt8]
    private var start = 0
    private var end = 0
    private var record: [UInt8] = []
    private var consumed = 0
    private var firstChunk = true

    init(url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw DictionaryError.fileNotFound(url.path) }
        guard let stream = InputStream(url: url) else { throw DictionaryError.cannotOpen(path: url.path, reason: "无法读取文件") }
        self.stream = stream
        self.path = url.path
        fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        buffer = [UInt8](repeating: 0, count: 1 << 20)
        stream.open()
        if let error = stream.streamError {
            throw DictionaryError.cannotOpen(path: url.path, reason: error.localizedDescription)
        }
    }

    deinit {
        stream.close()
    }

    /// Bytes of the last record read.
    var bytes: [UInt8] { record }

    /// Share of the file consumed so far, from 0 to 1.
    var progress: Double {
        fileSize > 0 ? min(1, Double(consumed) / Double(fileSize)) : 0
    }

    func withBytes<T>(_ body: (UnsafeBufferPointer<UInt8>) throws -> T) rethrows -> T {
        try record.withUnsafeBufferPointer(body)
    }

    /// Field ranges into `bytes` for the next record, or nil at the end of the file.
    func readRecord() throws -> [Range<Int>]? {
        record.removeAll(keepingCapacity: true)
        var fieldStarts: [Int] = [0]
        var quoted = false
        var afterQuote = false
        var hasContent = false
        while let byte = try readByte() {
            if quoted {
                if byte == 0x22 {
                    quoted = false
                    afterQuote = true
                } else {
                    record.append(byte)
                }
                continue
            }
            if afterQuote {
                afterQuote = false
                if byte == 0x22 {
                    record.append(byte)
                    quoted = true
                    continue
                }
            }
            switch byte {
            case 0x22 where record.count == fieldStarts[fieldStarts.count - 1]:
                quoted = true
                hasContent = true
            case 0x0A:
                if record.last == 0x0D { record.removeLast() }
                if hasContent || fieldStarts.count > 1 {
                    return ranges(fieldStarts)
                }
                record.removeAll(keepingCapacity: true)
            case 0x2C:
                fieldStarts.append(record.count)
            default:
                record.append(byte)
                hasContent = true
            }
        }
        guard hasContent || fieldStarts.count > 1 else { return nil }
        if record.last == 0x0D { record.removeLast() }
        return ranges(fieldStarts)
    }

    private func ranges(_ fieldStarts: [Int]) -> [Range<Int>] {
        fieldStarts.indices.map { index in
            let lower = fieldStarts[index]
            let upper = index + 1 < fieldStarts.count ? fieldStarts[index + 1] : record.count
            return lower..<max(lower, upper)
        }
    }

    @inline(__always)
    private func readByte() throws -> UInt8? {
        if start == end, try !fill() { return nil }
        let byte = buffer[start]
        start += 1
        consumed += 1
        return byte
    }

    private func fill() throws -> Bool {
        while true {
            start = 0
            end = 0
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                end = count
                if firstChunk {
                    firstChunk = false
                    if count >= 3, buffer[0] == 0xEF, buffer[1] == 0xBB, buffer[2] == 0xBF { start = 3 }
                }
                return true
            }
            if count == 0 { return false }
            if let error = stream.streamError { throw DictionaryError.cannotOpen(path: path, reason: error.localizedDescription) }
            return false
        }
    }
}
