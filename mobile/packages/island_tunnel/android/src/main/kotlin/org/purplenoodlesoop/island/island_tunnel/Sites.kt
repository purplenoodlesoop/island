package org.purplenoodlesoop.island.island_tunnel

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

class Sites(private val context: Context) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val links = HashMap<Network, LinkProperties>()
    private val kinds = HashMap<Network, String>()
    private var sink: EventChannel.EventSink? = null
    private var watching: ConnectivityManager.NetworkCallback? = null
    private var carrying: ConnectivityManager.NetworkCallback? = null
    private var best: Network? = null
    private var reported: List<String>? = null
    private val report = Runnable { publish() }
    // The network chain's one backstop (docs/reactive.md, clock 5): armed when
    // the watch starts and re-armed by every network callback, it fires once a
    // minute after the last of them and never arms itself again, so a network
    // the system dropped without its callback still counts as gone. It logs
    // only when it finds one.
    private val sweep = Runnable { swept() }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        close()
        sink = events
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return
        val callback =
            object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = heard(this, "available", network) {}

                override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                    if (this === watching && kinds[network] != kind(capabilities)) {
                        kinds[network] = kind(capabilities)
                        IslandLog.record("follow", "network ${network.networkHandle} (${kind(capabilities)}): capabilities")
                    }
                }

                override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) =
                    heard(this, "link properties with ${properties.linkAddresses.size} addresses", network) {
                        links[network] = properties
                    }

                override fun onLost(network: Network) =
                    heard(this, "lost", network) {
                        links.remove(network)
                        kinds.remove(network)
                    }
            }
        val request = NetworkRequest.Builder().removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build()
        watching = callback
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                connectivity.registerNetworkCallback(request, callback, main)
            } else {
                connectivity.registerNetworkCallback(request, callback)
            }
        }.onFailure {
            watching = null
            IslandLog.record("follow", "watching the network failed: ${Island.describe(it)}", true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val leading =
                object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) = heard(this, "best available", network) { best = network }

                    override fun onLost(network: Network) =
                        heard(this, "best lost", network) {
                            if (best == network) best = null
                        }
                }
            val outside =
                NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                    .build()
            carrying = leading
            runCatching { connectivity.registerBestMatchingNetworkCallback(outside, leading, main) }.onFailure {
                carrying = null
                IslandLog.record("follow", "watching the best network failed: ${Island.describe(it)}", true)
            }
        }
        armed()
    }

    private fun armed() {
        main.removeCallbacks(sweep)
        main.postDelayed(sweep, SWEEP)
    }

    override fun onCancel(arguments: Any?) = close()

    fun close() {
        main.removeCallbacks(report)
        main.removeCallbacks(sweep)
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        listOfNotNull(watching, carrying).forEach { callback ->
            runCatching { connectivity?.unregisterNetworkCallback(callback) }
        }
        watching = null
        carrying = null
        best = null
        sink = null
        reported = null
        links.clear()
        kinds.clear()
    }

    private fun heard(
        callback: ConnectivityManager.NetworkCallback,
        what: String,
        network: Network,
        change: () -> Unit,
    ) {
        if (callback !== watching && callback !== carrying) return
        armed()
        change()
        IslandLog.record("follow", "network ${network.networkHandle} (${kinds[network] ?: "unknown"}): $what")
        changed()
    }

    @Suppress("DEPRECATION")
    private fun swept() {
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return
        val present = runCatching { connectivity.allNetworks.toSet() }.getOrNull() ?: return
        val gone = links.keys.filter { it !in present }
        if (gone.isEmpty() && (best == null || best in present)) return
        gone.forEach { network ->
            IslandLog.record("follow", "network ${network.networkHandle} (${kinds[network] ?: "unknown"}): gone without a callback, found by the backstop")
            links.remove(network)
            kinds.remove(network)
        }
        if (best != null && best !in present) best = null
        changed()
    }

    private fun changed() {
        main.removeCallbacks(report)
        main.postDelayed(report, SETTLE)
    }

    private fun publish() {
        val used = best?.let { network -> links[network]?.let { mapOf(network to it) } } ?: links
        val now =
            used.entries
                .flatMap { (network, properties) -> properties.linkAddresses.map { it.address to network.networkHandle } }
                .filter { (address, _) -> !address.isLoopbackAddress && !address.isLinkLocalAddress }
                .mapNotNull { (address, network) -> address.hostAddress?.substringBefore('%')?.let { "$it net$network" } }
                .distinct()
                .sorted()
        if (now == reported) return
        reported = now
        IslandLog.record("follow", "network reported: ${if (now.isEmpty()) "no addresses" else now.joinToString(", ")}")
        sink?.success(now)
    }

    private fun kind(capabilities: NetworkCapabilities): String =
        listOf(
            NetworkCapabilities.TRANSPORT_WIFI to "Wi-Fi",
            NetworkCapabilities.TRANSPORT_CELLULAR to "mobile",
            NetworkCapabilities.TRANSPORT_ETHERNET to "Ethernet",
            NetworkCapabilities.TRANSPORT_VPN to "VPN",
            NetworkCapabilities.TRANSPORT_BLUETOOTH to "Bluetooth",
        ).filter { (transport, _) -> capabilities.hasTransport(transport) }
            .joinToString("+") { it.second }
            .ifEmpty { "other" }

    private companion object {
        // Settling (docs/reactive.md, clock 6): one network change comes as several callbacks within a moment, and
        // the app should hear of it once, with the addresses as they settled, not once per callback.
        const val SETTLE = 300L
        const val SWEEP = 60_000L
    }
}
