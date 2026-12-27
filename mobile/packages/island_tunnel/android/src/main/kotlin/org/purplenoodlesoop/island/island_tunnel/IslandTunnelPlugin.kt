package org.purplenoodlesoop.island.island_tunnel

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.ConnectivityManager
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PersistableBundle
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.fragment.app.FragmentActivity
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.BadConfigException
import com.wireguard.config.Config
import com.wireguard.config.InetNetwork
import com.wireguard.config.Interface
import com.wireguard.config.Peer
import com.wireguard.crypto.Key
import com.wireguard.crypto.KeyPair
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.net.DatagramSocket
import java.net.InetSocketAddress
import org.bouncycastle.crypto.generators.MLKEMKeyPairGenerator
import org.bouncycastle.crypto.kems.MLKEMExtractor
import org.bouncycastle.crypto.kems.MLKEMGenerator
import org.bouncycastle.crypto.params.MLKEMKeyGenerationParameters
import org.bouncycastle.crypto.params.MLKEMParameters
import org.bouncycastle.crypto.params.MLKEMPrivateKeyParameters
import org.bouncycastle.crypto.params.MLKEMPublicKeyParameters
import org.bouncycastle.math.ec.rfc7748.X25519
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.InetAddress
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class IslandTunnelPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {
    private lateinit var channel: MethodChannel
    private lateinit var network: EventChannel
    private lateinit var events: EventChannel
    private val listener = Pushes.Listener()
    private lateinit var sites: Sites
    private lateinit var context: Context
    private var activity: ActivityPluginBinding? = null
    private var permission: MethodChannel.Result? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        Island.attach(context)
        Lock.attach(context)
        channel = MethodChannel(binding.binaryMessenger, "island/tunnel")
        channel.setMethodCallHandler(this)
        sites = Sites(context)
        network = EventChannel(binding.binaryMessenger, "island/network")
        network.setStreamHandler(sites)
        events = EventChannel(binding.binaryMessenger, "island/events")
        events.setStreamHandler(listener)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        network.setStreamHandler(null)
        events.setStreamHandler(null)
        listener.onCancel(null)
        sites.close()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "keyPair" -> {
                val pair = KeyPair()
                result.success(mapOf("private" to pair.privateKey.toBase64(), "public" to pair.publicKey.toBase64()))
            }
            "publicKey" -> result.success(KeyPair(Key.fromBase64(call.arguments as String)).publicKey.toBase64())
            "x25519" -> x25519(call, result)
            "kemKeyPair" -> result.success(Island.kemKeyPair())
            "kemDecapsulate" -> kemDecapsulate(call, result)
            "kemEncapsulate" -> kemEncapsulate(call, result)
            "lockPublic" -> Lock.work(result, main) { Lock.public() }
            "lockCreate" -> Lock.work(result, main) { Lock.create() }
            "lockSign" -> lockSign(call, result)
            "lockVerify" -> lockVerify(call, result)
            "lockPublicFromSeeds" -> lockPublicFromSeeds(call, result)
            "lockSignWithSeeds" -> lockSignWithSeeds(call, result)
            "copySecret" -> copySecret(call, result)
            "prepare" -> prepare(result)
            "apply" -> apply(call, result)
            "down" -> Island.work(result, main) { Island.down() }
            "handshakes" -> Island.work(result, main) { Island.handshakes() }
            "listenPort" -> Island.work(result, main) { Island.listenPort() }
            "running" -> Island.work(result, main) { Island.running() }
            "wanted" -> result.success(Island.wanted)
            "setWanted" -> {
                Island.choose(call.arguments as? Boolean ?: false)
                result.success(null)
            }
            "state" -> Island.work(result, main) { Island.state() }
            "pushes" -> result.success(true)
            "log" -> {
                IslandLog.record(call.argument<String>("category") ?: "follow", call.argument<String>("message").orEmpty(), call.argument<Boolean>("error") == true, "app")
                result.success(null)
            }
            "readLog" -> Island.work(result, main) { IslandLog.read() }
            "lastError" -> result.success(null)
            "termux" -> Termux.run(context, call.argument<List<String>>("arguments").orEmpty(), result, main)
            else -> result.notImplemented()
        }
    }

    private fun apply(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments
        val text = arguments as? String ?: (arguments as? Map<*, *>)?.get("config") as? String
        val edge = (arguments as? Map<*, *>)?.get("edge") as? String
        if (text == null) return result.error("tunnel", "apply needs a config", null)
        Island.work(result, main) { Island.apply(text, edge) }
    }

    private fun x25519(call: MethodCall, result: MethodChannel.Result) {
        val own = call.argument<String>("private")?.let { runCatching { Base64.decode(it, Base64.NO_WRAP) }.getOrNull() }
        val peer = call.argument<String>("peer")?.let { runCatching { Base64.decode(it, Base64.NO_WRAP) }.getOrNull() }
        val agreed = ByteArray(X25519.POINT_SIZE)
        try {
            if (own != null && peer != null && own.size == X25519.SCALAR_SIZE && peer.size == X25519.POINT_SIZE && X25519.calculateAgreement(own, 0, peer, 0, agreed, 0)) {
                result.success(agreed)
            } else {
                result.error("tunnel", "not a pair of WireGuard keys", null)
            }
        } finally {
            own?.fill(0)
            agreed.fill(0)
        }
    }

    private fun kemDecapsulate(call: MethodCall, result: MethodChannel.Result) {
        val handle = call.argument<Number>("handle")?.toLong()
        val ciphertext = call.argument<ByteArray>("ciphertext")
        val secret = if (handle == null || ciphertext == null) null else Island.kemDecapsulate(handle, ciphertext)
        if (secret == null) result.error("kem", "no such key, or a malformed ciphertext", null) else result.success(secret)
    }

    private fun kemEncapsulate(call: MethodCall, result: MethodChannel.Result) {
        val key = call.arguments as? ByteArray
        val sealed = if (key == null) null else Island.kemEncapsulate(key)
        if (sealed == null) result.error("kem", "not a ${Island.KEM_PUBLIC}-byte ML-KEM-768 encapsulation key", null) else result.success(sealed)
    }

    private fun lockSign(call: MethodCall, result: MethodChannel.Result) {
        val message = call.argument<ByteArray>("message")
        val reason = call.argument<String>("reason")
        when {
            message == null -> result.error("lock", "no message to sign", null)
            !Lock.exists() -> result.error("nolock", "this device has no lock key", null)
            activity?.activity !is FragmentActivity -> result.error("cancelled", "no screen to ask on", null)
            !Lock.confirmable() -> result.error("nolock", "the device has no strong biometric enrolled", null)
            else -> {
                val reply = Lock.claim(result) ?: return result.error("cancelled", "another confirmation is open", null)
                Lock.step(main, { Lock.begin() }) { prepared ->
                    prepared.fold({ pending -> confirm(pending, message, reason, reply) }, reply::fail)
                }
            }
        }
    }

    private fun confirm(pending: Lock.Pending, message: ByteArray, reason: String?, reply: Lock.Reply) {
        prompt(reason, BiometricPrompt.CryptoObject(pending.cipher), reply) { outcome ->
            val cipher = outcome.cryptoObject?.cipher
            if (cipher == null) {
                reply.fail(Lock.Failure("cancelled", "the confirmation did not unlock the key"))
            } else {
                Lock.step(main, { Lock.sign(pending, cipher, message, false) }) { signed ->
                    signed.fold(reply::success) { failure ->
                        if (failure !is Lock.Stale) {
                            reply.fail(failure)
                        } else {
                            prompt(reason, null, reply) {
                                Lock.step(main, { Lock.sign(pending, cipher, message, true) }) { again -> again.fold(reply::success, reply::fail) }
                            }
                        }
                    }
                }
            }
        }
    }

    private fun prompt(
        reason: String?,
        crypto: BiometricPrompt.CryptoObject?,
        reply: Lock.Reply,
        next: (BiometricPrompt.AuthenticationResult) -> Unit,
    ) {
        val host = activity?.activity as? FragmentActivity ?: return reply.fail(Lock.Failure("cancelled", "no screen to ask on"))
        val callback =
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(outcome: BiometricPrompt.AuthenticationResult) {
                    next(outcome)
                }

                override fun onAuthenticationError(code: Int, text: CharSequence) {
                    reply.fail(Lock.Failure("cancelled", text.toString()))
                }
            }
        val info =
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(host.applicationInfo.loadLabel(host.packageManager))
                .setSubtitle(reason)
                .setAllowedAuthenticators(Lock.authenticators)
                .apply { if (Lock.authenticators and BiometricManager.Authenticators.DEVICE_CREDENTIAL == 0) setNegativeButtonText("Cancel") }
                .build()
        runCatching {
            val biometric = BiometricPrompt(host, { main.post(it) }, callback)
            if (crypto == null) biometric.authenticate(info) else biometric.authenticate(info, crypto)
        }.onFailure { reply.fail(Lock.Failure("cancelled", it.message ?: "the confirmation could not open")) }
    }

    private fun lockPublicFromSeeds(call: MethodCall, result: MethodChannel.Result) {
        val seeds = call.arguments as? ByteArray ?: return result.error("lock", "no seeds", null)
        Lock.work(result, main) {
            try {
                Lock.publicFrom(seeds)
            } finally {
                seeds.fill(0)
            }
        }
    }

    private fun lockSignWithSeeds(call: MethodCall, result: MethodChannel.Result) {
        val seeds = call.argument<ByteArray>("seeds") ?: return result.error("lock", "no seeds", null)
        val message = call.argument<ByteArray>("message")
        if (message == null) {
            seeds.fill(0)
            return result.error("lock", "no message to sign", null)
        }
        Lock.work(result, main) {
            try {
                Lock.signWithSeeds(seeds, message)
            } finally {
                seeds.fill(0)
            }
        }
    }

    private fun copySecret(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text") ?: return result.error("clipboard", "nothing to copy", null)
        val seconds = call.argument<Number>("seconds")?.toLong() ?: 60L
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        val clip = ClipData.newPlainText(SECRET_LABEL, text)
        clip.description.extras =
            PersistableBundle().apply {
                putBoolean(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE",
                    true,
                )
            }
        clipboard.setPrimaryClip(clip)
        // Clock 6 of docs/reactive.md: a deadline the owner set, not a way to notice anything.
        main.postDelayed(
            {
                runCatching {
                    val label = runCatching { clipboard.primaryClipDescription?.label }.getOrNull()
                    if (label == null || label == SECRET_LABEL) clipboard.clearPrimaryClip()
                }
            },
            seconds * 1000,
        )
        result.success(null)
    }

    private fun lockVerify(call: MethodCall, result: MethodChannel.Result) {
        val ed25519Public = call.argument<ByteArray>("ed25519Public")
        val mlDsaPublic = call.argument<ByteArray>("mlDsaPublic")
        val message = call.argument<ByteArray>("message")
        val ed25519Signature = call.argument<ByteArray>("ed25519Signature")
        val mlDsaSignature = call.argument<ByteArray>("mlDsaSignature")
        if (ed25519Public == null || mlDsaPublic == null || message == null || ed25519Signature == null || mlDsaSignature == null) {
            result.success(false)
            return
        }
        Lock.work(result, main) { Lock.verify(ed25519Public, mlDsaPublic, message, ed25519Signature, mlDsaSignature) }
    }

    private fun prepare(result: MethodChannel.Result) {
        val intent = VpnService.prepare(context)
        val current = activity?.activity
        when {
            intent == null -> result.success(true)
            current == null -> result.success(false)
            else -> {
                permission = result
                current.startActivityForResult(intent, REQUEST)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        permission?.success(resultCode == Activity.RESULT_OK)
        permission = null
        return true
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity?.removeActivityResultListener(this)
        activity = null
    }

    private companion object {
        const val REQUEST = 47110
        const val SECRET_LABEL = "island recovery phrase"
    }
}

object Island : Tunnel {
    private var backend: GoBackend? = null
    private lateinit var context: Context
    private lateinit var choices: SharedPreferences
    @Volatile private var chosen = true
    private val ticks = Executors.newSingleThreadScheduledExecutor()
    private var homeDns: Boolean? = null
    private var divertedTo = ""
    private var seen = emptyMap<String, Sampler.Seen>()
    private var answering = emptyMap<String, Unanswered.Seen>()
    private var answering: Map<String, Unanswered.Seen> = emptyMap()
    private var agesLogged = 0L
    private const val LOOK_EVERY = 5L
    private const val AGES_EVERY = 60_000L
    private const val WANTED = "island.wanted"
    private lateinit var saved: Sealed
    private lateinit var sockets: File
    private lateinit var edgeFile: File
    private var running: Config? = null
    private var bound: Int? = null
    private var through: Network? = null
    private val executor = Executors.newSingleThreadExecutor()
    private val random = SecureRandom()
    private val kemHandles = AtomicLong()
    private val kemKeys = ConcurrentHashMap<Long, Kem>()
    private const val KEM_LIFETIME = 120_000L
    // A call's deadline (docs/reactive.md, clock 6): wireguard-go answers its socket at once, so one that does not
    // is given up and the change applied as a whole instead.
    private const val UAPI_TIMEOUT = 5000
    private val ZERO_KEY = "0".repeat(64)
    const val KEM_PUBLIC = 1184

    override fun getName() = "island"

    // GoBackend calls this on every start and stop it makes, and its VpnService
    // when the system revokes or destroys the VPN: the tunnel's state is pushed
    // from here, never read on a clock.
    override fun onStateChange(newState: Tunnel.State) {
        when (newState) {
            Tunnel.State.UP -> Pushes.state("connected")
            Tunnel.State.DOWN -> Pushes.state("disconnected")
            Tunnel.State.TOGGLE -> Unit
        }
    }

    // On a new listener: the state and every link the sampler holds, at once, so
    // nothing pushed before it listened is missed.
    fun replay(sink: EventChannel.EventSink) {
        executor.execute {
            runCatching { Pushes.to(sink, Pushes.stateOf(state())) }
            seen.forEach { (key, link) -> Pushes.to(sink, Pushes.linkOf(key, link.handshake)) }
        }
    }

    fun attach(context: Context) {
        if (backend != null) return
        this.context = context
        IslandLog.attach(context)
        choices = context.getSharedPreferences("island", Context.MODE_PRIVATE)
        chosen = choices.getBoolean(WANTED, true)
        saved = Sealed(File(context.noBackupFilesDir, "island.conf"), "island.tunnel.wrap")
        sockets = File(context.cacheDir, "wireguard")
        edgeFile = File(context.noBackupFilesDir, "island.edge")
        backend = GoBackend(context)
        val plain = File(context.filesDir, "island.conf")
        executor.execute {
            if (plain.exists()) runCatching { saved.write(plain.readBytes()) }.onSuccess { plain.delete() }
        }
        Underlay.watch(context) { why -> executor.execute { rebind(why) } }
        GoBackend.setAlwaysOnCallback {
            executor.execute {
                runCatching {
                    saved.read()?.let {
                        IslandLog.record("tunnel", "always-on asks for the tunnel")
                        apply(String(it), keptEdge())
                    }
                }
            }
        }
        // Clock 1 of docs/reactive.md, reading WireGuard: the plugin's one
        // sampler. GoBackend announces no handshake, so it is read every five
        // seconds and only what changed is published.
        ticks.scheduleWithFixedDelay(
            { executor.execute { runCatching { look() }.onFailure { IslandLog.record("tunnel", "reading the links failed: ${describe(it)}", true) } } },
            LOOK_EVERY,
            LOOK_EVERY,
            TimeUnit.SECONDS,
        )
    }

    val wanted get() = chosen

    fun choose(on: Boolean) {
        if (chosen != on) IslandLog.record("follow", if (on) "turned on by the owner" else "turned off by the owner")
        chosen = on
        choices.edit().putBoolean(WANTED, on).apply()
    }

    fun state(): String = if (backend!!.getState(this) == Tunnel.State.UP) "connected" else "disconnected"

    fun apply(text: String, edge: String?): Boolean {
        require(!edge.isNullOrEmpty()) { "the tunnel does not start without the edge's address" }
        val config = Config.parse(text.byteInputStream())
        filterEdge(edge)
        val previous = running
        val changes = changes(previous, config, edge)
        if (previous != null && reconfigure(previous, config)) {
            IslandLog.record("tunnel", "applied in place: $changes")
        } else {
            if (!chosen) {
                IslandLog.record("follow", "not starting the tunnel: the owner turned island off")
                return false
            }
            val wanted = config.`interface`.listenPort.orElse(0)
            val port = if (wanted == 0 || backend!!.getState(this) == Tunnel.State.UP || free(wanted)) wanted else DatagramSocket(0).use { it.localPort }
            running = null
            bound = null
            homeDns = null
            seen = emptyMap()
            if (port != wanted) IslandLog.record("tunnel", "listen port $wanted is taken: listening on $port instead")
            backend!!.setState(this, Tunnel.State.UP, if (port == wanted) config else Config.parse(text.replace(Regex("(?m)^ListenPort\\s*=.*$"), "ListenPort = $port").byteInputStream()))
            bound = port.takeIf { it != 0 }
            through = null
            IslandLog.record("tunnel", if (previous == null) "started: $changes" else "applied the whole tunnel, every handshake starts again: $changes")
        }
        running = config
        rebind(if (previous == null) "started" else "applied")
        saved.write(text.toByteArray())
        keepEdge(edge)
        return true
    }

    fun down() {
        running = null
        through = null
        bound = null
        homeDns = null
        divertedTo = ""
        seen = emptyMap()
        wgSetDns("", "")
        backend!!.setState(this, Tunnel.State.DOWN, null)
        saved.delete()
        keepEdge(null)
        filterEdge(null)
        IslandLog.record("tunnel", "stopped")
    }

    // WireGuard's sockets, bound to the network Underlay chooses: on every start,
    // every change applied in place, and every network callback that changes the
    // choice. GoBackend keeps the handle and the sockets to itself, so they are
    // read through its private members (kept by consumer-rules.pro).
    private fun rebind(why: String) {
        runCatching { bindTo(why) }.onFailure { IslandLog.record("tunnel", "$why: WireGuard's sockets could not be bound: ${describe(it)}", true) }
    }

    private fun bindTo(why: String) {
        val config = running ?: return
        if (backend!!.getState(this) != Tunnel.State.UP) return
        val choice = Underlay.choose(config.peers.mapNotNull { numeric(it) })
        if (choice == null) {
            IslandLog.record("tunnel", "$why: no network under the tunnel is known yet, WireGuard follows the system's default")
            return
        }
        if (choice.network == through) return
        val handle = GoBackend::class.java.getDeclaredField("currentTunnelHandle").apply { isAccessible = true }.getInt(backend)
        if (handle < 0) return
        val outcomes =
            listOf("wgGetSocketV4", "wgGetSocketV6").mapNotNull { name ->
                val fd = GoBackend::class.java.getDeclaredMethod(name, Int::class.javaPrimitiveType).apply { isAccessible = true }.invoke(null, handle) as Int
                fd.takeIf { it >= 0 }?.let { socket ->
                    runCatching { ParcelFileDescriptor.fromFd(socket).use { choice.network.bindSocket(it.fileDescriptor) } }
                        .onFailure { IslandLog.record("tunnel", "binding WireGuard's ${name.takeLast(2)} socket failed: ${describe(it)}", true) }
                        .isSuccess
                }
            }
        if (outcomes.isEmpty() || outcomes.any { !it }) return
        through = choice.network
        IslandLog.record("tunnel", "$why: WireGuard goes out of network ${choice.network.networkHandle}, ${choice.why}")
    }

    private fun numeric(peer: Peer): InetAddress? {
        val host = peer.endpoint.map { it.host }.orElse(null) ?: return null
        if (!host.contains(':') && !host.all { it.isDigit() || it == '.' }) return null
        return runCatching { InetAddress.getByName(host) }.getOrNull()
    }

    @JvmStatic
    private external fun wgSetDns(resolver: String, servers: String): Int

    private fun look() {
        val config = running ?: return
        if (backend!!.getState(this) != Tunnel.State.UP) return
        val statistics = backend!!.getStatistics(this)
        val now = System.currentTimeMillis()
        val edge = keptEdge()
        val heard = config.peers.associate { it.publicKey.toBase64() to (statistics.peer(it.publicKey)?.latestHandshakeEpochMillis ?: 0L) }
        val before = seen
        val (after, transitions) = Sampler.sample(now, heard.map { (key, at) -> Sampler.Peer(key, at) }, before)
        seen = after
        val names = config.peers.associate { it.publicKey.toBase64() to "${role(it, config, edge)} ${it.publicKey.toBase64().take(8)}" }
        transitions.forEach { transition ->
            val at = heard[transition.key] ?: 0L
            when (transition) {
                is Sampler.Transition.Alive -> IslandLog.record("tunnel", "${names[transition.key]} is alive: last handshake ${age(at, now)}")
                is Sampler.Transition.Silent -> IslandLog.record("tunnel", "${names[transition.key]} is silent: last handshake ${age(at, now)}")
                else -> Unit
            }
        }
        Sampler.pushes(before, after, transitions).forEach { (key, handshake) -> Pushes.link(key, handshake) }
        // A neighbour with no address of its own here is not reached directly.
        val direct = config.peers.filter { role(it, config, edge) == "neighbour" && it.allowedIps.isNotEmpty() }
        val traffic =
            direct.mapNotNull { peer ->
                statistics.peer(peer.publicKey)?.let { peer.publicKey.toBase64() to Unanswered.Traffic(it.rxBytes, it.txBytes) }
            }.toMap()
        val (answering, unanswered) = Unanswered.read(SystemClock.uptimeMillis(), traffic, this.answering)
        this.answering = answering
        unanswered.forEach { key ->
            IslandLog.record("tunnel", "${names[key]} does not answer: last handshake ${age(heard[key] ?: 0L, now)}")
            Pushes.unanswered(key)
        }
        val ages = config.peers.map { peer -> "${names[peer.publicKey.toBase64()]} ${age(heard[peer.publicKey.toBase64()] ?: 0L, now)}" }
        if (now - agesLogged >= AGES_EVERY) {
            agesLogged = now
            IslandLog.record("tunnel", "handshakes: ${ages.joinToString(", ")}; DNS ${if (homeDns == false) "from the network" else "through home"}")
        }
        val resolver = config.`interface`.dnsServers.firstOrNull() ?: return
        val home = home(config, resolver) ?: return
        val at = heard[home.publicKey.toBase64()] ?: 0L
        val through = Sampler.aliveAt(now, at)
        val servers = if (through) "" else underlyingDns().joinToString(",")
        if (homeDns == through && servers == divertedTo) return
        if (wgSetDns(resolver.hostAddress.orEmpty(), servers) != 0) {
            IslandLog.record("tunnel", "DNS could not switch: the network's resolvers did not parse", true)
            return
        }
        val switched = homeDns != through
        homeDns = through
        divertedTo = servers
        when {
            through && switched -> IslandLog.record("tunnel", "DNS through home's resolver: home's last handshake ${age(at, now)}")
            !through && servers.isEmpty() -> IslandLog.record("tunnel", "DNS: home is silent (last handshake ${age(at, now)}) and the network names no resolver, so names wait for home")
            !through && switched -> IslandLog.record("tunnel", "DNS from the network's ${servers.split(',').size} resolvers: home's last handshake ${age(at, now)}, island names do not resolve until home is back")
            !through -> IslandLog.record("tunnel", "DNS from the network: its resolvers changed, now ${servers.split(',').size}")
        }
    }

    private fun age(handshake: Long, now: Long): String {
        if (handshake <= 0) return "never"
        val seconds = ((now - handshake) / 1000).coerceAtLeast(0)
        return if (seconds < 120) "$seconds s ago" else "${seconds / 60} min ago"
    }

    private fun holds(network: InetNetwork, address: InetAddress): Boolean {
        val mine = network.address.address
        val theirs = address.address
        if (mine.size != theirs.size) return false
        for (index in mine.indices) {
            val left = (network.mask - index * 8).coerceIn(0, 8)
            val mask = if (left == 0) 0 else (0xff shl (8 - left)) and 0xff
            if ((mine[index].toInt() and mask) != (theirs[index].toInt() and mask)) return false
        }
        return true
    }

    private fun home(config: Config, resolver: InetAddress): Peer? =
        config.peers
            .mapNotNull { peer -> peer.allowedIps.filter { holds(it, resolver) }.maxOfOrNull { it.mask }?.let { peer to it } }
            .maxByOrNull { it.second }
            ?.first

    private fun role(peer: Peer, config: Config, edge: String?): String {
        val resolver = config.`interface`.dnsServers.firstOrNull()
        if (resolver != null && home(config, resolver)?.publicKey == peer.publicKey) return "home"
        val address = edge?.let { runCatching { InetAddress.getByName(it) }.getOrNull() }
        if (address != null && peer.allowedIps.any { it.mask == 32 && holds(it, address) }) return "edge"
        return "neighbour"
    }

    private fun changes(previous: Config?, config: Config, edge: String?): String {
        fun name(peer: Peer) = "${role(peer, config, edge)} ${peer.publicKey.toBase64().take(8)}"
        if (previous == null) return "${config.peers.size} peers (${config.peers.joinToString(", ") { name(it) }})"
        val said = mutableListOf<String>()
        if (previous.`interface`.keyPair.privateKey != config.`interface`.keyPair.privateKey) said += "own key changed"
        if (previous.`interface`.addresses != config.`interface`.addresses) said += "address now ${config.`interface`.addresses.joinToString(", ")}"
        if (previous.`interface`.dnsServers != config.`interface`.dnsServers) said += "resolver now ${config.`interface`.dnsServers.joinToString(", ") { it.hostAddress.orEmpty() }}"
        val before = previous.peers.associateBy { it.publicKey }
        val after = config.peers.map { it.publicKey }.toSet()
        val added = config.peers.filter { it.publicKey !in before }
        val removed = previous.peers.filter { it.publicKey !in after }
        if (added.isNotEmpty()) said += "${added.size} added (${added.joinToString(", ") { name(it) }})"
        if (removed.isNotEmpty()) said += "${removed.size} removed (${removed.joinToString(", ") { it.publicKey.toBase64().take(8) }})"
        config.peers.forEach { peer ->
            val old = before[peer.publicKey] ?: return@forEach
            if (old.preSharedKey != peer.preSharedKey) said += "key rotated for ${name(peer)}"
            if (old.endpoint != peer.endpoint) said += "endpoint of ${name(peer)} now ${peer.endpoint.map { it.toString() }.orElse("none")}"
            if (old.allowedIps != peer.allowedIps) said += "routes of ${name(peer)} now ${peer.allowedIps.joinToString(", ").ifEmpty { "none" }}"
        }
        return if (said.isEmpty()) "nothing changed" else said.joinToString("; ")
    }

    private fun underlyingDns(): List<String> {
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return emptyList()
        @Suppress("DEPRECATION")
        val networks = connectivity.allNetworks
        return networks
            .mapNotNull { network -> connectivity.getNetworkCapabilities(network)?.let { network to it } }
            .filter { (_, capabilities) -> !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) }
            .sortedByDescending { (_, capabilities) -> capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) }
            .flatMap { (network, _) -> connectivity.getLinkProperties(network)?.dnsServers.orEmpty() }
            .mapNotNull { it.hostAddress }
            .distinct()
    }

    fun describe(failure: Throwable): String =
        when (failure) {
            is BadConfigException -> "the configuration did not parse (${failure.section}, ${failure.location}, ${failure.reason})"
            else -> failure.message ?: failure.javaClass.simpleName
        }

    @JvmStatic
    private external fun wgSetEdge(edge: String): Int

    private fun filterEdge(edge: String?) {
        require(wgSetEdge(edge.orEmpty()) == 0) { "the edge's address $edge is not an IPv4 address" }
    }

    private fun keptEdge(): String? = runCatching { edgeFile.readText() }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }

    private fun keepEdge(edge: String?) {
        if (edge.isNullOrEmpty()) {
            edgeFile.delete()
            return
        }
        val temporary = File(edgeFile.parentFile, "${edgeFile.name}.new")
        temporary.writeText(edge)
        if (!temporary.renameTo(edgeFile)) throw IOException("could not store ${edgeFile.name}")
    }

    fun running(): String? =
        if (backend!!.getState(this) == Tunnel.State.UP) {
            runCatching { saved.read() }.getOrNull()?.let { text ->
                MessageDigest.getInstance("SHA-256").digest(text).joinToString("") { "%02x".format(it) }
            }
        } else {
            null
        }

    fun listenPort(): Int? = bound.takeIf { backend!!.getState(this) == Tunnel.State.UP }

    private fun free(port: Int): Boolean =
        runCatching { DatagramSocket(null).use { it.reuseAddress = false; it.bind(InetSocketAddress(port)) } }.isSuccess

    fun handshakes(): Map<String, Long>? {
        if (backend!!.getState(this) != Tunnel.State.UP) return null
        val statistics = backend!!.getStatistics(this)
        return statistics.peers().associate { key -> key.toBase64() to (statistics.peer(key)?.latestHandshakeEpochMillis ?: 0L) }.takeIf { it.isNotEmpty() }
    }

    private class Kem(val key: MLKEMPrivateKeyParameters, val born: Long)

    fun kemKeyPair(): Map<String, Any> {
        val now = SystemClock.elapsedRealtime()
        kemKeys.forEach { (handle, kem) -> if (now - kem.born >= KEM_LIFETIME && kemKeys.remove(handle, kem)) kem.key.destroy() }
        val generator = MLKEMKeyPairGenerator()
        generator.init(MLKEMKeyGenerationParameters(random, MLKEMParameters.ml_kem_768))
        val pair = generator.generateKeyPair()
        val handle = kemHandles.incrementAndGet()
        kemKeys[handle] = Kem(pair.private as MLKEMPrivateKeyParameters, now)
        return mapOf("handle" to handle, "public" to (pair.public as MLKEMPublicKeyParameters).encoded)
    }

    fun kemDecapsulate(handle: Long, ciphertext: ByteArray): ByteArray? {
        val kem = kemKeys.remove(handle) ?: return null
        try {
            val extractor = MLKEMExtractor(kem.key)
            if (ciphertext.size != extractor.encapsulationLength) return null
            return runCatching { extractor.extractSecret(ciphertext) }.getOrNull()
        } finally {
            kem.key.destroy()
        }
    }

    fun kemEncapsulate(key: ByteArray): Map<String, ByteArray>? {
        if (key.size != KEM_PUBLIC) return null
        val public = runCatching { MLKEMPublicKeyParameters(MLKEMParameters.ml_kem_768, key) }.getOrNull() ?: return null
        val sealed = runCatching { MLKEMGenerator(random).generateEncapsulated(public) }.getOrNull() ?: return null
        return mapOf("ciphertext" to sealed.encapsulation, "secret" to sealed.secret)
    }

    fun work(result: MethodChannel.Result, main: Handler, action: () -> Any?) {
        executor.execute {
            val outcome = runCatching(action)
            outcome.onFailure { IslandLog.record("tunnel", "failed: ${describe(it)}", true) }
            main.post {
                outcome.fold({ result.success(if (it == Unit) null else it) }, { result.error("tunnel", describe(it), null) })
            }
        }
    }

    private fun reconfigure(previous: Config, config: Config): Boolean =
        backend!!.getState(this) == Tunnel.State.UP &&
            shape(previous.`interface`) == shape(config.`interface`) &&
            routes(previous) == routes(config) &&
            runCatching { uapiSet(peerChanges(previous, config)) }.getOrDefault(false)

    private fun shape(face: Interface): List<Any> =
        listOf(
            face.keyPair.privateKey,
            face.addresses,
            face.dnsServers,
            face.dnsSearchDomains,
            face.excludedApplications,
            face.includedApplications,
            face.listenPort,
            face.mtu,
        )

    private fun routes(config: Config): Pair<Set<InetNetwork>, Boolean> {
        val networks = config.peers.flatMap { it.allowedIps }.toSet()
        val covering = networks + config.`interface`.addresses
        val outermost = networks.filter { network -> covering.none { it.mask < network.mask && holds(it, network.address) } }.toSet()
        return outermost to (config.peers.size == 1 && networks.any { it.mask == 0 })
    }

    private fun peerChanges(previous: Config, config: Config): String {
        val wanted = config.peers.map { it.publicKey }.toSet()
        val request = StringBuilder("set=1\n")
        val before = previous.peers.associateBy { it.publicKey }
        config.peers.forEach { peer ->
            val old = before[peer.publicKey]
            val moved = old != null && peer.endpoint.isPresent && old.endpoint != peer.endpoint
            // Its direct route is given up until a new handshake, which comes at
            // once from a peer that begins anew, and else with the next rekey, up
            // to two minutes after the other end takes the route again.
            val left = old != null && old.allowedIps.isNotEmpty() && peer.allowedIps.isEmpty()
            if (moved || left) {
                request.append("public_key=${peer.publicKey.toHex()}\nremove=true\n")
                request.append(peerLines(peer, null))
            } else {
                request.append(peerLines(peer, old))
            }
        }
        previous.peers.filter { it.publicKey !in wanted }.forEach { request.append("public_key=${it.publicKey.toHex()}\nremove=true\n") }
        return request.append('\n').toString()
    }

    private fun peerLines(peer: Peer, old: Peer?): String {
        val lines = StringBuilder()
        lines.append("public_key=${peer.publicKey.toHex()}\n")
        lines.append("preshared_key=${peer.preSharedKey.map { it.toHex() }.orElse(ZERO_KEY)}\n")
        peer.endpoint.filter { old == null || old.endpoint != peer.endpoint }.ifPresent { endpoint ->
            val resolved = endpoint.resolved.orElseThrow { IllegalStateException("${endpoint.host} does not resolve") }
            lines.append("endpoint=$resolved\n")
        }
        lines.append("persistent_keepalive_interval=${peer.persistentKeepalive.orElse(0)}\n")
        lines.append("replace_allowed_ips=true\n")
        peer.allowedIps.forEach { lines.append("allowed_ip=$it\n") }
        return lines.toString()
    }

    private fun uapiSet(request: String): Boolean {
        val candidates = sockets.listFiles { file -> file.name.endsWith(".sock") }.orEmpty().sortedByDescending { it.lastModified() }
        for (socket in candidates) {
            val connection = LocalSocket()
            val connected = runCatching { connection.connect(LocalSocketAddress(socket.path, LocalSocketAddress.Namespace.FILESYSTEM)) }.isSuccess
            if (!connected) {
                connection.close()
                continue
            }
            return connection.use {
                it.soTimeout = UAPI_TIMEOUT
                it.outputStream.write(request.toByteArray())
                it.outputStream.flush()
                val reply = it.inputStream.bufferedReader().lineSequence().takeWhile { line -> line.isNotEmpty() }.toList()
                reply.contains("errno=0")
            }
        }
        return false
    }
}

