import Foundation
import zlib

enum AnalyticsParcel {
    static let limit = 500
    static let interval: TimeInterval = 60 * 60

    private static let minimumCount = 20
    private static let maximumAge: Int64 = 7 * 24 * 60 * 60 * 1000
    private static let endpoint = "https://osmand.net/api/submit_analytics"

    static func isReady(count: Int64, oldest: Int64, now: Int64) -> Bool {
        count > limit || (count >= minimumCount && now - oldest > maximumAge)
    }

    static func request(events: [AnalyticsEvent], version: String, language: String, days: Int32, starts: Int32, aid: String) -> URLRequest? {
        guard let first = events.first, let last = events.last, !aid.isEmpty,
              var components = URLComponents(string: endpoint) else { return nil }
        let parameters = [
            "os": "ios",
            "startDate": String(first.date),
            "finishDate": String(last.date),
            "version": version,
            "lang": language,
            "nd": String(days),
            "ns": String(starts),
            "aid": aid
        ]
        components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        var payload: [String: Any] = parameters
        payload["schema"] = 2
        payload["sdk"] = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        payload["events"] = events.map { ["date": $0.date, "event": $0.text] as [String: Any] }
        guard let url = components.url, let json = try? JSONSerialization.data(withJSONObject: payload),
              let compressed = gzip(json) else { return nil }
        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"analytics.json.gz\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body.append(compressed)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("OsmAnd", forHTTPHeaderField: "User-Agent")
        request.httpBody = body
        return request
    }

    private static func gzip(_ data: Data) -> Data? {
        var stream = z_stream()
        guard z_deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, MAX_WBITS + 16, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { z_deflateEnd(&stream) }
        var output = Data(count: Int(z_deflateBound(&stream, UInt(data.count))))
        let result = data.withUnsafeBytes { input in
            output.withUnsafeMutableBytes { destination in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(destination.count)
                return z_deflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END else { return nil }
        output.count = Int(stream.total_out)
        return output
    }
}
