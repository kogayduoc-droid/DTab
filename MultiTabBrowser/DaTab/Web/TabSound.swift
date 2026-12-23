import WebKit

/// Tắt/bật tiếng cả tab. WKWebView không có API công khai cho việc này,
/// nên ta đặt `muted` lên các thẻ video/audio trong trang và mọi iframe.
@MainActor
final class TabSound: NSObject {
    private weak var webView: WKWebView?
    private let controller: WKUserContentController
    private var frames: [WKFrameInfo] = []

    init(webView: WKWebView, controller: WKUserContentController) {
        self.webView = webView
        self.controller = controller
        super.init()
        controller.add(WeakHandler(self), name: "daTabFrame")
        installScript(muted: false)
    }

    func setMuted(_ muted: Bool) {
        installScript(muted: muted)
        // Gọi từ app được WebKit coi là thao tác của người dùng, nên bật tiếng lại không làm video dừng.
        for frame in frames {
            webView?.evaluateJavaScript(
                "window.__daTabSetMuted?.(\(muted))", in: frame, in: .page, completionHandler: nil
            )
        }
    }

    /// Trang và iframe tải sau này sẽ nhận trạng thái ngay từ đầu.
    private func installScript(muted: Bool) {
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(
            source: Self.source.replacingOccurrences(of: "INITIAL", with: "\(muted)"),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
    }

    fileprivate func register(_ frame: WKFrameInfo) {
        if frame.isMainFrame { frames.removeAll() }
        frames.append(frame)
    }

    private static let source = """
    (() => {
      if (window.__daTabSetMuted) return;
      let muted = INITIAL;
      const known = new Set();      // WeakRef tới các thẻ đã phát, kể cả thẻ không nằm trong DOM
      const seen = new WeakSet();
      const mutedByUs = new WeakSet();

      const apply = (media) => {
        if (!seen.has(media)) { seen.add(media); known.add(new WeakRef(media)); }
        if (muted && !media.muted) {
          mutedByUs.add(media);
          media.muted = true;
        } else if (!muted && mutedByUs.has(media)) {
          mutedByUs.delete(media);
          media.muted = false;
        }
      };

      const play = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function (...args) {
        apply(this);
        return play.apply(this, args);
      };
      for (const type of ['play', 'volumechange']) {
        document.addEventListener(type, (event) => {
          if (event.target instanceof HTMLMediaElement) apply(event.target);
        }, true);
      }

      Object.defineProperty(window, '__daTabSetMuted', { value: (value) => {
        muted = value;
        document.querySelectorAll('video, audio').forEach(apply);
        for (const ref of known) {
          const media = ref.deref();
          if (media) apply(media); else known.delete(ref);
        }
      }});
      window.webkit.messageHandlers.daTabFrame.postMessage(null);
    })();
    """

    /// WKUserContentController giữ chặt handler, nên cần lớp đệm để tab được giải phóng.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        private weak var owner: TabSound?
        init(_ owner: TabSound) { self.owner = owner }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            owner?.register(message.frameInfo)
        }
    }
}
