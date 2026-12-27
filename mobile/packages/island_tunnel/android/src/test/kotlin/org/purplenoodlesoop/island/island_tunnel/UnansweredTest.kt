package org.purplenoodlesoop.island.island_tunnel

import org.purplenoodlesoop.island.island_tunnel.Unanswered.PATIENCE
import org.purplenoodlesoop.island.island_tunnel.Unanswered.Traffic

// Runs with kotlinc alone, as SamplerTest does. Each reading is what came and
// what went since the one before, five seconds apart.
private fun told(vararg readings: Pair<Long, Long>): List<Int> {
    var seen = emptyMap<String, Unanswered.Seen>()
    var traffic = Traffic(1_000, 1_000)
    return (listOf(0L to 0L) + readings).mapIndexedNotNull { at, (came, went) ->
        traffic = Traffic(traffic.received + came, traffic.sent + went)
        val (after, unanswered) = Unanswered.read(at * 5_000L, mapOf("peer" to traffic), seen)
        seen = after
        at.takeIf { unanswered.isNotEmpty() }
    }
}

private fun <T> expect(name: String, actual: T, expected: T) = check(actual == expected) { "$name: expected $expected, got $actual" }

fun main() {
    val waits = (PATIENCE / 5_000).toInt()
    val nothing = 0L to 0L
    expect("data without an answer is told once", told(0L to 96L, nothing, nothing, 0L to 96L, nothing, nothing), listOf(1 + waits))
    expect("a handshake without an answer too", told(0L to 148L, 0L to 148L, 0L to 148L, 0L to 148L), listOf(1 + waits))
    expect("an answer in time is enough", told(0L to 96L, nothing, 32L to 0L, nothing, nothing, nothing), emptyList<Int>())
    expect("a keepalive asks for nothing", told(0L to 32L, nothing, nothing, nothing, 0L to 32L, nothing, nothing), emptyList<Int>())
    expect("a peer added again begins anew", told(0L to 96L, nothing, -1_000L to -1_000L, nothing, nothing), emptyList<Int>())
    expect("what was answered may fall silent again", told(0L to 96L, nothing, nothing, nothing, 92L to 0L, 0L to 96L, nothing, nothing, nothing), listOf(4, 9))
    println("6 cases passed")
}
