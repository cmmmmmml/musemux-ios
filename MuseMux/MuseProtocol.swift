import Foundation
import CryptoKit

// MARK: - Errors

enum MuseError: LocalizedError {
    case message(String)
    case timeout
    case auth(String)
    case gateway(Int, String)

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .timeout: return "连接 Muse 超时"
        case .auth(let m): return m
        case .gateway(let code, let body):
            if body.isEmpty { return "Muse 网关错误 HTTP \(code)" }
            return "Muse 网关错误 HTTP \(code)：\(body.prefix(180))"
        }
    }
}

// MARK: - Minimal protobuf wire codec

struct PBWriter {
    var data: [UInt8] = []

    mutating func varint(_ value: UInt64) {
        var v = value
        while true {
            var byte = UInt8(v & 0x7f)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            data.append(byte)
            if v == 0 { break }
        }
    }

    mutating func tag(_ field: Int, _ wire: Int) {
        varint(UInt64((field << 3) | wire))
    }

    mutating func uint(_ field: Int, _ value: UInt64) {
        tag(field, 0)
        varint(value)
    }

    mutating func bool(_ field: Int, _ value: Bool) {
        uint(field, value ? 1 : 0)
    }

    mutating func bytes(_ field: Int, _ value: Data) {
        tag(field, 2)
        varint(UInt64(value.count))
        data.append(contentsOf: value)
    }

    mutating func string(_ field: Int, _ value: String) {
        bytes(field, Data(value.utf8))
    }
}

struct PBReader {
    let bytes: [UInt8]
    var pos: Int = 0

    init(_ data: Data) { bytes = [UInt8](data) }
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var remaining: Int { bytes.count - pos }
    var isAtEnd: Bool { pos >= bytes.count }

    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard pos < bytes.count else { throw MuseError.message("protobuf 数据截断") }
            let b = bytes[pos]
            pos += 1
            if shift < 64 { result |= UInt64(b & 0x7f) << shift }
            if (b & 0x80) == 0 { return result }
            shift += 7
            if shift > 70 { throw MuseError.message("protobuf varint 过长") }
        }
    }

    mutating func readBytes() throws -> Data {
        let len = Int(try readVarint())
        guard len >= 0, pos + len <= bytes.count else { throw MuseError.message("protobuf 长度越界") }
        let d = Data(bytes[pos..<(pos + len)])
        pos += len
        return d
    }

    mutating func readString() throws -> String {
        String(data: try readBytes(), encoding: .utf8) ?? ""
    }

    mutating func nextField() throws -> (field: Int, wire: Int)? {
        if pos >= bytes.count { return nil }
        let key = try readVarint()
        return (Int(key >> 3), Int(key & 7))
    }

    mutating func skip(_ wire: Int) throws {
        switch wire {
        case 0: _ = try readVarint()
        case 1:
            guard pos + 8 <= bytes.count else { throw MuseError.message("protobuf 越界") }
            pos += 8
        case 2:
            let len = Int(try readVarint())
            guard pos + len <= bytes.count else { throw MuseError.message("protobuf 越界") }
            pos += len
        case 5:
            guard pos + 4 <= bytes.count else { throw MuseError.message("protobuf 越界") }
            pos += 4
        default:
            throw MuseError.message("不支持的 protobuf wire type \(wire)")
        }
    }
}

// MARK: - Gateway frames

struct NoiseTransportFrame {
    var chunkId: UInt64 = 0
    var chunkIndex: Int = 0
    var totalChunks: Int = 1
    var payload: Data = Data()

    init() {}

    init(chunkId: UInt64, chunkIndex: Int, totalChunks: Int, payload: Data) {
        self.chunkId = chunkId
        self.chunkIndex = chunkIndex
        self.totalChunks = totalChunks
        self.payload = payload
    }

    init(data: Data) throws {
        var r = PBReader(data)
        while let (field, wire) = try r.nextField() {
            switch (field, wire) {
            case (1, 0): chunkId = try r.readVarint()
            case (2, 0): chunkIndex = Int(try r.readVarint())
            case (3, 0): totalChunks = max(1, Int(try r.readVarint()))
            case (4, 2): payload = try r.readBytes()
            default: try r.skip(wire)
            }
        }
    }

    func encoded() -> Data {
        var w = PBWriter()
        w.uint(1, chunkId)
        w.uint(2, UInt64(chunkIndex))
        w.uint(3, UInt64(totalChunks))
        w.bytes(4, payload)
        return Data(w.data)
    }
}

