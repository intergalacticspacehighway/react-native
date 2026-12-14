/**
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 *
 * @noflow
 * @format
 */

'use strict';

function platform({projectConfig, dependencyConfig}) {
  return {projectConfig, dependencyConfig};
}

module.exports = {
  platforms: {
    ios: platform(require('@react-native-community/cli-platform-ios')),
    android: platform(require('@react-native-community/cli-platform-android')),
  },
};
