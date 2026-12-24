import Foundation

extension URL {
    var isWebPage: Bool { scheme == "http" || scheme == "https" }

    /// Tên miền bỏ "www.", dùng làm khoá cho cài đặt riêng từng trang.
    var siteName: String? {
        guard let host = host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Bản dịch của trang qua Google Dịch.
    func translated(to language: String) -> URL? {
        guard isWebPage, let host, !host.hasSuffix(".translate.goog"),
              var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = "https"
        components.port = nil
        components.host = host
            .replacingOccurrences(of: "-", with: "--")
            .replacingOccurrences(of: ".", with: "-") + ".translate.goog"
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "_x_tr_sl", value: "auto"),
            URLQueryItem(name: "_x_tr_tl", value: language),
            URLQueryItem(name: "_x_tr_hl", value: language),
        ]
        return components.url
    }
}
