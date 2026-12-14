/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package org.reactjs.startup.bare

import com.facebook.react.ReactActivity
import com.facebook.react.defaults.DefaultReactActivityDelegate

fun activityDelegate(activity: ReactActivity, name: String) =
    DefaultReactActivityDelegate(activity, name)