struct GatewayResponse {
    var status: Int = 0
    var body: Data = Data()
    var endBody: Bool = false
}

struct GatewayBodyChunk {
    var data: Data = Data()
    var endBody: Bool = false
}

struct GatewayServiceFrame {
    var streamId: Int = 0
    var response: GatewayResponse?
    var bodyChunk: GatewayBodyChunk?
    var resetReason: String?

    init() {}

    init(data: Data) throws {
        var r = PBReader(data)
        while let (field, wire) = try r.nextField() {
            switch (field, wire) {
            case (1, 0):
                streamId = Int(try r.readVarint())
            case (3, 2):
                response = try Self.decodeResponse(try r.readBytes())
            case (4, 2):
                bodyChunk = try Self.decodeChunk(try r.readBytes())
            case (5, 2):
                resetReason = Self.decodeReset(try r.readBytes())
            default:
                try r.skip(wire)
            }
        }
    }

    private static func decodeResponse(_ data: Data) throws -> GatewayResponse {
        var out = GatewayResponse()
        var r = PBReader(data)
        while let (field, wire) = try r.nextField() {
            switch (field, wire) {
            case (1, 0): out.status = Int(try r.readVarint())
            case (3, 2): out.body.append(try r.readBytes())
            case (4, 0): out.endBody = (try r.readVarint()) != 0
            default: try r.skip(wire)
            }
        }
        return out
    }

    private static func decodeChunk(_ data: Data) throws -> GatewayBodyChunk {
        var out = GatewayBodyChunk()
        var r = PBReader(data)
        while let (field, wire) = try r.nextField() {
            switch (field, wire) {
            case (1, 2): out.data.append(try r.readBytes())
            case (2, 0): out.endBody = (try r.readVarint()) != 0
            default: try r.skip(wire)
            }
        }
        return out
    }

    private static func decodeReset(_ data: Data) -> String {
        var r = PBReader(data)
        var reason = "stream reset"
        while let (field, wire) = try? r.nextField() {
            if field == 2, wire == 2, let s = try? r.readString() { reason = s }
            else { try? r.skip(wire) }
        }
        return reason
    }
}

// MARK: - Noise_XX_25519_AESGCM_SHA256 (initiator, no PSK)

private func hmacSHA256(key: Data, data: Data) -> Data {
    let k = SymmetricKey(data: key)
    return Data(HMAC<SHA256>.authenticationCode(for: data, using: k))
}

private func dhSecret(_ priv: Curve25519.KeyAgreement.PrivateKey,
                      _ pub: Curve25519.KeyAgreement.PublicKey) throws -> Data {
    let shared = try priv.sharedSecretFromKeyAgreement(with: pub)
    return shared.withUnsafeBytes { Data($0) }
}

final class NoiseCipherState {
    let key: Data?
    var nonce: UInt64 = 0

    init(key: Data?) { self.key = key }

    private func nonceData() -> Data {
        var bytes = [UInt8](repeating: 0, count: 12)
        var n = nonce
        for i in 0..<8 {
            bytes[4 + i] = UInt8(n & 0xff)
            n >>= 8
        }
        return Data(bytes)
    }

    func encrypt(_ plaintext: Data, ad: Data = Data()) throws -> Data {
        guard let key else { return plaintext }
        let nonceObj = try AES.GCM.Nonce(data: nonceData())
        let box = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key), nonce: nonceObj, authenticating: ad)
        nonce &+= 1
        return box.ciphertext + box.tag
    }

    func decrypt(_ ciphertext: Data, ad: Data = Data()) throws -> Data {
        guard let key else { return ciphertext }
        guard ciphertext.count >= 16 else { throw MuseError.message("Noise 密文过短") }
        let ct = Data(ciphertext.prefix(ciphertext.count - 16))
        let tag = Data(ciphertext.suffix(16))
        let nonceObj = try AES.GCM.Nonce(data: nonceData())
        let box = try AES.GCM.SealedBox(nonce: nonceObj, ciphertext: ct, tag: tag)
        let plain = try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: ad)
        nonce &+= 1
        return plain
    }
}

final class NoiseInitiator {
    private var h: Data
    private var ck: Data
    private var cipher: NoiseCipherState

    private let staticPriv = Curve25519.KeyAgreement.PrivateKey()
    private var ephemeralPriv: Curve25519.KeyAgreement.PrivateKey?
    private var remoteEphemeral: Curve25519.KeyAgreement.PublicKey?
    private var remoteStatic: Curve25519.KeyAgreement.PublicKey?

