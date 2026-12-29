import AppKit
import CryptoKit
import FlutterMacOS
import Foundation
import LocalAuthentication
import NetworkExtension
import Security

public class IslandTunnelPlugin: NSObject, FlutterPlugin {
    static let appIdentifier = Bundle.main.bundleIdentifier ?? "org.purplenoodlesoop.island"
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "island"
    static let extensionIdentifier = "\(appIdentifier).tunnel.system"
    static let kemLifetime: TimeInterval = 120
    static let lockQueue = DispatchQueue(label: "org.purplenoodlesoop.island.lock", qos: .userInitiated)
    static let wantedKey = "island.wanted"
    static let edgeMessage = "edge="
    private var kemKeys: [Int: (key: Any, born: TimeInterval)] = [:]
    private var nextKem = 1
    private var migrated = false

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "island/tunnel", binaryMessenger: registrar.messenger)
        registrar.addMethodCallDelegate(IslandTunnelPlugin(), channel: channel)
        FlutterEventChannel(name: "island/network", binaryMessenger: registrar.messenger).setStreamHandler(Sites())
        FlutterEventChannel(name: "island/events", binaryMessenger: registrar.messenger).setStreamHandler(Pushes())
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "keyPair":
            let key = Curve25519.KeyAgreement.PrivateKey()
            result([
                "private": key.rawRepresentation.base64EncodedString(),
                "public": key.publicKey.rawRepresentation.base64EncodedString(),
            ])
        case "publicKey":
            guard let raw = (call.arguments as? String).flatMap({ Data(base64Encoded: $0) }),
                  let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw)
            else {
                result(FlutterError(code: "tunnel", message: "not a WireGuard key", details: nil))
                return
            }
            result(key.publicKey.rawRepresentation.base64EncodedString())
        case "x25519":
            let arguments = call.arguments as? [String: Any]
            Self.agree(
                own: (arguments?["private"] as? String).flatMap { Data(base64Encoded: $0) },
                peer: (arguments?["peer"] as? String).flatMap { Data(base64Encoded: $0) },
                result: result
            )
        case "kemKeyPair":
            result(kemKeyPair())
        case "kemDecapsulate":
            let arguments = call.arguments as? [String: Any]
            result(kemDecapsulate(
                handle: arguments?["handle"] as? Int,
                ciphertext: (arguments?["ciphertext"] as? FlutterStandardTypedData)?.data
            ))
        case "kemEncapsulate":
            result(kemEncapsulate((call.arguments as? FlutterStandardTypedData)?.data))
        case "lockPublic":
            result(lockPublic())
        case "lockCreate":
            lockCreate(result: result)
        case "lockSign":
            let arguments = call.arguments as? [String: Any]
            lockSign(
                message: (arguments?["message"] as? FlutterStandardTypedData)?.data,
                reason: arguments?["reason"] as? String,
                result: result
            )
        case "lockVerify":
            let arguments = call.arguments as? [String: Any]
            let bytes = { (name: String) in (arguments?[name] as? FlutterStandardTypedData)?.data }
            guard #available(macOS 26.0, *) else {
                result(false)
                return
            }
            let ed25519Public = bytes("ed25519Public")
            let mlDsaPublic = bytes("mlDsaPublic")
            let message = bytes("message")
            let ed25519Signature = bytes("ed25519Signature")
            let mlDsaSignature = bytes("mlDsaSignature")
            DispatchQueue.global(qos: .userInitiated).async {
                let answer = Lock.verify(
                    ed25519Public: ed25519Public,
                    mlDsaPublic: mlDsaPublic,
                    message: message,
                    ed25519Signature: ed25519Signature,
                    mlDsaSignature: mlDsaSignature
                )
                DispatchQueue.main.async { result(answer) }
            }
        case "lockPublicFromSeeds":
            let seeds = (call.arguments as? FlutterStandardTypedData)?.data
            guard #available(macOS 26.0, *) else {
                Self.wipe(seeds)
                result(FlutterError(code: "lock", message: "the lock key needs macOS 26", details: nil))
                return
            }
            result(Self.fromSeeds(seeds) { $0.publicMap })
        case "lockSignWithSeeds":
            let arguments = call.arguments as? [String: Any]
            let seeds = (arguments?["seeds"] as? FlutterStandardTypedData)?.data
            guard #available(macOS 26.0, *), let message = (arguments?["message"] as? FlutterStandardTypedData)?.data else {
                Self.wipe(seeds)
                result(FlutterError(code: "lock", message: "signing with seeds needs macOS 26 and a message", details: nil))
                return
            }
            result(Self.fromSeeds(seeds) { Self.signed(message, by: $0) })
        case "copySecret":
            let arguments = call.arguments as? [String: Any]
            copySecret(arguments?["text"] as? String ?? "", after: arguments?["seconds"] as? Int ?? 60)
            result(nil)
        case "prepare":
            Task { result(await self.manager(save: false) != nil) }
        case "apply":
            let options = call.arguments as? [String: Any]
            let text = call.arguments as? String ?? options?["config"] as? String ?? ""
            let edge = options?["edge"] as? String
            Task { result(await self.apply(text, edge: edge)) }
        case "down":
            Task {
                let manager = await self.existing()
                IslandLog.record(.tunnel, "stop asked while the system shows \(Self.named(manager?.connection.status))")
                manager?.connection.stopVPNTunnel()
                result(nil)
            }
        case "running":
            Task { result(await self.running()) }
        case "handshakes":
            Task { result(await self.handshakes()) }
        case "listenPort":
            Task { result(await self.listenPort()) }
        case "wanted":
            result(Self.wanted)
        case "setWanted":
            let on = call.arguments as? Bool ?? false
            if Self.wanted != on {
                IslandLog.record(.follow, on ? "turned on by the owner" : "turned off by the owner")
            }
            UserDefaults.standard.set(on, forKey: Self.wantedKey)
            result(nil)
        case "state":
            Task { result(Self.named(await self.existing()?.connection.status)) }
        case "pushes":
            result(true)
        case "log":
            let arguments = call.arguments as? [String: Any]
            let category = (arguments?["category"] as? String).flatMap(IslandLog.Category.init(rawValue:)) ?? .follow
            IslandLog.record(category, arguments?["message"] as? String ?? "", error: arguments?["error"] as? Bool ?? false)
            result(nil)
        case "lastError":
            Task { result(await self.lastError()) }
        case "readLog":
            let since = ((call.arguments as? [String: Any])?["since"] as? NSNumber)
                .map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
            Task {
                let tunnel = await self.tunnelLog()
                DispatchQueue.global(qos: .utility).async {
                    let text = IslandLog.merged(
                        IslandLog.tail(IslandLog.read(), since: since),
                        IslandLog.tail(tunnel, since: since)
                    )
                    DispatchQueue.main.async { result(text) }
                }
            }
        case "extension":
            result(Activation.shared.shown)
        case "openApproval":
            Activation.openApproval()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    static var wanted: Bool {
        UserDefaults.standard.object(forKey: wantedKey) == nil || UserDefaults.standard.bool(forKey: wantedKey)
    }

    static func named(_ status: NEVPNStatus?) -> String {
        switch status {
        case .connected: return "connected"
        case .connecting, .reasserting: return "connecting"
        case .disconnecting: return "disconnecting"
        default: return "disconnected"
        }
    }

    private func dropStaleKem() {
        let now = ProcessInfo.processInfo.systemUptime
        kemKeys = kemKeys.filter { now - $0.value.born < Self.kemLifetime }
    }

    private func kemKeyPair() -> Any {
        dropStaleKem()
        guard #available(macOS 26.0, *) else {
            return FlutterError(code: "kem", message: "ML-KEM needs macOS 26", details: nil)
        }
        do {
            let key = try MLKEM768.PrivateKey()
            let handle = nextKem
            nextKem += 1
            kemKeys[handle] = (key: key, born: ProcessInfo.processInfo.systemUptime)
            return ["handle": handle, "public": FlutterStandardTypedData(bytes: key.publicKey.rawRepresentation)]
        } catch {
            return FlutterError(code: "kem", message: error.localizedDescription, details: nil)
        }
    }

    private func kemDecapsulate(handle: Int?, ciphertext: Data?) -> Any {
        let stored = handle.flatMap { kemKeys.removeValue(forKey: $0) }
        guard #available(macOS 26.0, *), let key = stored?.key as? MLKEM768.PrivateKey, let ciphertext else {
            dropStaleKem()
            return FlutterError(code: "kem", message: "no such ML-KEM key", details: nil)
        }
        do {
            let secret = try key.decapsulate(ciphertext)
            return FlutterStandardTypedData(bytes: secret.withUnsafeBytes { Data($0) })
        } catch {
            dropStaleKem()
            return FlutterError(code: "kem", message: error.localizedDescription, details: nil)
        }
    }

    private func kemEncapsulate(_ key: Data?) -> Any {
        guard #available(macOS 26.0, *) else {
            return FlutterError(code: "kem", message: "ML-KEM needs macOS 26", details: nil)
        }
        guard let key, key.count == 1184 else {
            return FlutterError(code: "kem", message: "not an ML-KEM-768 encapsulation key", details: nil)
        }
        do {
            let encapsulated = try MLKEM768.PublicKey(rawRepresentation: key).encapsulate()
            return [
                "ciphertext": FlutterStandardTypedData(bytes: encapsulated.encapsulated),
                "secret": FlutterStandardTypedData(bytes: encapsulated.sharedSecret.withUnsafeBytes { Data($0) }),
            ]
        } catch {
            return FlutterError(code: "kem", message: error.localizedDescription, details: nil)
        }
    }

    private func lockPublic() -> Any? {
        guard #available(macOS 26.0, *), case .success(let keys?) = Lock.publicKeys() else {
            return nil
        }
        return keys
    }

    private func lockCreate(result: @escaping FlutterResult) {
        guard #available(macOS 26.0, *) else {
            result(FlutterError(code: "lock", message: "the lock key needs macOS 26", details: nil))
            return
        }
        Self.lockQueue.async {
            let answer: Any
            switch Lock.create() {
            case .success(let keys):
                answer = keys
            case .failure(let failure):
                answer = FlutterError(code: "lock", message: "the lock key could not be made ready: \(failure)", details: nil)
            }
            DispatchQueue.main.async { result(answer) }
        }
    }

    private func lockSign(message: Data?, reason: String?, result: @escaping FlutterResult) {
        guard #available(macOS 26.0, *) else {
            result(FlutterError(code: "lock", message: "the lock key needs macOS 26", details: nil))
            return
        }
        guard let message, let reason, !reason.isEmpty else {
            result(FlutterError(code: "lock", message: "lockSign needs a message and a reason", details: nil))
            return
        }
        Self.lockQueue.async {
            let answer: Any
            switch Lock.unlock(reason: reason) {
            case .success(let lock):
                answer = Self.signed(message, by: lock)
            case .failure(.status(let status)) where status == errSecUserCanceled:
                answer = FlutterError(code: "cancelled", message: "the owner did not confirm", details: nil)
            case .failure(.status(let status)) where status == errSecItemNotFound:
                answer = FlutterError(code: "lock", message: "there is no lock key", details: nil)
            case .failure(let failure):
                answer = FlutterError(code: "lock", message: "\(failure)", details: nil)
            }
            DispatchQueue.main.async { result(answer) }
        }
    }

    @available(macOS 26.0, *)
    private static func fromSeeds(_ seeds: Data?, use: (Lock) -> Any) -> Any {
        defer { wipe(seeds) }
        guard let seeds, seeds.count == 64, let lock = Lock.decoded(seeds) else {
            return FlutterError(code: "lock", message: "the seeds do not make a lock key", details: nil)
        }
        return use(lock)
    }

    private static func agree(own: Data?, peer: Data?, result: FlutterResult) {
        defer { wipe(own) }
        guard let own, let peer,
              let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: own),
              let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer),
              let shared = try? key.sharedSecretFromKeyAgreement(with: theirs)
        else {
            result(FlutterError(code: "tunnel", message: "not a pair of WireGuard keys", details: nil))
            return
        }
        let agreed = shared.withUnsafeBytes { Data($0) }
        result(FlutterStandardTypedData(bytes: agreed))
        wipe(agreed)
    }

    private static func wipe(_ data: Data?) {
        data?.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress {
                _ = memset_s(UnsafeMutableRawPointer(mutating: base), bytes.count, 0, bytes.count)
            }
        }
    }

    private func copySecret(_ text: String, after seconds: Int) {
        let pasteboard = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let written = pasteboard.changeCount
        // Clock 6 of docs/reactive.md: a deadline the owner set, not a way to
        // notice anything.
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) {
            if pasteboard.changeCount == written {
                pasteboard.clearContents()
            }
        }
    }

    @available(macOS 26.0, *)
    private static func signed(_ message: Data, by lock: Lock) -> Any {
        do {
            return [
                "ed25519": FlutterStandardTypedData(bytes: try lock.ed25519.signature(for: message)),
                "mlDsa": FlutterStandardTypedData(bytes: try lock.mlDsa.signature(for: message)),
            ]
        } catch {
            return FlutterError(code: "lock", message: error.localizedDescription, details: nil)
        }
    }

    private func existing() async -> NETunnelProviderManager? {
        await Self.existing()
    }

    static func existing() async -> NETunnelProviderManager? {
        (try? await NETunnelProviderManager.loadAllFromPreferences())?.first { provider(of: $0) == extensionIdentifier }
    }

    // Waits for the system to push a state outside `states`. Clock 5 of
    // docs/reactive.md: one backstop, far longer than a start or a stop
    // takes, says so in the log and goes on if that push never comes.
    private static func leaving(_ states: Set<NEVPNStatus>, of session: NEVPNConnection, within seconds: Int) async {
        guard states.contains(session.status) else {
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let wait = Waiting()
            let finish = { (late: Bool) in
                guard !wait.done else {
                    return
                }
                wait.done = true
                wait.observer.map(NotificationCenter.default.removeObserver)
                if late {
                    IslandLog.record(.tunnel, "the system still shows \(named(session.status)) after \(seconds) s: going on")
                }
                continuation.resume()
            }
            wait.observer = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: session, queue: .main) { _ in
                if !states.contains(session.status) {
                    finish(false)
                }
            }
            DispatchQueue.main.async {
                if !states.contains(session.status) {
                    finish(false)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) { finish(true) }
        }
    }

    private static func provider(of manager: NETunnelProviderManager) -> String? {
        (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
    }

    @MainActor
    private func migrate() async {
        guard !migrated else {
            return
        }
        guard let all = try? await NETunnelProviderManager.loadAllFromPreferences() else {
            return
        }
        var left = false
        for old in all where Self.provider(of: old) != Self.extensionIdentifier {
            let named = Self.provider(of: old) ?? "no provider"
            IslandLog.record(.tunnel, "removing the VPN configuration of the old tunnel \(named)")
            old.connection.stopVPNTunnel()
            do {
                try await old.removeFromPreferences()
            } catch {
                left = true
                IslandLog.record(.tunnel, "the old VPN configuration of \(named) could not be removed: \(error.localizedDescription)", error: true)
            }
        }
        migrated = !left
    }

    private func saved(_ manager: NETunnelProviderManager) async -> NETunnelProviderManager? {
        let configured = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        configured.providerBundleIdentifier = Self.extensionIdentifier
        configured.serverAddress = Self.appName
        configured.providerConfiguration = configured.providerConfiguration?.filter { $0.key != "config" }
        manager.protocolConfiguration = configured
        manager.localizedDescription = Self.appName
        manager.isEnabled = true
        do {
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            return manager
        } catch {
            return nil
        }
    }

    private func manager(save: Bool) async -> NETunnelProviderManager? {
        guard await Activation.shared.ready() else {
            return nil
        }
        await migrate()
        if let found = await existing(), !save {
            return found
        }
        return await saved(await existing() ?? NETunnelProviderManager())
    }

    private func apply(_ text: String, edge: String?) async -> Any? {
        let edgeStored = TunnelKeychain.store(edge, account: "edge")
        let configStored = TunnelKeychain.store(text)
        let stored = configStored == errSecSuccess ? edgeStored : configStored
        if stored != errSecSuccess {
            IslandLog.record(.tunnel, "the tunnel keys could not be kept in the shared keychain: \(stored)", error: true)
        }
        if let found = await existing(), let session = found.connection as? NETunnelProviderSession {
            await Self.leaving([.connecting, .reasserting], of: session, within: 10)
            if session.status == .connected {
                let config = Data(text.utf8)
                do {
                    try session.sendProviderMessage(Data((Self.edgeMessage + (edge ?? "")).utf8)) { _ in
                        try? session.sendProviderMessage(config) { _ in }
                    }
                } catch {
                    try? session.sendProviderMessage(config) { _ in }
                }
                return true
            }
        }
        guard Self.wanted else {
            IslandLog.record(.follow, "not starting the tunnel: the owner turned island off")
            return false
        }
        guard let manager = await manager(save: true),
              let session = manager.connection as? NETunnelProviderSession
        else {
            if case .failed(let reason, let detail) = Activation.shared.phase {
                return FlutterError(code: "tunnel", message: "\(reason) \(detail)", details: nil)
            }
            return FlutterError(code: "tunnel", message: "the VPN configuration could not be saved", details: nil)
        }
        await Self.leaving([.disconnecting], of: session, within: 5)
        let failure: String? = await MainActor.run {
            guard Self.wanted else {
                return "off"
            }
            do {
                try session.startVPNTunnel(options: ["config": text as NSString, "edge": (edge ?? "") as NSString])
                return nil
            } catch {
                return error.localizedDescription
            }
        }
        switch failure {
        case nil:
            IslandLog.record(.tunnel, "start asked while the system showed \(Self.named(session.status))")
            return true
        case "off":
            IslandLog.record(.follow, "not starting the tunnel: the owner turned island off")
            return false
        case let failure?:
            IslandLog.record(.tunnel, "starting the tunnel failed: \(failure)", error: true)
            return FlutterError(code: "tunnel", message: failure, details: nil)
        }
    }

    private func tunnelLog() async -> String {
        guard let session = await existing()?.connection as? NETunnelProviderSession, [.connected, .reasserting].contains(session.status) else {
            return ""
        }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(Data("log".utf8)) { data in
                    continuation.resume(returning: data.map { String(decoding: $0, as: UTF8.self) } ?? "")
                }
            } catch {
                continuation.resume(returning: "")
            }
        }
    }

    private func lastError() async -> String? {
        guard #available(macOS 13.0, *), let connection = await existing()?.connection else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            connection.fetchLastDisconnectError { error in
                continuation.resume(returning: error.map { ($0 as NSError).localizedDescription })
            }
        }
    }

    private func running() async -> String? {
        guard let session = await existing()?.connection as? NETunnelProviderSession, [.connected, .reasserting].contains(session.status) else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(Data("running".utf8)) { data in
                    continuation.resume(returning: data.map { String(decoding: $0, as: UTF8.self) })
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private func listenPort() async -> Int? {
        guard let manager = try? await NETunnelProviderManager.loadAllFromPreferences().first,
              let session = manager.connection as? NETunnelProviderSession,
              [.connected, .reasserting].contains(session.status)
        else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(Data("port".utf8)) { data in
                    continuation.resume(returning: data.flatMap { Int(String(decoding: $0, as: UTF8.self)) })
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private func handshakes() async -> [String: Int]? {
        guard let manager = try? await NETunnelProviderManager.loadAllFromPreferences().first,
              let session = manager.connection as? NETunnelProviderSession,
              [.connected, .reasserting].contains(session.status)
        else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(Data("handshakes".utf8)) { data in
                    let decoded = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Int] }
                    continuation.resume(returning: decoded.flatMap { $0.isEmpty ? nil : $0 })
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }
}

final class Waiting {
    var observer: NSObjectProtocol?
    var done = false
}

// The tunnel's pushes on island/events: its state from NEVPNStatusDidChange,
// the Mac's wake from NSWorkspace, and what the extension sees (a link's
// handshake, a line it logged) through one request the app keeps open at
// the extension, which answers it the moment it has something to say.
final class Pushes: NSObject, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var manager: NETunnelProviderManager?
    private var session: NETunnelProviderSession?
    private var listening = false
    private var asks = 0
    private var lastState: String?
    private var generation = 0
    private var reading: DispatchSourceTimer?
    private var heard: [String: Int] = [:]
    private var alive: [String: Bool] = [:]

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        stop()
        sink = events
        let wake = NSWorkspace.shared.notificationCenter
        observers = [
            (NotificationCenter.default, NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) { [weak self] note in
                if let pushed = note.object as? NETunnelProviderSession {
                    self?.changed(pushed)
                }
            }),
            (wake, wake.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.sink?(["event": "wake"])
                self?.refresh()
            }),
        ]
        refresh()
        return nil
    }

    private func refresh() {
        let started = generation
        Task { @MainActor in
            let manager = await IslandTunnelPlugin.existing()
            guard self.generation == started, self.sink != nil else {
                return
            }
            self.manager = manager
            self.changed(manager?.connection as? NETunnelProviderSession)
        }
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stop()
        return nil
    }

    private func stop() {
        generation += 1
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers = []
        sink = nil
        manager = nil
        session = nil
        listening = false
        lastState = nil
        unread()
    }

    private func changed(_ pushed: NETunnelProviderSession?) {
        guard sink != nil else {
            return
        }
        guard let pushed else {
            said(IslandTunnelPlugin.named(nil))
            return
        }
        if let provider = (pushed.manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier,
           provider != IslandTunnelPlugin.extensionIdentifier {
            return
        }
        // Every loaded copy of the configuration posts its own change, so
        // any of them stands for the session and a state is said once.
        session = pushed
        said(IslandTunnelPlugin.named(pushed.status))
        if [.connected, .reasserting].contains(pushed.status) {
            listen()
        } else {
            // A request held by an extension that went away may never be
            // answered: forget it, so the next connect asks again.
            listening = false
            asks += 1
            unread()
        }
    }

    private func said(_ state: String) {
        guard state != lastState else {
            return
        }
        lastState = state
        sink?(["event": "state", "state": state])
    }

    private func listen() {
        guard !listening, let session else {
            return
        }
        listening = true
        asks += 1
        let asked = (generation, asks)
        let done = { [weak self] (data: Data?) in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                let events = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
                for event in events ?? [] {
                    self.sink?(event)
                }
                guard self.generation == asked.0, self.asks == asked.1 else {
                    return
                }
                self.listening = false
                guard [.connected, .reasserting].contains(session.status) else {
                    return
                }
                if events == nil {
                    self.read()
                } else {
                    self.unread()
                    self.listen()
                }
            }
        }
        do {
            try session.sendProviderMessage(Data("events".utf8), responseHandler: done)
        } catch {
            listening = false
            read()
        }
    }

    // Clock 1 of docs/reactive.md, reading WireGuard, kept only while the
    // running extension does not push (one started before an update): the
    // app reads its handshakes every five seconds, passes on only what
    // changed, and asks for the extension's pushes again with each read.
    private func read() {
        guard reading == nil else {
            return
        }
        IslandLog.record(.follow, "the tunnel does not push its links: reading them every 5 s until it does")
        heard = [:]
        alive = [:]
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: 5)
        timer.setEventHandler { [weak self] in
            guard let self, let session = self.session, !self.listening else {
                return
            }
            try? session.sendProviderMessage(Data("handshakes".utf8)) { data in
                let read = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Int] } ?? [:]
                DispatchQueue.main.async { self.readHandshakes(read) }
            }
            self.listen()
        }
        timer.resume()
        reading = timer
    }

    private func readHandshakes(_ read: [String: Int]) {
        guard reading != nil else {
            return
        }
        let now = Int(Date().timeIntervalSince1970 * 1000)
        for (key, at) in read {
            let fresh = at > 0 && now - at < 180_000
            if heard[key] != at || alive[key] != fresh {
                heard[key] = at
                alive[key] = fresh
                sink?(["event": "link", "key": key, "handshake": at])
            }
        }
    }

    private func unread() {
        reading?.cancel()
        reading = nil
    }
}

