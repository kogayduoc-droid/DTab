import SwiftUI

struct AddressBar: View {
    @ObservedObject var tab: BrowserTab
    @State private var draft = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(tab.url?.scheme == "http" ? Color.orange : Color.secondary)
                .accessibilityHidden(true)

            TextField("Tìm kiếm hoặc nhập địa chỉ", text: $draft)
                .focused($isEditing)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(submit)

            if isEditing {
                if !draft.isEmpty {
                    trailingButton("Xoá", icon: "xmark.circle.fill") { draft = "" }
                }
            } else if tab.isLoading {
                trailingButton("Dừng", icon: "xmark", action: tab.stop)
            } else if tab.url != nil {
                trailingButton("Tải lại", icon: "arrow.clockwise", action: tab.reload)
            }
        }
        .padding(.leading, 12)
        .frame(height: 40)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottomLeading) {
            if tab.isLoading {
                GeometryReader { proxy in
                    Color.accentColor
                        .frame(width: proxy.size.width * tab.progress, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .top) {
            if isEditing && !suggestions.isEmpty {
                suggestionList.offset(y: 46)
            }
        }
        .onAppear(perform: showCurrent)
        .onChange(of: tab.id) { _ in isEditing = false; showCurrent() }
        .onChange(of: tab.url) { _ in if !isEditing { showCurrent() } }
        .onChange(of: isEditing) { editing in
            if editing {
                draft = tab.url?.absoluteString ?? ""
                // Chọn sẵn toàn bộ để gõ đè lên được ngay.
                DispatchQueue.main.async {
                    UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                }
            } else {
                showCurrent()
            }
        }
    }

    /// Chỉ gợi ý khi đã gõ khác địa chỉ đang mở.
    private var suggestions: [SavedPage] {
        draft == tab.url?.absoluteString ? [] : Library.shared.suggestions(for: draft)
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions) { page in
                Button {
                    tab.load(page.url)
                    isEditing = false
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.displayTitle).font(.subheadline).lineLimit(1)
                        Text(page.url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }

    private var icon: String {
        if tab.isPrivate { return "eyeglasses" }
        switch tab.url?.scheme {
        case "https": return "lock.fill"
        case "http": return "exclamationmark.triangle.fill"
        default: return "magnifyingglass"
        }
    }

    private func trailingButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    /// Lúc không gõ chỉ hiện tên miền, để nhìn phát biết ngay đang ở trang nào.
    private func showCurrent() {
        let host = tab.url?.host ?? ""
        draft = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func submit() {
        guard let url = AddressParser.url(from: draft, engine: AppSettings.shared.values.searchEngine) else { return }
        tab.load(url)
        isEditing = false
    }
}
