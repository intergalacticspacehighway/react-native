/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.runtime

import com.facebook.proguard.annotations.DoNotStrip
import com.facebook.soloader.SoLoader

/** Native side of [com.facebook.react.bridge.UiThreadUtil.unsafeRunOnUiThreadSync]. */
@DoNotStrip
internal object MainThreadScheduler {
  init {
    SoLoader.loadLibrary("rninstance")
  }

  @DoNotStrip @JvmStatic external fun unsafeExecuteOnMainThreadSync(runnable: Runnable)
}
