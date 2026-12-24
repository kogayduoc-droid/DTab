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

    /// Giải nén gói vào thư mục (iOS không có sẵn hàm nào làm việc này).
    static func unpack(_ data: Data, to folder: URL) throws {
        guard let archive = zip(from: data) else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = [UInt8](archive)
        func slice(_ start: Int, _ count: Int) throws -> ArraySlice<UInt8> {
            guard start >= 0, start + count <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
            return bytes[start..<start + count]
        }
        func number(_ start: Int, _ size: Int) throws -> Int {
            try slice(start, size).reversed().reduce(0) { $0 << 8 | Int($1) }
        }

        // Mục lục nằm ở cuối tệp.
        var end = bytes.count - 22
        while try number(end, 4) != 0x0605_4B50 { end -= 1 }
        var entry = try number(end + 16, 4)
        for _ in 0..<(try number(end + 10, 2)) {
            guard try number(entry, 4) == 0x0201_4B50 else { throw CocoaError(.fileReadCorruptFile) }
            let method = try number(entry + 10, 2)
            let packedSize = try number(entry + 20, 4)
            let size = try number(entry + 24, 4)
            let nameLength = try number(entry + 28, 2)
            let local = try number(entry + 42, 4)
            let name = String(decoding: try slice(entry + 46, nameLength), as: UTF8.self)
            entry += 46 + nameLength + (try number(entry + 30, 2)) + (try number(entry + 32, 2))

            if name.hasSuffix("/") { continue }
            // Tên kiểu "../../x" sẽ ghi ra ngoài thư mục của tiện ích.
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let start = local + 30 + (try number(local + 26, 2)) + (try number(local + 28, 2))
            let packed = Data(try slice(start, packedSize))
            let content: Data
            switch method {
            case _ where size == 0: content = Data()
            case 0: content = packed
            case 8: content = try (packed as NSData).decompressed(using: .zlib) as Data
            default: throw CocoaError(.fileReadCorruptFile)
            }
            let file = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try content.write(to: file)
        }
        try useBackgroundPage(in: folder)
    }

    /// Đổi khai báo phần nền sang dạng iOS chạy được: một trang nền không thường trực.
    /// WebKit không nạp được service worker trong app thường, còn iOS từ chối trang nền thường trực.
    private static func useBackgroundPage(in folder: URL) throws {
        let file = folder.appendingPathComponent("manifest.json")
        guard var manifest = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
              var background = manifest["background"] as? [String: Any] else { return }
        let worker = background.removeValue(forKey: "service_worker") as? String
        if let worker, background["scripts"] == nil, background["page"] == nil { background["scripts"] = [worker] }
        background["preferred_environment"] = nil
        background["persistent"] = false
        manifest["background"] = background
        try JSONSerialization.data(withJSONObject: manifest).write(to: file)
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
