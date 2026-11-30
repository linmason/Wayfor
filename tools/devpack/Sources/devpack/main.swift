import Foundation

// devpack: development site packs. Run from the repo root.
//
//   swift run --package-path tools/devpack devpack build tools/devpack/oslo-dev.json SitePacks/oslo-dev
//   swift run --package-path tools/devpack devpack break SitePacks/oslo-dev SitePacks/broken
//   swift run --package-path tools/devpack devpack check SitePacks/oslo-dev

let usage = """
usage: devpack build <spec.json> <pack-folder>   route via OSM centrelines, write the pack, validate it
       devpack break <pack-folder> <out-folder>  write the five broken packs for AT1
       devpack check <pack-folder>               validate a pack and print its report
       devpack route <lat,lon> <lat,lon> …       print the walking path through the points (authoring aid)
"""

let args = CommandLine.arguments.dropFirst()
let cwd = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
func url(_ path: String) -> URL { URL(filePath: path, relativeTo: cwd).standardizedFileURL }

do {
    switch (args.first, args.count) {
    case ("build", 3):
        let spec = url(args[args.startIndex + 1])
        let cache = spec.deletingLastPathComponent().appending(path: ".cache")
        try await PackBuilder.build(specURL: spec, out: url(args[args.startIndex + 2]), cache: cache)
    case ("break", 3):
        try BrokenPacks.write(from: url(args[args.startIndex + 1]), to: url(args[args.startIndex + 2]))
    case ("route", let n) where n >= 3:
        let points = args.dropFirst().map { $0.split(separator: ",").compactMap { Double($0) } }
        try await PackBuilder.explore(points.map(\.latLon), cache: cwd.appending(path: "tools/devpack/.cache"))
    case ("check", 2):
        try PackBuilder.check(url(args[args.startIndex + 1]))
    default:
        print(usage)
        exit(2)
    }
} catch {
    print("error: \(error)")
    exit(1)
}
