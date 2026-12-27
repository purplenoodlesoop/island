package org.purplenoodlesoop.island.island_tunnel

// Which peers leave what is sent to them without an answer. WireGuard answers
// a handshake at once and data within ten seconds, if only with a keepalive,
// so a peer from which nothing comes for longer does not hear this device, or
// is not heard. Keepalives alone may also be those that it sends of itself
// while it hears nothing. They are an answer to something sent once, such as
// the last packet of a connection, and none to what is sent again and again.
// It reads nothing itself: the plugin hands it each reading, with a clock that
// stands still in sleep.
object Unanswered {
    const val PATIENCE = 15_000L
    private const val AGAIN = 3
    private const val SETTLED = 10_000L
    private val KEEPALIVES = setOf(32L, 64L)

    data class Traffic(val received: Long, val sent: Long)

    // What was sent since the last answer: when first, when last, in how many readings.
    data class Asked(val first: Long, val last: Long, val times: Int = 1, val keptAlive: Boolean = false)

    data class Seen(val traffic: Traffic, val asked: Asked? = null, val told: Boolean = false)

    // The peers as they stand now, and those that have just run out of patience.
    fun read(now: Long, peers: Map<String, Traffic>, before: Map<String, Seen>): Pair<Map<String, Seen>, List<String>> {
        val after = peers.mapValues { (key, traffic) -> before[key]?.next(now, traffic) ?: Seen(traffic) }
        return after to after.filter { (key, seen) -> seen.told && before[key]?.told != true }.keys.toList()
    }

    private fun Seen.next(now: Long, traffic: Traffic): Seen {
        val came = traffic.received - this.traffic.received
        val went = traffic.sent - this.traffic.sent
        if (went < 0 || came != 0L && came !in KEEPALIVES) return Seen(traffic)
        val asks = went != 0L && went !in KEEPALIVES
        val asked =
            when {
                asked == null -> if (asks) Asked(now, now) else null
                asks -> asked.copy(last = now, times = asked.times + 1, keptAlive = asked.keptAlive || came != 0L)
                else -> asked.copy(keptAlive = asked.keptAlive || came != 0L)
            }?.takeUnless { it.keptAlive && now - it.last >= SETTLED }
        val late = asked != null && now - asked.first >= PATIENCE && (!asked.keptAlive || asked.times >= AGAIN)
        return Seen(traffic, asked, told && asked != null || late)
    }
}
