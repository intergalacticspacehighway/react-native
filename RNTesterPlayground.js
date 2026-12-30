/**
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 *
 * @flow strict-local
 * @format
 */

import type {RNTesterModuleExample} from '../../types/RNTesterTypes';

import RNTesterText from '../../components/RNTesterText';
import * as React from 'react';
import {useEffect} from 'react';
import {
  Animated,
  Easing,
  StyleSheet,
  View,
  useAnimatedValue,
} from 'react-native';

function Row({label, native, style}: any) {
  const progress = useAnimatedValue(0);
  useEffect(() => {
    Animated.loop(
      Animated.timing(progress, {
        toValue: 1,
        duration: 3000,
        easing: Easing.linear,
        useNativeDriver: native,
      }),
    ).start();
  }, [progress, native]);
  return (
    <View style={{marginBottom: 12}}>
      <RNTesterText>{label}</RNTesterText>
      <View style={{width: 200, height: 60, borderWidth: 1}}>
        <Animated.View
          style={[
            {width: 100, height: 58, backgroundColor: 'red'},
            style(progress),
          ]}
        />
      </View>
    </View>
  );
}

function Playground() {
  const range = (v: any, to: any) =>
    v.interpolate({
      inputRange: [0, 1],
      outputRange: [typeof to === 'string' ? '0%' : 0, to],
    });
  const translate = (to: any) => (v: any) => ({
    transform: [{translateX: range(v, to)}],
  });
  return (
    <View style={styles.container}>
      <Row label="translateX 0 → 100, native" native style={translate(100)} />
      <Row label="translateX 0% → 100%, JS" native={false} style={translate('100%')} />
      <Row label="translateX 0% → 100%, native" native style={translate('100%')} />
      <Row label="borderRadius 0% → 50%, JS" native={false} style={v => ({borderRadius: range(v, '50%')})} />
      <Row label="borderRadius 0% → 50%, native" native style={v => ({borderRadius: range(v, '50%')})} />
      <Row
        label="animated translateX + static translateY 50%, native"
        native
        style={v => ({transform: [{translateX: range(v, '100%')}, {translateY: '50%'}]})}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    padding: 10,
  },
});

export default {
  title: 'Playground',
  name: 'playground',
  description: 'Test out new features and ideas.',
  render: (): React.Node => <Playground />,
} as RNTesterModuleExample;
