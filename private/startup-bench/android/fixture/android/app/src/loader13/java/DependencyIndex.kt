/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import android.content.Context
import com.facebook.soloader.NativeDeps

internal fun loadDependencyIndex(context: Context): Boolean =
    NativeDeps.useDepsFileWithAssetManager(context)
