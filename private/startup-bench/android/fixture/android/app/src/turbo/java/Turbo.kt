package org.reactjs.startup.bare

import android.app.Activity
import android.app.AppComponentFactory
import android.app.Application
import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Bundle
import android.os.Process
import android.os.SystemClock
import android.os.Trace
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import com.facebook.react.PackageList
import com.facebook.react.ReactApplication
import com.facebook.react.ReactHost
import com.facebook.react.defaults.DefaultReactHost.getDefaultReactHost
import com.facebook.react.internal.featureflags.ReactNativeFeatureFlags
import com.facebook.react.internal.featureflags.ReactNativeNewArchitectureFeatureFlagsDefaults
import com.facebook.react.runtime.ReactSurfaceImpl
import com.facebook.react.runtime.ReactSurfaceView
import com.facebook.react.soloader.OpenSourceMergedSoMapping
import com.facebook.soloader.SoLoader
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import org.reactjs.startup.reportContent

/**
 * Bench switches, read once from the system property `debug.sb.<applicationId suffix>`, e.g.
 * `adb shell setprop debug.sb.t1 hold,noprealloc`. Lets one APK run several setups.
 */
object Cfg {
  val flags: Set<String> by lazy {
    val key = "debug.sb." + BuildConfig.APPLICATION_ID.substringAfterLast('.')
    val v =
        try {
          Class.forName("android.os.SystemProperties")
              .getMethod("get", String::class.java)
              .invoke(null, key) as String
        } catch (_: Throwable) {
          ""
        }
    v.split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet()
  }

  fun has(f: String) = f in flags
}

// Starts native library loading as soon as Android gives us the class loader (before the
// Application object exists).
class TurboFactory : AppComponentFactory() {
  override fun instantiateClassLoader(cl: ClassLoader, info: ApplicationInfo): ClassLoader {
    if (!Cfg.has("nolink")) {
      thread(name = "RNLinker") {
        Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
        Trace.beginSection("TurboLink")
        System.loadLibrary("reactnative")
        System.loadLibrary("hermesvm")
        Trace.endSection()
      }
    }
    return cl
  }
}

class TurboApplication : Application(), ReactApplication {
  private val ready = CountDownLatch(1)
  private lateinit var host: ReactHost
  private var firstSurface: ReactSurfaceImpl? = null

  override val reactHost: ReactHost
    get() {
      ready.await()
      return host
    }

  fun takeSurface(): ReactSurfaceImpl? {
    ready.await(5, TimeUnit.SECONDS)
    return firstSurface.also { firstSurface = null }
  }

  private fun loadReact() {
    if (Cfg.has("sysload")) {
      // Load through System.loadLibrary only: the system linker resolves dependencies itself, so
      // SoLoader skips its own APK and ELF reads. Needs com.facebook.soloader.enabled=true.
      SoLoader.init(this, SoLoader.SOLOADER_ENABLE_SYSTEMLOAD_WRAPPER_SOSOURCE)
    }
    SoLoader.init(this, OpenSourceMergedSoMapping)
    val noPrealloc = Cfg.has("noprealloc")
    ReactNativeFeatureFlags.override(
        // Same as the stable OSS overrides, plus bench switches.
        object : ReactNativeNewArchitectureFeatureFlagsDefaults() {
          override fun optimizedAnimatedPropUpdates(): Boolean = true

          override fun useSharedAnimatedBackend(): Boolean = true

          override fun disableViewPreallocationAndroid(): Boolean = noPrealloc

          override fun enableTextLayoutPrefetchAndroid(): Boolean = Cfg.has("prefetch")

          override fun enableCppPropsIteratorSetter(): Boolean = Cfg.has("iter")

          override fun enablePreallocationBetweenFramesAndroid(): Boolean = Cfg.has("idlepre")

          override fun enableMountBeforeNextFrameAndroid(): Boolean = Cfg.has("earlymount")

          override fun disableIdleEventDispatchFrameCallbackRearmAndroid(): Boolean = Cfg.has("idle")

          override fun disableIdleMountItemFrameCallbackRearmAndroid(): Boolean = Cfg.has("idle")

          override fun enablePropsUpdateReconciliationAndroid(): Boolean = Cfg.has("props2")

          override fun enableExclusivePropsUpdateAndroid(): Boolean = Cfg.has("props2")

          override fun enableAccumulatedUpdatesInRawPropsAndroid(): Boolean = Cfg.has("props2")
        }
    )
    SoLoader.loadLibrary("react_newarchdefaults")
    SoLoader.loadLibrary("appmodules")
  }

  private fun start() {
    Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
    Trace.beginSection("TurboStart")
    loadReact()
    val h = getDefaultReactHost(this, PackageList(this).packages)
    h.start()
    val surface = ReactSurfaceImpl(this, "Startup", null)
    surface.attach(h)
    surface.prerender()
    host = h
    firstSurface = surface
    Trace.endSection()
    ready.countDown()
  }

  override fun attachBaseContext(base: Context) {
    super.attachBaseContext(base)
    if (Cfg.has("late")) return
    thread(name = "RNStartup") { start() }
  }

  override fun onCreate() {
    super.onCreate()
    if (Cfg.has("late")) start()
  }
}

class TurboActivity : Activity() {
  private var host: ReactHost? = null
  private var surface: ReactSurfaceImpl? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val app = application as TurboApplication
    Trace.beginSection("TurboWaitHost")
    val s = app.takeSurface()
    val h = app.reactHost
    Trace.endSection()
    host = h
    val root = s ?: (h.createSurface(this, "Startup", null) as ReactSurfaceImpl)
    if (s != null) root.attachView(ReactSurfaceView(this, root))
    surface = root
    setContentView(root.view)
    root.start()
    if (Cfg.has("hold")) {
      // Do not draw an empty React root: wait (bounded) for the first mounted children.
      val decor = window.decorView
      val start = SystemClock.uptimeMillis()
      decor.viewTreeObserver.addOnPreDrawListener(
          object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
              val v = root.view as? ViewGroup
              if ((v == null || v.childCount == 0) && SystemClock.uptimeMillis() - start < 1000) {
                return false
              }
              decor.viewTreeObserver.removeOnPreDrawListener(this)
              return true
            }
          }
      )
    }
    reportContent {
      val text = window.decorView.findViewWithTag<View>("startup-content")
      text != null && text.width > 0 && text.height > 0 && text.isShown
    }
  }

  override fun onResume() {
    super.onResume()
    host?.onHostResume(this)
  }

  override fun onPause() {
    host?.onHostPause(this)
    super.onPause()
  }

  override fun onDestroy() {
    surface?.stop()
    host?.onHostDestroy(this)
    super.onDestroy()
  }
}
