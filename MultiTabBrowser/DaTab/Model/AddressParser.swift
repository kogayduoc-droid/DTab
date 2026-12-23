import Foundation

/// Biến nội dung gõ vào thanh địa chỉ thành URL, hoặc thành một lượt tìm kiếm Google.
enum AddressParser {
    static func url(from input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let lowercased = text.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            if let url = URL(string: text), url.host?.isEmpty == false { return url }
            return searchURL(for: text)
        }
        if let url = addressWithoutScheme(text) { return url }
        return searchURL(for: text)
    }

    private static func addressWithoutScheme(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace), !text.contains("@"),
              let candidate = URLComponents(string: "https://" + text),
              let host = candidate.host, !host.isEmpty else { return nil }

        // Máy trong mạng nội bộ hiếm khi có HTTPS.
        if host == "localhost" || isIPv4(host) {
            return URL(string: "http://" + text)
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }),
              let topLevel = labels.last, topLevel.count >= 2,
              !topLevel.allSatisfy(\.isNumber) else { return nil }
        return candidate.url
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    private static func searchURL(for text: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: text)]
        // URLComponents để nguyên dấu "+", mà máy chủ lại hiểu đó là khoảng trắng.
        let query = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = query
        return components?.url
    }
}
