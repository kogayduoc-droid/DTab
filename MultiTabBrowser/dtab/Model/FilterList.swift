import Foundation

/// Chuyển danh sách lọc kiểu Adblock Plus (EasyList, ABPVN…) sang luật chặn nội dung của WebKit.
/// Luật nào WebKit không diễn đạt được thì bỏ qua, thà sót còn hơn chặn nhầm.
enum FilterList {
    /// iOS từ chối danh sách dài hơn 150.000 luật.
    static let ruleLimit = 149_000

    static func webKitRules(from text: String) -> (json: String, count: Int)? {
        var simpleSelectors: [String] = []
        var genericHides: [[String: Any]] = []
        var hideExceptions: [String: [String]] = [:]
        var hideOffSites: [[String: Any]] = []
        var specificHides: [[String: Any]] = []
        var blocks: [[String: Any]] = []
        var exceptions: [[String: Any]] = []

        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        for line in lines {
            guard let range = line.range(of: "#@#") else { continue }
            let domains = plainDomains(String(line[..<range.lowerBound]).split(separator: ","))
            if !domains.isEmpty { hideExceptions[String(line[range.upperBound...]), default: []] += domains }
        }

        for line in lines where !line.isEmpty && !line.hasPrefix("!") && !line.hasPrefix("[") {
            if line.contains("#@#") || line.contains("#?#") || line.contains("#$#") || line.contains("#%#") {
                continue
            }
            if let range = line.range(of: "##") {
                let selector = String(line[range.upperBound...])
                let domains = String(line[..<range.lowerBound])
                guard isPlainCSS(selector) else { continue }
                if domains.isEmpty {
                    if let excluded = hideExceptions[selector] {
                        genericHides.append(hide(selector, ["unless-domain": excluded.map { "*" + $0 }]))
                    } else if selector.range(of: "^[#.][A-Za-z0-9_-]+$", options: .regularExpression) != nil {
                        simpleSelectors.append(selector)
                    } else {
                        genericHides.append(hide(selector, [:]))
                    }
                } else if let condition = domainCondition(domains, separator: ",") {
                    specificHides.append(hide(selector, condition))
                }
                continue
            }
            guard let rule = NetworkRule(line) else { continue }
            if rule.disablesHiding {
                hideOffSites.append(rule.webKit)
            } else if rule.isException {
                exceptions.append(rule.webKit)
            } else {
                blocks.append(rule.webKit)
            }
        }

        // Gộp các lớp CSS đơn giản cho nhẹ.
        let grouped = stride(from: 0, to: simpleSelectors.count, by: 100).map { start in
            hide(simpleSelectors[start..<min(start + 100, simpleSelectors.count)].joined(separator: ","), [:])
        }

        // Ngoại lệ huỷ mọi luật đứng trước nó, nên thứ tự ở đây quan trọng.
        let head = grouped + genericHides + hideOffSites + specificHides
        let room = max(0, ruleLimit - head.count - exceptions.count)
        let rules = head + blocks.prefix(room) + exceptions
        guard !rules.isEmpty, rules.count <= ruleLimit,
              let data = try? JSONSerialization.data(withJSONObject: rules) else { return nil }
        return (String(decoding: data, as: UTF8.self), rules.count)
    }

    private static func hide(_ selector: String, _ condition: [String: Any]) -> [String: Any] {
        [
            "trigger": ["url-filter": ".*"].merging(condition) { $1 } as [String: Any],
            "action": ["type": "css-display-none", "selector": selector],
        ]
    }

    /// Loại các cú pháp mở rộng của từng trình chặn, WebKit không hiểu.
    private static func isPlainCSS(_ selector: String) -> Bool {
        let extended = [
            ":-abp-", ":has-text(", ":contains(", ":matches-", ":xpath(", ":upward(", ":style(", ":remove(",
            ":min-text-length(", ":watch-attr(", ":nth-ancestor(", ":others(", ":if(", ":if-not(", "+js(", "^",
        ]
        return !selector.isEmpty && !selector.contains("{") && selector.allSatisfy(\.isASCII)
            && !extended.contains { $0 == "^" ? selector.hasPrefix($0) : selector.contains($0) }
    }

    /// WebKit chỉ nhận tên miền ASCII viết thường và không có ký tự đại diện.
    static func plainDomains<S: StringProtocol>(_ names: [S]) -> [String] {
        names.map { $0.lowercased() }.filter { name in
            !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        }
    }

    /// nil khi điều kiện không diễn đạt được, tức là phải bỏ cả luật.
    static func domainCondition(_ text: String, separator: Character) -> [String: Any]? {
        let names = text.split(separator: separator)
        let excluded = names.filter { $0.hasPrefix("~") }.map { $0.dropFirst() }
        let included = names.filter { !$0.hasPrefix("~") }
        if !included.isEmpty && !excluded.isEmpty { return nil }
        let domains = plainDomains(included.isEmpty ? excluded.map(String.init) : included.map(String.init))
        // Bỏ sót một miền trong danh sách loại trừ sẽ thành chặn nhầm trên miền đó.
        if domains.isEmpty || (included.isEmpty && domains.count != excluded.count) { return nil }
        return [included.isEmpty ? "unless-domain" : "if-domain": domains.map { "*" + $0 }]
    }
}

