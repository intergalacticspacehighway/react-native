/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup

import android.app.Activity
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.view.ViewTreeObserver

// Reports fully drawn in the pre-draw of the first frame that has the content, and logs
// (for the bench harness) the draw time from process start and how many draws came before.
fun Activity.reportContent(ready: () -> Boolean) {
  val decor = window.decorView
  var draws = 0
  var done = false
  val onDraw = ViewTreeObserver.OnDrawListener {
    if (!done) {
      if (ready()) {
        done = true
        val now = SystemClock.uptimeMillis()
        Log.i(
            "SBENCH",
            "content_draw_ms=${now - Process.getStartUptimeMillis()} empty_draws=$draws",
        )
      } else {
        draws++
      }
    }
  }
  decor.viewTreeObserver.addOnDrawListener(onDraw)
  decor.viewTreeObserver.addOnPreDrawListener(
      object : ViewTreeObserver.OnPreDrawListener {
        override fun onPreDraw(): Boolean {
          if (ready()) {
            decor.viewTreeObserver.removeOnPreDrawListener(this)
            reportFullyDrawn()
          }
          return true
        }
      }
  )
}
