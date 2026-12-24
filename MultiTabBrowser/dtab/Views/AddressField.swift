import SwiftUI

/// Ô nhập bên trong nút tìm kiếm khi nút mở rộng ra.
struct AddressField: View {
    @ObservedObject var tab: BrowserTab
    let didOpen: () -> Void
    let close: () -> Void

    @State private var draft = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        TextField(
            "Tìm hoặc nhập địa chỉ", text: $draft,
            prompt: Text("Tìm hoặc nhập địa chỉ").foregroundColor(Theme.secondary)
        )
        .font(Theme.font(16))
        .foregroundStyle(Theme.ink)
        .focused($isEditing)
        .keyboardType(.webSearch)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.go)
        .onSubmit {
            guard let url = AddressParser.url(from: draft, engine: AppSettings.shared.values.searchEngine) else { return }
            open(url)
        }
        .padding(.leading, 16)
        .frame(height: 44)
        .overlay(alignment: .topLeading) {
            if isEditing && !suggestions.isEmpty { suggestionList.offset(y: 54) }
        }
        .task {
            draft = tab.url?.absoluteString ?? ""
            isEditing = true
        }
        .onChange(of: isEditing) { editing in
            guard editing else { return close() }
            // Chọn sẵn toàn bộ để gõ đè lên được ngay. Chờ một nhịp cho địa chỉ hiện ra trong ô.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
            }
        }
    }

    private func open(_ url: URL) {
        tab.load(url)
        didOpen()
        close()
    }

    /// Chỉ gợi ý khi đã gõ khác địa chỉ đang mở.
    private var suggestions: [SavedPage] {
        draft == tab.url?.absoluteString ? [] : Library.shared.suggestions(for: draft)
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions) { page in
                Button { open(page.url) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.displayTitle).font(Theme.font(14)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(page.url.absoluteString)
                            .font(Theme.font(12)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
        .glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), blurs: true)
    }
}
