import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var blocker = ContentBlocker.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newContainer = ""
    @State private var asksToClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Công cụ tìm kiếm", selection: $settings.values.searchEngine) {
                        ForEach(SearchEngine.allCases) { Text($0.name).tag($0) }
                    }
                    Toggle("Nền tối cho mọi trang", isOn: $settings.values.darkensPages)
                    Toggle("Nghe tiếp khi rời app", isOn: $settings.values.playsInBackground)
                    Toggle("Liên kết mở được app khác", isOn: $settings.values.opensOtherApps)
                }
                blockerSection
                if #available(iOS 18.4, *) {
                    ExtensionSection()
                } else {
                    Section("Tiện ích") {
                        Text("Tiện ích Chrome và Firefox cần iOS 18.4 trở lên.").foregroundStyle(.secondary)
                    }
                }
                if #available(iOS 17.0, *) { containerSection }
                Section {
                    Button("Đóng mọi tab và xoá dữ liệu", role: .destructive) { asksToClear = true }
                } footer: {
                    Text("Xoá cookie, đăng nhập, dữ liệu trang và lịch sử. Dấu trang và danh sách đọc sau được giữ lại.")
                }
                Section {
                    Text("dtab không gửi dữ liệu của bạn đi đâu. Danh sách chặn lấy từ EasyList, EasyPrivacy và ABPVN; "
                         + "chế độ đọc dùng Mozilla Readability (Apache 2.0).")
                        .font(Theme.font(13))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .closable()
            .themedList()
            .confirmationDialog("Đóng mọi tab và xoá dữ liệu?", isPresented: $asksToClear, titleVisibility: .visible) {
                Button("Đóng tab và xoá", role: .destructive) {
                    Task { await store.closeAllAndClearData() }
                    dismiss()
                }
            }
        }
    }

    private var blockerSection: some View {
        Section {
            Toggle("Chặn quảng cáo và theo dõi", isOn: $settings.values.blocksAds)
            ForEach(ContentBlocker.sources) { source in
                LabeledContent(source.name) { statusText(blocker.status[source.id] ?? .waiting) }
                    .font(Theme.font(14))
            }
            Button("Cập nhật danh sách") { Task { await blocker.update() } }
                .disabled(blocker.status.values.contains(.updating))
        } header: {
            Text("Quảng cáo")
        } footer: {
            Text("Danh sách tự cập nhật vài ngày một lần. Nếu một trang bị lỗi hiển thị, tắt chặn riêng cho trang đó "
                 + "trong mục Thêm > Khác.")
        }
    }

    @ViewBuilder
    private func statusText(_ status: ContentBlocker.Status) -> some View {
        switch status {
        case .waiting: Text("Chưa tải")
        case .updating: ProgressView()
        case .ready(let rules, _): Text("\(rules) luật")
        case .failed: Text("Lỗi tải").foregroundStyle(.red)
        }
    }

    private var containerSection: some View {
        Section {
            ForEach(settings.values.containers) { container in
                Text(container.name)
                    .swipeActions {
                        Button("Xoá", role: .destructive) { Task { await store.deleteContainer(container) } }
                    }
            }
            HStack {
                TextField("Thêm vùng mới", text: $newContainer)
                Button("Thêm") {
                    settings.values.containers.append(Container(name: newContainer))
                    newContainer = ""
                }
                .disabled(newContainer.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Đăng nhập tách biệt")
        } footer: {
            Text("Mỗi vùng có cookie riêng, để dùng nhiều tài khoản của cùng một trang cùng lúc. "
                 + "Giữ lâu nút + để mở tab trong một vùng. Vuốt để xoá.")
        }
    }
}

@available(iOS 18.4, *)
private struct ExtensionSection: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var host = ExtensionHost.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picksFile = false

    private static let types = [UTType.zip] + ["xpi", "crx"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        Section {
            ForEach(host.installed) { item in
                Toggle(isOn: Binding(
                    get: { item.isEnabled },
                    set: { isEnabled in Task { await host.setEnabled(isEnabled, item) } }
                )) {
                    Text(item.name)
                    Text(item.version).font(Theme.font(12)).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Gỡ", role: .destructive) { host.uninstall(item) }
                    if let options = host.options(for: item) {
                        Button("Tuỳ chỉnh") { store.newTab(url: options); dismiss() }
                    }
                }
            }
            Button("Mở kho tiện ích Firefox") { open("https://addons.mozilla.org/vi/firefox/") }
            Button("Mở kho tiện ích Chrome") { open("https://chromewebstore.google.com/?hl=vi") }
            Button("Cài từ tệp…") { picksFile = true }
        } header: {
            Text("Tiện ích")
        } footer: {
            Text("Mở trang của tiện ích trong kho rồi chọn Thêm > Khác > Cài tiện ích trên trang này. "
                 + "iOS chưa hỗ trợ đủ mọi tính năng, nên có tiện ích không chạy được.")
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: Self.types) { result in
            guard let file = try? result.get() else { return }
            Task { await host.install(from: file, over: store.focusedTab.webView) }
        }
    }

    private func open(_ address: String) {
        store.newTab(url: URL(string: address))
        dismiss()
    }
}

struct SiteSettingsView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var settings = AppSettings.shared

    private var site: Binding<SiteSettings> {
        Binding(get: { settings.values.site(for: tab.url) }, set: { settings.values.setSite($0, for: tab.url) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Chặn quảng cáo", isOn: site.blocksAds).disabled(!settings.values.blocksAds)
                    Toggle("Cho chạy JavaScript", isOn: site.allowsJavaScript)
                    Picker("Nền tối", selection: site.darkens) {
                        Text("Theo cài đặt chung").tag(Bool?.none)
                        Text("Bật").tag(Bool?.some(true))
                        Text("Tắt").tag(Bool?.some(false))
                    }
                    Stepper("Cỡ chữ: \(site.wrappedValue.textSize)%", value: site.textSize, in: 50...250, step: 10)
                }
                Section {
                    TextField("Ví dụ: .banner { display: none }", text: site.css, axis: .vertical)
                        .font(.footnote.monospaced())
                        .lineLimit(3...10)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("CSS riêng")
                } footer: {
                    Text("Nền tối, cỡ chữ và CSS có tác dụng ngay. Hai mục đầu có tác dụng sau khi tải lại trang.")
                }
                Section {
                    Button("Tải lại trang", action: tab.reload)
                    Button("Về mặc định", role: .destructive) { site.wrappedValue = SiteSettings() }
                }
            }
            .navigationTitle(tab.url?.siteName ?? "Trang này")
            .navigationBarTitleDisplayMode(.inline)
            .closable()
            .themedList()
        }
    }
}
