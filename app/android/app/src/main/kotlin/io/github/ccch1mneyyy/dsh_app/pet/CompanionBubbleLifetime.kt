package io.github.ccch1mneyyy.dsh_app.pet

/** Text completion and speech completion are independent; zero is the user's never-close choice. */
internal class CompanionBubbleLifetime {
    private var id: String? = null
    private var seconds = 10
    private var streaming = false
    var speaking = false
        private set

    val delayMs: Long?
        get() = if (streaming || speaking || seconds <= 0) null else seconds * 1_000L

    fun line(id: String, streaming: Boolean, speaking: Boolean, seconds: Int) {
        this.speaking = speaking || (this.id == id && this.speaking)
        this.id = id
        this.streaming = streaming
        this.seconds = seconds
    }

    fun speech(speaking: Boolean) {
        this.speaking = speaking
    }
}
