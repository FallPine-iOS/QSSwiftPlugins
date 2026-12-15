import XCTest
@testable import QSIpLocation

final class QSIpLocationModelTests: XCTestCase {
    /// Custom Funcs

    func testProviderFieldsAndCanonicalRoundTrip() throws {
        let fixtures = [
            #"{"ipAddress":"8.8.8.8","countryCode":"US","cityName":"City","latitude":"1","longitude":2}"#,
            #"{"ip":"8.8.8.8","country":"US","city":"City","loc":"1,2"}"#,
            #"{"clientIp":"8.8.8.8","countryCodeAlpha2":"US","city":"City","latitude":1,"longitude":2}"#,
            #"{"ip":"8.8.8.8","country_code":"US","city":"City","latitude":1,"longitude":2}"#,
            #"{"query":"8.8.8.8","countryCode":"US","city":"City","lat":1,"lon":2}"#
        ]
        for fixture in fixtures {
            let model = try XCTUnwrap(QSIpLocationModel.validated(data: Data(fixture.utf8)))
            XCTAssertEqual(model.ip, "8.8.8.8")
            XCTAssertEqual(model.countryName, "United States")
            XCTAssertEqual(model.countryCode, "US")
            XCTAssertEqual(model.cityName, "City")
            XCTAssertEqual(model.lat, 1)
            XCTAssertEqual(model.lon, 2)
            let data = try JSONEncoder().encode(model)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(object.keys), [
                "ip", "countryName", "countryCode", "regionName", "regionCode",
                "cityName", "cityCode", "timezone", "lat", "lon"
            ])
            XCTAssertTrue(object["regionName"] is NSNull)
            let restored = try XCTUnwrap(QSIpLocationModel.validated(data: data))
            XCTAssertEqual(restored.ip, model.ip)
            XCTAssertEqual(restored.lon, model.lon)
        }
    }

    func testCountryFallbackDistinguishesNameAndCode() throws {
        let code = try decode(json: #"{"country":" us "}"#)
        XCTAssertEqual(code.countryName, "United States")
        XCTAssertEqual(code.countryCode, "US")

        let name = try decode(json: #"{"country":"United States"}"#)
        XCTAssertEqual(name.countryName, "United States")
        XCTAssertNil(name.countryCode)

        let both = try decode(json: #"{"country":"United States","countryCode":"us"}"#)
        XCTAssertEqual(both.countryName, "United States")
        XCTAssertEqual(both.countryCode, "US")

        let localized = try decode(json: #"{"countryName":"中国","countryCode":"CN"}"#)
        XCTAssertEqual(localized.countryName, "中国")
        XCTAssertEqual(localized.countryCode, "CN")

        let explicit = try decode(json: #"{"countryName":"Given name","country":"US"}"#)
        XCTAssertEqual(explicit.countryName, "Given name")
        XCTAssertEqual(explicit.countryCode, "US")
    }

    func testCountryAliasesAndInvalidValues() throws {
        let shortName = try decode(json: #"{"country_name":"de"}"#)
        XCTAssertEqual(shortName.countryName, "Germany")
        XCTAssertEqual(shortName.countryCode, "DE")

        let mixed = try decode(json: #"{"countryCode":"USA","country_code":"jp","country":"Japan"}"#)
        XCTAssertEqual(mixed.countryName, "Japan")
        XCTAssertEqual(mixed.countryCode, "JP")

        for json in [#"{"country":"ZZ"}"#, #"{"countryCode":"invalid"}"#, #"{"country":"  "}"#, "{}"] {
            let model = try decode(json: json)
            XCTAssertNil(model.countryName)
            XCTAssertNil(model.countryCode)
        }
    }

    func testPriorityAndNormalization() throws {
        let model = try decode(json: #"""
        {
          "query": " 8.8.8.8\n", "ip": "1.1.1.1", "countryCode": " ", "country_code": "US",
          "country_name": "United States", "country": "other", "region": "fallback",
          "regionName": "California", "region_code": "CA", "city": " A ", "cityName": "B",
          "city_code": 12, "timeZone": " UTC ", "lat": 10, "lon": 20, "loc": "1.5, -2.5"
        }
        """#)
        XCTAssertEqual(model.ip, "8.8.8.8")
        XCTAssertEqual(model.countryName, "United States")
        XCTAssertEqual(model.countryCode, "US")
        XCTAssertEqual(model.regionName, "California")
        XCTAssertEqual(model.regionCode, "CA")
        XCTAssertEqual(model.cityName, "A")
        XCTAssertEqual(model.cityCode, "12")
        XCTAssertEqual(model.timezone, "UTC")
        XCTAssertEqual(model.lat, 1.5)
        XCTAssertEqual(model.lon, -2.5)
    }

    func testInvalidCoordinatesAndUnexpectedTypes() throws {
        let model = try decode(json: #"""
        {"ip":[],"country":{},"region":false,"cityCode":true,"lat":"NaN","lon":"Infinity"}
        """#)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(model)) as? [String: Any])
        XCTAssertTrue(object.values.allSatisfy { $0 is NSNull })
        let fallback = try decode(json: #"{"lat":true,"latitude":"1","lon":"0x1p4","longitude":2,"loc":"1,,3"}"#)
        XCTAssertEqual(fallback.lat, 1)
        XCTAssertEqual(fallback.lon, 2)
        let partial = try decode(json: #"{"lat":10,"lon":20,"loc":", -2.5"}"#)
        XCTAssertNil(partial.lat)
        XCTAssertEqual(partial.lon, -2.5)
    }

    func testOnlyPlainIPv4AndIPv6AreAcceptedForLookup() throws {
        for ip in ["8.8.8.8", "2001:db8::1", "::ffff:192.0.2.1"] {
            let data = try JSONEncoder().encode(QSIpLocationModel(ip: ip))
            XCTAssertEqual(QSIpLocationModel.validated(data: data)?.ip, ip)
        }
        for ip in ["", "invalid", "1.2.3", "256.1.1.1", "fe80::1%en0", "[::1]", "8.8.8.8\0suffix"] {
            let data = try JSONEncoder().encode(QSIpLocationModel(ip: ip))
            XCTAssertNil(QSIpLocationModel.validated(data: data))
        }
        XCTAssertNil(QSIpLocationModel.validated(data: Data(#"{"country":"US"}"#.utf8)))
    }

    private func decode(json: String) throws -> QSIpLocationModel {
        try JSONDecoder().decode(QSIpLocationModel.self, from: Data(json.utf8))
    }
}
