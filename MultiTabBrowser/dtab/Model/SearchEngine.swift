import Foundation

enum SearchEngine: String, Codable, CaseIterable, Identifiable {
    case google, duckDuckGo, bing, brave, kagi, cocCoc

    var id: String { rawValue }

    var name: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .brave: return "Brave"
        case .kagi: return "Kagi"
        case .cocCoc: return "Cốc Cốc"
        }
    }

    private var endpoint: (address: String, parameter: String) {
        switch self {
        case .google: return ("https://www.google.com/search", "q")
        case .duckDuckGo: return ("https://duckduckgo.com/", "q")
        case .bing: return ("https://www.bing.com/search", "q")
        case .brave: return ("https://search.brave.com/search", "q")
        case .kagi: return ("https://kagi.com/search", "q")
        case .cocCoc: return ("https://coccoc.com/search", "query")
        }
    }

    func url(for text: String) -> URL? {
        var components = URLComponents(string: endpoint.address)
        components?.queryItems = [URLQueryItem(name: endpoint.parameter, value: text)]
        // URLComponents để nguyên dấu "+", mà máy chủ lại hiểu đó là khoảng trắng.
        let query = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = query
        return components?.url
    }
}
