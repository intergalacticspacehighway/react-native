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

import React from 'react';
import {AppRegistry, Text, View} from 'react-native';

const screen = {
  flex: 1,
  alignItems: 'center',
  justifyContent: 'center',
};
const paintedScreen = {...screen, backgroundColor: 'white'};
const title = {fontSize: 20, color: 'black'};

function App({rootHasBackground}) {
  return (
    <View style={rootHasBackground ? screen : paintedScreen}>
      <Text testID="startup-content" style={title}>
        Hello World
      </Text>
    </View>
  );
}

AppRegistry.registerComponent('Startup', () => App);
