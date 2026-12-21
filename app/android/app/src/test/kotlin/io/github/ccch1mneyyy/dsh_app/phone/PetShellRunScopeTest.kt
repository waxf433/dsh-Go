package io.github.ccch1mneyyy.dsh_app.phone

import org.junit.Assert.*
import org.junit.Test

class PetShellRunScopeTest {
    @Test fun bindsOneConsentToExactRunBackendUidAndProviderInstance() {
        var current = true
        var prompts = 0
        val scope = PetShellRunScope("companion:lite-pet:source:run", "run") { current }
        assertTrue(scope.matches("companion:lite-pet:source:run", "run"))
        assertFalse(scope.matches("companion:lite-pet:other:run", "run"))
        assertFalse(scope.matches("companion:lite-pet:source:other", "other"))

        fun consent() = scope.authorize("shizuku", 2000, "service-a") { prompts++; Decision.ALLOW_ONCE }
        assertEquals(Decision.ALLOW_ONCE, consent())
        assertEquals(Decision.ALLOW_ONCE, consent())
        assertEquals(1, prompts)
        assertEquals(Decision.DENY, scope.authorize("shizuku", 0, "service-a") { prompts++; Decision.ALLOW_ONCE })
        assertFalse(scope.current())
        assertEquals(Decision.DENY, scope.authorize("root", 0, "service-a") { prompts++; Decision.ALLOW_ONCE })
        assertEquals(Decision.DENY, scope.authorize("shizuku", 2000, "service-b") { prompts++; Decision.ALLOW_ONCE })
        assertEquals(1, prompts)
    }

    @Test fun lockCancellationAndRevocationInvalidateTheScope() {
        var current = true
        var prompts = 0
        val scope = PetShellRunScope("companion:lite-pet:source:run", "run") { current }
        assertEquals(Decision.ALLOW_ONCE, scope.authorize("shizuku", 2000, "service-a") { prompts++; Decision.ALLOW_ONCE })
        current = false // includes lock, cancellation, setting off, detach and provider lease loss
        assertFalse(scope.current())
        assertEquals(Decision.STOP, scope.authorize("shizuku", 2000, "service-a") { prompts++; Decision.ALLOW_ONCE })
        assertEquals(1, prompts)

        current = true
        scope.revoke()
        assertEquals(Decision.STOP, scope.authorize("shizuku", 2000, "service-a") { prompts++; Decision.ALLOW_ONCE })
        assertEquals(1, prompts)
    }

    @Test fun providerDenialCannotCreateRunGrant() {
        val scope = PetShellRunScope("companion:lite-pet:source:run", "run") { true }
        var prompts = 0
        assertEquals(Decision.DENY, scope.authorize("root", 0, "root-instance") { prompts++; Decision.DENY })
        assertEquals(Decision.DENY, scope.authorize("root", 0, "root-instance") { prompts++; Decision.ALLOW_ONCE })
        assertEquals(1, prompts)
    }

    @Test fun taskChoiceStillCreatesOnlyTheBoundPetRunGrant() {
        val scope = PetShellRunScope("companion:lite-pet:source:run", "run") { true }
        var prompts = 0
        fun consent() = scope.authorize("root", 0, "root-instance") { prompts++; Decision.ALLOW_APP_FOR_TASK }
        assertEquals(Decision.ALLOW_ONCE, consent())
        assertEquals(Decision.ALLOW_ONCE, consent())
        assertEquals(1, prompts)
    }
}
