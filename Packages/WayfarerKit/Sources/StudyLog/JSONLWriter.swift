import Foundation

/// Appends log lines to one JSONL file through a serial queue, one `write` per line, so a line
/// is on disk as soon as it is written and lines never interleave.
///
/// On iOS the folder and the file use `.completeUntilFirstUserAuthentication`: the stricter default
/// would make writes fail while the phone is locked, which is exactly when lock and unlock events
/// matter (spec §7).
public final class JSONLWriter: @unchecked Sendable {
    public let url: URL
    private let queue: DispatchQueue
    // Touched only on `queue`.
    private var handle: FileHandle?
    private var lineCount = 0
    private var failureCount = 0
    private var lastError: String?

    public init(url: URL) throws {
        self.url = url
        queue = DispatchQueue(label: "wayfarer.jsonl.\(url.lastPathComponent)")
        let fm = FileManager.default
        let folder = url.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: JSONLWriter.protectionAttributes)
        if !fm.fileExists(atPath: url.path) {
            guard fm.createFile(atPath: url.path, contents: nil, attributes: JSONLWriter.protectionAttributes) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        handle = try FileHandle(forWritingTo: url)
        try handle?.seekToEnd()
    }

    deinit {
        try? handle?.close()
    }

    /// Queues one line. It returns at once; the write happens in order on the writer's queue.
    public func append(_ line: LogLine) {
        let data = Data((line.encoded + "\n").utf8)
        queue.async { self.write(data) }
    }

    /// Waits until every queued line is written.
    public func flush() {
        queue.sync {}
    }

    /// Lines written and writes that failed so far (after waiting for queued lines).
    public var stats: (lines: Int, failures: Int, lastError: String?) {
        queue.sync { (lineCount, failureCount, lastError) }
    }

    public func close() {
        queue.sync {
            try? handle?.close()
            handle = nil
        }
    }

    private func write(_ data: Data) {
        do {
            if handle == nil {
                handle = try FileHandle(forWritingTo: url)
                try handle?.seekToEnd()
            }
            try handle?.write(contentsOf: data)
            lineCount += 1
        } catch {
            failureCount += 1
            lastError = String(describing: error)
            // Reopen on the next write: the handle may be unusable after a protection change.
            try? handle?.close()
            handle = nil
        }
    }

    static var protectionAttributes: [FileAttributeKey: Any]? {
        #if os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
        return [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #else
        return nil
        #endif
    }
}
