import Foundation
import Alamofire
import UniformTypeIdentifiers

extension NetRequest {
    /// Custom Funcs

    /// 使用 multipart/form-data POST 上传字段和文件。文件 URL 由 Alamofire 按需读取。
    public static func upload(
        url: String,
        files: [NetUploadFile],
        fields: [String: String] = [:],
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil,
        onProgress: ProgressHandler? = nil
    ) async throws -> NetResponse<Data> {
        try await perform(url: url, method: .post, headers: headers, timeout: timeout, isTransfer: true) { request in
            guard !files.isEmpty || !fields.isEmpty else { throw NetRequestError.invalidParameters }
            let form = MultipartFormData()
            for (name, value) in fields {
                try validatePart(values: [name])
                form.append(Data(value.utf8), withName: name)
            }
            for file in files {
                switch file {
                case let .file(name, url, fileName, mimeType):
                    let filename = fileName ?? url.lastPathComponent
                    let mime = mimeType ?? UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    try validatePart(values: [name, filename, mime])
                    form.append(url, withName: name, fileName: filename, mimeType: mime)
                case let .data(name, data, fileName, mimeType):
                    try validatePart(values: [name, fileName, mimeType])
                    form.append(data, withName: name, fileName: fileName, mimeType: mimeType)
                }
            }
            let upload = session.upload(multipartFormData: form, with: request)
            if let onProgress {
                upload.uploadProgress(queue: .main) { progress in
                    MainActor.assumeIsolated { onProgress(progress.fractionCompleted) }
                }
            }
            return try await receive(request: upload)
        }
    }

    private static func validatePart(values: [String]) throws {
        guard values.allSatisfy({ !$0.isEmpty && $0.rangeOfCharacter(from: CharacterSet(charactersIn: "\r\n\"")) == nil }) else {
            throw NetRequestError.invalidParameters
        }
    }
}
