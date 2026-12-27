import CryptoKit
import Foundation
import Network
import NetworkExtension
import os
import Security
import WireGuardKit

enum IslandError: Error {
    case noConfiguration
    case badEdge
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    static let aliveFor: TimeInterval = 180
    static let lookEvery: TimeInterval = 5
    static let agesEvery: TimeInterval = 60
    static let silentBackstop: TimeInterval = 600
    static let listenerHeld: TimeInterval = 20
    static let appGone: TimeInterval = 300
    static let pushesKept = 500
    static let edgeMessage = "edge="
    static let eventsMessage = "events"

    private lazy var adapter = WireGuardAdapter(with: self) { level, message in
        if level == .error {
            IslandLog.recordSometimes(.tunnel, "wireguard: \(message)")
        }
    }
    private var running: TunnelConfiguration?
    private var pending: TunnelConfiguration?
    private var runningText = ""
    private var pendingText = ""
    private var lastHeard = Date()
    private var sampler: DispatchSourceTimer?
    private var backstop: DispatchSourceTimer?
    private var backstopSpent: Set<String>?
    private var pendingPeers: Set<String> = []
    private var dropping = false
    private var logSource: DispatchSourceFileSystemObject?
    private var logRead: UInt64 = 0
    private var logPartial = Data()
    private var pushes: [[String: Any]] = []
    private var listener: ((Data?) -> Void)?
    private var listenerSince = Date()
    private var pushed: [String: Int] = [:]
    private var homeDNS = false
    private var switching = false
    private var links: [String: Bool] = [:]
    private var answering: [String: Unanswered.Seen] = [:]
    private var agesLogged = Date.distantPast

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let given = options?["config"] as? String
        if let given {
            TunnelKeychain.keep(given, account: "config")
            TunnelKeychain.keep((options?["edge"] as? String).flatMap { $0.isEmpty ? nil : $0 }, account: "edge")
        }
        IslandLog.record(.tunnel, "start asked\(given != nil ? " by the app" : options == nil ? "" : " with options from the system")")
        let text = given
            ?? TunnelKeychain.config()
            ?? (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?["config"] as? String
        guard let text, let configuration = WgQuick.configuration(text) else {
            IslandLog.record(.tunnel, "start failed: no configuration from the app and none kept", error: true)
            completionHandler(IslandError.noConfiguration)
            return
        }
        guard case .found(let edge?) = TunnelKeychain.read("edge"), !edge.isEmpty, WireGuardAdapter.filterEdge(edge) else {
            IslandLog.record(.tunnel, "start failed: the edge's address is missing or not an IPv4 address", error: true)
            completionHandler(IslandError.badEdge)
            return
        }
        adapter.start(tunnelConfiguration: configuration) { error in
            DispatchQueue.main.async {
                self.running = error == nil ? configuration : nil
                self.runningText = error == nil ? text : ""
                self.homeDNS = false
                self.links = [:]
                if let error {
                    IslandLog.record(.tunnel, "start failed: \(error)", error: true)
                } else {
                    IslandLog.record(.tunnel, "started: \(WgQuick.changes(from: nil, to: configuration, edge: edge)); DNS stays with the network until home answers")
                }
                completionHandler(error)
                if error == nil {
                    self.sample()
                    self.followLog()
                }
                if error == nil, let waiting = self.pending {
                    self.pending = nil
                    self.apply(waiting, text: self.pendingText) {}
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        IslandLog.record(.tunnel, "stop: \(WgQuick.reason(reason))")
        DispatchQueue.main.async {
            self.sampler?.cancel()
            self.backstop?.cancel()
            self.backstop = nil
            self.backstopSpent = nil
            self.logSource?.cancel()
            self.listener?(nil)
            self.listener = nil
        }
        adapter.stop { _ in completionHandler() }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        lastHeard = Date()
        let message = String(decoding: messageData, as: UTF8.self)
        if message == "running" {
            let digest = SHA256.hash(data: Data(runningText.utf8)).map { String(format: "%02x", $0) }.joined()
            completionHandler?(runningText.isEmpty ? nil : Data(digest.utf8))
        } else if message == "handshakes" {
            adapter.getRuntimeConfiguration { runtime in
                completionHandler?(Data(WgQuick.handshakes(runtime ?? "").utf8))
            }
        } else if message == "port" {
            adapter.getRuntimeConfiguration { runtime in
                completionHandler?(WgQuick.listenPort(runtime ?? "").map { Data(String($0).utf8) })
            }
        } else if message == Self.eventsMessage {
            DispatchQueue.main.async {
                self.listener?(Data("[]".utf8))
                self.listener = completionHandler
                self.listenerSince = Date()
                self.flush()
            }
        } else if message == "log" {
            IslandLog.queue.async {
                let text = IslandLog.read()
                completionHandler?(Data(text.utf8))
            }
        } else if message.hasPrefix(Self.edgeMessage) {
            let edge = String(message.dropFirst(Self.edgeMessage.count))
            TunnelKeychain.keep(edge.isEmpty ? nil : edge, account: "edge")
            completionHandler?(nil)
        } else if let configuration = WgQuick.configuration(message) {
            TunnelKeychain.keep(message, account: "config")
            if case .found(let edge) = TunnelKeychain.read("edge") {
                _ = WireGuardAdapter.filterEdge(edge)
            }
            DispatchQueue.main.async {
                self.apply(configuration, text: message) { completionHandler?(nil) }
            }
        } else {
            completionHandler?(nil)
        }
    }
}

extension PacketTunnelProvider {
    // Clock 1 of docs/reactive.md, reading WireGuard: the one place the
    // extension reads its handshakes. It pushes only what changed (a new
    // handshake, a link alive or silent) to the app the moment it sees it,
    // and drops the neighbours once the app has not spoken for five minutes.
    // A held request with nothing to say is answered empty after 20 s, the
    // stream liveness of clock 3: it reads nothing and moves no deadline.
    private func sample() {
        sampler?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: Self.lookEvery)
        timer.setEventHandler { [weak self] in
            guard let self, self.running != nil else {
                return
            }
            if let listener = self.listener, Date().timeIntervalSince(self.listenerSince) >= Self.listenerHeld {
                // The app was listening until now: a held request is the app
                // speaking, also across a sleep, so its answer moves lastHeard.
                self.listener = nil
                self.lastHeard = Date()
                listener(Data("[]".utf8))
            }
            self.dropNeighboursIfAlone()
            self.adapter.getRuntimeConfiguration { runtime in
                let heard = WgQuick.lastHandshakes(runtime ?? "")
                let traffic = WgQuick.traffic(runtime ?? "")
                DispatchQueue.main.async {
                    self.judge(heard)
                    self.answers(traffic, heard)
                }
            }
        }
        timer.resume()
        sampler = timer
    }

    private func dropNeighboursIfAlone() {
        guard !dropping, let running, running.peers.count > 2, Date().timeIntervalSince(lastHeard) > Self.appGone else {
            return
        }
        IslandLog.record(.watchdog, "the app has not spoken for five minutes: keeping only home and the edge, dropping \(running.peers.count - 2) neighbours")
        let alone = TunnelConfiguration(name: running.name, interface: running.interface, peers: Array(running.peers.prefix(2)))
        dropping = true
        update(alone, text: "", why: "neighbours dropped") { self.dropping = false }
    }

    // Clock 5 of docs/reactive.md, the link chains' one backstop: armed when
    // home or the edge goes silent, disarmed when both are alive again. It
    // fires only if pairing and rejoining left one silent for ten minutes,
    // and then sets the whole tunnel again so every handshake starts over.
    // It fires once: only a link going silent again arms it again, and a peer
    // the tunnel itself just set again is pending until its first handshake,
    // so a reset is never taken for a new silence.
    private func guardSilence(_ down: [String], _ silent: [String]) {
        guard !down.isEmpty else {
            backstop?.cancel()
            backstop = nil
            backstopSpent = nil
            return
        }
        if let spent = backstopSpent {
            backstopSpent = spent.intersection(silent)
            guard !Set(silent).isSubset(of: spent) else {
                return
            }
        }
        guard backstop == nil, !silent.isEmpty else {
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + Self.silentBackstop)
        timer.setEventHandler { [weak self] in
            guard let self else {
                return
            }
            self.backstop?.cancel()
            self.backstop = nil
            guard let running = self.running else {
                return
            }
            let still = self.silentChains(running)
            guard !still.isEmpty else {
                return
            }
            self.backstopSpent = Set(still)
            let why = "\(still.joined(separator: " and ")) silent for ten minutes"
            IslandLog.record(.watchdog, "\(why): setting the whole tunnel again")
            self.update(running, text: self.runningText, why: why) {}
        }
        timer.resume()
        backstop = timer
    }

    private func silentChains(_ running: TunnelConfiguration, pendingToo: Bool = true) -> [String] {
        let edge = TunnelKeychain.edgeAddress()
        return running.peers.compactMap { peer in
            let key = peer.publicKey.base64Key
            let role = WgQuick.role(peer, in: running, edge: edge)
            guard role != "neighbour", links[key] != true, pendingToo || !pendingPeers.contains(key) else {
                return nil
            }
            return role
        }
    }

    private func push(_ event: [String: Any]) {
        pushes.append(event)
        if pushes.count > Self.pushesKept {
            pushes.removeFirst(pushes.count - Self.pushesKept)
        }
        flush()
    }

    private func flush() {
        guard let listener, !pushes.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: pushes)
        else {
            return
        }
        pushes = []
        self.listener = nil
        lastHeard = Date()
        listener(data)
    }

    // The log file is an event source: each line written to it reaches the
    // app as a push, read when the file grows, never on a timer.
    private func followLog(fromStart: Bool = false) {
        logSource?.cancel()
        logSource = nil
        guard let path = IslandLog.folder?.appendingPathComponent("island.log").path else {
            return
        }
        let file = open(path, O_CREAT | O_RDONLY, 0o600)
        guard file >= 0 else {
            return
        }
        var info = stat()
        logRead = fromStart || fstat(file, &info) != 0 ? 0 : UInt64(info.st_size)
        if !fromStart {
            logPartial = Data()
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: [.write, .extend, .rename, .delete], queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else {
                return
            }
            self.readLog(file)
            if !source.data.isDisjoint(with: [.rename, .delete]) {
                self.followLog(fromStart: true)
                if let logSource = self.logSource {
                    self.readLog(Int32(logSource.handle))
                }
            }
        }
        source.setCancelHandler { close(file) }
        source.resume()
        logSource = source
    }

    private func readLog(_ file: Int32) {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = buffer.withUnsafeMutableBytes { pread(file, $0.baseAddress, $0.count, off_t(logRead)) }
            guard count > 0 else {
                break
            }
            data.append(contentsOf: buffer[0..<count])
            logRead += UInt64(count)
        }
        guard !data.isEmpty else {
            return
        }
        logPartial.append(data)
        guard let end = logPartial.lastIndex(of: UInt8(ascii: "\n")) else {
            return
        }
        let whole = logPartial[logPartial.startIndex...end]
        logPartial = Data(logPartial[logPartial.index(after: end)...])
        for line in String(decoding: whole, as: UTF8.self).split(separator: "\n") {
            push(["event": "log", "line": String(line)])
        }
    }

