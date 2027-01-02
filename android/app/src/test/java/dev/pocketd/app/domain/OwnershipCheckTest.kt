package dev.pocketd.app.domain

import dev.pocketd.app.domain.pro.OwnershipCheck
import dev.pocketd.app.domain.pro.ProAccess
import org.junit.Assert.*
import org.junit.Test

class OwnershipCheckTest {
    private val scan = OwnershipCheck()
    private var cached = true
    private var verified: Boolean? = null
    private fun refresh() = scan.begin().also { verified = null }
    private fun settle(ticket: Long, complete: Boolean = true, paid: Boolean = false, pending: Boolean = false) =
        scan.accept(ticket, complete, paid, pending) { cached = it; verified = it }
    private fun offer() = ProAccess.offerOnOpen(false, false, cached, verified, false, false)

    @Test fun aNewScanOrFailedRefreshWithdrawsTheFreeVerdictImmediately() {
        assertTrue(settle(refresh())); assertTrue(offer())
        val check = refresh()
        assertFalse(offer()); assertNull(verified)
        assertFalse(settle(check, complete = false)); assertFalse(offer()); assertNull(verified)
        assertTrue(settle(refresh())); assertTrue(offer())
    }

    @Test fun aPendingApprovalDoesNotAuthorizeAnOfferOrGrantAccess() {
        cached = false
        assertFalse(settle(refresh(), pending = true))
        assertFalse(offer()); assertFalse(cached); assertNull(verified)
        assertTrue(settle(refresh(), paid = true, pending = true))
        assertTrue(cached); assertFalse(offer())
    }

    @Test fun aLateEmptyResponseCannotUndoAPurchaseAndFailureKeepsOfflineAccess() {
        val stale = refresh()
        val newest = refresh()
        assertTrue(settle(newest, paid = true))
        assertFalse(settle(stale)); assertFalse(settle(newest))
        assertEquals(true, verified); assertTrue(cached); assertFalse(offer())
        assertFalse(settle(refresh(), complete = false))
        assertTrue(cached); assertNull(verified); assertFalse(offer())
    }
}
