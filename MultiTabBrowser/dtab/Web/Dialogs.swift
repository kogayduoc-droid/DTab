import UIKit
import WebKit

/// Nhiều tab chạy song song có thể cùng bật hộp thoại, nên phải xếp hàng hiện từng cái.
/// WebKit bắt buộc mỗi completion được gọi đúng một lần, kể cả khi không hiện được gì.
@MainActor
final class Dialogs {
    static let shared = Dialogs()

    private struct Request {
        weak var webView: WKWebView?
        let make: (_ finished: @escaping () -> Void) -> UIViewController
        let cancel: () -> Void
    }

    private var queue: [Request] = []
    private var isPresenting = false

    func alert(title: String, message: String, from webView: WKWebView, completion: @escaping () -> Void) {
        enqueue(from: webView, cancel: completion) { finished in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion(); finished() })
            return alert
        }
    }

    func confirm(
        title: String, message: String, accept: String = "OK", from webView: WKWebView,
        completion: @escaping (Bool) -> Void
    ) {
        enqueue(from: webView, cancel: { completion(false) }) { finished in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completion(false); finished() })
            alert.addAction(UIAlertAction(title: accept, style: .default) { _ in completion(true); finished() })
            return alert
        }
    }

    func prompt(
        title: String, message: String, text: String?, from webView: WKWebView,
        completion: @escaping (String?) -> Void
    ) {
        enqueue(from: webView, cancel: { completion(nil) }) { finished in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addTextField { $0.text = text }
            alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completion(nil); finished() })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                completion(alert?.textFields?.first?.text ?? "")
                finished()
            })
            return alert
        }
    }

    /// Bảng chia sẻ của iOS, có sẵn mục "Lưu vào Tệp".
    func share(_ file: URL, from webView: WKWebView) {
        enqueue(from: webView, cancel: {}) { finished in
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            sheet.completionWithItemsHandler = { activity, completed, _, _ in
                // Chọn một mục rồi huỷ thì bảng chia sẻ vẫn còn mở.
                if completed || activity == nil { finished() }
            }
            return sheet
        }
    }

    /// Màn hình tự lo việc đóng, nên không xếp hàng.
    func present(_ controller: UIViewController, from webView: WKWebView) {
        guard !isPresenting, let presenter = topController(of: webView.window) else { return }
        anchor(controller, to: webView)
        presenter.present(controller, animated: true)
    }

    private func anchor(_ controller: UIViewController, to webView: WKWebView) {
        controller.popoverPresentationController?.sourceView = webView
        controller.popoverPresentationController?.sourceRect = CGRect(
            x: webView.bounds.midX, y: webView.bounds.midY, width: 1, height: 1
        )
    }

    private func enqueue(
        from webView: WKWebView, cancel: @escaping () -> Void,
        make: @escaping (@escaping () -> Void) -> UIViewController
    ) {
        queue.append(Request(webView: webView, make: make, cancel: cancel))
        presentNext()
    }

    private func presentNext() {
        guard !isPresenting, !queue.isEmpty else { return }
        let request = queue.removeFirst()
        guard let webView = request.webView, let presenter = topController(of: webView.window) else {
            request.cancel()
            presentNext()
            return
        }
        isPresenting = true
        let controller = request.make { [weak self] in
            // Đợi hộp thoại vừa rồi đóng hẳn.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self?.isPresenting = false
                self?.presentNext()
            }
        }
        anchor(controller, to: webView)
        presenter.present(controller, animated: true)
    }

    private func topController(of window: UIWindow?) -> UIViewController? {
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
