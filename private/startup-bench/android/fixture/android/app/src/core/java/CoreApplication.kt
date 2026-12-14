/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

@file:OptIn(com.facebook.react.common.annotations.UnstableReactNativeAPI::class)

package org.reactjs.startup.bare

import android.app.Application
import android.content.Context
import com.facebook.react.PackageList
import com.facebook.react.ReactApplication
import com.facebook.react.ReactHost
import com.facebook.react.ReactNativeApplicationEntryPoint.loadReactNative
import com.facebook.react.defaults.DefaultReactHost.getDefaultReactHost
import com.facebook.react.defaults.ReactNativeStartup
import com.facebook.soloader.SoLoader

class CoreApplication : Application(), ReactApplication {
  override fun attachBaseContext(base: Context) {
    super.attachBaseContext(base)
    if (BuildConfig.CORE_DEPS) {
      check(loadDependencyIndex(this)) { "Missing or invalid benchmark dependency index" }
    }
    if (BuildConfig.CORE_LINKER) {
      SoLoader.init(this, SoLoader.SOLOADER_ENABLE_SYSTEMLOAD_WRAPPER_SOSOURCE)
    }
    if (BuildConfig.PRELOAD_LIBRARIES) {
      ReactNativeStartup.preloadLibraries(
          this,
          preloadHermes = BuildConfig.PRELOAD_HERMES,
          useDependencyIndex = BuildConfig.WORKER_INDEX,
      )
    }
  }

  override fun onCreate() {
    super.onCreate()
    loadReactNative(this)
  }

  override val reactHost: ReactHost by lazy {
    getDefaultReactHost(this, PackageList(this).packages)
  }
}
