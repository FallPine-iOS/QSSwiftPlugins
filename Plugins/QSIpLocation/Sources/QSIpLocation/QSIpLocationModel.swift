import Darwin
import Foundation

/// 各服务共用的位置模型。查询和缓存读取时校验 IP，单独编解码时允许字段缺失。
public struct QSIpLocationModel: Codable, Sendable {
    /// System Funcs

    public init(
        ip: String? = nil, countryName: String? = nil, countryCode: String? = nil,
        regionName: String? = nil, regionCode: String? = nil, cityName: String? = nil,
        cityCode: String? = nil, timezone: String? = nil, lat: Double? = nil, lon: Double? = nil
    ) {
        self.ip = ip
        self.countryName = countryName
        self.countryCode = countryCode
        self.regionName = regionName
        self.regionCode = regionCode
        self.cityName = cityName
        self.cityCode = cityCode
        self.timezone = timezone
        self.lat = lat
        self.lon = lon
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)

        func text(keys: [CodingKeys]) -> String? {
            for key in keys {
                if let value = try? values.decode(String.self, forKey: key) {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                } else if let value = try? values.decode(Int64.self, forKey: key) {
                    return String(value)
                } else if let value = try? values.decode(Double.self, forKey: key), value.isFinite {
                    return String(value)
                }
            }
            return nil
        }

        func coordinate(keys: [CodingKeys]) -> Double? {
            for key in keys {
                if let number = try? values.decode(Double.self, forKey: key), number.isFinite {
                    return number
                }
                if let string = try? values.decode(String.self, forKey: key),
                   let number = Self.coordinate(text: string) {
                    return number
                }
            }
            return nil
        }

        ip = text(keys: [.query, .ip, .ipAddress, .clientIp])
        // 不同服务的 country 可能是全名或两位代码，旧缓存也可能把同一个值写进两个字段。
        let names: [CodingKeys] = [.country_name, .countryName, .country]
        let codes: [CodingKeys] = [.countryCode, .country_code, .countryCodeAlpha2]
        let nameValues = names.compactMap { text(keys: [$0]) }
        let codeValues = codes.compactMap { text(keys: [$0]) }
        let code = (codeValues + nameValues).first(where: Self.isRegionCode)?.uppercased()
        countryCode = code
        countryName = nameValues.first {
            !Self.isTwoLetterCode($0) && $0.contains(where: \.isLetter)
        } ?? code.flatMap { Locale(identifier: "en_US").localizedString(forRegionCode: $0) }
        regionName = text(keys: [.regionName, .region_name, .region, .subdivision_1_name])
        regionCode = text(keys: [.region_code, .regionCode, .region])
        cityName = text(keys: [.city, .cityName])
        cityCode = text(keys: [.cityCode, .city_code])
        timezone = text(keys: [.timezone, .timeZone, .time_zone])

        // 保留空分量。只要 loc 恰好包含两项，就覆盖单独的经纬度字段。
        if let parts = text(keys: [.loc])?.components(separatedBy: ","), parts.count == 2 {
            lat = Self.coordinate(text: parts[0])
            lon = Self.coordinate(text: parts[1])
        } else {
            lat = coordinate(keys: [.lat, .latitude])
            lon = coordinate(keys: [.lon, .longitude])
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(ip, forKey: .ip)
        try values.encode(countryName, forKey: .countryName)
        try values.encode(countryCode, forKey: .countryCode)
        try values.encode(regionName, forKey: .regionName)
        try values.encode(regionCode, forKey: .regionCode)
        try values.encode(cityName, forKey: .cityName)
        try values.encode(cityCode, forKey: .cityCode)
        try values.encode(timezone, forKey: .timezone)
        try values.encode(lat, forKey: .lat)
        try values.encode(lon, forKey: .lon)
    }

    /// Custom Funcs

    static func validated(data: Data) -> Self? {
        guard let model = try? JSONDecoder().decode(Self.self, from: data),
              let ip = model.ip, !ip.utf8.contains(0), !ip.contains("%") else { return nil }
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        let valid = ip.withCString {
            inet_pton(AF_INET, $0, &ipv4) == 1 || inet_pton(AF_INET6, $0, &ipv6) == 1
        }
        return valid ? model : nil
    }

    private static func isTwoLetterCode(_ value: String) -> Bool {
        value.utf8.count == 2 && value.allSatisfy { $0.isASCII && $0.isLetter }
    }

    private static func isRegionCode(_ value: String) -> Bool {
        isTwoLetterCode(value) && regionCodes.contains(value.uppercased())
    }

    private static func coordinate(text: String) -> Double? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.lowercased().contains("x"), let number = Double(value), number.isFinite else { return nil }
        return number
    }

    /// Properties

    private static let regionCodes = Set(CFLocaleCopyISOCountryCodes() as? [String] ?? [])

    public let ip: String?
    public let countryName: String?
    public let countryCode: String?
    public let regionName: String?
    public let regionCode: String?
    public let cityName: String?
    public let cityCode: String?
    public let timezone: String?
    public let lat: Double?
    public let lon: Double?

    private enum CodingKeys: String, CodingKey {
        case ip, query, ipAddress, clientIp
        case country, countryName, country_name, countryCode, country_code, countryCodeAlpha2
        case region, regionName, region_name, subdivision_1_name, regionCode, region_code
        case city, cityName, cityCode, city_code
        case timezone, timeZone, time_zone
        case lat, latitude, lon, longitude, loc
    }
}