enum Entitled {
    static func group(_ suffix: String) -> String? {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) as? [String]
        else {
            return nil
        }
        return groups.first { $0.hasSuffix(suffix) }
    }
}

enum TunnelKeychain {
    static func store(_ text: String?, account: String = "config") -> OSStatus {
        guard let group = Entitled.group(".\(IslandTunnelPlugin.appIdentifier).shared") else {
            return errSecMissingEntitlement
        }
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: group,
            kSecAttrService: "org.purplenoodlesoop.island.tunnel",
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false,
        ]
        guard let text else {
            let deleted = SecItemDelete(item as CFDictionary)
            return deleted == errSecItemNotFound ? errSecSuccess : deleted
        }
        let value: [CFString: Any] = [
            kSecValueData: Data(text.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updated = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        guard updated == errSecItemNotFound else {
            return updated
        }
        return SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)
    }
}

enum LockFailure: Error, CustomStringConvertible {
    case status(OSStatus)
    case undecodable
    case mismatch
    case unpublished
    case generation(String)

    var description: String {
        switch self {
        case .status(let status):
            return (SecCopyErrorMessageString(status, nil) as String?) ?? "keychain status \(status)"
        case .undecodable:
            return "the stored lock key is not an Ed25519 key and an ML-DSA-65 seed"
        case .mismatch:
            return "the protected copy of the lock key does not match the original, so both are kept"
        case .unpublished:
            return "the lock key's public half could not be stored"
        case .generation(let reason):
            return "the lock key could not be generated: \(reason)"
        }
    }
}