    init() {
        var name = Data("Noise_XX_25519_AESGCM_SHA256".utf8)
        if name.count <= 32 {
            name.append(Data(repeating: 0, count: 32 - name.count))
        } else {
            name = Data(SHA256.hash(data: name))
        }
        h = name
        ck = name
        cipher = NoiseCipherState(key: nil)
    }

    private func mixHash(_ data: Data) {
        var joined = h
        joined.append(data)
        h = Data(SHA256.hash(data: joined))
    }

    private func mixKey(_ ikm: Data) {
        let temp = hmacSHA256(key: ck, data: ikm)
        let o1 = hmacSHA256(key: temp, data: Data([0x01]))
        let o2 = hmacSHA256(key: temp, data: o1 + Data([0x02]))
        ck = o1
        cipher = NoiseCipherState(key: o2)
    }

    private func encryptAndHash(_ plaintext: Data) throws -> Data {
        let c = try cipher.encrypt(plaintext, ad: h)
        mixHash(c)
        return c
    }

    private func decryptAndHash(_ ciphertext: Data) throws -> Data {
        let p = try cipher.decrypt(ciphertext, ad: h)
        mixHash(ciphertext)
        return p
    }

    func writeMsg1() throws -> Data {
        let eph = Curve25519.KeyAgreement.PrivateKey()
        ephemeralPriv = eph
        let pub = eph.publicKey.rawRepresentation
        mixHash(pub)
        var out = pub
        out.append(try encryptAndHash(Data()))
        return out
    }

    func readMsg2(_ message: Data) throws -> Data {
        guard let eph = ephemeralPriv else { throw MuseError.message("Noise 状态错误") }
        guard message.count >= 32 + 48 + 16 else { throw MuseError.message("Noise 握手响应过短") }
        let reData = message.prefix(32)
        let re = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(reData))
        remoteEphemeral = re
        mixHash(Data(reData))

        mixKey(try dhSecret(eph, re))

        let sStart = message.startIndex + 32
        let sEnd = sStart + 48
        let sPlain = try decryptAndHash(Data(message[sStart..<sEnd]))
        guard sPlain.count == 32 else { throw MuseError.message("Noise 静态公钥无效") }
        let rs = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: sPlain)
        remoteStatic = rs

        mixKey(try dhSecret(eph, rs))

        let payloadCipher = Data(message[sEnd..<message.endIndex])
        return try decryptAndHash(payloadCipher)
    }

    func writeMsg3() throws -> Data {
        guard let re = remoteEphemeral else { throw MuseError.message("Noise 状态错误") }
        var out = try encryptAndHash(staticPriv.publicKey.rawRepresentation)
        mixKey(try dhSecret(staticPriv, re))
        out.append(try encryptAndHash(Data()))
        return out
    }

    func split() -> (NoiseCipherState, NoiseCipherState) {
        let temp = hmacSHA256(key: ck, data: Data())
        let k1 = hmacSHA256(key: temp, data: Data([0x01]))
        let k2 = hmacSHA256(key: temp, data: k1 + Data([0x02]))
        return (NoiseCipherState(key: k1), NoiseCipherState(key: k2))
    }
}

// MARK: - HTTPS auth (muse.ai)

