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

struct MuseGatewayCreds {
    let cookie: String
    let vmId: String
    let vmName: String
    let gatewayUrl: String
    let authToken: String
    let notaryToken: String?
}

enum MuseREST {
    static let origin = "https://muse.ai"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"

    // Never let URLSession's shared cookie jar inject or merge stale cookies.
    private static let apiSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 45
        return URLSession(configuration: c)
    }()

    static func normalizeCookie(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\u{feff}", with: "")
        if s.lowercased().hasPrefix("cookie:") {
            s = String(s.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.contains("=") { return s }
        if !s.isEmpty { return "hatch_sess=\(s)" }
        return ""
    }

    /// Build a Cookie header from every muse.ai cookie held by WKWebView.
    /// Muse's edge checks the full signed-in cookie set, not just hatch_sess.
    static func buildCookieHeader(from cookies: [HTTPCookie]) -> String {
        let relevant = cookies.filter { c in
            guard !c.name.isEmpty else { return false }
            let d = c.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return d == "muse.ai" || d.hasSuffix(".muse.ai")
        }
        var byName: [String: HTTPCookie] = [:]
        for c in relevant {
            if let old = byName[c.name] {
                let oldExp = old.expiresDate ?? Date.distantFuture
                let newExp = c.expiresDate ?? Date.distantFuture
                let oldBroad = old.domain.hasPrefix(".")
                let newBroad = c.domain.hasPrefix(".")
                if (newBroad && !oldBroad) || (newBroad == oldBroad && newExp >= oldExp) {
                    byName[c.name] = c
                }
            } else {
                byName[c.name] = c
            }
        }
        return byName.keys.sorted().compactMap { k in
            byName[k].map { "\($0.name)=\($0.value)" }
        }.joined(separator: "; ")
    }

    static func headers(cookie: String, accessToken: String? = nil) -> [String: String] {
        var h: [String: String] = [
            "User-Agent": userAgent,
            "Referer": "https://muse.ai/",
            "Origin": "https://muse.ai",
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Cookie": cookie,
            "sec-ch-ua": "\"Chromium\";v=\"136\", \"Google Chrome\";v=\"136\", \"Not.A/Brand\";v=\"99\"",
            "sec-ch-ua-mobile": "?0",
            "sec-ch-ua-platform": "\"macOS\"",
            "sec-fetch-site": "same-origin",
            "sec-fetch-mode": "cors",
            "sec-fetch-dest": "empty",
        ]
        if let accessToken, !accessToken.isEmpty { h["Authorization"] = "Bearer \(accessToken)" }
        return h
    }

    private static func request(_ url: URL, method: String, headers: [String: String], body: Data?) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body { req.httpBody = body }
        let (data, response) = try await apiSession.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data)
    }

    private static func jsonObject(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func postJSON(_ path: String, cookie: String, body: [String: Any]) async throws -> (Int, Data) {
        guard let url = URL(string: origin + path) else { throw MuseError.message("无效接口地址") }
        let data = try JSONSerialization.data(withJSONObject: body, options: [])
        return try await request(url, method: "POST", headers: headers(cookie: cookie), body: data)
    }

    private static func authCheck(cookie: String) async throws {
        let (status, data) = try await postJSON("/api/auth/check", cookie: cookie, body: [:])
        let obj = jsonObject(data)
        if status == 401 || status == 403 {
            let text = String(data: data, encoding: .utf8) ?? ""
            if status == 403 && text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                throw MuseError.auth("Muse 站点风控拦截了验证请求(403)，请切换网络后重试")
            }
            throw MuseError.auth("Muse 登录已失效，请重新登录")
        }
        if let ok = obj["ok"] as? Bool {
            if ok { return }
            throw MuseError.auth("Muse 会话未登录")
        }
        if let token = obj["access_token"] as? String, !token.isEmpty { return }
        throw MuseError.auth("Muse 登录验证失败（HTTP \(status)）")
    }

    /// Current Muse flow: auth/check -> wake -> lease-vm (standard/hatch_vm) -> hatch/token (+ notary token).
    static func gatewayCreds(cookie rawCookie: String) async throws -> MuseGatewayCreds {
        let cookie = normalizeCookie(rawCookie)
        guard !cookie.isEmpty else { throw MuseError.auth("缺少 Muse 会话密钥") }
        try await authCheck(cookie: cookie)

        var lease: (vmId: String, vmName: String, gatewayUrl: String)?
        var lastMessage = ""
        let deadline = Date().addingTimeInterval(38)
        var round = 0
        while Date() < deadline && lease == nil {
            if round % 3 == 0 {
                _ = try? await postJSON("/api/hatch/vm/wake", cookie: cookie, body: ["retry_count": round])
            }
            for vmType in ["standard", "hatch_vm"] {
                if Date() >= deadline { break }
                let (status, data) = try await postJSON("/api/hatch/lease-vm", cookie: cookie, body: ["vmType": vmType])
                if status == 401 || status == 403 {
                    throw MuseError.auth("Muse 登录已失效，请重新登录")
                }
                if (200..<300).contains(status) {
                    let obj = jsonObject(data)
                    let state = (obj["status"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let gw = obj["gatewayUrl"] as? String ?? ""
                    let vmNameRaw = obj["vmName"] as? String ?? ""
                    let vmIdRaw = obj["vmId"] as? String ?? ""
                    let vmId = vmIdRaw.isEmpty ? vmNameRaw : vmIdRaw
                    let vmName = vmNameRaw.isEmpty ? vmId : vmNameRaw
                    if state.lowercased() == "assigned", !gw.isEmpty, !vmId.isEmpty {
                        lease = (vmId: vmId, vmName: vmName, gatewayUrl: gw)
                        break
                    }
                    let fatal: Set<String> = ["error", "failed", "disconnected", "suspended", "banned", "denied", "disabled"]
                    if fatal.contains(state.lowercased()) {
                        throw MuseError.auth("Muse 实例状态异常：\(state)")
                    }
                    if !state.isEmpty { lastMessage = "Muse 实例状态：\(state)" }
                } else if [429, 502, 503, 504].contains(status) {
                    lastMessage = "Muse 实例暂时不可用（HTTP \(status)）"
                } else {
                    lastMessage = "Muse 实例分配失败（HTTP \(status)）"
                }
            }
            if lease == nil && Date() < deadline {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                round += 1
            }
        }
        guard let lease else {
            throw MuseError.auth(lastMessage.isEmpty ? "Muse 实例暂未分配，请稍后再试" : lastMessage)
        }

        let (tokenStatus, tokenData) = try await postJSON(
            "/api/hatch/token",
            cookie: cookie,
            body: ["vmAddress": lease.gatewayUrl, "vmName": lease.vmName]
        )
        if tokenStatus == 401 || tokenStatus == 403 {
            throw MuseError.auth("Muse 登录已失效，请重新登录")
        }
        guard (200..<300).contains(tokenStatus) else {
            throw MuseError.auth("Muse 网关令牌获取失败（HTTP \(tokenStatus)）")
        }
        let tokenObj = jsonObject(tokenData)
        guard let authToken = tokenObj["token"] as? String, !authToken.isEmpty else {
            throw MuseError.auth("Muse 未返回网关令牌")
        }
        var notary = tokenObj["notary_token"] as? String
        if notary == nil || notary?.isEmpty == true {
            if let nres = try? await postJSON("/api/hatch/noise-notary-token", cookie: cookie, body: ["vmName": lease.vmName]) {
                let nobj = jsonObject(nres.1)
                notary = (nobj["notaryToken"] as? String) ?? (nobj["notary_token"] as? String)
            }
        }
        if let nt = notary, nt.hasPrefix("delegation.") {
            throw MuseError.auth("此账号使用的是机密 VM，需要网页端证明，暂不支持原生协议连接")
        }
        return MuseGatewayCreds(
            cookie: cookie,
            vmId: lease.vmId,
            vmName: lease.vmName,
            gatewayUrl: lease.gatewayUrl,
            authToken: authToken,
            notaryToken: notary
        )
    }

    static func wake(cookie rawCookie: String) async {
        let cookie = normalizeCookie(rawCookie)
        _ = try? await postJSON("/api/hatch/vm/wake", cookie: cookie, body: ["retry_count": 0])
    }

    /// Full native login check: auth/check + lease-vm + hatch/token directly against Muse.
    static func validate(cookie rawCookie: String) async throws -> (cookie: String, vmId: String) {
        let creds = try await gatewayCreds(cookie: rawCookie)
        return (creds.cookie, creds.vmId)
    }
}

// MARK: - Native Muse gateway (Noise WebSocket, direct API)

actor MuseGateway {
    private var creds: MuseGatewayCreds
    private var urlSession: URLSession?
    private var ws: URLSessionWebSocketTask?
    private var sendCipher: NoiseCipherState?
    private var recvCipher: NoiseCipherState?
    private var nextStreamId: Int = 1
    private var chunkBuffers: [UInt64: [Int: Data]] = [:]

    private init(creds: MuseGatewayCreds) {
        self.creds = creds
    }

    static func connect(cookie rawCookie: String) async throws -> MuseGateway {
        let creds = try await MuseREST.gatewayCreds(cookie: rawCookie)
        let gw = MuseGateway(creds: creds)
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
                if attempt < 2 {
                    await MuseREST.wake(cookie: creds.cookie)
                    if let fresh = try? await MuseREST.gatewayCreds(cookie: creds.cookie) {
                        creds = fresh
                    }
                    try? await Task.sleep(nanoseconds: UInt64(1_200_000_000 * (attempt + 1)))
                }
            }
        }
        throw lastError
    }

    private static func noiseURL(_ creds: MuseGatewayCreds) -> URL? {
        var raw = creds.gatewayUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("https://") { raw = "wss://" + String(raw.dropFirst(8)) }
        else if raw.hasPrefix("http://") { raw = "ws://" + String(raw.dropFirst(7)) }
        else if !raw.contains("://") {
            raw = raw.contains(".") ? ("wss://" + raw) : "wss://hatch.metaaivm.com/v1/noise"
        }
        if raw.isEmpty || !raw.contains(".") { raw = "wss://hatch.metaaivm.com/v1/noise" }
        let defaultURL = "wss://hatch.metaaivm.com/v1/noise"
        var comps: URLComponents
        if let parsed = URLComponents(string: raw), let host = parsed.host?.lowercased(), !host.isEmpty {
            let isPublic = host == "hatch.metaaivm.com" || host.hasSuffix(".metaaivm.com") || host.hasSuffix(".muse.ai") || host.hasSuffix(".meta.ai")
            // The lease-vm endpoint may hand out an internal-only hostname.
            // It is not resolvable from a phone, so fall back to Muse's public Noise gateway.
            if isPublic {
                comps = parsed
                comps.scheme = "wss"
                comps.path = "/v1/noise"
                comps.queryItems = nil
                comps.fragment = nil
            } else {
                comps = URLComponents(string: defaultURL)!
            }
        } else {
            comps = URLComponents(string: defaultURL)!
        }
        var items = [
            URLQueryItem(name: "vm_id", value: creds.vmId),
            URLQueryItem(name: "auth_token", value: creds.authToken),
            URLQueryItem(name: "app_id", value: "hatch-web"),
            URLQueryItem(name: "request_id", value: UUID().uuidString.lowercased()),
        ]
        if let nt = creds.notaryToken, !nt.isEmpty {
            items.append(URLQueryItem(name: "notary_token", value: nt))
        }
        comps.queryItems = items
        return comps.url
    }

    private func openOnce() async throws {
        closeCurrent()
        guard let url = Self.noiseURL(creds) else { throw MuseError.message("网关地址无效") }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.waitsForConnectivity = false
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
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
                    else if let b = v as? Bool { merged[k] = b ? "true" : "false" }
                    else if let n = v as? NSNumber { merged[k] = n.stringValue }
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
                collected.append(resp.body)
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

    /// Fire-and-forget subscription (chat/stream).
    func openStreamCall(path: String, body: [String: Any], service: Int = 0) async throws {
        if ws == nil { try await openWithRetry() }
        let sid = nextStreamId
        nextStreamId += 1
        let bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        try await openStream(streamId: sid, service: service, http: "POST", path: path, bodyData: bodyData)
    }

    func close() async {
        closeCurrent()
    }
}
