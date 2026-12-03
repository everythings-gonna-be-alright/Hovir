import Compression
import Foundation

/// Unpacks a .gz file (tinyasr ships its models gzipped) to another file, streaming: a 32 MB download becomes a
/// 38 MB model without either being in memory at once. Apple's Compression reads the raw DEFLATE stream; the gzip
/// header around it is skipped here.
enum Gunzip {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    static func file(_ source: URL, to destination: URL) throws {
        let input = try Data(contentsOf: source, options: .alwaysMapped)
        let start = try deflateStart(input)
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let out = try FileHandle(forWritingTo: destination)
        defer { try? out.close() }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw Failure(reason: "can't start decompression")
        }
        defer { compression_stream_destroy(stream) }

        let chunk = 1 << 20
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { buffer.deallocate() }
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let base = raw.bindMemory(to: UInt8.self).baseAddress!
            stream.pointee.src_ptr = base.advanced(by: start)
            stream.pointee.src_size = input.count - start
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = chunk
                let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunk - stream.pointee.dst_size
                if produced > 0 { try out.write(contentsOf: Data(bytesNoCopy: buffer, count: produced, deallocator: .none)) }
                switch status {
                case COMPRESSION_STATUS_OK: continue
                case COMPRESSION_STATUS_END: return
                default: throw Failure(reason: "the download is damaged")
                }
            }
        }
    }

    /// Where the DEFLATE data begins: after the gzip header (RFC 1952) and its optional fields.
    private static func deflateStart(_ d: Data) throws -> Int {
        guard d.count > 18, d[d.startIndex] == 0x1f, d[d.startIndex + 1] == 0x8b, d[d.startIndex + 2] == 8 else {
            throw Failure(reason: "not a gzip file")
        }
        let b = { (i: Int) in Int(d[d.startIndex + i]) }
        let flags = b(3)
        var i = 10
        if flags & 0x04 != 0 { i += 2 + b(i) + (b(i + 1) << 8) }      // FEXTRA
        if flags & 0x08 != 0 { while i < d.count, b(i) != 0 { i += 1 }; i += 1 }  // FNAME
        if flags & 0x10 != 0 { while i < d.count, b(i) != 0 { i += 1 }; i += 1 }  // FCOMMENT
        if flags & 0x02 != 0 { i += 2 }                                   // FHCRC
        guard i < d.count else { throw Failure(reason: "not a gzip file") }
        return i
    }
}
