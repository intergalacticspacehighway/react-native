/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.app.Activity
import android.app.AppComponentFactory
import android.app.Application
import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Process
import android.os.Trace
import android.text.TextPaint
import android.view.View
import android.view.ViewGroup
import com.facebook.react.PackageList
import com.facebook.react.ReactApplication
import com.facebook.react.ReactHost
import com.facebook.react.ReactNativeApplicationEntryPoint.loadReactNative
import com.facebook.react.defaults.DefaultReactHost.getDefaultReactHost
import com.facebook.react.interfaces.fabric.ReactSurface
import com.facebook.react.runtime.ReactSurfaceImpl
import com.facebook.react.runtime.ReactSurfaceView
import com.facebook.soloader.SoLoader
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread
import org.reactjs.startup.reportContent

// Start linker I/O as soon as Android supplies the application class loader.
class EarlyLoader : AppComponentFactory() {
  override fun instantiateClassLoader(cl: ClassLoader, info: ApplicationInfo): ClassLoader {
    thread(name = "RNLinker") {
      if (BuildConfig.OVERLAP) Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
      if (BuildConfig.LINKED) {
        // This release links hermestooling against both reactnative and hermesvm.
        // Load the dependency graph together. RN still performs JNI registration.
        System.loadLibrary("hermestooling")
      } else {
        System.loadLibrary("reactnative")
        System.loadLibrary("hermesvm")
      }
      if (BuildConfig.OVERLAP) {
        // Exercise the platform font path without laying out or caching the app's text.
        Trace.beginSection("WarmText")
        TextPaint().measureText("M")
        Trace.endSection()
      }
    }
    return cl
  }
}

class FastApplication : Application(), ReactApplication {
  private var onReady: ((ReactHost) -> Unit)? = null
  override lateinit var reactHost: ReactHost
    private set

  fun whenReady(callback: (ReactHost) -> Unit) {
    if (::reactHost.isInitialized) callback(reactHost) else onReady = callback
  }

  // Only the first activity gets the prerendered surface. Recreated activities
  // need their own view and surface.
  private var firstSurface: ReactSurfaceImpl? = null

  private fun initialProps() =
      if (BuildConfig.FLAT) Bundle().apply { putBoolean("rootHasBackground", true) } else null

  fun createSurface(activity: Activity): ReactSurface {
    val root = firstSurface ?: return reactHost.createSurface(activity, "Startup", initialProps())
    firstSurface = null
    root.attachView(ReactSurfaceView(activity, root))
    return root
  }

  private val created = CountDownLatch(1)

  override fun attachBaseContext(base: Context) {
    super.attachBaseContext(base)
    thread(name = "RNStartup") {
      if (BuildConfig.OVERLAP) Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
      if (BuildConfig.DIRECT_LOAD) {
        // Select the platform linker before RN registers its merged JNI mapping.
        SoLoader.init(this, SoLoader.SOLOADER_ENABLE_SYSTEMLOAD_WRAPPER_SOSOURCE)
      }
      loadReactNative(this)
      created.await()
      val host = getDefaultReactHost(this, PackageList(this).packages)
      host.start()
      val initial =
          if (BuildConfig.PRERENDER) {
            ReactSurfaceImpl(this, "Startup", initialProps()).apply {
              attach(host)
              prerender()
            }
          } else null
      val ui = if (BuildConfig.OVERLAP) Handler.createAsync(mainLooper) else Handler(mainLooper)
      ui.post {
        firstSurface = initial
        reactHost = host
        val callback = onReady
        onReady = null
        callback?.invoke(host)
      }
    }
  }

  override fun onCreate() {
    super.onCreate()
    created.countDown()
  }
}

class FastActivity : Activity() {
  private var host: ReactHost? = null
  private var surface: ReactSurface? = null
  private var resumed = false

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    if (BuildConfig.WAIT_FOR_CONTENT) {
      window.decorView.skipEmptyDraws {
        val root = surface?.view as? ViewGroup
        root != null && root.childCount > 0
      }
    }
    reportContent {
      val text = window.decorView.findViewWithTag<View>("startup-content")
      text != null && text.width > 0 && text.height > 0 && text.isShown
    }
    val app = application as FastApplication
    app.whenReady { reactHost ->
      if (!isDestroyed && !isFinishing) {
        host = reactHost
        val root = app.createSurface(this)
        if (BuildConfig.FLAT) root.view?.setBackgroundColor(Color.WHITE)
        surface = root
        root.start()
        setContentView(root.view)
        if (resumed) reactHost.onHostResume(this)
      }
    }
  }

  override fun onResume() {
    super.onResume()
    resumed = true
    host?.onHostResume(this)
  }

  override fun onPause() {
    resumed = false
    host?.onHostPause(this)
    super.onPause()
  }

  override fun onDestroy() {
    surface?.stop()
    host?.onHostDestroy(this)
    super.onDestroy()
  }
}
