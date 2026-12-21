import Foundation

public struct QSApiConfig: Sendable, Equatable {
    public init(api: String, parameterNameModel: QSApiParameterNameModel, ignoreFailedEventCodes: Set<String> = []) {
        self.api = api
        self.parameterNameModel = parameterNameModel
        self.ignoreFailedEventCodes = ignoreFailedEventCodes
    }

    func validate() throws {
        guard let url = URL(string: api), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host?.isEmpty == false else {
            throw QSEventAnalyticsError.invalidURL
        }
        try parameterNameModel.validate()
    }

    public let api: String
    public let parameterNameModel: QSApiParameterNameModel
    public let ignoreFailedEventCodes: Set<String>
}
