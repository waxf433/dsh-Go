package io.github.ccch1mneyyy.dsh_app.pet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CompanionBubbleLifetimeTest {
    @Test fun streamingWithoutSpeechWaitsForExplicitSettlement() {
        val lifetime = CompanionBubbleLifetime()
        lifetime.line("reply", streaming = true, speaking = false, seconds = 10)
        assertNull(lifetime.delayMs)
        lifetime.line("reply", streaming = false, speaking = false, seconds = 10)
        assertEquals(10_000L, lifetime.delayMs)
    }

    @Test fun speechAndStreamingMustBothFinish() {
        val lifetime = CompanionBubbleLifetime()
        lifetime.line("reply", streaming = true, speaking = false, seconds = 20)
        lifetime.speech(true)
        lifetime.line("reply", streaming = false, speaking = false, seconds = 20)
        assertNull(lifetime.delayMs)
        lifetime.speech(false)
        assertEquals(20_000L, lifetime.delayMs)
        lifetime.line("reply", streaming = true, speaking = true, seconds = 5)
        lifetime.speech(false)
        assertNull(lifetime.delayMs)
    }

    @Test fun neverCloseRemainsUnscheduledAfterSettlementAndSpeech() {
        val lifetime = CompanionBubbleLifetime()
        lifetime.line("reply", streaming = true, speaking = true, seconds = 0)
        lifetime.line("reply", streaming = false, speaking = false, seconds = 0)
        lifetime.speech(false)
        assertNull(lifetime.delayMs)
    }

    @Test fun replacementGetsItsOwnFullCountdownWithoutOldSpeechHold() {
        val lifetime = CompanionBubbleLifetime()
        lifetime.line("old", streaming = false, speaking = true, seconds = 30)
        lifetime.line("new", streaming = false, speaking = false, seconds = 10)
        assertEquals(10_000L, lifetime.delayMs)
        lifetime.line("new", streaming = false, speaking = false, seconds = 5)
        assertEquals(5_000L, lifetime.delayMs)
    }
}
