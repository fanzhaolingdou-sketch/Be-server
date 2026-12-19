import Foundation
import Combine
import Darwin

/// BDSを使わずに iOS ネイティブの POSIX UDP ソケットで直接動作する
/// Minecraft Bedrock (RakNet) サーバーコア。
/// - Unconnected Ping (0x01) -> Unconnected Pong (0x1c) でマイクラ一覧に表示
/// - Open Connection Request 1 (0x05) -> Reply 1 (0x06)
/// - Open Connection Request 2 (0x07) -> Reply 2 (0x08)
final class BedrockServerEngine: ObservableObject {
    @Published var isRunning = false
    @Published var statusText = "停止中"
    @Published var localIP = "取得中..."
    @Published var pingCount = 0
    @Published var handshakeCount = 0
    @Published var recentLogs: [String] = []

    let port: UInt16 = 19132
    let serverName = "CraftBridge クロスプレイ鯖"
    let motd = "Java版・統合版 OK | アスレ・サバイバル・整地・PvP・木こり"
    let bedrockVersion = "1.21.50"
    let protocolVersion = "766"
    let maxPlayers = 30
    let banThreshold = 5
    private let serverGUID: UInt64 = UInt64.random(in: 1...UInt64.max)

    private let raknetMagic: [UInt8] = [
        0x00, 0xff, 0xff, 0x00,
        0xfe, 0xfe, 0xfe, 0xfe,
        0xfd, 0xfd, 0xfd, 0xfd,
        0x12, 0x34, 0x56, 0x78
    ]

    private var socketFD: Int32 = -1
    private var workerQueue = DispatchQueue(label: "jp.craftbridge.raknet", qos: .userInitiated)
    private var shouldRun = false

    init() {
        localIP = Self.fetchWiFiIP()
    }

    func toggle() {
        if isRunning { stop() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        localIP = Self.fetchWiFiIP()

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            appendLog("UDPソケット作成に失敗しました")
            return
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            appendLog("ポート \(port)/UDP の待ち受けに失敗しました (errno=\(errno))")
            return
        }

        // 500ms receive timeout so stop() exits cleanly
        var tv = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        socketFD = fd
        shouldRun = true
        isRunning = true
        statusText = "\(localIP):\(port) 稼働中"
        appendLog("BDSレス RakNetサーバーを開始: \(localIP):\(port)/UDP")

        workerQueue.async { [weak self] in
            self?.receiveLoop(fd: fd)
        }
    }

    func stop() {
        shouldRun = false
        if socketFD >= 0 {
            close(socketFD)
            socketFD = -1
        }
        DispatchQueue.main.async {
            self.isRunning = false
            self.statusText = "停止中"
            self.appendLog("サーバーを停止しました")
        }
    }

    private func receiveLoop(fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 2048)
        while shouldRun {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let bytesRead = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buffer, buffer.count, 0, $0, &clientLen)
                }
            }
            if bytesRead <= 0 { continue }
            let packet = Array(buffer[0..<bytesRead])
            handlePacket(packet, from: &clientAddr, len: clientLen, fd: fd)
        }
    }

    private func handlePacket(_ data: [UInt8], from addr: inout sockaddr_in, len: socklen_t, fd: Int32) {
        guard let pid = data.first else { return }

        // 0x01: Unconnected Ping -> 0x1c: Unconnected Pong
        if pid == 0x01 || pid == 0x02 {
            guard data.count >= 25 else { return }
            let clientTime = Array(data[1..<9])
            let pongText = "MCPE;\(serverName);\(protocolVersion);\(bedrockVersion);0;\(maxPlayers);\(serverGUID);\(motd);Survival;1;\(port);\(port + 1);"
            let pongBytes = Array(pongText.utf8)
            let lenBE = UInt16(pongBytes.count).bigEndian

            var reply: [UInt8] = [0x1c]
            reply.append(contentsOf: clientTime)
            reply.append(contentsOf: withUnsafeBytes(of: serverGUID.bigEndian) { Array($0) })
            reply.append(contentsOf: raknetMagic)
            reply.append(contentsOf: withUnsafeBytes(of: lenBE) { Array($0) })
            reply.append(contentsOf: pongBytes)

            sendPacket(reply, to: &addr, len: len, fd: fd)
            DispatchQueue.main.async {
                self.pingCount += 1
            }
            return
        }

        // 0x05: Open Connection Request 1 -> 0x06: Open Connection Reply 1
        if pid == 0x05 {
            guard data.count >= 18 else { return }
            let mtu = UInt16(min(1492, max(576, data.count + 28))).bigEndian
            var reply: [UInt8] = [0x06]
            reply.append(contentsOf: raknetMagic)
            reply.append(contentsOf: withUnsafeBytes(of: serverGUID.bigEndian) { Array($0) })
            reply.append(0x00) // no security
            reply.append(contentsOf: withUnsafeBytes(of: mtu) { Array($0) })

            sendPacket(reply, to: &addr, len: len, fd: fd)
            DispatchQueue.main.async {
                self.handshakeCount += 1
                self.appendLog("接続リクエスト1を受信 (MTU応答)")
            }
            return
        }

        // 0x07: Open Connection Request 2 -> 0x08: Open Connection Reply 2
        if pid == 0x07 {
            guard data.count >= 25 else { return }
            let mtu = UInt16(1400).bigEndian
            var reply: [UInt8] = [0x08]
            reply.append(contentsOf: raknetMagic)
            reply.append(contentsOf: withUnsafeBytes(of: serverGUID.bigEndian) { Array($0) })

            // IPv4 encoded address (inverted octets per RakNet spec)
            let ipBytes = withUnsafeBytes(of: addr.sin_addr.s_addr) { Array($0) }
            reply.append(0x04)
            for b in ipBytes { reply.append(~b) }
            reply.append(contentsOf: withUnsafeBytes(of: addr.sin_port) { Array($0) })
            reply.append(contentsOf: withUnsafeBytes(of: mtu) { Array($0) })
            reply.append(0x00) // encryption disabled

            sendPacket(reply, to: &addr, len: len, fd: fd)
            DispatchQueue.main.async {
                self.handshakeCount += 1
                self.appendLog("接続リクエスト2に応答 (RakNetハンドシェイク完了)")
            }
        }
    }

    private func sendPacket(_ bytes: [UInt8], to addr: inout sockaddr_in, len: socklen_t, fd: Int32) {
        withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { ptr in
                _ = sendto(fd, bytes, bytes.count, 0, ptr, len)
            }
        }
    }

    private func appendLog(_ msg: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let line = "[\(fmt.string(from: Date()))] \(msg)"
        recentLogs.insert(line, at: 0)
        if recentLogs.count > 20 {
            recentLogs = Array(recentLogs.prefix(20))
        }
    }

    static func fetchWiFiIP() -> String {
        var address = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return address }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            guard let ifaAddr = interface.ifa_addr else { continue }
            let addrFamily = ifaAddr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(ifaAddr, socklen_t(ifaAddr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                    address = String(cString: hostname)
                    break
                }
            }
        }
        return address
    }
}
