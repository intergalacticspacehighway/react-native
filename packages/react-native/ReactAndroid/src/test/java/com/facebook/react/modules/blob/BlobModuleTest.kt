/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.modules.blob

import android.net.Uri
import com.facebook.react.bridge.JavaOnlyArray
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactTestHelper
import com.facebook.react.internal.featureflags.ReactNativeFeatureFlagsForTests
import com.facebook.soloader.SoLoader
import com.facebook.testutils.shadows.ShadowArguments
import com.facebook.testutils.shadows.ShadowSoLoader
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.nio.ByteBuffer
import java.util.UUID
import kotlin.random.Random
import okhttp3.RequestBody
import okio.Buffer
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.MockedStatic
import org.mockito.Mockito.mockStatic
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, shadows = [ShadowArguments::class, ShadowSoLoader::class])
class BlobModuleTest {
  private lateinit var bytes: ByteArray
  private lateinit var blobId: String
  private lateinit var context: ReactApplicationContext
  private lateinit var blobModule: BlobModule
  private lateinit var mockedStaticSoLoader: MockedStatic<SoLoader>

  @Before
  fun prepareModules() {
    ReactNativeFeatureFlagsForTests.setUp()
    mockedStaticSoLoader = mockStatic(SoLoader::class.java)
    mockedStaticSoLoader
        .`when`<Boolean> { SoLoader.loadLibrary("reactnativeblob") }
        .thenReturn(true)

    bytes = ByteArray(120)
    Random.Default.nextBytes(bytes)

    context = ReactTestHelper.createTestReactApplicationContext()
    blobModule = BlobModule(context)
    blobId = blobModule.store(bytes)
  }

  @After
  fun cleanUp() {
    blobModule.remove(blobId)
    mockedStaticSoLoader.close()
  }

  @Test
  fun testResolve() {
    assertThat(blobModule.resolve(blobId, 0, bytes.size)).isEqualTo(bytes)
    val expectedRange = bytes.copyOfRange(30, bytes.size)
    assertThat(blobModule.resolve(blobId, 30, bytes.size - 30)).isEqualTo(expectedRange)
  }

  @Test
  fun testResolveUri() {
    val uri =
        Uri.Builder()
            .appendPath(blobId)
            .appendQueryParameter("offset", "0")
            .appendQueryParameter("size", bytes.size.toString())
            .build()

    assertThat(blobModule.resolve(uri)).isEqualTo(bytes)
  }

  @Test
  fun testResolveMap() {
    val blob =
        JavaOnlyMap().apply {
          putString("blobId", blobId)
          putInt("offset", 0)
          putInt("size", bytes.size)
        }

    assertThat(blobModule.resolve(blob)).isEqualTo(bytes)
  }

  @Test
  fun testRemove() {
    assertThat(blobModule.resolve(blobId, 0, bytes.size)).isNotNull()

    blobModule.remove(blobId)

    assertThat(blobModule.resolve(blobId, 0, bytes.size)).isNull()
  }

  @Test
  fun testCreateFromParts() {
    val id = UUID.randomUUID().toString()

    val blobData =
        JavaOnlyMap().apply {
          putString("blobId", blobId)
          putInt("offset", 0)
          putInt("size", bytes.size)
        }
    val blob =
        JavaOnlyMap().apply {
          putMap("data", blobData)
          putString("type", "blob")
        }

    val stringData = "i \u2665 dogs"
    val stringBytes = stringData.encodeToByteArray()
    val string =
        JavaOnlyMap().apply {
          putString("data", stringData)
          putString("type", "string")
        }

    val parts =
        JavaOnlyArray().apply {
          pushMap(blob)
          pushMap(string)
        }

    blobModule.createFromParts(parts, id)

    val resultSize = bytes.size + stringBytes.size

    val result = blobModule.resolve(id, 0, resultSize)

    val buffer =
        ByteBuffer.allocate(resultSize).apply {
          put(bytes)
          put(stringBytes)
        }

    assertThat(result).isEqualTo(buffer.array())
  }

