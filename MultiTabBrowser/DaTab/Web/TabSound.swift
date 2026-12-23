import WebKit

/// Điều khiển tiếng của cả tab. WKWebView không có API công khai cho việc này,
/// nên ta đặt `muted` lên các thẻ video/audio trong trang và mọi iframe.
@MainActor
final class TabSound: NSObject {
    struct State: Equatable {
        var isMuted = false
        /// Cho phép phát chồng tiếng với tab khác. Bình thường iOS dừng tab cũ khi tab mới lên tiếng.
        /// Đổi lại, tiếng ở chế độ này tuân theo cần gạt im lặng của iPhone.
        var mixesWithOthers = false

        fileprivate var arguments: String { "\(isMuted), \(mixesWithOthers)" }
    }

    private weak var webView: WKWebView?
    private let controller: WKUserContentController
    private var frames: [WKFrameInfo] = []
    private var state = State()

    init(webView: WKWebView, controller: WKUserContentController) {
        self.webView = webView
        self.controller = controller
        super.init()
        controller.add(WeakHandler(self), name: "daTabFrame")
        installScript()
    }

    func apply(_ newState: State) {
        guard state != newState else { return }
        state = newState
        installScript()
        // Gọi từ app được WebKit coi là thao tác của người dùng, nên bật tiếng lại không làm video dừng.
        for frame in frames {
            // Tên có "__" là hàm gốc của WebKit. Bản Swift tương ứng kéo theo libswiftWebKit.dylib,
            // thư viện mà một số bản iOS không có, làm app văng ngay khi mở.
            webView?.__evaluateJavaScript(
                "window.__daTabSetSound?.(\(state.arguments))", inFrame: frame, in: .page, completionHandler: nil
            )
        }
    }

    /// Trang và iframe tải sau này sẽ nhận trạng thái ngay từ đầu.
    private func installScript() {
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(
            source: Self.source.replacingOccurrences(of: "INITIAL_STATE", with: state.arguments),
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
      if (window.__daTabSetSound) return;
      let muted = false, mixes = false, settlingUntil = 0;
      const known = new Set();      // WeakRef tới các thẻ đã gặp, kể cả thẻ không nằm trong DOM
      const seen = new WeakSet();
      const mutedByUs = new WeakSet();
      const play = HTMLMediaElement.prototype.play;

      const apply = (media) => {
        if (!seen.has(media)) {
          seen.add(media);
          known.add(new WeakRef(media));
          // Khi tiếng chuyển từ tab này sang tab khác, iOS có thể dừng nhầm tab vừa nhường tiếng.
          media.addEventListener('pause', () => {
            if (performance.now() > settlingUntil || media.ended) return;
            setTimeout(() => { if (media.paused) play.call(media).catch(() => {}); }, 150);
          });
        }
        if (muted && !media.muted) {
          mutedByUs.add(media);
          media.muted = true;
        } else if (!muted && mutedByUs.has(media)) {
          mutedByUs.delete(media);
          media.muted = false;
        }
      };

      const setSessionType = (type) => {
        try { if (navigator.audioSession) navigator.audioSession.type = type; } catch {}
      };
      const setSound = (newMuted, newMixes) => {
        muted = newMuted;
        if (mixes !== newMixes) {
          mixes = newMixes;
          setSessionType(mixes ? 'ambient' : 'auto');
        }
        settlingUntil = performance.now() + 1500;
        document.querySelectorAll('video, audio').forEach(apply);
        for (const ref of known) {
          const media = ref.deref();
          if (media) apply(media); else known.delete(ref);
        }
      };

      HTMLMediaElement.prototype.play = function (...args) {
        apply(this);
        return play.apply(this, args);
      };
      for (const type of ['play', 'volumechange']) {
        document.addEventListener(type, (event) => {
          if (event.target instanceof HTMLMediaElement) apply(event.target);
        }, true);
      }

      // Chế độ phát chồng tiếng không dùng được micro, nên trả về mặc định khi trang gọi điện.
      const devices = window.MediaDevices?.prototype;
      if (devices?.getUserMedia) {
        const getUserMedia = devices.getUserMedia;
        devices.getUserMedia = function (...args) {
          if (mixes) setSessionType('auto');
          return getUserMedia.apply(this, args);
        };
      }

      Object.defineProperty(window, '__daTabSetSound', { value: setSound });
      setSound(INITIAL_STATE);
      settlingUntil = 0;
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