@available(macOS 26.0, *)
struct Lock {
    static let legacyAccount = "lock"
    static let securedAccount = "lock-v2"
    static let publicAccount = "lock-public"
    static let recoveryReason = "read the \(IslandTunnelPlugin.appName) lock key"

    let ed25519: Curve25519.Signing.PrivateKey
    let mlDsa: MLDSA65.PrivateKey

    var secret: Data {
        ed25519.rawRepresentation + mlDsa.seedRepresentation
    }

    var publicBytes: Data {
        ed25519.publicKey.rawRepresentation + mlDsa.publicKey.rawRepresentation
    }

    var publicMap: [String: FlutterStandardTypedData] {
        [
            "ed25519": FlutterStandardTypedData(bytes: ed25519.publicKey.rawRepresentation),
            "mlDsa": FlutterStandardTypedData(bytes: mlDsa.publicKey.rawRepresentation),
        ]
    }

    static func decoded(_ stored: Data) -> Lock? {
        guard stored.count == 64,
              let ed25519 = try? Curve25519.Signing.PrivateKey(rawRepresentation: stored.prefix(32)),
              let mlDsa = try? MLDSA65.PrivateKey(seedRepresentation: stored.suffix(32), publicKey: nil)
        else {
            return nil
        }
        return Lock(ed25519: ed25519, mlDsa: mlDsa)
    }

