import SwiftUI
import UIKit
import WebKit

@main
struct CraftBridgeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    private let initialURL = URL(string: "https://ais-dev-eruf6f5gbekawajvcjvjwi-19063069832.asia-southeast1.run.app/")!
    private let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    @StateObject private var server = BedrockServerEngine()
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var downloadedFileURL: URL?
    @State private var showServerSheet = false
    @State private var showFilesSheet = false

    var body: some View {
        VStack(spacing: 0) {
            // Native File Manager + BDS-less RakNet UDP Control Bar
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.isRunning ? "UDP \(server.port) 稼働中" : "サーバー停止中")
                        .font(.caption.bold())
                        .foregroundColor(server.isRunning ? .green : .primary)
                    Text("\(server.localIP):\(server.port)")
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("ファイル") {
                    showFilesSheet = true
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                Button("詳細") {
                    showServerSheet = true
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                Button(server.isRunning ? "停止" : "起動") {
                    server.toggle()
                }
                .font(.caption.bold())
                .buttonStyle(.borderedProminent)
                .tint(server.isRunning ? .red : .green)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground))

            ZStack {
                CraftBridgeWebView(
                    url: initialURL,
                    isLoading: $isLoading,
                    loadFailed: $loadFailed,
                    downloadedFileURL: $downloadedFileURL
                )
                .ignoresSafeArea(edges: .bottom)

                if loadFailed {
                    VStack(spacing: 12) {
                        Text("接続できませんでした")
                            .font(.headline)
                        Text("ネットワーク接続とURLを確認して再読み込みしてください。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("再読み込み") {
                            loadFailed = false
                            isLoading = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(24)
                    .background(Color(.systemBackground))
                    .cornerRadius(14)
                    .shadow(radius: 8)
                    .padding(24)
                } else if isLoading {
                    ProgressView("読み込み中...")
                        .padding(16)
                        .background(Color(.systemBackground).opacity(0.9))
                        .cornerRadius(10)
                }
            }
        }
        .sheet(isPresented: $showServerSheet) {
            NavigationStack {
                List {
                    Section("BDSレス RakNetコア（Swift直実装）") {
                        LabeledContent("待ち受けアドレス", value: "\(server.localIP):\(server.port)/UDP")
                        LabeledContent("サーバー名", value: server.serverName)
                        LabeledContent("対応バージョン", value: server.bedrockVersion)
                        LabeledContent("受信Ping回数", value: "\(server.pingCount)")
                        LabeledContent("ハンドシェイク回数", value: "\(server.handshakeCount)")
                    }
                    Section("注意") {
                        Text("BDSバイナリやJavaを使わず、iPhone上で本物のUDP 19132ソケットを開いてMinecraft統合版のLAN/サーバー一覧検索(Ping/Pong)とRakNet初期接続に応答します。完全なワールド地形・ブロック演算エンジンは今後拡張対象です。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Section("ログ") {
                        if server.recentLogs.isEmpty {
                            Text("まだログはありません").font(.caption).foregroundColor(.secondary)
                        } else {
                            ForEach(server.recentLogs, id: \.self) { line in
                                Text(line).font(.caption2.monospaced())
                            }
                        }
                    }
                }
                .navigationTitle("ネイティブサーバー")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("閉じる") { showServerSheet = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showFilesSheet) {
            NavigationStack {
                LocalFilesView(directory: docsDir, title: "ファイル管理")
            }
        }
        .sheet(isPresented: Binding(
            get: { downloadedFileURL != nil },
            set: { if !$0 { downloadedFileURL = nil } }
        )) {
            if let fileURL = downloadedFileURL {
                ShareSheet(items: [fileURL])
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct CraftBridgeWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var loadFailed: Bool
    @Binding var downloadedFileURL: URL?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if !loadFailed && uiView.url == nil {
            uiView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        let parent: CraftBridgeWebView
        private var lastDownloadDestination: URL?

        init(_ parent: CraftBridgeWebView) {
            self.parent = parent
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            if let webView = sender.superview?.superview as? WKWebView {
                webView.reload()
            }
            sender.endRefreshing()
        }

        // Open minecraft:// deep links directly in Bedrock Edition and trigger native downloads for .mcpack/.mcaddon/.zip
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let targetURL = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if targetURL.scheme?.lowercased() == "minecraft" {
                UIApplication.shared.open(targetURL, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
                return
            }
            let lowerPath = targetURL.path.lowercased()
            let isPackDownload = lowerPath.hasSuffix(".mcpack")
                || lowerPath.hasSuffix(".mcaddon")
                || lowerPath.hasSuffix(".mcworld")
                || lowerPath.hasSuffix(".zip")
                || lowerPath.contains("/api/export/")
                || lowerPath.contains("/api/files/download")
            if isPackDownload {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            if let http = navigationResponse.response as? HTTPURLResponse,
               let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let safeName = URL(fileURLWithPath: suggestedFilename).lastPathComponent
            let dest = docs.appendingPathComponent(safeName.isEmpty ? "CraftBridge-Pack.mcpack" : safeName)
            try? FileManager.default.removeItem(at: dest)
            self.lastDownloadDestination = dest
            completionHandler(dest)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let dest = self.lastDownloadDestination else { return }
            DispatchQueue.main.async {
                self.parent.downloadedFileURL = dest
            }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            self.lastDownloadDestination = nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            parent.loadFailed = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            parent.loadFailed = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            parent.loadFailed = true
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
            parent.loadFailed = true
        }
    }
}