    private func answers(_ traffic: [String: Unanswered.Traffic], _ heard: [String: Int]) {
        guard let running else {
            return
        }
        let edge = TunnelKeychain.edgeAddress()
        // A neighbour with no address of its own here is not reached directly.
        let neighbours = running.peers.filter { WgQuick.role($0, in: running, edge: edge) == "neighbour" && !$0.allowedIPs.isEmpty }
        let read = Dictionary(neighbours.compactMap { peer in traffic[peer.publicKey.hexKey].map { (peer.publicKey.hexKey, $0) } }) { $1 }
        let (after, unanswered) = Unanswered.read(at: ProcessInfo.processInfo.systemUptime, read, before: answering)
        answering = after
        for peer in neighbours where unanswered.contains(peer.publicKey.hexKey) {
            let key = peer.publicKey.base64Key
            IslandLog.record(.tunnel, "neighbour \(key.prefix(8)) does not answer: last handshake \(WgQuick.age(heard[peer.publicKey.hexKey] ?? 0, now: Date()))")
            push(["event": "unanswered", "key": key])
        }
    }

    private func judge(_ heard: [String: Int]) {
        guard let running else {
            return
        }
        let now = Date()
        let edge = TunnelKeychain.edgeAddress()
        var ages: [String] = []
        for peer in running.peers {
            let key = peer.publicKey.base64Key
            let at = heard[peer.publicKey.hexKey] ?? 0
            let alive = WgQuick.alive(at, now: now)
            let name = "\(WgQuick.role(peer, in: running, edge: edge)) \(key.prefix(8))"
            ages.append("\(name) \(WgQuick.age(at, now: now))")
            if pushed[key] != at || links[key] != alive {
                pushed[key] = at
                push(["event": "link", "key": key, "handshake": at])
            }
            if alive {
                pendingPeers.remove(key)
            }
            if links[key] != alive {
                if links[key] != nil || alive {
                    IslandLog.record(.tunnel, "\(name) is \(alive ? "alive" : "silent"): last handshake \(WgQuick.age(at, now: now))")
                }
                links[key] = alive
            }
        }
        let kept = Set(running.peers.map(\.publicKey.base64Key))
        links = links.filter { kept.contains($0.key) }
        pushed = pushed.filter { kept.contains($0.key) }
        pendingPeers = pendingPeers.intersection(kept)
        guardSilence(silentChains(running), silentChains(running, pendingToo: false))
        if now.timeIntervalSince(agesLogged) >= Self.agesEvery {
            agesLogged = now
            IslandLog.record(.tunnel, "handshakes: \(ages.joined(separator: ", ")); DNS \(homeDNS ? "through home" : "from the network")")
        }
        guard let home = WgQuick.home(of: running), !switching else {
            return
        }
        let at = heard[home.publicKey.hexKey] ?? 0
        let wanted = WgQuick.alive(at, now: now)
        guard wanted != homeDNS else {
            return
        }
        switching = true
        adapter.setHomeDNS(wanted) { error in
            DispatchQueue.main.async {
                self.switching = false
                if let error {
                    IslandLog.record(.tunnel, "DNS could not switch \(wanted ? "to home" : "to the network"): \(error)", error: true)
                    return
                }
                self.homeDNS = wanted
                IslandLog.record(
                    .tunnel,
                    wanted
                        ? "DNS through home's resolver: home's last handshake \(WgQuick.age(at, now: now))"
                        : "DNS from the network: home's last handshake \(WgQuick.age(at, now: now)), island names do not resolve until home is back"
                )
            }
        }
    }

