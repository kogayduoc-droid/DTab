import Foundation

/// Đọc gói tiện ích và nhận ra trang tiện ích trên cửa hàng Chrome, Firefox.
enum ExtensionPackage {
    /// Tệp .crx của Chrome là một tệp ZIP có thêm phần chữ ký ở đầu.
    static func zip(from data: Data) -> Data? {
        let bytes = [UInt8](data.prefix(16))
        guard bytes.count == 16 else { return nil }
        func number(at index: Int) -> Int {
            (0..<4).reduce(0) { $0 | Int(bytes[index + $1]) << (8 * $1) }
        }
        var start = 0
        if bytes[0..<4] == [0x43, 0x72, 0x32, 0x34] {  // "Cr24"
            switch number(at: 4) {
            case 2: start = 16 + number(at: 8) + number(at: 12)
            case 3: start = 12 + number(at: 8)
            default: return nil
            }
        }
        guard start + 4 <= data.count else { return nil }
        let archive = Data(data.dropFirst(start))
        return archive.starts(with: [0x50, 0x4B, 0x03, 0x04]) ? archive : nil  // "PK"
    }

    /// Địa chỉ tải gói, khi trang đang mở là trang của một tiện ích.
    static func downloadURL(forStorePage page: URL?) -> URL? {
        guard let page, let host = page.host else { return nil }
        let parts = page.path.split(separator: "/").map(String.init)
        if host == "addons.mozilla.org", let index = parts.firstIndex(of: "addon"), index + 1 < parts.count {
            return URL(string: "https://addons.mozilla.org/firefox/downloads/latest/\(parts[index + 1])/latest.xpi")
        }
        let isChromeStore = host == "chromewebstore.google.com"
            || (host == "chrome.google.com" && parts.first == "webstore")
        if isChromeStore, parts.contains("detail"),
           let id = parts.last(where: { $0.count == 32 && $0.allSatisfy { ("a"..."p").contains($0) } }) {
            return URL(string: "https://clients2.google.com/service/update2/crx?response=redirect"
                + "&prodversion=140.0.0.0&acceptformat=crx2,crx3&x=id%3D\(id)%26uc")
        }
        return nil
    }
}
