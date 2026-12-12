/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

@file:Suppress("DEPRECATION", "DEPRECATION_ERROR") // Conflicting okhttp versions

package com.facebook.react.modules.blob

import android.net.Uri
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import com.facebook.common.logging.FLog
import com.facebook.fbreact.specs.NativeBlobModuleSpec
import com.facebook.proguard.annotations.DoNotStrip
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReadableArray
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.bridge.WritableMap
import com.facebook.react.bridge.buildReadableMap
import com.facebook.react.module.annotations.ReactModule
import com.facebook.react.modules.network.NetworkingModule
import com.facebook.react.modules.websocket.WebSocketModule
import com.facebook.react.turbomodule.core.interfaces.BindingsInstallerHolder
import com.facebook.react.turbomodule.core.interfaces.TurboModuleWithJSIBindings
import com.facebook.soloader.SoLoader
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.util.ArrayList
import java.util.Arrays
import java.util.HashMap
import java.util.UUID
import okhttp3.MediaType
import okhttp3.RequestBody
import okio.BufferedSink
import okio.ByteString
import okio.Okio

@ReactModule(name = NativeBlobModuleSpec.NAME)
public class BlobModule(reactContext: ReactApplicationContext) :
    NativeBlobModuleSpec(reactContext), TurboModuleWithJSIBindings {

  /** The bytes of a blob: in memory, or in a file that is read only when the blob is read. */
  private sealed class BlobData {
    abstract val size: Long
  }

  private class MemoryBlobData(val bytes: ByteArray) : BlobData() {
    override val size: Long
      get() = bytes.size.toLong()
  }

  private class FileBlobData(
      val file: File,
      override val size: Long,
      val lastModified: Long,
      val deleteOnRelease: Boolean,
  ) : BlobData()

  /** A range of a file that holds the bytes of a blob. */
  internal class FileRange(val file: File, val offset: Long, val length: Long) {
    @Throws(IOException::class)
    fun openStream(): InputStream {
      val stream = FileInputStream(file)
      try {
        stream.channel.position(offset)
      } catch (e: IOException) {
        stream.close()
        throw e
      }
      return stream
    }

    /** Writes exactly [length] bytes of the range to [out]. */
    @Throws(IOException::class)
    fun writeTo(out: OutputStream) {
      openStream().use { input ->
        val buffer = ByteArray(COPY_BUFFER_SIZE)
        var remaining = length
        while (remaining > 0) {
          val read = input.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
          if (read == -1) {
            throw IOException("Unexpected end of $file")
          }
          out.write(buffer, 0, read)
          remaining -= read
        }
      }
    }
  }

  private val blobs = HashMap<String, BlobData>()

  private val webSocketContentHandler =
      object : WebSocketModule.ContentHandler {
        override fun onMessage(text: String, params: WritableMap) {
          params.putString("data", text)
        }

        override fun onMessage(byteString: ByteString, params: WritableMap) {
          val data = byteString.toByteArray()

          val blob = buildReadableMap {
            put("blobId", store(data))
            put("offset", 0)
            put("size", data.size)
          }

          params.putMap("data", blob)
          params.putString("type", "blob")
        }
      }

  internal val networkingUriHandler =
      object : NetworkingModule.UriHandler {
        override fun supports(uri: Uri, responseType: String): Boolean {
          val scheme = uri.scheme
          val isRemote = scheme == "http" || scheme == "https"
          return !isRemote && responseType == "blob"
        }

        override fun fetch(uri: Uri): Pair<WritableMap, () -> ByteArray> {
          val blobId = storeFromUri(uri)
          val size = synchronized(blobs) { blobs[blobId]?.size } ?: 0
          if (size > Int.MAX_VALUE) {
            remove(blobId)
            throw IOException("File is too large for a blob: $uri")
          }

          val blob = Arguments.createMap()
          blob.putString("blobId", blobId)
          blob.putInt("offset", 0)
          blob.putInt("size", size.toInt())
          blob.putString("type", getMimeTypeFromUri(uri))

          // Needed for files
          blob.putString("name", getNameFromUri(uri))
          blob.putDouble("lastModified", getLastModifiedFromUri(uri))

          return blob to { resolve(blobId, 0, -1) ?: ByteArray(0) }
        }
      }

  internal val networkingRequestBodyHandler =
      object : NetworkingModule.RequestBodyHandler {
        override fun supports(map: ReadableMap): Boolean {
          return map.hasKey("blob")
        }

        override fun toRequestBody(map: ReadableMap, contentType: String?): RequestBody {
          var type: String? = contentType
          if (map.hasKey("type") && !map.getString("type").isNullOrEmpty()) {
            type = map.getString("type")
          }
          if (type == null) {
            type = "application/octet-stream"
          }

          val blob = checkNotNull(map.getMap("blob"))
          val blobId = blob.getString("blobId")
          val offset = blob.getInt("offset")
          val size = blob.getInt("size")
          val mediaType = MediaType.parse(type)

          // Stream a file-backed blob from disk, so the upload does not need the bytes in memory.
          val fileRange = getFileRange(blobId, offset, size)
          if (fileRange != null) {
            return FileRangeRequestBody(this@BlobModule, checkNotNull(blobId), fileRange, mediaType)
          }

          val bytes = checkNotNull(resolve(blobId, offset, size))
          return RequestBody.create(mediaType, bytes)
        }
      }

  private val networkingResponseHandler =
      object : NetworkingModule.ResponseHandler {
        override fun supports(responseType: String): Boolean {
          return responseType == "blob"
        }

        override fun toResponseData(data: ByteArray): WritableMap {
          val blob = Arguments.createMap()
          blob.putString("blobId", store(data))
          blob.putInt("offset", 0)
          blob.putInt("size", data.size)
          return blob
        }
      }

  public override fun getTypedExportedConstants(): Map<String, Any> {
    val resources = reactApplicationContext.resources
    val packageName = reactApplicationContext.packageName
    val resourceId = resources.getIdentifier("blob_provider_authority", "string", packageName)
    if (resourceId == 0) {
      return mapOf()
    }

    return mapOf("BLOB_URI_SCHEME" to "content", "BLOB_URI_HOST" to resources.getString(resourceId))
  }

  public fun store(data: ByteArray): String {
    val blobId = UUID.randomUUID().toString()
    store(data, blobId)
    return blobId
  }

  public fun store(data: ByteArray, blobId: String) {
    put(blobId, MemoryBlobData(data))
  }

  /**
   * Stores a blob whose bytes are in [file]. The file is read only when the blob is read. As in the
   * File API, the blob is a snapshot: reads fail if the file changes. If [deleteOnRelease] is true,
   * the file is deleted when the blob is released.
   */
  internal fun storeFile(file: File, deleteOnRelease: Boolean): String {
    val blobId = UUID.randomUUID().toString()
    put(blobId, FileBlobData(file, file.length(), file.lastModified(), deleteOnRelease))
    return blobId
  }

  private fun put(blobId: String, data: BlobData) {
    val previous = synchronized(blobs) { blobs.put(blobId, data) }
    previous?.let { dispose(it) }
  }

  /**
   * Returns the memory that a blob holds. The JS garbage collector uses it as external memory, so a
   * file-backed blob counts as 0.
   */
  @DoNotStrip
  public fun getLengthOfBlob(blobId: String): Long {
    synchronized(blobs) {
      val data = blobs[blobId]
      return if (data is MemoryBlobData) data.size else 0
    }
  }

  @DoNotStrip
  public fun remove(blobId: String) {
    val data = synchronized(blobs) { blobs.remove(blobId) }
    data?.let { dispose(it) }
  }

  private fun dispose(data: BlobData) {
    if (data is FileBlobData && data.deleteOnRelease) {
      data.file.delete()
    }
  }

  override fun invalidate() {
    val files = synchronized(blobs) { blobs.values.toList().also { blobs.clear() } }
    files.forEach { dispose(it) }
    super.invalidate()
  }

  public fun resolve(uri: Uri): ByteArray? {
    val blobId = uri.lastPathSegment
    var offset = 0
    var size = -1
    val offsetParam = uri.getQueryParameter("offset")
    if (offsetParam != null) {
      offset = offsetParam.toInt()
    }
    val sizeParam = uri.getQueryParameter("size")
    if (sizeParam != null) {
      size = sizeParam.toInt()
    }
    return resolve(blobId, offset, size)
  }

  public fun resolve(blobId: String?, offset: Int, size: Int): ByteArray? {
    val data = synchronized(blobs) { blobs[blobId] } ?: return null
    if (data is MemoryBlobData) {
      val bytes = data.bytes
      var newSize = size
      if (newSize == -1) {
        newSize = bytes.size - offset
      }
      if (offset > 0 || newSize != bytes.size) {
        return Arrays.copyOfRange(bytes, offset, offset + newSize)
      }
      return bytes
    }

    return try {
      val range = getFileRange(blobId, offset, size) ?: return null
      if (range.length > Int.MAX_VALUE) {
        return null
      }
      val bytes = ByteArray(range.length.toInt())
      range.openStream().use { input ->
        if (readFully(input, bytes) != bytes.size) {
          throw IOException("Unexpected end of ${range.file}")
        }
      }
      bytes
    } catch (e: IOException) {
      FLog.w(NAME, "Could not read blob $blobId", e)
      null
    }
  }

  /**
   * Returns the file range of a file-backed blob, or null if the blob is in memory or is not found.
   * A [size] of -1 means to the end of the blob.
   *
   * @throws IOException if the file changed after the blob was made
   */
  @Throws(IOException::class)
  internal fun getFileRange(blobId: String?, offset: Int, size: Int): FileRange? {
    val data = synchronized(blobs) { blobs[blobId] } as? FileBlobData ?: return null
    checkNotChanged(data)
    val length = if (size == -1) data.size - offset else size.toLong()
    if (offset < 0 || length < 0 || offset + length > data.size) {
      throw IOException("Range $offset+$length is outside the blob $blobId")
    }
    return FileRange(data.file, offset.toLong(), length)
  }

  /** Throws if the file of the blob is not the same as when the blob was made. */
  @Throws(IOException::class)
  internal fun checkNotChanged(blobId: String) {
    val data = synchronized(blobs) { blobs[blobId] } as? FileBlobData ?: return
    checkNotChanged(data)
  }

  @Throws(IOException::class)
  private fun checkNotChanged(data: FileBlobData) {
    if (data.file.length() != data.size || data.file.lastModified() != data.lastModified) {
      throw IOException("The file of the blob changed or was deleted: ${data.file}")
    }
  }

  public fun resolve(blob: ReadableMap): ByteArray? {
    return resolve(blob.getString("blobId"), blob.getInt("offset"), blob.getInt("size"))
  }

  /**
   * Stores the content of [uri] as a blob. A `file://` blob points to the file and is not read now.
   * For other URIs, the content is copied: small content stays in memory, larger content goes to a
   * file in the cache directory, so it is not held in the Java heap.
   */
  @Throws(IOException::class)
  private fun storeFromUri(uri: Uri): String {
    val path = uri.path
    if (uri.scheme == "file" && path != null) {
      val file = File(path)
      // Open the file once, so a missing or unreadable file fails now, as before.
      FileInputStream(file).close()
      return storeFile(file, deleteOnRelease = false)
    }

    val inputStream =
        reactApplicationContext.contentResolver.openInputStream(uri)
            ?: throw FileNotFoundException("File not found for $uri")
    inputStream.use { input ->
      val buffer = ByteArray(COPY_BUFFER_SIZE)
      val head = ByteArrayOutputStream()
      while (head.size() <= MAX_MEMORY_BLOB_SIZE) {
        val read = input.read(buffer)
        if (read == -1) {
          return store(head.toByteArray())
        }
        head.write(buffer, 0, read)
      }

      val file = createBlobFile()
      try {
        FileOutputStream(file).use { out ->
          head.writeTo(out)
          input.copyTo(out, COPY_BUFFER_SIZE)
        }
      } catch (e: IOException) {
        file.delete()
        throw e
      }
      return storeFile(file, deleteOnRelease = true)
    }
  }

  /** Reads until [buffer] is full or the stream ends, and returns the number of bytes read. */
  private fun readFully(input: InputStream, buffer: ByteArray): Int {
    var total = 0
    while (total < buffer.size) {
      val read = input.read(buffer, total, buffer.size - total)
      if (read == -1) {
        break
      }
      total += read
    }
    return total
  }

  @Throws(IOException::class)
  private fun createBlobFile(): File {
    val directory = File(reactApplicationContext.cacheDir, BLOB_DIRECTORY)
    // The lock makes other copies wait until the cleanup is done, so it cannot delete their files.
    synchronized(blobDirectoryLock) {
      if (!staleFilesDeleted) {
        // Files from an earlier process are not used by any blob now.
        directory.listFiles()?.forEach { it.delete() }
        staleFilesDeleted = true
      }
      if (!directory.isDirectory && !directory.mkdirs()) {
        throw IOException("Could not create $directory")
      }
    }
    return File(directory, UUID.randomUUID().toString())
  }

  private fun getNameFromUri(contentUri: Uri): String? {
    if (contentUri.scheme == "file") {
      return contentUri.lastPathSegment
    }
    val projection = arrayOf(MediaStore.MediaColumns.DISPLAY_NAME)
    val metaCursor =
        reactApplicationContext.contentResolver.query(contentUri, projection, null, null, null)
    metaCursor?.use {
      if (it.moveToFirst()) {
        return it.getString(0)
      }
    }
    return contentUri.lastPathSegment
  }

  private fun getLastModifiedFromUri(contentUri: Uri): Double {
    return if (contentUri.scheme == "file") {
      File(contentUri.toString()).lastModified().toDouble()
    } else 0.0
  }

  private fun getMimeTypeFromUri(contentUri: Uri): String {
    var type = reactApplicationContext.contentResolver.getType(contentUri)
    if (type == null) {
      val ext = MimeTypeMap.getFileExtensionFromUrl(contentUri.path)
      if (ext != null) {
        type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
      }
    }
    return type.orEmpty()
  }

  private val webSocketModule: WebSocketModule?
    get() = reactApplicationContext.getNativeModule(WebSocketModule::class.java)

  public override fun addNetworkingHandler() {
    val networkingModule =
        checkNotNull(reactApplicationContext.getNativeModule(NetworkingModule::class.java))
    networkingModule.addUriHandler(networkingUriHandler)
    networkingModule.addRequestBodyHandler(networkingRequestBodyHandler)
    networkingModule.addResponseHandler(networkingResponseHandler)
  }

  public override fun addWebSocketHandler(idDouble: Double) {
    val id = idDouble.toInt()
    webSocketModule?.setContentHandler(id, webSocketContentHandler)
  }

  public override fun removeWebSocketHandler(idDouble: Double) {
    val id = idDouble.toInt()
    webSocketModule?.setContentHandler(id, null)
  }

  public override fun sendOverSocket(blob: ReadableMap, idDouble: Double) {
    val id = idDouble.toInt()
    webSocketModule?.let {
      val data = resolve(blob.getString("blobId"), blob.getInt("offset"), blob.getInt("size"))
      data?.let { bytes -> it.sendBinary(ByteString.of(ByteBuffer.wrap(bytes)), id) }
    }
  }

  public override fun createFromParts(parts: ReadableArray, blobId: String) {
    var totalBlobSize = 0
    val partList = ArrayList<ByteArray>(parts.size())

    for (i in 0 until parts.size()) {
      val part = checkNotNull(parts.getMap(i))
      val type = checkNotNull(part.getString("type"))
      when (type) {
        "blob" -> {
          val blob = checkNotNull(part.getMap("data"))
          totalBlobSize += blob.getInt("size")
          partList.add(i, checkNotNull(resolve(blob)))
        }
        "string" -> {
          val data = checkNotNull(part.getString("data"))
          val bytes = data.toByteArray(Charset.forName("UTF-8"))
          totalBlobSize += bytes.size
          partList.add(i, bytes)
        }
        else -> throw IllegalArgumentException("Invalid type for blob: ${part.getString("type")}")
      }
    }

    val buffer = ByteBuffer.allocate(totalBlobSize)
    for (bytes in partList) {
      buffer.put(bytes)
    }
    store(buffer.array(), blobId)
  }

  public override fun release(blobId: String) {
    remove(blobId)
  }

  @DoNotStrip external override fun getBindingsInstaller(): BindingsInstallerHolder

  public companion object {
    init {
      SoLoader.loadLibrary("reactnativeblob")
    }

    public const val NAME: String = NativeBlobModuleSpec.NAME

    /** Content up to this size is kept in memory. Larger content is copied to a file. */
    private const val MAX_MEMORY_BLOB_SIZE = 1024 * 1024
    private const val COPY_BUFFER_SIZE = 64 * 1024
    private const val BLOB_DIRECTORY = "react-native-blobs"
    private val blobDirectoryLock = Any()
    private var staleFilesDeleted = false
  }
}

/** Streams a range of a file-backed blob. The file is read each time the body is written. */
private class FileRangeRequestBody(
    private val blobModule: BlobModule,
    private val blobId: String,
    private val range: BlobModule.FileRange,
    private val mediaType: MediaType?,
) : RequestBody() {
  override fun contentType(): MediaType? = mediaType

  override fun contentLength(): Long = range.length

  @Throws(IOException::class)
  override fun writeTo(sink: BufferedSink) {
    blobModule.checkNotChanged(blobId)
    Okio.source(range.openStream()).use { source -> sink.write(source, range.length) }
  }
}