  @Test
  fun testRelease() {
    assertThat(blobModule.resolve(blobId, 0, bytes.size)).isNotNull()

    blobModule.release(blobId)

    assertThat(blobModule.resolve(blobId, 0, bytes.size)).isNull()
  }

  @Test
  fun testUriHandlerSupportsContentUri() {
    val handler = blobModule.networkingUriHandler
    val uri = Uri.parse("content://com.example.provider/blob/123")
    assertThat(handler.supports(uri, "blob")).isTrue()
  }

  @Test
  fun testUriHandlerDoesNotSupportContentUriWithNonBlobResponseType() {
    val handler = blobModule.networkingUriHandler
    val uri = Uri.parse("content://com.example.provider/blob/123")
    assertThat(handler.supports(uri, "text")).isFalse()
  }

  @Test
  fun testUriHandlerDoesNotSupportHttpUri() {
    val handler = blobModule.networkingUriHandler
    val uri = Uri.parse("http://example.com/blob/123")
    assertThat(handler.supports(uri, "blob")).isFalse()
  }

  @Test
  fun testUriHandlerDoesNotSupportHttpsUri() {
    val handler = blobModule.networkingUriHandler
    val uri = Uri.parse("https://example.com/blob/123")
    assertThat(handler.supports(uri, "blob")).isFalse()
  }

  @Test
  fun testUriHandlerSupportsFileUriWithBlobResponseType() {
    val handler = blobModule.networkingUriHandler
    val uri = Uri.parse("file:///storage/emulated/0/Download/test.pdf")
    assertThat(handler.supports(uri, "blob")).isTrue()
  }

  @Test
  fun testUriHandlerFetchesContentUri() {
    val testData = "Hello from content provider!".toByteArray()
    val contentUri = Uri.parse("content://com.example.provider/files/test.txt")

    val shadowResolver = shadowOf(context.contentResolver)
    shadowResolver.registerInputStream(contentUri, ByteArrayInputStream(testData))

    val handler = blobModule.networkingUriHandler
    assertThat(handler.supports(contentUri, "blob")).isTrue()

    val (blob, readData) = handler.fetch(contentUri)
    assertThat(readData()).isEqualTo(testData)
    assertThat(blob.getInt("offset")).isEqualTo(0)
    assertThat(blob.getInt("size")).isEqualTo(testData.size)
    assertThat(blob.getString("blobId")).isNotEmpty()
  }

  @Test
  fun testUriHandlerFetchesFileUri() {
    val testData = "Hello from a local file!".toByteArray()
    val file = createTempFile(testData)

    val handler = blobModule.networkingUriHandler
    val fileUri = Uri.fromFile(file)
    assertThat(handler.supports(fileUri, "blob")).isTrue()

    val (blob, readData) = handler.fetch(fileUri)
    val id = checkNotNull(blob.getString("blobId"))
    assertThat(readData()).isEqualTo(testData)
    assertThat(blob.getInt("offset")).isEqualTo(0)
    assertThat(blob.getInt("size")).isEqualTo(testData.size)
    assertThat(blob.getString("name")).isEqualTo(file.name)
    assertThat(blob.getDouble("lastModified")).isEqualTo(file.lastModified().toDouble())

    // The blob points to the file, so it holds no memory.
    assertThat(blobModule.getLengthOfBlob(id)).isEqualTo(0)
    assertThat(blobModule.resolve(id, 6, 4)).isEqualTo("from".toByteArray())

    // Releasing the blob does not delete the file of the app.
    blobModule.release(id)
    assertThat(file.exists()).isTrue()
  }

  @Test(expected = FileNotFoundException::class)
  fun testUriHandlerFailsForMissingFile() {
    val file = File(context.cacheDir, "missing-${UUID.randomUUID()}")
    blobModule.networkingUriHandler.fetch(Uri.fromFile(file))
  }