    private func apply(_ configuration: TunnelConfiguration, text: String, done: @escaping () -> Void) {
        guard running != nil else {
            IslandLog.record(.tunnel, "apply waits for the tunnel to start")
            pending = configuration
            pendingText = text
            done()
            return
        }
        let changes = WgQuick.changes(from: running, to: configuration, edge: TunnelKeychain.edgeAddress())
        guard let running, let uapi = WgQuick.peersOnly(from: running, to: configuration) else {
            update(configuration, text: text, why: changes, done: done)
            return
        }
        adapter.updatePeers(tunnelConfiguration: configuration, uapi: uapi) { applied in
            DispatchQueue.main.async {
                if applied {
                    self.running = configuration
                    self.runningText = text
                    IslandLog.record(.tunnel, "applied in place: \(changes)")
                    done()
                } else {
                    IslandLog.record(.tunnel, "applying in place failed: setting the whole tunnel again", error: true)
                    self.update(configuration, text: text, why: changes, done: done)
                }
            }
        }
    }

    private func update(_ configuration: TunnelConfiguration, text: String, why: String, done: @escaping () -> Void) {
        adapter.update(tunnelConfiguration: configuration) { error in
            DispatchQueue.main.async {
                if let error {
                    IslandLog.record(.tunnel, "applying the whole tunnel failed: \(error)", error: true)
                } else {
                    self.running = configuration
                    self.runningText = text
                    self.links = [:]
                    self.pendingPeers = Set(configuration.peers.map(\.publicKey.base64Key))
                    IslandLog.record(.tunnel, "applied the whole tunnel, every handshake starts again: \(why)")
                }
                done()
            }
        }
    }
}

