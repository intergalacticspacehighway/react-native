/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.examples.firstdraw

import android.os.SystemClock
import android.view.View
import android.view.ViewTreeObserver
import com.facebook.react.ReactActivity
import com.facebook.react.ReactRootView
import com.facebook.react.defaults.DefaultReactActivityDelegate

/** Opt-in example for a dedicated, full-screen React activity. */
class FirstDrawActivityDelegate(activity: ReactActivity, mainComponentName: String) :
    DefaultReactActivityDelegate(activity, mainComponentName) {
  override fun loadApp(appKey: String?) {
    super.loadApp(appKey)
    val root = reactDelegate?.reactRootView ?: return
    if (root.childCount == 0) {
      val listener = FirstDrawListener(root)
      root.addOnAttachStateChangeListener(listener)
      root.viewTreeObserver.addOnPreDrawListener(listener)
    }
  }
}

private class FirstDrawListener(private val root: ReactRootView) :
    ViewTreeObserver.OnPreDrawListener, View.OnAttachStateChangeListener {
  private var deadline = 0L

  override fun onPreDraw(): Boolean {
    val now = SystemClock.uptimeMillis()
    if (deadline == 0L) deadline = now + 100
    // Cancel only drawing. Android can still measure, lay out and mount the surface.
    if (root.childCount == 0 && now < deadline) return false
    remove()
    return true
  }

  override fun onViewAttachedToWindow(view: View) = Unit

  override fun onViewDetachedFromWindow(view: View) = remove()

  private fun remove() {
    root.removeOnAttachStateChangeListener(this)
    root.viewTreeObserver.removeOnPreDrawListener(this)
  }
}