class Sealed(private val file: File, private val alias: String) {
    fun write(bytes: ByteArray) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val temporary = File(file.parentFile, "${file.name}.new")
        temporary.writeBytes(cipher.iv + cipher.doFinal(bytes))
        if (!temporary.renameTo(file)) throw IOException("could not store ${file.name}")
    }

    fun read(): ByteArray? {
        if (!file.exists()) return null
        val key = store().getKey(alias, null) as? SecretKey ?: return null
        val sealed = file.readBytes()
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, sealed, 0, IV_BYTES))
        return cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }

    fun delete() = file.delete()

    private fun store(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(): SecretKey {
        (store().getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(KEY_BITS)
                .build(),
        )
        return generator.generateKey()
    }

    private companion object {
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val TAG_BITS = 128
        const val IV_BYTES = 12
        const val KEY_BITS = 256
    }
}

object IslandLog {
    private const val TAG = "island"
    private const val LIMIT = 1_000_000L
    private var file: File? = null
    private val stamp = ThreadLocal.withInitial { SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSSXXX", Locale.ROOT) }

    fun attach(context: Context) {
        if (file == null) file = File(context.noBackupFilesDir, "island.log")
    }

    @Synchronized
    fun record(category: String, message: String, error: Boolean = false, origin: String = "tunnel") {
        if (error) Log.e(TAG, "$origin $category: $message") else Log.i(TAG, "$origin $category: $message")
        val target = file ?: return
        runCatching {
            if (target.length() >= LIMIT) target.renameTo(File("${target.path}.1"))
            FileOutputStream(target, true).use {
                it.write("${stamp.get()!!.format(Date())} $origin $category${if (error) " error" else ""}: $message\n".toByteArray())
            }
        }
        // A line is an event: the plugin's own are pushed; the app's came from the app.
        if (origin != "app") Pushes.log("$origin $category${if (error) " error" else ""}: $message")
    }

    @Synchronized
    fun read(): String {
        val target = file ?: return ""
        return listOf(File("${target.path}.1"), target).filter { it.exists() }.joinToString("") { it.readText() }
    }
}

// The plugin's pushes on island/events (`TunnelEvent` in the app): the tunnel's
// state, a link's handshake whenever it changes and when it passes 180 s, and
// each line the plugin logs. Every engine the plugin is attached to (the app's
// and the foreground task's) listens with its own sink.
object Pushes {
    private val main = Handler(Looper.getMainLooper())
    private val sinks = CopyOnWriteArraySet<EventChannel.EventSink>()

    class Listener : EventChannel.StreamHandler {
        private var sink: EventChannel.EventSink? = null

        override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
            sink?.let(sinks::remove)
            sink = events
            sinks.add(events)
            Island.replay(events)
        }

        override fun onCancel(arguments: Any?) {
            sink?.let(sinks::remove)
            sink = null
        }
    }

    fun state(state: String) = push(stateOf(state))

    fun link(key: String, handshake: Long) = push(linkOf(key, handshake))

    fun unanswered(key: String) = push(mapOf("event" to "unanswered", "key" to key))

    fun log(line: String) = push(mapOf("event" to "log", "line" to line))

    fun stateOf(state: String): Map<String, Any> = mapOf("event" to "state", "state" to state)

    fun linkOf(key: String, handshake: Long): Map<String, Any> = mapOf("event" to "link", "key" to key, "handshake" to handshake)

    fun to(sink: EventChannel.EventSink, event: Map<String, Any>) {
        main.post { if (sink in sinks) sink.success(event) }
    }

    private fun push(event: Map<String, Any>) {
        if (sinks.isEmpty()) return
        main.post { sinks.forEach { it.success(event) } }
    }
}
