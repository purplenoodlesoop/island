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
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap

// The networks under the tunnel, as the system's callbacks announce them, and
// which of them WireGuard's own sockets go out of. GoBackend only protects its
// sockets from the tunnel, so they follow the system's default network: on
// home's Wi-Fi with mobile data preferred, the phone answered home's handshakes
// over mobile data and they never reached the LAN. The plugin binds them
// instead, again on every callback that changes the choice.
object Underlay {
    private val main = Handler(Looper.getMainLooper())
    private val kinds = ConcurrentHashMap<Network, Kind>()
    private val links = ConcurrentHashMap<Network, LinkProperties>()
    private var watching: ConnectivityManager.NetworkCallback? = null

    data class Kind(val validated: Boolean, val metered: Boolean, val name: String)

    data class Choice(val network: Network, val why: String)

    fun watch(context: Context, changed: (String) -> Unit) {
        if (watching != null) return
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return
        val callback =
            object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                    val kind = kindOf(capabilities)
                    // Signal strength and bandwidth change these all the time: only what the choice reads counts.
                    if (kinds.put(network, kind) != kind) changed("network ${network.networkHandle} (${kind.name}) ${if (kind.validated) "validated" else "not validated"}")
                }

                override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
                    val before = links.put(network, properties)
                    if (before?.routes != properties.routes || before?.linkAddresses != properties.linkAddresses) {
                        changed("network ${network.networkHandle} (${kinds[network]?.name ?: "unknown"}) routes")
                    }
                }

                override fun onLost(network: Network) {
                    val kind = kinds.remove(network)
                    links.remove(network)
                    changed("network ${network.networkHandle} (${kind?.name ?: "unknown"}) lost")
                }
            }
        val request =
            NetworkRequest.Builder()
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                .build()
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                connectivity.registerNetworkCallback(request, callback, main)
            } else {
                connectivity.registerNetworkCallback(request, callback)
            }
            watching = callback
        }.onFailure { IslandLog.record("tunnel", "watching the networks under the tunnel failed: ${Island.describe(it)}", true) }
    }

    // A validated network with a route straight to a peer's endpoint comes
    // first, as home's Wi-Fi while home's endpoint is on it, so the phone
    // answers home on the LAN even when the system prefers mobile data.
    // Otherwise the network the system itself would rank first: validated,
    // then unmetered.
    fun choose(endpoints: List<InetAddress>): Choice? {
        val known = kinds.entries.filter { (network, _) -> links.containsKey(network) }
        val direct =
            known.firstNotNullOfOrNull { (network, kind) ->
                val reached = endpoints.firstOrNull { endpoint -> kind.validated && reaches(links[network], endpoint) }
                reached?.let { Choice(network, "${kind.name} reaches ${it.hostAddress} directly") }
            }
        if (direct != null) return direct
        val best = known.sortedWith(compareByDescending<Map.Entry<Network, Kind>> { it.value.validated }.thenBy { it.value.metered }).firstOrNull()
        return best?.let { (network, kind) -> Choice(network, "${kind.name} is the best network") }
    }

    private fun reaches(properties: LinkProperties?, endpoint: InetAddress): Boolean =
        properties?.routes.orEmpty().any { route ->
            val gateway = route.gateway
            (gateway == null || gateway.isAnyLocalAddress) && route.destination.prefixLength > 0 && route.matches(endpoint)
        }

    private fun kindOf(capabilities: NetworkCapabilities) =
        Kind(
            validated = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            metered = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED),
            name =
                listOf(
                    NetworkCapabilities.TRANSPORT_WIFI to "Wi-Fi",
                    NetworkCapabilities.TRANSPORT_CELLULAR to "mobile",
                    NetworkCapabilities.TRANSPORT_ETHERNET to "Ethernet",
                    NetworkCapabilities.TRANSPORT_BLUETOOTH to "Bluetooth",
                ).filter { (transport, _) -> capabilities.hasTransport(transport) }
                    .joinToString("+") { it.second }
                    .ifEmpty { "other" },
        )
}
