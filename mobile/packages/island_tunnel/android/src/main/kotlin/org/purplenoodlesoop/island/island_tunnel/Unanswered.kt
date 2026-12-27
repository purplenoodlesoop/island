package org.purplenoodlesoop.island.island_tunnel

// Which peers leave what is sent to them without an answer. WireGuard answers
// data within ten seconds, if only with a keepalive, and a handshake at once,
// so a peer from which nothing comes for longer does not hear this device, or
// is not heard. Only a keepalive asks for no answer. It reads nothing itself:
// the plugin hands it each reading, with a clock that stands still in sleep.
object Unanswered {
    const val PATIENCE = 15_000L
    private const val KEEPALIVE = 32L

    data class Traffic(val received: Long, val sent: Long)

    data class Seen(val traffic: Traffic, val since: Long? = null, val told: Boolean = false)

    // The peers as they stand now, and those that have just run out of patience.
    fun read(now: Long, peers: Map<String, Traffic>, before: Map<String, Seen>): Pair<Map<String, Seen>, List<String>> {
        val after =
            peers.mapValues { (key, traffic) ->
                val previous = before[key]
                val sent = traffic.sent - (previous?.traffic?.sent ?: traffic.sent)
                when {
                    previous == null || sent < 0 || traffic.received != previous.traffic.received -> Seen(traffic)
                    previous.since == null && sent != 0L && sent != KEEPALIVE -> Seen(traffic, since = now)
                    else -> previous.copy(traffic = traffic, told = previous.told || previous.since?.let { now - it >= PATIENCE } == true)
                }
            }
        return after to after.filter { (key, seen) -> seen.told && before[key]?.told != true }.keys.toList()
    }
}
