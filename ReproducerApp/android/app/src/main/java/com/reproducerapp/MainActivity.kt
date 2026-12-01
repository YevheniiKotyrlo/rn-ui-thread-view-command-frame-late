package com.reproducerapp

import android.os.Bundle
import android.util.Log
import android.view.Choreographer
import android.view.View
import android.view.ViewTreeObserver
import com.facebook.react.ReactActivity
import com.facebook.react.ReactActivityDelegate
import com.facebook.react.bridge.Arguments
import com.facebook.react.defaults.DefaultReactActivityDelegate
import com.facebook.react.fabric.FabricUIManager
import com.facebook.react.modules.core.ReactChoreographer
import com.facebook.react.uimanager.PixelUtil
import com.facebook.react.uimanager.UIManagerHelper
import com.facebook.react.uimanager.common.UIManagerType
import com.facebook.react.uimanager.util.ReactFindViewUtil

/**
 * Scrolls the ScrollView with nativeID "scroller" from a UI-thread frame callback in
 * ReactChoreographer's NATIVE_ANIMATED_MODULE slot, where UI-thread animations run, and moves the
 * View with nativeID "marker" by the same offset in the same callback. Each frame logs the scrollY
 * it asked for and the ScrollView's scrollY when that frame draws.
 *
 * 1. "direct": the callback calls View.scrollTo on the ScrollView.
 * 2. "command": the callback dispatches the ScrollView's "scrollTo" view command with
 *    FabricUIManager.dispatchCommand, on the UI thread.
 */
class MainActivity : ReactActivity() {

  override fun getMainComponentName(): String = "ReproducerApp"

  override fun createReactActivityDelegate(): ReactActivityDelegate =
      DefaultReactActivityDelegate(this, mainComponentName)

  private val views = mutableMapOf<String, View>()
  private var driver: FrameDriver? = null

  private val viewsListener =
      ReactFindViewUtil.OnMultipleViewsFoundListener { view: View, nativeId: String ->
        views[nativeId] = view
        val scroller = views["scroller"]
        val marker = views["marker"]
        if (scroller != null && marker != null && driver == null) {
          driver = FrameDriver(scroller, marker).also { scroller.post { it.start() } }
        }
      }

  override fun onCreate(savedInstanceState: Bundle?) {
    ReactFindViewUtil.addViewsListener(viewsListener, setOf("scroller", "marker"))
    super.onCreate(savedInstanceState)
  }

  override fun onDestroy() {
    ReactFindViewUtil.removeViewsListener(viewsListener)
    driver?.stop()
    super.onDestroy()
  }

  private class FrameDriver(private val scroller: View, private val marker: View) :
      Choreographer.FrameCallback, ViewTreeObserver.OnPreDrawListener {

    private val choreographer = ReactChoreographer.getInstance()
    private var phase = 0
    private var frame = -SETTLE_FRAMES
    private var stopped = false

    // The frame whose draw is awaited: its phase, its number and the scrollY it asked for.
    private var pendingLabel: String? = null
    private var pendingY = 0

    fun start() {
      Log.i(TAG, "scroller: view ${scroller.id}, surface ${UIManagerHelper.getSurfaceId(scroller)}")
      scroller.viewTreeObserver.addOnPreDrawListener(this)
      post()
    }

    fun stop() {
      stopped = true
      choreographer.removeFrameCallback(ReactChoreographer.CallbackType.NATIVE_ANIMATED_MODULE, this)
      if (scroller.viewTreeObserver.isAlive) {
        scroller.viewTreeObserver.removeOnPreDrawListener(this)
      }
    }

    private fun post() {
      choreographer.postFrameCallback(ReactChoreographer.CallbackType.NATIVE_ANIMATED_MODULE, this)
    }

    override fun doFrame(frameTimeNanos: Long) {
      if (stopped) {
        return
      }
      pendingLabel?.let { Log.i(TAG, "$it: no draw before the next frame") }
      pendingLabel = null
      if (frame < 0) {
        // Settle at offset 0 before the phase's first frame.
        scroller.scrollTo(0, 0)
        marker.translationY = 0f
      } else {
        val offsetDp = (frame + 1) * STEP_DP
        val requestedY = Math.round(PixelUtil.toPixelFromDIP(offsetDp.toDouble()))
        if (PHASES[phase] == "direct") {
          scroller.scrollTo(0, requestedY)
        } else {
          val args =
              Arguments.createArray().apply {
                pushDouble(0.0)
                pushDouble(offsetDp.toDouble())
                pushBoolean(false)
              }
          val uiManager =
              UIManagerHelper.getUIManager(
                  UIManagerHelper.getReactContext(scroller), UIManagerType.FABRIC)
                  as FabricUIManager
          uiManager.dispatchCommand(
              UIManagerHelper.getSurfaceId(scroller), scroller.id, "scrollTo", args)
        }
        // The marker moves by the same offset in this frame, which also makes this frame draw.
        marker.translationY = -requestedY.toFloat()
        pendingLabel = "${PHASES[phase]} frame ${frame + 1}"
        pendingY = requestedY
      }
      frame += 1
      if (frame == FRAMES_PER_PHASE) {
        phase += 1
        frame = -SETTLE_FRAMES
      }
      if (phase == PHASES.size) {
        // The last frame's draw ends the run.
        return
      }
      post()
    }

    override fun onPreDraw(): Boolean {
      val label = pendingLabel ?: return true
      pendingLabel = null
      Log.i(
          TAG,
          "$label: asked for scrollY $pendingY, scrollY at this frame's draw ${scroller.scrollY}" +
              ", marker translationY ${marker.translationY.toInt()}")
      if (phase == PHASES.size) {
        Log.i(TAG, "done")
        stop()
      }
      return true
    }

    private companion object {
      val PHASES = listOf("direct", "command")
      const val SETTLE_FRAMES = 10
      const val FRAMES_PER_PHASE = 20
      const val STEP_DP = 8
    }
  }

  private companion object {
    const val TAG = "ViewCommandFrameReproducer"
  }
}
