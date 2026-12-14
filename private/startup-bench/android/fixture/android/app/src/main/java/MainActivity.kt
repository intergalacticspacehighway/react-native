/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.app.Application
import android.content.Context
import android.os.Bundle
import android.os.Trace
import android.view.View
import com.facebook.react.PackageList
import com.facebook.react.ReactActivity
import com.facebook.react.ReactActivityDelegate
import com.facebook.react.ReactApplication
import com.facebook.react.ReactHost
import com.facebook.react.ReactNativeApplicationEntryPoint.loadReactNative
import com.facebook.react.defaults.DefaultReactHost.getDefaultReactHost
import com.facebook.react.soloader.OpenSourceMergedSoMapping
import com.facebook.soloader.SoLoader
import java.util.concurrent.FutureTask
import org.reactjs.startup.reportContent

class MainApplication : Application(), ReactApplication {
  init {
    if (BuildConfig.PRELINK) {
      Thread({
        Trace.beginSection("StartupPrelink")
        try {
          System.loadLibrary("reactnative")
        } catch (_: UnsatisfiedLinkError) {
          // The normal entry point still performs SoLoader initialization and recovery.
          Trace.beginSection("StartupPrelinkFailed")
          Trace.endSection()
        } finally {
          Trace.endSection()
        }
      }, "RNPrelink").start()
    }
  }

  private var libraryLoad: FutureTask<Boolean>? = null

  override fun attachBaseContext(base: Context) {
    super.attachBaseContext(base)
    if (BuildConfig.PRELINK_SOLOADER) {
      SoLoader.init(this, OpenSourceMergedSoMapping)
      Thread({
        Trace.beginSection("StartupPrelink")
        try {
          // Resolve the physical DSO now. Leave the merged JNI entry point for onCreate.
          SoLoader.loadLibrary("react_featureflagsjni", SoLoader.SOLOADER_SKIP_MERGED_JNI_ONLOAD)
          if (BuildConfig.WARM_ENGINE) {
            SoLoader.loadLibrary("hermesinstancejni", SoLoader.SOLOADER_SKIP_MERGED_JNI_ONLOAD)
          }
        } catch (_: UnsatisfiedLinkError) {
          Trace.beginSection("StartupPrelinkFailed")
          Trace.endSection()
        } finally {
          Trace.endSection()
        }
      }, "RNPrelink").start()
    }
    if (BuildConfig.WARM_LIBRARY) {
      val task = FutureTask {
        SoLoader.init(this, OpenSourceMergedSoMapping)
        SoLoader.loadLibrary("react_featureflagsjni")
      }
      libraryLoad = task
      Thread(task, "RNLibraryLoad").start()
    }
  }

  // Only this app's single activity and host consume RN. Keep package creation and
  // feature flag overrides on main, after the library has finished loading.
  private val entryPoint by lazy {
    Trace.beginSection("StartupWaitForLibrary")
    try {
      libraryLoad?.get()
      loadReactNative(this)
    } finally {
      Trace.endSection()
    }
  }

  fun ensureReactLoaded() {
    entryPoint
  }

  private fun createHost(): ReactHost {
    if (BuildConfig.ACTIVITY_LOAD) ensureReactLoaded()
    return getDefaultReactHost(this, PackageList(this).packages)
  }

  // This fixture has no other RN consumers or packages requiring the main thread.
  // Publish one fully constructed host to the activity, including on recreation.
  private val startup =
      if (BuildConfig.PARALLEL_REACT) {
        FutureTask {
          loadReactNative(this)
          createHost().also { it.start() }
        }
      } else null

  override val reactHost: ReactHost by
      lazy(LazyThreadSafetyMode.NONE) { startup?.get() ?: createHost() }

  override fun onCreate() {
    super.onCreate()
    if (BuildConfig.ACTIVITY_LOAD) return
    libraryLoad?.get()
    if (BuildConfig.SYSTEM_LINKER) {
      SoLoader.init(this, SoLoader.SOLOADER_ENABLE_SYSTEMLOAD_WRAPPER_SOSOURCE)
    }
    if (startup != null) {
      Thread(startup, "RNStartup").start()
    } else {
      loadReactNative(this)
      if (BuildConfig.PRELOAD_REACT) {
        reactHost.start()
      }
    }
  }
}

open class MainActivity : ReactActivity() {
  override fun getMainComponentName() = "Startup"

  override fun createReactActivityDelegate(): ReactActivityDelegate =
      activityDelegate(this, mainComponentName)

  override fun onCreate(savedInstanceState: Bundle?) {
    // The delegate reads native feature flags before requesting the host.
    if (BuildConfig.ACTIVITY_LOAD) {
      (application as MainApplication).ensureReactLoaded()
    }
    if (BuildConfig.PARALLEL_REACT) {
      (application as MainApplication).reactHost
    }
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
