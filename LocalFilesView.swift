import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LocalFileItem: Identifiable, Hashable {
    let id: URL
    let name: String
    let isDirectory: Bool
    let size: Int64

    var formattedSize: String {
        if isDirectory { return "フォルダ" }
        if size < 1024 { return "\(size) B" }
        if size < 1024 * 1024 { return String(format: "%.1f KB", Double(size) / 1024.0) }
        return String(format: "%.2f MB", Double(size) / (1024.0 * 1024.0))
    }

    var isEditableText: Bool {
        if isDirectory { return false }
        let ext = id.pathExtension.lowercased()
        return ["yml", "yaml", "json", "properties", "txt", "md", "js", "sh", "bat", "cfg", "lang"].contains(ext)
    }
}

struct LocalFilesView: View {
    let directory: URL
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var items: [LocalFileItem] = []
    @State private var showNewFolder = false
    @State private var showNewFile = false
    @State private var newName = ""
    @State private var shareURL: URL?
    @State private var editURL: URL?
    @State private var showImporter = false
    @State private var statusMessage = ""

    var body: some View {
        List {
            if !statusMessage.isEmpty {
                Section {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
            if items.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Text("ファイルはまだありません")
                            .font(.subheadline.bold())
                        Text("「追加」から .mcpack / .mcaddon / .zip / 設定ファイルを取り込むか、管理画面からダウンロードするとここに表示されます。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else {
                ForEach(items) { item in
                    if item.isDirectory {
                        NavigationLink {
                            LocalFilesView(directory: item.id, title: item.name)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.subheadline)
                                    Text("フォルダ").font(.caption2).foregroundColor(.secondary)
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            Button {
                                if item.isEditableText {
                                    editURL = item.id
                                } else {
                                    shareURL = item.id
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: iconName(for: item.name))
                                        .foregroundColor(.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text(item.formattedSize)
                                            .font(.caption2.monospaced())
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                shareURL = item.id
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.subheadline)
                                    .padding(.leading, 4)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("共有・マイクラで開く")
                        }
                    }
                }
                .onDelete(perform: deleteItems)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showImporter = true
                    } label: {
                        Label("ファイルを取り込む", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        newName = ""
                        showNewFile = true
                    } label: {
                        Label("新規テキストファイル", systemImage: "doc.badge.plus")
                    }
                    Button {
                        newName = ""
                        showNewFolder = true
                    } label: {
                        Label("新規フォルダ", systemImage: "folder.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
                Button("閉じる") { dismiss() }
            }
        }
        .onAppear(perform: reload)
        .refreshable { reload() }
        .alert("新規フォルダ", isPresented: $showNewFolder) {
            TextField("例: behavior_packs", text: $newName)
            Button("作成") { createFolder() }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("新規ファイル", isPresented: $showNewFile) {
            TextField("例: server.properties", text: $newName)
            Button("作成") { createFile() }
            Button("キャンセル", role: .cancel) {}
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let url = shareURL {
                ShareSheet(items: [url])
            }
        }
        .sheet(isPresented: Binding(
            get: { editURL != nil },
            set: { if !$0 { editURL = nil; reload() } }
        )) {
            if let url = editURL {
                NavigationStack {
                    LocalTextEditorView(fileURL: url)
                }
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.data, .zip, .json, .plainText],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                var count = 0
                for src in urls {
                    let accessed = src.startAccessingSecurityScopedResource()
                    defer { if accessed { src.stopAccessingSecurityScopedResource() } }
                    let safeName = URL(fileURLWithPath: src.lastPathComponent).lastPathComponent
                    guard !safeName.isEmpty, safeName != ".", safeName != ".." else { continue }
                    let dest = directory.appendingPathComponent(safeName)
                    try? FileManager.default.removeItem(at: dest)
                    if (try? FileManager.default.copyItem(at: src, to: dest)) != nil {
                        count += 1
                    }
                }
                statusMessage = "\(count) 件のファイルを追加しました"
                reload()
            case .failure:
                statusMessage = "取り込みをキャンセルしました"
            }
        }
    }

    private func iconName(for name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".mcpack") || lower.hasSuffix(".mcaddon") || lower.hasSuffix(".mcworld") || lower.hasSuffix(".zip") {
            return "shippingbox.fill"
        }
        return "doc.text"
    }

    private func reload() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            items = []
            return
        }
        items = urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isDir = values?.isDirectory ?? false
            let size = Int64(values?.fileSize ?? 0)
            return LocalFileItem(id: url, name: url.lastPathComponent, isDirectory: isDir, size: size)
        }
        .sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private func createFolder() {
        let safe = URL(fileURLWithPath: newName.trimmingCharacters(in: .whitespacesAndNewlines)).lastPathComponent
        guard !safe.isEmpty, safe != ".", safe != ".." else { return }
        let dest = directory.appendingPathComponent(safe)
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        statusMessage = "フォルダ「\(safe)」を作成しました"
        reload()
    }

    private func createFile() {
        let safe = URL(fileURLWithPath: newName.trimmingCharacters(in: .whitespacesAndNewlines)).lastPathComponent
        guard !safe.isEmpty, safe != ".", safe != ".." else { return }
        let dest = directory.appendingPathComponent(safe)
        if !FileManager.default.fileExists(atPath: dest.path) {
            try? "".write(to: dest, atomically: true, encoding: .utf8)
        }
        statusMessage = "ファイル「\(safe)」を作成しました"
        reload()
        editURL = dest
    }

    private func deleteItems(at offsets: IndexSet) {
        for idx in offsets {
            try? FileManager.default.removeItem(at: items[idx].id)
        }
        reload()
    }
}

struct LocalTextEditorView: View {
    let fileURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var saved = false

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.caption, design: .monospaced))
            .padding(8)
            .navigationTitle(fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(saved ? "保存済み" : "保存") {
                        try? text.write(to: fileURL, atomically: true, encoding: .utf8)
                        saved = true
                    }
                    .bold()
                }
            }
            .onAppear {
                text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
            }
            .onChange(of: text) { _ in
                saved = false
            }
    }
}
