import Foundation
import Darwin
import Alamofire

extension NetRequest {
    /// 进度在主线程回调，取值为 0 到 1。
    public typealias ProgressHandler = @MainActor @Sendable (Double) -> Void

    /// Custom Funcs

    /// 下载到内存，适用于小文件。
    public static func download(
        url: String,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil,
        onProgress: ProgressHandler? = nil
    ) async throws -> NetResponse<Data> {
        try await perform(url: url, method: .get, headers: headers, timeout: timeout, isTransfer: true) { request in
            let download = session.request(request)
            if let onProgress {
                download.downloadProgress(queue: .main) { progress in
                    MainActor.assumeIsolated { onProgress(progress.fractionCompleted) }
                }
            }
            return try await receive(request: download)
        }
    }

    /// 下载到本地文件。仅在下载、状态码校验均成功后提交文件。
    public static func downloadFile(
        url: String,
        destination: URL,
        overwrite: Bool = false,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil,
        onProgress: ProgressHandler? = nil
    ) async throws -> NetResponse<URL> {
        try await perform(url: url, method: .get, headers: headers, timeout: timeout, isTransfer: true) { request in
            guard destination.isFileURL, !destination.hasDirectoryPath, !destination.path.contains("\0") else {
                throw NetRequestError.fileError(underlying: CocoaError(.fileWriteInvalidFileName))
            }
            if !overwrite, FileManager.default.fileExists(atPath: destination.path) {
                throw NetRequestError.fileAlreadyExists
            }
            let directory = destination.deletingLastPathComponent()
            let staging = directory.appendingPathComponent(".\(UUID().uuidString).part")
            let download = session.download(request, to: { _, _ in (staging, [.createIntermediateDirectories]) })
            if let onProgress {
                download.downloadProgress(queue: .main) { progress in
                    MainActor.assumeIsolated { onProgress(progress.fractionCompleted) }
                }
            }
            let result = await download.serializingDownloadedFileURL(automaticallyCancelling: true).response
            defer { try? FileManager.default.removeItem(at: staging) }
            let response = try validate(
                response: result.response, error: result.error,
                data: try? Data(contentsOf: staging, options: .mappedIfSafe)
            )
            // 临时文件和目标在同一目录。RENAME_EXCL 同时防止并发下载覆盖刚写入的同名文件。
            let flags = overwrite ? 0 : UInt32(RENAME_EXCL)
            guard renamex_np(staging.path, destination.path, flags) == 0 else {
                let code = errno
                if code == EEXIST { throw NetRequestError.fileAlreadyExists }
                let error = NSError(domain: NSPOSIXErrorDomain, code: Int(code))
                throw NetRequestError.fileError(underlying: error, statusCode: response.statusCode)
            }
            return NetResponse(value: destination, statusCode: response.statusCode, headers: response.headers.dictionary)
        }
    }
}
