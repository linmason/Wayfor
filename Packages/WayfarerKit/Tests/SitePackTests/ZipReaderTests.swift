import Foundation
import Testing
import TestSupport
@testable import SitePack

/// Zips made by macOS's own tools, so the reader is checked against real archives.
struct ZipReaderTests {
    let tmp = FileManager.default.temporaryDirectory.appending(path: "zip-\(UUID().uuidString)")

    func run(_ tool: String, _ args: [String], in dir: URL) throws {
        let p = Process()
        p.executableURL = URL(filePath: tool)
        p.arguments = args
        p.currentDirectoryURL = dir
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }

    var osloDev: URL { Fixtures.repoRoot.appending(path: "SitePacks/oslo-dev") }

    @Test func finderStyleZipOfAFolderLoadsLikeTheFolder() throws {
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let zip = tmp.appending(path: "oslo-dev.zip")
        // ditto -c -k --keepParent is what Finder's Compress does, including __MACOSX-style metadata.
        try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", osloDev.path, zip.path], in: tmp)
        let files = try ZipReader.files(in: Data(contentsOf: zip))
        let folder = try SitePackLoader.readFiles(in: osloDev)
        #expect(files == folder)
        let (pack, report) = try SitePackLoader.load(zip: Data(contentsOf: zip))
        #expect(report.errors.isEmpty)
        #expect(pack?.sha256 == SitePackLoader.sha256(folder), "same files, same hash, however the pack arrives")
    }

    @Test func storedEntriesWithoutAFolderToo() throws {
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let zip = tmp.appending(path: "stored.zip")
        try run("/usr/bin/zip", ["-0", "-q", "-r", zip.path, "."], in: osloDev)
        let files = try ZipReader.files(in: Data(contentsOf: zip))
        #expect(Set(files.keys) == ["site.json", "practice.gpx", "route-A.gpx", "route-B.gpx"])
    }

    @Test func refusesDamagedOrUnsafeArchives() throws {
        #expect(throws: ZipReader.ZipError.self) { try ZipReader.files(in: Data("not a zip".utf8)) }
        #expect(throws: ZipReader.ZipError.self) { try ZipReader.safePath("../etc/passwd") }
        #expect(throws: ZipReader.ZipError.self) { try ZipReader.safePath("/abs") }
        #expect(try ZipReader.safePath("a//b/c.gpx") == "a/b/c.gpx")
    }

    @Test func crcMatchesTheStandardCheckValue() {
        #expect(ZipReader.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
    }
}