    static func publicMap(_ stored: Data) -> [String: FlutterStandardTypedData]? {
        guard stored.count == 32 + 1952,
              let ed25519 = try? Curve25519.Signing.PublicKey(rawRepresentation: stored.prefix(32)),
              let mlDsa = try? MLDSA65.PublicKey(rawRepresentation: stored.suffix(1952))
        else {
            return nil
        }
        return [
            "ed25519": FlutterStandardTypedData(bytes: ed25519.rawRepresentation),
            "mlDsa": FlutterStandardTypedData(bytes: mlDsa.rawRepresentation),
        ]
    }

    private static func item(_ account: String) -> [CFString: Any] {
        var item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrService: "org.purplenoodlesoop.island.lock",
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false,
        ]
        if let group = Entitled.group(".\(IslandTunnelPlugin.appIdentifier)") {
            item[kSecAttrAccessGroup] = group
        }
        return item
    }

    private static func silent() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    private static func read(_ account: String, context: LAContext) -> Result<Data?, LockFailure> {
        var query = item(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = context
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        switch status {
        case errSecSuccess:
            guard let stored = found as? Data else {
                return .failure(.status(errSecDecode))
            }
            return .success(stored)
        case errSecItemNotFound:
            return .success(nil)
        default:
            return .failure(.status(status))
        }
    }

    private static func exists(_ account: String) -> Result<Bool, LockFailure> {
        var query = item(account)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = silent()
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        switch status {
        case errSecSuccess, errSecInteractionNotAllowed, errSecAuthFailed:
            return .success(true)
        case errSecItemNotFound:
            return .success(false)
        default:
            return .failure(.status(status))
        }
    }

    private static func add(_ account: String, _ value: Data, protected: Bool) -> OSStatus {
        var added = item(account)
        added[kSecValueData] = value
        if protected {
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil
            ) else {
                return errSecParam
            }
            added[kSecAttrAccessControl] = access
        } else {
            added[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        return SecItemAdd(added as CFDictionary, nil)
    }

    private static func publish(_ lock: Lock) -> Bool {
        let value: [CFString: Any] = [
            kSecValueData: lock.publicBytes,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(item(publicAccount) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = add(publicAccount, lock.publicBytes, protected: false)
        }
        guard status == errSecSuccess, case .success(let stored?) = read(publicAccount, context: silent()) else {
            return false
        }
        return stored == lock.publicBytes
    }

    static func publicKeys() -> Result<[String: FlutterStandardTypedData]?, LockFailure> {
        switch read(legacyAccount, context: silent()) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let stored?):
            guard let lock = decoded(stored) else {
                return .failure(.undecodable)
            }
            return .success(lock.publicMap)
        case .success(nil):
            break
        }
        switch exists(securedAccount) {
        case .failure(let failure):
            return .failure(failure)
        case .success(false):
            return .success(nil)
        case .success(true):
            break
        }
        guard case .success(let stored?) = read(publicAccount, context: silent()) else {
            return .success(nil)
        }
        return .success(publicMap(stored))
    }

    static func create() -> Result<[String: FlutterStandardTypedData], LockFailure> {
        switch publicKeys() {
        case .failure(let failure):
            return .failure(failure)
        case .success(let keys?):
            return .success(keys)
        case .success(nil):
            break
        }
        switch exists(securedAccount) {
        case .failure(let failure):
            return .failure(failure)
        case .success(true):
            return unlock(reason: recoveryReason).map(\.publicMap)
        case .success(false):
            break
        }
        let lock: Lock
        do {
            lock = Lock(ed25519: Curve25519.Signing.PrivateKey(), mlDsa: try MLDSA65.PrivateKey())
        } catch {
            return .failure(.generation(error.localizedDescription))
        }
        let status = add(securedAccount, lock.secret, protected: true)
        guard status == errSecSuccess else {
            return .failure(.status(status))
        }
        guard publish(lock) else {
            SecItemDelete(item(securedAccount) as CFDictionary)
            SecItemDelete(item(publicAccount) as CFDictionary)
            return .failure(.unpublished)
        }
        return .success(lock.publicMap)
    }

    static func unlock(reason: String) -> Result<Lock, LockFailure> {
        let context = LAContext()
        context.localizedReason = reason
        switch read(legacyAccount, context: silent()) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let stored?):
            return migrate(stored, context: context)
        case .success(nil):
            break
        }
        switch read(securedAccount, context: context) {
        case .failure(let failure):
            return .failure(failure)
        case .success(nil):
            return .failure(.status(errSecItemNotFound))
        case .success(let stored?):
            guard let lock = decoded(stored) else {
                return .failure(.undecodable)
            }
            let current = try? read(publicAccount, context: silent()).get()
            if current != lock.publicBytes {
                _ = publish(lock)
            }
            return .success(lock)
        }
    }

    private static func migrate(_ legacy: Data, context: LAContext) -> Result<Lock, LockFailure> {
        guard let source = decoded(legacy) else {
            return .failure(.undecodable)
        }
        let added = add(securedAccount, legacy, protected: true)
        guard added == errSecSuccess || added == errSecDuplicateItem else {
            return .failure(.status(added))
        }
        switch read(securedAccount, context: context) {
        case .failure(let failure):
            return .failure(failure)
        case .success(nil):
            return .failure(.status(errSecItemNotFound))
        case .success(let copied?):
            guard copied == legacy, let lock = decoded(copied), lock.publicBytes == source.publicBytes else {
                return .failure(.mismatch)
            }
            if publish(lock) {
                SecItemDelete(item(legacyAccount) as CFDictionary)
            }
            return .success(lock)
        }
    }

    static func verify(
        ed25519Public: Data?,
        mlDsaPublic: Data?,
        message: Data?,
        ed25519Signature: Data?,
        mlDsaSignature: Data?
    ) -> Bool {
        guard let ed25519Public, let mlDsaPublic, let message, let ed25519Signature, let mlDsaSignature,
              ed25519Public.count == 32, mlDsaPublic.count == 1952,
              ed25519Signature.count == 64, mlDsaSignature.count == 3309,
              let ed25519 = try? Curve25519.Signing.PublicKey(rawRepresentation: ed25519Public),
              let mlDsa = try? MLDSA65.PublicKey(rawRepresentation: mlDsaPublic)
        else {
            return false
        }
        return ed25519.isValidSignature(ed25519Signature, for: message)
            && mlDsa.isValidSignature(mlDsaSignature, for: message)
    }
}