enum Kept {
    case found(String?)
    case unreadable
}

enum TunnelKeychain {
    private static let appIdentifier = (Bundle.main.bundleIdentifier ?? "org.purplenoodlesoop.island.tunnel.system")
        .replacingOccurrences(of: ".tunnel.system", with: "", options: [.anchored, .backwards])

    static func config() -> String? {
        guard case .found(let text?) = read("config") else {
            return nil
        }
        return text
    }

    static func edgeAddress() -> String? {
        guard case .found(let edge?) = read("edge") else {
            return nil
        }
        return edge
    }

    static func read(_ account: String) -> Kept {
        if case .found(let kept?) = kept(account) {
            return .found(kept)
        }
        return shared(account)
    }

    static func keep(_ text: String?, account: String) {
        guard let path = path(account) else {
            return
        }
        guard let text else {
            unlink(path)
            return
        }
        let staging = path + ".new"
        let file = open(staging, O_CREAT | O_WRONLY | O_TRUNC, 0o600)
        guard file >= 0 else {
            IslandLog.record(.tunnel, "the tunnel could not keep its \(account): \(String(cString: strerror(errno)))", error: true)
            return
        }
        let bytes = Array(text.utf8)
        let written = bytes.withUnsafeBufferPointer { write(file, $0.baseAddress, $0.count) }
        close(file)
        guard written == bytes.count, rename(staging, path) == 0 else {
            unlink(staging)
            IslandLog.record(.tunnel, "the tunnel could not keep its \(account)", error: true)
            return
        }
    }

