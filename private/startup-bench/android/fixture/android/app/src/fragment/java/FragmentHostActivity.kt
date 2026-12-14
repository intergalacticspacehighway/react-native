/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.os.Bundle
import android.os.Trace
import android.view.View
import com.facebook.react.ReactFragmentHostActivity
import org.reactjs.startup.reportContent

class FragmentHostActivity : ReactFragmentHostActivity() {
  override fun getMainComponentName() = "Startup"

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    fun hasText(): Boolean {
      val text = window.decorView.findViewWithTag<View>("startup-content")
      return text != null && text.width > 0 && text.height > 0 && text.isShown
    }
    reportContent(::hasText)
    // Observe actual draws separately from pre-draw, which can be cancelled.
    var firstDraw = true
    window.decorView.viewTreeObserver.addOnDrawListener {
      if (firstDraw) {
        firstDraw = false
        Trace.beginSection(if (hasText()) "StartupFirstDrawWithText" else "StartupFirstDrawEmpty")
        Trace.endSection()
      }
    }
  }
}
