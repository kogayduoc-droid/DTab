import WebKit

/// Các script app chèn vào trang, và cách gọi chúng ở mọi khung của trang.
@MainActor
final class PageScripts: NSObject {
    struct Sound: Equatable {
        var isMuted = false
        /// Cho phép phát chồng tiếng với tab khác. Bình thường iOS dừng tab cũ khi tab mới lên tiếng.
        /// Đổi lại, tiếng ở chế độ này tuân theo cần gạt im lặng của iPhone.
        var mixesWithOthers = false

        fileprivate var arguments: String { "\(isMuted), \(mixesWithOthers)" }
    }

    private weak var webView: WKWebView?
    private let controller: WKUserContentController
    private var frames: [WKFrameInfo] = []
    private var sound = Sound()
    private var settings: AppSettings.Values

    init(webView: WKWebView, controller: WKUserContentController, settings: AppSettings.Values) {
        self.webView = webView
        self.controller = controller
        self.settings = settings
        super.init()
        controller.add(WeakHandler(self), name: "dtabFrame")
        install()
    }

    func apply(_ newSound: Sound) {
        guard sound != newSound else { return }
        sound = newSound
        install()
        runInAllFrames("window.__dtabSetSound?.(\(sound.arguments))", in: .page)
    }

    func apply(_ newSettings: AppSettings.Values) {
        guard settings.playsInBackground != newSettings.playsInBackground
            || settings.blocksAds != newSettings.blocksAds
            || settings.darkensPages != newSettings.darkensPages
            || settings.sites != newSettings.sites else { return }
        settings = newSettings
        install()
        runInAllFrames(styleScript, in: .defaultClient)
    }

    /// iOS dừng video khi app ra nền; script sẽ cho phát tiếp ngay sau đó.
    func keepPlaying() {
        guard settings.playsInBackground else { return }
        runInAllFrames("window.__dtabKeepPlaying?.()", in: .page)
    }

    /// Bật hoặc tắt PiP cho video lớn nhất đang phát. `completion` nhận false khi trang không có video phù hợp.
    func togglePictureInPicture(completion: @escaping (Bool) -> Void) {
        var remaining = frames
        func tryNext() {
            guard let webView, !remaining.isEmpty else { return completion(false) }
            webView.__evaluateJavaScript(Self.pictureInPicture, inFrame: remaining.removeFirst(), in: .page) { value, _ in
                if value as? Bool == true { completion(true) } else { tryNext() }
            }
        }
        tryNext()
    }

    /// Tên có "__" là hàm gốc của WebKit. Bản Swift tương ứng kéo theo libswiftWebKit.dylib,
    /// thư viện mà một số bản iOS không có, làm app văng ngay khi mở.
    private func runInAllFrames(_ source: String, in world: WKContentWorld) {
        // Gọi từ app được WebKit coi là thao tác của người dùng, nên bật tiếng lại không làm video dừng.
        for frame in frames {
            webView?.__evaluateJavaScript(source, inFrame: frame, in: world, completionHandler: nil)
        }
    }