    private static func path(_ account: String) -> String? {
        IslandLog.folder?.appendingPathComponent("tunnel-\(account)").path
    }

    private static func kept(_ account: String) -> Kept {
        guard let path = path(account) else {
            return .unreadable
        }
        guard let data = FileManager.default.contents(atPath: path) else {
            return .found(nil)
        }
        return .found(String(decoding: data, as: UTF8.self))
    }

    private static func shared(_ account: String) -> Kept {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) as? [String],
              let group = groups.first(where: { $0.hasSuffix(".\(appIdentifier).shared") })
        else {
            return .unreadable
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrAccessGroup: group,
            kSecAttrService: "org.purplenoodlesoop.island.tunnel",
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound {
            return .found(nil)
        }
        guard status == errSecSuccess, let data = found as? Data, let text = String(data: data, encoding: .utf8) else {
            return .unreadable
        }
        return .found(text)
    }
}

enum WgQuick {
    static func peersOnly(from running: TunnelConfiguration, to wanted: TunnelConfiguration) -> String? {
        guard running.interface == wanted.interface, routes(running) == routes(wanted) else { return nil }
        var lines: [String] = []
        let before = Dictionary(running.peers.map { ($0.publicKey, $0) }, uniquingKeysWith: { first, _ in first })
        for peer in wanted.peers {
            let old = before[peer.publicKey]
            let moved = old != nil && peer.endpoint != nil && old?.endpoint != peer.endpoint
            // Its direct route is given up until a new handshake, which comes at
            // once from a peer that begins anew, and else with the next rekey, up
            // to two minutes after the other end takes the route again.
            let left = old?.allowedIPs.isEmpty == false && peer.allowedIPs.isEmpty
            if moved || left {
                lines.append("public_key=\(peer.publicKey.hexKey)")
                lines.append("remove=true")
            }
            lines.append("public_key=\(peer.publicKey.hexKey)")
            lines.append("preshared_key=\(peer.preSharedKey?.hexKey ?? String(repeating: "0", count: 64))")
            if let endpoint = peer.endpoint, left || old?.endpoint != endpoint {
                if case .name = endpoint.host { return nil }
                lines.append("endpoint=\(endpoint.stringRepresentation)")
            }
            lines.append("persistent_keepalive_interval=\(peer.persistentKeepAlive ?? 0)")
            lines.append("replace_allowed_ips=true")
            lines.append(contentsOf: peer.allowedIPs.map { "allowed_ip=\($0.stringRepresentation)" })
        }
        let kept = Set(wanted.peers.map(\.publicKey))
        for peer in running.peers where !kept.contains(peer.publicKey) {
            lines.append("public_key=\(peer.publicKey.hexKey)")
            lines.append("remove=true")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func routes(_ configuration: TunnelConfiguration) -> Set<String> {
        let ranges = configuration.interface.addresses.map(\.masked) + configuration.peers.flatMap(\.allowedIPs)
        return Set(ranges.filter { range in
            !ranges.contains { other in other.networkPrefixLength < range.networkPrefixLength && other.holds(range.address) }
        }.map(\.masked.stringRepresentation))
    }

    static func home(of configuration: TunnelConfiguration) -> PeerConfiguration? {
        guard let resolver = configuration.interface.dns.first?.address else {
            return nil
        }
        return configuration.peers
            .compactMap { peer in peer.allowedIPs.filter { $0.holds(resolver) }.map(\.networkPrefixLength).max().map { (peer, $0) } }
            .max { $0.1 < $1.1 }?.0
    }

    static func role(_ peer: PeerConfiguration, in configuration: TunnelConfiguration, edge: String?) -> String {
        if peer.publicKey == home(of: configuration)?.publicKey {
            return "home"
        }
        if let edge, let address = IPv4Address(edge), peer.allowedIPs.contains(where: { $0.holds(address) && $0.networkPrefixLength == 32 }) {
            return "edge"
        }
        return "neighbour"
    }

    static func changes(from running: TunnelConfiguration?, to wanted: TunnelConfiguration, edge: String?) -> String {
        let name = { (peer: PeerConfiguration) in "\(role(peer, in: wanted, edge: edge)) \(peer.publicKey.base64Key.prefix(8))" }
        guard let running else {
            return "\(wanted.peers.count) peers (\(wanted.peers.map(name).joined(separator: ", ")))"
        }
        var said: [String] = []
        if running.interface.privateKey != wanted.interface.privateKey {
            said.append("own key changed")
        }
        if running.interface.addresses != wanted.interface.addresses {
            said.append("address now \(wanted.interface.addresses.map(\.stringRepresentation).joined(separator: ", "))")
        }
        if running.interface.dns != wanted.interface.dns {
            said.append("resolver now \(wanted.interface.dns.map(\.stringRepresentation).joined(separator: ", "))")
        }
        let before = Dictionary(running.peers.map { ($0.publicKey, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Set(wanted.peers.map(\.publicKey))
        let added = wanted.peers.filter { before[$0.publicKey] == nil }
        let removed = running.peers.filter { !after.contains($0.publicKey) }
        if !added.isEmpty {
            said.append("\(added.count) added (\(added.map(name).joined(separator: ", ")))")
        }
        if !removed.isEmpty {
            said.append("\(removed.count) removed (\(removed.map { $0.publicKey.base64Key.prefix(8) }.joined(separator: ", ")))")
        }
        for peer in wanted.peers {
            guard let old = before[peer.publicKey] else { continue }
            if old.preSharedKey != peer.preSharedKey {
                said.append("key rotated for \(name(peer))")
            }
            if old.endpoint != peer.endpoint {
                said.append("endpoint of \(name(peer)) now \(peer.endpoint?.stringRepresentation ?? "none")")
            }
            if Set(old.allowedIPs) != Set(peer.allowedIPs) {
                said.append("routes of \(name(peer)) now \(peer.allowedIPs.map(\.stringRepresentation).joined(separator: ", ").ifEmpty("none"))")
            }
        }
        return said.isEmpty ? "nothing changed" : said.joined(separator: "; ")
    }

    static func alive(_ handshake: Int, now: Date) -> Bool {
        handshake > 0 && now.timeIntervalSince1970 - TimeInterval(handshake) / 1000 < PacketTunnelProvider.aliveFor
    }

    static func age(_ handshake: Int, now: Date) -> String {
        guard handshake > 0 else {
            return "never"
        }
        let seconds = max(0, Int(now.timeIntervalSince1970) - handshake / 1000)
        return seconds < 120 ? "\(seconds) s ago" : "\(seconds / 60) min ago"
    }

    static func reason(_ reason: NEProviderStopReason) -> String {
        switch reason {
        case .none: return "no reason given"
        case .userInitiated: return "asked by the app or from System Settings"
        case .providerFailed: return "the tunnel failed"
        case .noNetworkAvailable: return "no network"
        case .unrecoverableNetworkChange: return "the network changed beyond recovery"
        case .providerDisabled: return "the tunnel was disabled"
        case .authenticationCanceled: return "authentication was cancelled"
        case .configurationFailed: return "the configuration failed"
        case .idleTimeout: return "idle too long"
        case .configurationDisabled: return "the VPN configuration was turned off"
        case .configurationRemoved: return "the VPN configuration was removed"
        case .superceded: return "another VPN took over"
        case .userLogout: return "the user logged out"
        case .userSwitch: return "the user switched"
        case .connectionFailed: return "the connection failed"
        case .sleep: return "the Mac went to sleep"
        case .appUpdate: return "the app is being updated"
        @unknown default: return "reason \(reason.rawValue)"
        }
    }

    static func configuration(_ text: String) -> TunnelConfiguration? {
        var interface: InterfaceConfiguration?
        var peers: [PeerConfiguration] = []
        var section: [String: String] = [:]
        var kind = ""
        func flush() {
            if kind == "Interface", let key = section["PrivateKey"].flatMap(PrivateKey.init(base64Key:)) {
                var made = InterfaceConfiguration(privateKey: key)
                made.addresses = list(section["Address"]).compactMap(IPAddressRange.init(from:))
                made.dns = list(section["DNS"]).compactMap(DNSServer.init(from:))
                made.listenPort = section["ListenPort"].flatMap(UInt16.init)
                interface = made
            } else if kind == "Peer", let key = section["PublicKey"].flatMap(PublicKey.init(base64Key:)) {
                var made = PeerConfiguration(publicKey: key)
                made.preSharedKey = section["PresharedKey"].flatMap(PreSharedKey.init(base64Key:))
                made.allowedIPs = list(section["AllowedIPs"]).compactMap(IPAddressRange.init(from:))
                made.endpoint = section["Endpoint"].flatMap(Endpoint.init(from:))
                made.persistentKeepAlive = section["PersistentKeepalive"].flatMap(UInt16.init)
                peers.append(made)
            }
            section = [:]
        }
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                flush()
                kind = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            } else if let equals = line.firstIndex(of: "=") {
                let name = line[..<equals].trimmingCharacters(in: .whitespaces)
                section[name] = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            }
        }
        flush()
        return interface.map { TunnelConfiguration(name: "island", interface: $0, peers: peers) }
    }

    // In milliseconds: a link that starts over has its handshake within the
    // same second, and a time without the rest of it would come before that.
    static func lastHandshakes(_ runtime: String) -> [String: Int] {
        var result: [String: Int] = [:]
        var key: String?
        for line in runtime.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if parts[0] == "public_key" {
                key = parts[1]
            } else if parts[0] == "last_handshake_time_sec", let key, let seconds = Int(parts[1]) {
                result[key] = seconds * 1000
            } else if parts[0] == "last_handshake_time_nsec", let key, let nanoseconds = Int(parts[1]) {
                result[key, default: 0] += nanoseconds / 1_000_000
            }
        }
        return result
    }

    static func traffic(_ runtime: String) -> [String: Unanswered.Traffic] {
        var result: [String: Unanswered.Traffic] = [:]
        var key: String?
        for line in runtime.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if parts[0] == "public_key" {
                key = parts[1]
                result[parts[1]] = Unanswered.Traffic(received: 0, sent: 0)
            } else if parts[0] == "rx_bytes", let key, let bytes = Int64(parts[1]) {
                result[key]?.received = bytes
            } else if parts[0] == "tx_bytes", let key, let bytes = Int64(parts[1]) {
                result[key]?.sent = bytes
            }
        }
        return result
    }

    static func listenPort(_ runtime: String) -> Int? {
        runtime.split(separator: "\n")
            .first { $0.hasPrefix("listen_port=") }
            .flatMap { Int($0.dropFirst("listen_port=".count)) }
            .flatMap { $0 > 0 ? $0 : nil }
    }

    static func handshakes(_ runtime: String) -> String {
        var result: [String: Int] = [:]
        for (hex, at) in lastHandshakes(runtime) {
            if let key = Data(hex: hex)?.base64EncodedString() {
                result[key] = at
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    private static func list(_ value: String?) -> [String] {
        (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension IPAddressRange {
    var masked: IPAddressRange {
        IPAddressRange(from: "\(maskedAddress())/\(networkPrefixLength)") ?? self
    }

    func holds(_ other: IPAddress) -> Bool {
        let mine = address.rawValue
        let theirs = other.rawValue
        guard mine.count == theirs.count else {
            return false
        }
        let bits = Int(networkPrefixLength)
        for index in 0..<mine.count {
            let left = max(0, min(8, bits - index * 8))
            let mask = left == 0 ? UInt8(0) : UInt8(truncatingIfNeeded: 0xff << (8 - left))
            if mine[mine.startIndex + index] & mask != theirs[theirs.startIndex + index] & mask {
                return false
            }
        }
        return true
    }
}

extension String {
    func ifEmpty(_ other: String) -> String {
        isEmpty ? other : self
    }
}

extension Data {
    init?(hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}

enum IslandLog {
    enum Category: String {
        case tunnel
        case follow
        case watchdog
    }

    static let subsystem = "org.purplenoodlesoop.island"
    static let limit: off_t = 1_000_000
    static let queue = DispatchQueue(label: "org.purplenoodlesoop.island.log", qos: .utility)
    static let loggers: [Category: Logger] = [
        .tunnel: Logger(subsystem: subsystem, category: Category.tunnel.rawValue),
        .follow: Logger(subsystem: subsystem, category: Category.follow.rawValue),
        .watchdog: Logger(subsystem: subsystem, category: Category.watchdog.rawValue),
    ]
    static let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter
    }()
    static let folder: URL? = {
        if let task = SecTaskCreateFromSelf(nil),
           let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String],
           let group = groups.first,
           let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return shared
        }
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let own = support.appendingPathComponent("org.purplenoodlesoop.island", isDirectory: true)
        try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return own
    }()

    private static var lastSaid: [String: Date] = [:]

    static func recordSometimes(_ category: Category, _ message: String) {
        let shape = message.filter { !$0.isNumber }
        queue.async {
            let now = Date()
            if let said = lastSaid[shape], now.timeIntervalSince(said) < 60 {
                return
            }
            if lastSaid.count > 256 {
                lastSaid = [:]
            }
            lastSaid[shape] = now
            record(category, message, error: true)
        }
    }

    static func record(_ category: Category, _ message: String, error: Bool = false, from origin: String = "tunnel") {
        let logger = loggers[category] ?? Logger(subsystem: subsystem, category: category.rawValue)
        if error {
            logger.error("\(message, privacy: .public)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
        let line = "\(stamp.string(from: Date())) \(origin) \(category.rawValue)\(error ? " error" : ""): \(message)\n"
        queue.async { append(line) }
    }

    static func read() -> String {
        guard let folder else {
            return ""
        }
        let path = folder.appendingPathComponent("island.log").path
        let lock = open(folder.appendingPathComponent("island.log.lock").path, O_CREAT | O_RDWR, 0o600)
        if lock >= 0 {
            flock(lock, LOCK_EX)
        }
        defer {
            if lock >= 0 {
                flock(lock, LOCK_UN)
                close(lock)
            }
        }
        return [path + ".1", path]
            .compactMap { FileManager.default.contents(atPath: $0) }
            .map { String(decoding: $0, as: UTF8.self) }
            .joined()
    }

    private static func append(_ line: String) {
        guard let folder else {
            return
        }
        let path = folder.appendingPathComponent("island.log").path
        let lock = open(folder.appendingPathComponent("island.log.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else {
            return
        }
        defer { close(lock) }
        flock(lock, LOCK_EX)
        defer { flock(lock, LOCK_UN) }
        var info = stat()
        if stat(path, &info) == 0, info.st_size >= limit {
            rename(path, path + ".1")
        }
        let file = open(path, O_CREAT | O_WRONLY | O_APPEND, 0o600)
        guard file >= 0 else {
            return
        }
        defer { close(file) }
        let bytes = Array(line.utf8)
        _ = bytes.withUnsafeBufferPointer { write(file, $0.baseAddress, $0.count) }
    }
}

// Which peers leave what is sent to them without an answer, as the phone's
// Unanswered.kt has it and says, in seconds.
enum Unanswered {
    static let patience: TimeInterval = 15
    private static let again = 3
    private static let settled: TimeInterval = 10
    private static let keepalives: Set<Int64> = [32, 64]

    struct Traffic: Equatable {
        var received: Int64
        var sent: Int64
    }

    // What was sent since the last answer: when first, when last, in how many readings.
    struct Asked: Equatable {
        let first: TimeInterval
        let last: TimeInterval
        var times = 1
        var keptAlive = false
    }

    struct Seen: Equatable {
        var traffic: Traffic
        var asked: Asked?
        var told = false

        fileprivate func next(at now: TimeInterval, _ traffic: Traffic) -> Seen {
            let came = traffic.received - self.traffic.received
            let went = traffic.sent - self.traffic.sent
            guard went >= 0, came == 0 || keepalives.contains(came) else {
                return Seen(traffic: traffic)
            }
            var asked = self.asked
            if went != 0, !keepalives.contains(went) {
                asked = asked.map { Asked(first: $0.first, last: now, times: $0.times + 1, keptAlive: $0.keptAlive || came != 0) } ?? Asked(first: now, last: now)
            } else if came != 0 {
                asked?.keptAlive = true
            }
            guard let asked, !asked.keptAlive || now - asked.last < settled else {
                return Seen(traffic: traffic)
            }
            let late = now - asked.first >= patience && (!asked.keptAlive || asked.times >= again)
            return Seen(traffic: traffic, asked: asked, told: told || late)
        }
    }

    // The peers as they stand now, and those that have just run out of patience.
    static func read(at now: TimeInterval, _ peers: [String: Traffic], before: [String: Seen]) -> ([String: Seen], [String]) {
        let after = Dictionary(uniqueKeysWithValues: peers.map { ($0, before[$0]?.next(at: now, $1) ?? Seen(traffic: $1)) })
        return (after, after.filter { $1.told && before[$0]?.told != true }.map(\.key))
    }
}
