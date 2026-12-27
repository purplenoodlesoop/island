package org.purplenoodlesoop.island.island_tunnel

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
    val nothing = 0L to 0L
    val sends = 0L to 96L
    expect("data without an answer is told once", told(sends, nothing, nothing, sends, nothing, nothing), listOf(4))
    expect("a handshake without an answer too", told(0L to 148L, 0L to 148L, 0L to 148L, 0L to 148L), listOf(4))
    expect("an answer in time is enough", told(sends, nothing, 96L to 0L, nothing, nothing, nothing), emptyList<Int>())
    expect("a keepalive answers what was sent once", told(sends, 32L to 0L, nothing, nothing, 32L to 0L, nothing), emptyList<Int>())
    expect("keepalives do not answer what is sent again", told(32L to 96L, 32L to 96L, 32L to 0L, 32L to 96L, 32L to 0L), listOf(4))
    expect("a sending now and then is answered by them", told(32L to 96L, 32L to 0L, 32L to 0L, 32L to 96L, 32L to 0L, 32L to 0L, 32L to 96L, 32L to 0L), emptyList<Int>())
    expect("a keepalive asks for nothing", told(0L to 32L, nothing, nothing, nothing, 0L to 32L, nothing, nothing), emptyList<Int>())
    expect("a peer added again begins anew", told(sends, nothing, -1_000L to -1_000L, nothing, nothing), emptyList<Int>())
    expect("what was answered may fall silent again", told(sends, nothing, nothing, nothing, 92L to 0L, sends, nothing, nothing, nothing), listOf(4, 9))
    println("9 cases passed")
}
