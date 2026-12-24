import SwiftUI

/// Danh sách tab dọc, chia theo nhóm. Là thanh bên trên iPad và một bảng trên iPhone.
struct TabList: View {
    @EnvironmentObject private var store: BrowserStore
    /// Gọi sau khi chọn tab; nil khi danh sách luôn nằm trên màn hình.
    let close: (() -> Void)?

    @State private var filter = ""
    @State private var naming: Naming?
    @State private var name = ""

    private enum Naming { case new, rename(UUID) }

    var body: some View {
        List {
            TextField("Tìm trong các tab", text: $filter)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            ForEach(store.groups) { group in
                Section {
                    ForEach(store.tabs(in: group.id).filter(matches)) { tab in
                        TabRow(tab: tab, isFocused: tab.id == store.focusedTab.id) {
                            store.select(tab)
                            close?()
                        }
                    }
                } header: {
                    header(of: group)
                }
            }
            Button { name = ""; naming = .new } label: {
                Label("Nhóm tab mới", systemImage: "folder.badge.plus")
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Tab")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Tên nhóm", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Ví dụ: Học tập", text: $name)
            Button("Huỷ", role: .cancel) {}
            Button("Lưu", action: saveName)
        }
    }

    private func header(of group: TabGroup) -> some View {
        HStack {
            Button {
                store.selectGroup(group.id)
            } label: {
                Text(group.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(group.id == store.groupID ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(group.id == store.groupID ? .isSelected : [])
            Menu {
                Button { name = group.name; naming = .rename(group.id) } label: {
                    Label("Đổi tên", systemImage: "pencil")
                }
                Button(role: .destructive) { store.closeGroup(group.id) } label: {
                    Label(store.groups.count > 1 ? "Đóng cả nhóm" : "Đóng mọi tab", systemImage: "xmark")
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 36, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Tuỳ chọn nhóm \(group.name)")
        }
        .textCase(nil)
    }

    private func matches(_ tab: BrowserTab) -> Bool {
        filter.isEmpty || (tab.displayTitle + " " + (tab.url?.absoluteString ?? ""))
            .localizedCaseInsensitiveContains(filter)
    }

    private func saveName() {
        let name = name.trimmingCharacters(in: .whitespaces)
        switch naming {
        case .new: store.newGroup(named: name.isEmpty ? "Nhóm \(store.groups.count + 1)" : name)
        case .rename(let id): store.renameGroup(id, to: name)
        case nil: break
        }
    }
}

private struct TabRow: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let select: () -> Void

    var body: some View {
        HStack {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        TabBadges(tab: tab).font(.caption)
                        Text(tab.displayTitle).lineLimit(1)
                    }
                    if let site = tab.url?.siteName {
                        Text(site).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            Button { store.close(tab) } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Đóng \(tab.displayTitle)")
        }
        .buttonStyle(.plain)
        .listRowBackground(isFocused ? Color.accentColor.opacity(0.2) : nil)
        .contextMenu {
            Menu("Chuyển sang nhóm") {
                ForEach(store.groups.filter { $0.id != tab.groupID }) { group in
                    Button(group.name) { store.move(tab, to: group.id) }
                }
            }
            .disabled(store.groups.count < 2)
            if store.group.isFloating(tab.id) {
                Button("Gắn vào ô") { store.dock(tab) }
            } else {
                Button("Tách thành cửa sổ nổi") { store.float(tab) }
            }
        }
    }
}

private struct Closable: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } }
        }
    }
}

extension View {
    /// Nút "Xong" cho các bảng.
    func closable() -> some View { modifier(Closable()) }
}
