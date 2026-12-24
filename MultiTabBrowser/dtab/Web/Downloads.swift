import Combine
import Foundation
import WebKit

/// Tệp đã tải, nằm trong thư mục dtab của app Tệp.
@MainActor
final class Downloads: NSObject, ObservableObject {
    struct Item: Identifiable {
        enum State: Equatable { case running, finished, failed(String) }

        let id: ObjectIdentifier
        var name: String
        var file: URL
        var progress = 0.0
        var state = State.running
    }

    static let shared = Downloads()

    @Published private(set) var items: [Item] = []
    /// Giữ lượt tải sống tới khi xong; `source` là trang bắt đầu tải.
    private var active: [ObjectIdentifier: (download: WKDownload, source: WKWebView, progress: AnyCancellable)] = [:]

    func start(_ download: WKDownload, from webView: WKWebView) {
        let id = ObjectIdentifier(download)
        download.delegate = self
        let progress = download.progress.publisher(for: \.fractionCompleted)
            .throttle(for: .milliseconds(200), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] value in self?.change(id) { $0.progress = value } }
        active[id] = (download, webView, progress)
    }

    func cancel(_ item: Item) {
        guard let download = active[item.id]?.download else { return }
        active[item.id] = nil
        change(item.id) { $0.state = .failed("Đã huỷ") }
        download.cancel { _ in }
    }

    func remove(_ item: Item) {
        cancel(item)
        try? FileManager.default.removeItem(at: item.file)
        items.removeAll { $0.id == item.id }
    }

    private func change(_ id: ObjectIdentifier, _ body: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id && $0.state == .running }) else { return }
        body(&items[index])
    }

    /// "bai.pdf" đã có thì thành "bai 2.pdf". WebKit không chịu ghi đè.
    static func freeFile(named name: String, in folder: URL) -> URL {
        let safe = (name as NSString).lastPathComponent as NSString
        var file = folder.appendingPathComponent(safe as String)
        var number = 2
        while FileManager.default.fileExists(atPath: file.path) {
            let suffix = safe.pathExtension.isEmpty ? "" : "." + safe.pathExtension
            file = folder.appendingPathComponent("\(safe.deletingPathExtension) \(number)\(suffix)")
            number += 1
        }
        return file
    }
}

extension Downloads: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
    ) {
        let file = Self.freeFile(named: suggestedFilename, in: .documentsDirectory)
        // Hai lượt tải có thể trùng địa chỉ ô nhớ của lượt đã xong từ trước.
        items.removeAll { $0.id == ObjectIdentifier(download) }
        items.insert(Item(id: ObjectIdentifier(download), name: file.lastPathComponent, file: file), at: 0)
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let id = ObjectIdentifier(download)
        guard let source = active.removeValue(forKey: id)?.source,
              let item = items.first(where: { $0.id == id }) else { return }
        change(id) { $0.progress = 1; $0.state = .finished }
        if #available(iOS 18.4, *), ["xpi", "crx"].contains(item.file.pathExtension.lowercased()) {
            Task { await ExtensionHost.shared.install(from: item.file, over: source) }
        } else {
            Dialogs.shared.share(item.file, from: source)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let id = ObjectIdentifier(download)
        guard let source = active.removeValue(forKey: id)?.source else { return }
        change(id) { $0.state = .failed(error.localizedDescription) }
        Dialogs.shared.alert(title: "Không tải được tệp", message: error.localizedDescription, from: source) {}
    }
}