/// Một luật mạng, ví dụ `||quangcao.vn^$third-party` hoặc `@@||trang.vn/ads.js$script`.
private struct NetworkRule {
    let isException: Bool
    private(set) var disablesHiding = false
    private var trigger: [String: Any] = [:]

    private static let types: [String: [String]] = [
        "script": ["script"], "image": ["image", "svg-document"], "stylesheet": ["style-sheet"],
        "font": ["font"], "media": ["media"], "xmlhttprequest": ["fetch", "raw"],
        "websocket": ["websocket"], "ping": ["ping"], "other": ["other"], "object": ["other"],
    ]
    /// Mọi thứ trừ chính trang đang mở: bấm vào liên kết thì không bao giờ bị chặn.
    private static let subresources = [
        "image", "svg-document", "style-sheet", "script", "font", "media", "fetch", "raw", "websocket", "ping", "other",
    ]

    var webKit: [String: Any] {
        ["trigger": trigger, "action": ["type": isException || disablesHiding ? "ignore-previous-rules" : "block"]]
    }

    init?(_ line: String) {
        isException = line.hasPrefix("@@")
        var pattern = isException ? String(line.dropFirst(2)) : line
        var options: [Substring] = []
        if let dollar = pattern.lastIndex(of: "$") {
            let tail = pattern[pattern.index(after: dollar)...]
            if tail.range(of: "^[~A-Za-z0-9_=|.,*-]+$", options: .regularExpression) != nil {
                options = tail.split(separator: ",")
                pattern = String(pattern[..<dollar])
            }
        }

        var included: [String] = []
        var excluded: [String] = []
        var isThirdParty: Bool?
        var isSubdocument = false
        var isWholePage = false
        for option in options {
            let isNegated = option.hasPrefix("~")
            let name = String(isNegated ? option.dropFirst() : option).lowercased()
            if let types = Self.types[name] {
                if isNegated { excluded += types } else { included += types }
            } else if name == "third-party" || name == "3p" {
                isThirdParty = !isNegated
            } else if name == "subdocument" {
                if !isNegated { isSubdocument = true }
            } else if name.hasPrefix("domain=") {
                guard let condition = FilterList.domainCondition(String(name.dropFirst(7)), separator: "|") else {
                    return nil
                }
                trigger.merge(condition) { $1 }
            } else if name == "match-case" {
                trigger["url-filter-is-case-sensitive"] = true
            } else if isException, !isNegated, ["elemhide", "generichide", "ghide", "ehide"].contains(name) {
                disablesHiding = true
            } else if isException, !isNegated, name == "document" {
                isWholePage = true
            } else {
                return nil
            }
        }

        if disablesHiding || isWholePage {
            // Ngoại lệ cho cả trang: chỉ hiểu dạng `||tên-miền^`.
            guard pattern.hasPrefix("||") else { return nil }
            let host = pattern.dropFirst(2).prefix { $0 != "^" && $0 != "/" }
            let domains = FilterList.plainDomains([host])
            guard !domains.isEmpty else { return nil }
            trigger = ["url-filter": ".*", "if-domain": domains.map { "*" + $0 }]
            return
        }

        guard let filter = Self.regularExpression(for: pattern) else { return nil }
        if filter == ".*" && trigger["if-domain"] == nil { return nil }
        trigger["url-filter"] = filter
        if let isThirdParty { trigger["load-type"] = [isThirdParty ? "third-party" : "first-party"] }

        if isSubdocument {
            // WebKit không gộp được khung con với loại khác trong cùng một luật.
            guard included.isEmpty else { return nil }
            trigger["resource-type"] = ["document"]
            trigger["load-context"] = ["child-frame"]
        } else if !included.isEmpty {
            trigger["resource-type"] = included
        } else if isThirdParty != true || !excluded.isEmpty {
            // Luật bên thứ ba thì để trống: trang chính luôn là bên thứ nhất nên không bị chặn,
            // còn khung quảng cáo thì có.
            trigger["resource-type"] = Self.subresources.filter { !excluded.contains($0) }
        }
    }

    private static func regularExpression(for text: String) -> String? {
        var pattern = Substring(text)
        guard pattern.allSatisfy(\.isASCII) else { return nil }
        if pattern.count > 1, pattern.hasPrefix("/"), pattern.hasSuffix("/") { return nil }

        var result = ""
        if pattern.hasPrefix("||") {
            result = "^[^:]+://+([^:/]+\\.)?"
            pattern = pattern.dropFirst(2)
        } else if pattern.hasPrefix("|") {
            result = "^"
            pattern = pattern.dropFirst()
        }
        let isAnchoredAtEnd = pattern.hasSuffix("|")
        if isAnchoredAtEnd { pattern = pattern.dropLast() }
        while pattern.hasSuffix("*") { pattern = pattern.dropLast() }
        while result.isEmpty && pattern.hasPrefix("*") { pattern = pattern.dropFirst() }
        if pattern.isEmpty { return result.isEmpty ? ".*" : nil }

        for character in pattern {
            switch character {
            case "*": result += ".*"
            case "^": result += "[^a-zA-Z0-9_.%-]"
            case ".", "+", "?", "(", ")", "[", "]", "{", "}", "|", "\\", "$": result += "\\" + String(character)
            default: result.append(character)
            }
        }
        return isAnchoredAtEnd ? result + "$" : result
    }
}