  @Test
  fun testUriHandlerCopiesLargeContentToFile() {
    val testData = ByteArray(3 * 1024 * 1024 + 7)
    Random.Default.nextBytes(testData)
    val contentUri = Uri.parse("content://com.example.provider/files/large.bin")
    shadowOf(context.contentResolver)
        .registerInputStream(contentUri, ByteArrayInputStream(testData))

    val (blob, _) = blobModule.networkingUriHandler.fetch(contentUri)
    val id = checkNotNull(blob.getString("blobId"))
    assertThat(blob.getInt("size")).isEqualTo(testData.size)
    assertThat(blobModule.getLengthOfBlob(id)).isEqualTo(0)
    assertThat(blobModule.resolve(id, 0, -1)).isEqualTo(testData)

    val blobFiles = blobDirectory().listFiles().orEmpty()
    assertThat(blobFiles).hasSize(1)

    // Releasing the blob deletes the copy.
    blobModule.release(id)
    assertThat(blobFiles[0].exists()).isFalse()
  }

  @Test
  fun testUriHandlerKeepsSmallContentInMemory() {
    val testData = ByteArray(1024 * 1024)
    Random.Default.nextBytes(testData)
    val contentUri = Uri.parse("content://com.example.provider/files/small.bin")
    shadowOf(context.contentResolver)
        .registerInputStream(contentUri, ByteArrayInputStream(testData))

    val (blob, _) = blobModule.networkingUriHandler.fetch(contentUri)
    val id = checkNotNull(blob.getString("blobId"))
    assertThat(blobModule.getLengthOfBlob(id)).isEqualTo(testData.size.toLong())
    assertThat(blobModule.resolve(id, 0, -1)).isEqualTo(testData)
    assertThat(blobDirectory().listFiles().orEmpty()).isEmpty()
  }

  @Test
  fun testFileBlobRequestBodyStreamsRange() {
    val testData = ByteArray(200 * 1024)
    Random.Default.nextBytes(testData)
    val id = blobModule.storeFile(createTempFile(testData), deleteOnRelease = true)

    val body =
        requestBodyFor(
            blobRequestData(id, offset = 1000, size = 100 * 1024),
            null,
        )
    assertThat(body.contentLength()).isEqualTo(100L * 1024)

    val buffer = Buffer()
    body.writeTo(buffer)
    assertThat(buffer.readByteArray()).isEqualTo(testData.copyOfRange(1000, 1000 + 100 * 1024))
  }

  @Test
  fun testFileBlobFailsAfterFileChanges() {
    val file = createTempFile("before".toByteArray())
    val id = blobModule.storeFile(file, deleteOnRelease = true)
    val body =
        requestBodyFor(
            blobRequestData(id, offset = 0, size = 6),
            null,
        )

    file.writeText("after, longer")

    assertThat(blobModule.resolve(id, 0, 6)).isNull()
    assertThatThrownBy { body.writeTo(Buffer()) }.isInstanceOf(IOException::class.java)
  }

  @Test
  fun testInvalidateDeletesBlobFiles() {
    val file = createTempFile("data".toByteArray())
    val id = blobModule.storeFile(file, deleteOnRelease = true)

    blobModule.invalidate()

    assertThat(file.exists()).isFalse()
    assertThat(blobModule.resolve(id, 0, -1)).isNull()
  }

  private fun createTempFile(data: ByteArray): File {
    val file = File.createTempFile("blob-test", null, context.cacheDir)
    file.writeBytes(data)
    return file
  }

  private fun requestBodyFor(data: JavaOnlyMap, contentType: String?): RequestBody =
      checkNotNull(blobModule.networkingRequestBodyHandler.toRequestBody(data, contentType))

  private fun blobDirectory(): File = File(context.cacheDir, "react-native-blobs")

  private fun blobRequestData(blobId: String, offset: Int, size: Int): JavaOnlyMap =
      JavaOnlyMap().apply {
        putMap(
            "blob",
            JavaOnlyMap().apply {
              putString("blobId", blobId)
              putInt("offset", offset)
              putInt("size", size)
            },
        )
      }
}
