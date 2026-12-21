package io.github.ccch1mneyyy.dsh_app.phone

/** One real UserGate consent, bound to one exact pet run and probed shell channel. */
internal class PetShellRunScope(
    val sessionId: String,
    val runId: String,
    private val stillCurrent: () -> Boolean,
) {
    private data class Binding(val backend: String, val uid: Int, val providerInstance: String)

    private var binding: Binding? = null
    private var allowed = false
    @Volatile private var revoked = false

    fun current(): Boolean {
        if (revoked) return false
        if (runCatching { stillCurrent() }.getOrDefault(false)) return true
        revoke()
        return false
    }

    @Synchronized
    fun authorize(
        backend: String,
        uid: Int,
        providerInstance: String,
        consent: () -> Decision,
    ): Decision {
        if (!current()) return Decision.STOP
        val requested = Binding(backend, uid, providerInstance)
        val existing = binding
        if (existing != null) {
            if (existing != requested) revoke()
            return if (existing == requested && allowed && current()) Decision.ALLOW_ONCE else Decision.DENY
        }
        val decision = consent()
        if (!current()) return Decision.STOP
        binding = requested
        allowed = decision == Decision.ALLOW_ONCE || decision == Decision.ALLOW_APP_FOR_TASK
        return if (allowed) Decision.ALLOW_ONCE else decision
    }

    @Synchronized
    fun revoke() {
        revoked = true
        binding = null
        allowed = false
    }

    fun matches(session: String?, run: String?): Boolean =
        sessionId == session && runId == run && current()
}
