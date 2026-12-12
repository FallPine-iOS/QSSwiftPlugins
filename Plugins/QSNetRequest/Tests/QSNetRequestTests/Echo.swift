struct Echo: Decodable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: String
}