enum MuseREST {
    static let origin = "https://muse.ai"
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    static func normalizeCookie(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\u{feff}", with: "")
        if s.lowercased().hasPrefix("cookie:") {
            s = String(s.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.contains("hatch_sess=") { return s }
        // A bare hatch_sess value is accepted as well.
        if !s.isEmpty { return "hatch_sess=\(s)" }
        return ""
    }

    static func headers(cookie: String, accessToken: String? = nil, json: Bool = true) -> [String: String] {
        var h: [String: String] = [
            "User-Agent": userAgent,
            "Referer": "https://muse.ai/",
            "Origin": "https://muse.ai",
            "Accept": "application/json, text/plain, */*",
            "Cookie": cookie,
        ]
        if json { h["Content-Type"] = "application/json" }
        if let accessToken { h["Authorization"] = "Bearer \(accessToken)" }
        return h
    }

    private static func request(_ url: URL, method: String, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body { req.httpBody = body }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data)
    }

    private static func jsonObject(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// POST /api/auth/check -> short-lived access token
    static func accessToken(cookie rawCookie: String) async throws -> String {
        let cookie = normalizeCookie(rawCookie)
        guard !cookie.isEmpty else { throw MuseError.auth("缺少 Muse 会话密钥") }
        let url = URL(string: origin + "/api/auth/check")!
        let (status, data) = try await request(url, method: "POST", headers: headers(cookie: cookie), body: Data("{}".utf8))
        let obj = jsonObject(data)
        if status == 401 || status == 403 { throw MuseError.auth("Muse 登录已过期或会话密钥无效") }
        if let token = obj["access_token"] as? String, !token.isEmpty { return token }
        if (obj["ok"] as? Bool) == true {
            // Older responses may only return ok; fetch token from cookie-backed endpoint again.
            throw MuseError.auth("Muse 未返回 access_token（会话可能未登录）")
        }
        throw MuseError.auth("Muse 登录验证失败（HTTP \(status)）")
    }

    /// GET /api/session -> personal VM id
    static func vmId(cookie rawCookie: String) async throws -> String {
        let cookie = normalizeCookie(rawCookie)
        let url = URL(string: origin + "/api/session")!
        let (status, data) = try await request(url, method: "GET", headers: headers(cookie: cookie, json: false), body: nil)
        let obj = jsonObject(data)
        if status == 401 || status == 403 { throw MuseError.auth("Muse 会话未登录") }
        if let vm = obj["vm_id"] as? String, !vm.isEmpty { return vm }
        if let issue = obj["vm_resolution_issue"] as? [String: Any] {
            throw MuseError.message("Muse 个人实例暂不可用：\(issue["kind"] as? String ?? "unknown")")
        }
        throw MuseError.auth("无法获取 Muse 实例 ID（HTTP \(status)）")
    }

    /// POST /api/hatch/token -> gateway token
    static func hatchToken(cookie rawCookie: String, accessToken: String, vmId: String) async throws -> String {
        let cookie = normalizeCookie(rawCookie)
        let url = URL(string: origin + "/api/hatch/token")!
        let body = try JSONSerialization.data(withJSONObject: [
            "vmAddress": "wss://\(vmId).metaaivm.com/",
            "vmName": vmId
        ])
        let (status, data) = try await request(url, method: "POST", headers: headers(cookie: cookie, accessToken: accessToken), body: body)
        let obj = jsonObject(data)
        if status == 401 || status == 403 { throw MuseError.auth("Muse 登录已过期") }
        if let token = obj["token"] as? String, !token.isEmpty { return token }
        throw MuseError.auth("Muse 网关令牌获取失败（HTTP \(status)）")
    }

    static func wake(cookie rawCookie: String, accessToken: String, vmId: String) async {
        let cookie = normalizeCookie(rawCookie)
        guard let url = URL(string: origin + "/api/hatch/vm/wake") else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["vm_id": vmId, "retry_count": 0])
        _ = try? await request(url, method: "POST", headers: headers(cookie: cookie, accessToken: accessToken), body: body)
    }

    /// Full native login check: verifies cookie, VM and gateway token directly against Muse.
    static func validate(cookie rawCookie: String) async throws -> (cookie: String, vmId: String) {
        let cookie = normalizeCookie(rawCookie)
        let access = try await accessToken(cookie: cookie)
        let vm = try await vmId(cookie: cookie)
        _ = try await hatchToken(cookie: cookie, accessToken: access, vmId: vm)
        return (cookie, vm)
    }
}

// MARK: - Native Muse gateway (Noise WebSocket, direct API)

actor MuseGateway {
    private let cookie: String
    private let vmId: String
    private var accessToken: String
    private var hatchTokenValue: String
    private var urlSession: URLSession?
    private var ws: URLSessionWebSocketTask?
    private var sendCipher: NoiseCipherState?
    private var recvCipher: NoiseCipherState?
    private var nextStreamId: Int = 1
    private var chunkBuffers: [UInt64: [Int: Data]] = [:]

    private init(cookie: String, vmId: String, accessToken: String, hatchToken: String) {
        self.cookie = cookie
        self.vmId = vmId
        self.accessToken = accessToken
        self.hatchTokenValue = hatchToken
    }


    static func connect(cookie rawCookie: String) async throws -> MuseGateway {
        let cookie = MuseREST.normalizeCookie(rawCookie)
        guard !cookie.isEmpty else { throw MuseError.auth("缺少 Muse 会话密钥") }
        let access = try await MuseREST.accessToken(cookie: cookie)
        let vm = try await MuseREST.vmId(cookie: cookie)
        let token = try await MuseREST.hatchToken(cookie: cookie, accessToken: access, vmId: vm)
        let gw = MuseGateway(cookie: cookie, vmId: vm, accessToken: access, hatchToken: token)
        try await gw.openWithRetry()
        return gw
    }

    private func openWithRetry() async throws {
        var lastError: Error = MuseError.message("连接失败")
        for attempt in 0..<3 {
            do {
                try await openOnce()
                return
            } catch {
                lastError = error
                await MuseREST.wake(cookie: cookie, accessToken: accessToken, vmId: vmId)
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: UInt64(1_200_000_000 * (attempt + 1)))
                }
            }
        }
        throw lastError
    }

    private func openOnce() async throws {
        closeCurrent()
        let encodedToken = hatchTokenValue.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? hatchTokenValue
        let encodedVM = vmId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? vmId
        guard let url = URL(string: "wss://hatch.metaaivm.com/v1/noise?vm_id=\(encodedVM)&auth_token=\(encodedToken)&app_id=hatch-web") else {
            throw MuseError.message("网关地址无效")
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.setValue("https://muse.ai", forHTTPHeaderField: "Origin")
        req.setValue("https://muse.ai/", forHTTPHeaderField: "Referer")
        req.setValue(MuseREST.userAgent, forHTTPHeaderField: "User-Agent")
        let task = session.webSocketTask(with: req)
        task.resume()
        urlSession = session
        ws = task

        // Noise XX: -> e / <- e, ee, s, es / -> s, se
        let noise = NoiseInitiator()
        let m1 = try noise.writeMsg1()
        do {
            try await task.send(.data(m1))
            let m2 = try await receiveRaw(timeout: 18)
            _ = try noise.readMsg2(m2)
            let m3 = try noise.writeMsg3()
            try await task.send(.data(m3))
        } catch {
            closeCurrent()
            throw error
        }
        let (send, recv) = noise.split()
        sendCipher = send
        recvCipher = recv
    }

    private func closeCurrent() {
        ws?.cancel(with: .goingAway, reason: nil)
        ws = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        sendCipher = nil
        recvCipher = nil
        chunkBuffers.removeAll()
    }

    private func receiveRaw(timeout: TimeInterval) async throws -> Data {
        guard let task = ws else { throw MuseError.message("Muse 网关未连接") }
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                let msg = try await task.receive()
                switch msg {
                case .data(let d): return d
                case .string(let s): return Data(s.utf8)
                @unknown default: throw MuseError.message("未知 WebSocket 消息")
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                throw MuseError.timeout
            }
            guard let first = try await group.next() else { throw MuseError.timeout }
            group.cancelAll()
            return first
        }
    }

    private func sendEncrypted(_ plaintext: Data) async throws {
        guard let task = ws, let sendCipher else { throw MuseError.message("Muse 网关未连接") }
        let ciphertext = try sendCipher.encrypt(plaintext)
        try await task.send(.data(ciphertext))
    }

    private func sendServiceFrame(streamId: Int, service: Int, request: Data) async throws {
        // NoiseTransportFrame payload limit: split before the 60 KB Noise message cap.
        let maxChunk = 55_000
        let total = max(1, (request.count + maxChunk - 1) / maxChunk)
        let chunkId = UInt64.random(in: 1..<UInt64.max)
        for index in 0..<total {
            let start = index * maxChunk
            let end = min(request.count, start + maxChunk)
            let part = request.subdata(in: start..<end)
            let transport = NoiseTransportFrame(chunkId: chunkId, chunkIndex: index, totalChunks: total, payload: part)
            try await sendEncrypted(transport.encoded())
        }
    }

    private func receiveServiceFrame(timeout: TimeInterval) async throws -> GatewayServiceFrame {
        guard let recvCipher else { throw MuseError.message("Muse 网关未连接") }
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { throw MuseError.timeout }
            let raw = try await receiveRaw(timeout: remaining)
            let plain = try recvCipher.decrypt(raw)
            let ntf = try NoiseTransportFrame(data: plain)
            let payload: Data
            if ntf.totalChunks <= 1 {
                payload = ntf.payload
            } else {
                var parts = chunkBuffers[ntf.chunkId] ?? [:]
                parts[ntf.chunkIndex] = ntf.payload
                chunkBuffers[ntf.chunkId] = parts
                if parts.count == ntf.totalChunks {
                    var joined = Data()
                    for i in 0..<ntf.totalChunks {
                        if let p = parts[i] { joined.append(p) }
                    }
                    chunkBuffers.removeValue(forKey: ntf.chunkId)
                    payload = joined
                } else {
                    continue
                }
            }
            // ServiceResponse { payload = 1 (ServiceFrame) }
            var outer = PBReader(payload)
            var frameData: Data?
            while let (field, wire) = try outer.nextField() {
                if field == 1, wire == 2 { frameData = try outer.readBytes() }
                else { try outer.skip(wire) }
            }
            guard let frameData else { continue }
            return try GatewayServiceFrame(data: frameData)
        }
    }

    private func addQuery(_ path: String, _ query: [String: String]) -> String {
        guard !query.isEmpty else { return path }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let pairs = query.keys.sorted().compactMap { key -> String? in
            guard let value = query[key] else { return nil }
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }
        guard !pairs.isEmpty else { return path }
        return path + (path.contains("?") ? "&" : "?") + pairs.joined(separator: "&")
    }

    private func openStream(streamId: Int, service: Int, http: String, path: String, bodyData: Data) async throws {
        var app = PBWriter()
        app.string(1, http)
        app.string(2, path)
        var h1 = PBWriter()
        h1.string(1, "x-request-id")
        h1.string(2, UUID().uuidString)
        app.bytes(3, Data(h1.data))
        if !bodyData.isEmpty {
            var h2 = PBWriter()
            h2.string(1, "content-type")
            h2.string(2, "application/json")
            app.bytes(3, Data(h2.data))
        }
        app.bytes(4, bodyData)
        app.bool(5, true)

        var frame = PBWriter()
        frame.uint(1, UInt64(streamId))
        frame.bytes(2, Data(app.data))

        var outer = PBWriter()
        outer.uint(1, UInt64(service))
        outer.bytes(2, Data(frame.data))
        try await sendServiceFrame(streamId: streamId, service: service, request: Data(outer.data))
    }

    /// Unary JSON call through the Noise gateway.
    func call(http: String = "GET", path: String, body: [String: Any]? = nil, query: [String: String] = [:], service: Int = 0, timeout: TimeInterval = 45) async throws -> Any {
        if ws == nil { try await openWithRetry() }
        var finalPath = path
        var bodyData = Data()
        if http.uppercased() == "GET" {
            var merged = query
            if let body {
                for (k, v) in body {
                    if let s = v as? String { merged[k] = s }
                    else if let n = v as? NSNumber { merged[k] = n.stringValue }
                    else if let b = v as? Bool { merged[k] = b ? "true" : "false" }
                    else { merged[k] = String(describing: v) }
                }
            }
            finalPath = addQuery(path, merged)
        } else if let body {
            bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        let sid = nextStreamId
        nextStreamId += 1
        try await openStream(streamId: sid, service: service, http: http.uppercased(), path: finalPath, bodyData: bodyData)

        var status: Int?
        var collected = Data()
        var done = false
        let deadline = Date().addingTimeInterval(timeout)
        while !done {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { throw MuseError.timeout }
            let sf = try await receiveServiceFrame(timeout: remaining)
            if sf.streamId != sid { continue }
            if let reason = sf.resetReason {
                throw MuseError.message("Muse 网关重置了请求：\(reason)")
            }
            if let resp = sf.response {
                status = resp.status
                if 200..<300 ~= resp.status { collected.append(resp.body) }
                else { collected.append(resp.body) }
                done = resp.endBody
            } else if let chunk = sf.bodyChunk {
                collected.append(chunk.data)
                done = chunk.endBody
            }
        }
        let code = status ?? 0
        if !(200..<300 ~= code) {
            let text = String(data: collected, encoding: .utf8) ?? ""
            throw MuseError.gateway(code, text)
        }
        if collected.isEmpty { return [String: Any]() }
        let obj = try JSONSerialization.jsonObject(with: collected, options: [.fragmentsAllowed])
        if let dict = obj as? [String: Any], let result = dict["result"] {
            return result
        }
        return obj
    }

    /// Fire-and-forget subscription (chat/stream). The stream id is reserved; its frames are ignored by unary calls.
    func openStreamCall(path: String, body: [String: Any], service: Int = 0) async throws {
        if ws == nil { try await openWithRetry() }
        let sid = nextStreamId
        nextStreamId += 1
        let bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        try await openStream(streamId: sid, service: service, http: "POST", path: path, bodyData: bodyData)
    }

    func close() async {
        ws?.cancel(with: .normalClosure, reason: nil)
        closeCurrent()
    }
}