package io.github.ccch1mneyyy.dsh_app.pet

import android.os.SystemClock
import android.test.InstrumentationTestCase
import android.view.MotionEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.concurrent.FutureTask

@Suppress("DEPRECATION")
class PetLongPressTest : InstrumentationTestCase() {
    private class Events : PetView.Listener {
        var pokes = 0
        var opens = 0
        var menus = 0
        var moves = 0
        var ends = 0
        override fun onDragStart() = Unit
        override fun onDrag(dx: Int, dy: Int) = Unit
        override fun onDragEnd(velocityX: Float) = Unit
        override fun onDragCancel() = Unit
        override fun onPoke(leftHalf: Boolean, x: Float, y: Float) { pokes++ }
        override fun onTap(leftHalf: Boolean) { opens++ }
        override fun onLongPress(rawX: Float?, rawY: Float?) { menus++ }
        override fun onMenuMove(rawX: Float, rawY: Float) { moves++ }
        override fun onMenuEnd(rawX: Float, rawY: Float, cancelled: Boolean) { ends++ }
        override fun onShownChanged(shown: Boolean) = Unit
        override fun onBlendEnd() = Unit
    }

    private fun <T> onMain(block: () -> T): T {
        val task = FutureTask { block() }
        instrumentation.runOnMainSync(task)
        return task.get()
    }

    private fun touch(view: PetView, down: Long, action: Int) {
        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, 10f, 10f, 0)
        try { assertTrue(view.onTouchEvent(event)) } finally { event.recycle() }
    }

    fun testDisabledHoldConsumesMoveAndReleaseWithoutMenuOrPoke() {
        val events = Events()
        val view = onMain { PetView(instrumentation.targetContext, events) }
        // An unattached View queues delayed work until attached. Execute the posted timeout
        // itself so this regression needs no overlay permission or application window.
        val timeout = PetView::class.java.getDeclaredField("longPress").apply { isAccessible = true }
        val down = SystemClock.uptimeMillis()
        onMain {
            touch(view, down, MotionEvent.ACTION_DOWN)
            (timeout.get(view) as Runnable).run()
            touch(view, down, MotionEvent.ACTION_MOVE)
            touch(view, down, MotionEvent.ACTION_UP)
            assertEquals(0, events.menus)
            assertEquals(0, events.moves)
            assertEquals(0, events.ends)
            assertEquals(0, events.pokes)
            val tapDown = SystemClock.uptimeMillis()
            touch(view, tapDown, MotionEvent.ACTION_DOWN)
            touch(view, tapDown, MotionEvent.ACTION_UP)
            assertEquals(1, events.pokes)
            assertEquals(0, events.opens)
        }
    }

    fun testEnabledHoldForwardsTheMenuGesture() {
        val events = Events()
        val view = onMain { PetView(instrumentation.targetContext, events).apply { longPressMenu = true } }
        val timeout = PetView::class.java.getDeclaredField("longPress").apply { isAccessible = true }
        val down = SystemClock.uptimeMillis()
        onMain {
            touch(view, down, MotionEvent.ACTION_DOWN)
            (timeout.get(view) as Runnable).run()
            touch(view, down, MotionEvent.ACTION_MOVE)
            touch(view, down, MotionEvent.ACTION_UP)
            assertEquals(1, events.menus)
            assertEquals(1, events.moves)
            assertEquals(1, events.ends)
            assertEquals(0, events.pokes)
        }
    }

    fun testAccessibilityLongClickFollowsTheSwitch() = onMain {
        val events = Events()
        val view = PetView(instrumentation.targetContext, events)
        val node = AccessibilityNodeInfo.obtain()
        try {
            view.onInitializeAccessibilityNodeInfo(node)
            assertFalse(node.isLongClickable)
            assertFalse(node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK })
            assertFalse(view.performAccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
            assertEquals(0, events.menus)
            view.longPressMenu = true
            view.onInitializeAccessibilityNodeInfo(node)
            assertTrue(node.isLongClickable)
            assertTrue(node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_LONG_CLICK })
            assertTrue(view.performAccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
            assertEquals(1, events.menus)
            view.longPressMenu = false
            assertFalse(view.performAccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, null))
            assertTrue(view.performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null))
            assertEquals(1, events.opens)
        } finally { node.recycle() }
    }
}
