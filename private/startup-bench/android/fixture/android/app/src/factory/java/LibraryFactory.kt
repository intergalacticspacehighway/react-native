/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.app.Application
import android.content.pm.ApplicationInfo
import android.os.Trace
import androidx.core.app.AppComponentFactory
import kotlin.concurrent.thread

class LibraryFactory : AppComponentFactory() {
  override fun instantiateClassLoader(cl: ClassLoader, info: ApplicationInfo): ClassLoader {
    val loader = super.instantiateClassLoader(cl, info)
    if (Application.getProcessName() == info.processName) {
      thread(name = "RNPrelink") {
        Trace.beginSection("StartupFactoryLoad")
        try {
          if (!BuildConfig.GRAPH) System.loadLibrary("reactnative")
          System.loadLibrary("hermestooling")
        } catch (_: UnsatisfiedLinkError) {
          Trace.beginSection("StartupPrelinkFailed")
          Trace.endSection()
        } finally {
          Trace.endSection()
        }
      }
    }
    return loader
  }
}
