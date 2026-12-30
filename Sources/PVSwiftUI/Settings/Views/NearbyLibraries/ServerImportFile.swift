import Foundation

/// A queue success may also mean an existing library record was reused.
enum ServerImportFile {
    enum Failure: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "The import finished, but the game file is unavailable in the local library."
        }
    }

    static func verify(_ url: URL?, outside stagingFolder: URL) throws {
        try Task.checkCancellation()
        guard let url, url.isFileURL else { throw Failure.unavailable }
        let file = url.resolvingSymlinksInPath().standardizedFileURL
        let staging = stagingFolder.resolvingSymlinksInPath().standardizedFileURL
        guard !file.pathComponents.starts(with: staging.pathComponents),
              FileManager.default.isReadableFile(atPath: file.path),
              let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw Failure.unavailable
        }
    }
}
