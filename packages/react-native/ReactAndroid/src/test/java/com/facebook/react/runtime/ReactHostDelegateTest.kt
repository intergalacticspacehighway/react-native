/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.runtime

import com.facebook.jni.HybridData
import com.facebook.react.ReactPackageTurboModuleManagerDelegate
import com.facebook.react.bridge.JSBundleLoader
import com.facebook.react.common.annotations.UnstableReactNativeAPI
import com.facebook.react.defaults.DefaultReactHostDelegate
import com.facebook.react.runtime.hermes.HermesInstance
import com.facebook.react.runtime.internal.bolts.Task
import com.facebook.testutils.shadows.ShadowSoLoader
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.assertj.core.api.Assertions.assertThat
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements

@RunWith(RobolectricTestRunner::class)
@OptIn(UnstableReactNativeAPI::class)
@Config(shadows = [ShadowSoLoader::class])
class ReactHostDelegateTest {

  /**
   * Mock test for {@link DefaultReactHostDelegate}, used to setup the process to create a stable
   * API
   */
  @Test
  fun testDefaultReactHostDelegateCreation() {
    val jsBundleLoader: JSBundleLoader = Mockito.mock(JSBundleLoader::class.java)
    val turboModuleManagerDelegateBuilderMock: ReactPackageTurboModuleManagerDelegate.Builder =
        Mockito.mock(ReactPackageTurboModuleManagerDelegate.Builder::class.java)
    val hermesInstance: JSRuntimeFactory = Mockito.mock(HermesInstance::class.java)
    val jsMainModulePathMocked = "mockedJSMainModulePath"
    val delegate =
        DefaultReactHostDelegate(
            jsMainModulePath = jsMainModulePathMocked,
            jsBundleLoader = jsBundleLoader,
            jsRuntimeFactory = hermesInstance,
            turboModuleManagerDelegateBuilder = turboModuleManagerDelegateBuilderMock,
        )

    assertThat(delegate.jsMainModulePath).isEqualTo(jsMainModulePathMocked)
    assertThat(delegate.jsRuntimeFactory).isSameAs(hermesInstance)
  }

  @Test
  fun defaultHermesFactoryIsCreatedOnlyOnFirstAccess() {
    Mockito.mockConstruction(HermesInstance::class.java).use { instances ->
      val delegate = createDelegate()
      assertThat(instances.constructed()).isEmpty()
      val factory = delegate.jsRuntimeFactory
      assertThat(delegate.jsRuntimeFactory).isSameAs(factory)
      assertThat(instances.constructed().single()).isSameAs(factory)
    }
  }

  @Test
  fun concurrentAccessSharesOneFactory() {
    val delegate = createDelegate()
    val start = CyclicBarrier(2)
    val executor = Executors.newFixedThreadPool(2)
    try {
      val calls =
          List(2) {
            executor.submit<Pair<JSRuntimeFactory, Int>> {
              // Mockito constructor mocks are scoped to the calling thread.
              Mockito.mockConstruction(HermesInstance::class.java).use { instances ->
                start.await(10, TimeUnit.SECONDS)
                delegate.jsRuntimeFactory to instances.constructed().size
              }
            }
          }
      val results = calls.map { it.get(15, TimeUnit.SECONDS) }
      assertThat(results.first().first).isSameAs(results.last().first)
      assertThat(results.sumOf { it.second }).isEqualTo(1)
    } finally {
      executor.shutdownNow()
    }
  }

  @Test
  @Config(shadows = [FailingHermes::class])
  fun hermesLinkageFailureIsReportedAsAnExceptionWithTheOriginalCause() {
    val delegate = createDelegate()
    val creation = Task.forResult(Unit).onSuccess({ delegate.jsRuntimeFactory })
    assertThat(creation.isFaulted()).isTrue()
    assertThat(creation.getError())
        .isInstanceOf(IllegalStateException::class.java)
        .hasCauseInstanceOf(UnsatisfiedLinkError::class.java)
        .hasRootCauseMessage("Missing Hermes binding")
  }

  @Implements(HermesInstance::class)
  class FailingHermes {
    companion object {
      @JvmStatic
      @Implementation
      @Suppress("UNUSED_PARAMETER")
      fun initHybrid(allocInOldGenBeforeTTI: Boolean): HybridData =
          throw UnsatisfiedLinkError("Missing Hermes binding")
    }
  }

  private fun createDelegate() =
      DefaultReactHostDelegate(
          jsMainModulePath = "index",
          jsBundleLoader = Mockito.mock(JSBundleLoader::class.java),
          turboModuleManagerDelegateBuilder =
              Mockito.mock(ReactPackageTurboModuleManagerDelegate.Builder::class.java),
      )
}
