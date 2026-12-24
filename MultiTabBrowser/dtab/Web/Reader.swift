import Foundation
import WebKit

/// Bài viết đã tách khỏi menu, quảng cáo và khung bên.
struct ReaderArticle: Decodable, Identifiable {
    let title: String?
    let byline: String?
    let siteName: String?
    let content: String
    let dir: String?

    var id: String { content }

    @MainActor
    static func extract(from webView: WKWebView, completion: @escaping (ReaderArticle?) -> Void) {
        guard let file = Bundle.main.url(forResource: "Readability", withExtension: "txt"),
              let library = try? String(contentsOf: file, encoding: .utf8) else { return completion(nil) }
        let source = "(() => {" + library + """

          const article = new Readability(document.cloneNode(true)).parse();
          return article?.content && article.length > 200 ? JSON.stringify(article) : null;
        })()
        """
        webView.__evaluateJavaScript(source, inFrame: nil, in: .defaultClient) { value, _ in
            completion((value as? String).flatMap {
                try? JSONDecoder().decode(ReaderArticle.self, from: Data($0.utf8))
            })
        }
    }

    func html(textSize: Int) -> String {
        let details = [byline, siteName].compactMap { $0 }.filter { !$0.isEmpty }.map(Self.escape)
        return """
        <!doctype html><html dir="\(dir == "rtl" ? "rtl" : "ltr")"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          :root { color-scheme: light dark; }
          body { font: \(textSize)px/1.65 ui-serif, Georgia, serif; margin: 0 auto; padding: 24px 20px 60px;
                 max-width: 42em; background: Canvas; color: CanvasText; overflow-wrap: break-word; }
          h1 { font-size: 1.6em; line-height: 1.25; margin: 0 0 .4em; }
          .details { font: .8em -apple-system; opacity: .65; margin-bottom: 1.6em; }
          img, video, figure, iframe { max-width: 100% !important; height: auto; margin-inline: 0; border-radius: 6px; }
          figcaption { font-size: .8em; opacity: .7; }
          a { color: LinkText; }
          pre { overflow-x: auto; font-size: .8em; }
          table { display: block; overflow-x: auto; }
          blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid color-mix(in srgb, CanvasText 30%, Canvas); }
        </style></head><body>
        <h1>\(Self.escape(title ?? ""))</h1><div class="details">\(details.joined(separator: " · "))</div>
        \(content)</body></html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
