/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.benchmark

import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.StartupTimingMetric
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import org.junit.Rule
import org.junit.Test
import org.junit.runner.OrderWith
import org.junit.runner.manipulation.Ordering
import org.junit.runner.manipulation.Sorter

// Reverse entire blocks to check for temperature and order effects.
class StartupOrder : Ordering.Factory {
  override fun create(context: Ordering.Context): Ordering {
    val first = InstrumentationRegistry.getArguments().getString("startupFirst", "compose")
    return Sorter(compareBy { it.methodName != first })
  }
}

@OrderWith(StartupOrder::class)
class StartupTest {
  @get:Rule val rule = MacrobenchmarkRule()

  @Test fun compose() = measure("compose")

  @Test
  fun reactNative() {
    val split = InstrumentationRegistry.getArguments().getString("startupSplit") == "true"
    measure(if (split) "bare.split" else "bare")
  }

  private val retainShaders =
      InstrumentationRegistry.getArguments().getString("retainShaders") == "true"

  private fun measure(app: String) =
      rule.measureRepeated(
          packageName = "org.reactjs.startup.$app",
          metrics = listOf(StartupTimingMetric()),
          startupMode = if (retainShaders) null else StartupMode.COLD,
          compilationMode = CompilationMode.Full(),
          iterations = 10,
          setupBlock = {
            pressHome()
            if (retainShaders) {
              // Prime the cache once outside measurement. Each sample still starts a new
              // process with the same page-cache eviction as AndroidX COLD.
              if (iteration == 0) {
                startActivityAndWait()
                check(device.wait(Until.hasObject(By.text("Hello World")), 10000))
                Thread.sleep(2000)
                pressHome()
              }
              killProcess()
              dropKernelPageCache()
            }
          },
      ) {
        startActivityAndWait()
        check(device.wait(Until.hasObject(By.text("Hello World")), 10000)) {
          "Missing content in $app"
        }
      }
}