    /// Trang và khung tải sau này sẽ nhận trạng thái ngay từ đầu.
    private func install() {
        controller.removeAllUserScripts()
        let page = Self.media
            .replacingOccurrences(of: "INITIAL_STATE", with: sound.arguments)
            .replacingOccurrences(of: "PLAYS_IN_BACKGROUND", with: "\(settings.playsInBackground)")
        controller.addUserScript(WKUserScript(
            source: page, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page
        ))
        if settings.blocksAds(on: URL(string: "https://youtube.com")) {
            controller.addUserScript(WKUserScript(
                source: Self.youTube, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page
            ))
        }
        controller.addUserScript(WKUserScript(
            source: styleScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
    }

    fileprivate func register(_ frame: WKFrameInfo) {
        if frame.isMainFrame { frames.removeAll() }
        frames.append(frame)
    }

    // MARK: Kiểu hiển thị

    private var styleScript: String {
        let sites = (try? JSONEncoder().encode(settings.sites)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return Self.style
            .replacingOccurrences(of: "DARKENS_ALL", with: "\(settings.darkensPages)")
            .replacingOccurrences(of: "SITES", with: sites)
    }

    private static let style = """
    (() => {
      if (window !== top) return;
      const site = (SITES)[location.hostname.toLowerCase().replace(/^www\\./, '')] || {};
      const set = (id, css) => {
        let node = document.getElementById(id);
        if (!css) { node?.remove(); return; }
        if (!node) {
          node = document.createElement('style');
          node.id = id;
          (document.head || document.documentElement).append(node);
        }
        node.textContent = css;
      };
      const size = site.textSize ?? 100;
      const darkens = site.darkens ?? DARKENS_ALL;
      const update = () => {
        if (!document.documentElement) return;
        set('dtab-css', (size === 100 ? '' : `html { -webkit-text-size-adjust: ${size}% !important; }\\n`) + (site.css || ''));
        set('dtab-dark', '');
        if (!darkens) return;
        // Trang vốn đã tối thì để nguyên, đảo màu nữa sẽ thành sáng.
        const color = [document.body, document.documentElement]
          .filter(Boolean)
          .map((node) => getComputedStyle(node).backgroundColor.match(/[\\d.]+/g)?.map(Number) || [])
          .find((c) => c.length >= 3 && (c[3] ?? 1) > 0.5);
        if (color && 0.3 * color[0] + 0.59 * color[1] + 0.11 * color[2] < 90) return;
        set('dtab-dark', `
          html { filter: invert(0.92) hue-rotate(180deg) !important; background-color: white !important; }
          img, video, canvas, iframe, embed, object, [style*="background-image"] {
            filter: invert(1) hue-rotate(180deg) !important;
          }`);
      };
      update();
      document.addEventListener('DOMContentLoaded', update);
      if (darkens) window.addEventListener('load', update);
    })();
    """

    // MARK: Âm thanh và video

    private static let media = """
    (() => {
      if (window.__dtabSetSound) return;
      let muted = false, mixes = false, settlingUntil = 0;
      const known = new Set();      // WeakRef tới các thẻ đã gặp, kể cả thẻ không nằm trong DOM
      const seen = new WeakSet();
      const pausedAt = new WeakMap();
      const mutedByUs = new WeakSet();
      const play = HTMLMediaElement.prototype.play;

      const apply = (media) => {
        if (!seen.has(media)) {
          seen.add(media);
          known.add(new WeakRef(media));
          // Khi tiếng chuyển tab hoặc app ra nền, iOS dừng cả những thẻ đáng lẽ vẫn phát.
          media.addEventListener('pause', () => {
            pausedAt.set(media, performance.now());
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
      const settle = () => {
        settlingUntil = performance.now() + 1500;
        document.querySelectorAll('video, audio').forEach(apply);
        for (const ref of known) {
          const media = ref.deref();
          if (media) apply(media); else known.delete(ref);
        }
      };
      const keepPlaying = () => {
        settle();
        // Có thể iOS đã kịp dừng trước khi script này được gọi.
        for (const ref of known) {
          const media = ref.deref();
          if (!media?.paused || media.ended) continue;
          if (performance.now() - (pausedAt.get(media) ?? -Infinity) < 1000) play.call(media).catch(() => {});
        }
      };
      const setSound = (newMuted, newMixes) => {
        muted = newMuted;
        if (mixes !== newMixes) {
          mixes = newMixes;
          setSessionType(mixes ? 'ambient' : 'auto');
        }
        settle();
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

      if (PLAYS_IN_BACKGROUND) {
        // Nhiều trang tự dừng video khi biết mình không còn trên màn hình, hoặc tự thoát PiP.
        Object.defineProperty(document, 'hidden', { configurable: true, get: () => false });
        Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'visible' });
        for (const type of ['visibilitychange', 'webkitvisibilitychange', 'webkitpresentationmodechanged']) {
          window.addEventListener(type, (event) => event.stopImmediatePropagation(), true);
        }
      }

      Object.defineProperty(window, '__dtabSetSound', { value: setSound });
      Object.defineProperty(window, '__dtabKeepPlaying', { value: keepPlaying });
      setSound(INITIAL_STATE);
      settlingUntil = 0;
      window.webkit.messageHandlers.dtabFrame.postMessage(null);
    })();
    """

    /// Quảng cáo YouTube đi cùng máy chủ với video nên danh sách chặn không bắt được.
    /// Bỏ phần quảng cáo khỏi dữ liệu trình phát; cái nào lọt thì tua tới hết.
    private static let youTube = """
    (() => {
      if (!/(^|\\.)youtube(-nocookie)?\\.com$/.test(location.hostname)) return;
      const prune = (data) => {
        if (data && typeof data === 'object') {
          for (const item of [data, data.playerResponse]) {
            if (!item) continue;
            delete item.adPlacements;
            delete item.playerAds;
            delete item.adSlots;
          }
        }
        return data;
      };
      let initial;
      Object.defineProperty(window, 'ytInitialPlayerResponse', {
        configurable: true, get: () => initial, set: (value) => { initial = prune(value); }
      });
      const parse = JSON.parse;
      JSON.parse = function (...args) { return prune(parse.apply(this, args)); };
      const json = Response.prototype.json;
      Response.prototype.json = function () { return json.call(this).then(prune); };

      setInterval(() => {
        const player = document.querySelector('.html5-video-player.ad-showing');
        if (!player) return;
        player.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern')?.click();
        const video = player.querySelector('video');
        if (video && Number.isFinite(video.duration)) video.currentTime = video.duration;
      }, 400);
    })();
    """

    private static let pictureInPicture = """
    (() => {
      const area = (video) => video.clientWidth * video.clientHeight;
      const video = [...document.querySelectorAll('video')]
        .filter((video) => video.readyState > 0)
        .sort((a, b) => (a.paused - b.paused) || (area(b) - area(a)))[0];
      if (!video?.webkitSetPresentationMode) return false;
      if (video.webkitPresentationMode === 'picture-in-picture') {
        video.webkitSetPresentationMode('inline');
        return true;
      }
      video.disablePictureInPicture = false;
      if (!video.webkitSupportsPresentationMode('picture-in-picture')) return false;
      video.webkitSetPresentationMode('picture-in-picture');
      return true;
    })()
    """

    /// WKUserContentController giữ chặt handler, nên cần lớp đệm để tab được giải phóng.
    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        private weak var owner: PageScripts?
        init(_ owner: PageScripts) { self.owner = owner }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            owner?.register(message.frameInfo)
        }
    }
}
