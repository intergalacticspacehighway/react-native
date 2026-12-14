/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.os.SystemClock
import android.view.View
import android.view.ViewTreeObserver

// Keep layout and Fabric mounting running. Bound the wait for empty components.
fun View.skipEmptyDraws(hasContent: () -> Boolean) {
  val target = this
  target.viewTreeObserver.addOnPreDrawListener(
      object : ViewTreeObserver.OnPreDrawListener {
        private var deadline = 0L

        override fun onPreDraw(): Boolean {
          val now = SystemClock.uptimeMillis()
          if (deadline == 0L) deadline = now + 100
          if (!hasContent() && now < deadline) return false
          target.viewTreeObserver.removeOnPreDrawListener(this)
          return true
        }
      }
  )
}
