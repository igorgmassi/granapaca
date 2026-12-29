package io.github.igorgmassi.granapaca

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.Executors

class NativeFileTransferHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val stateLock = Any()

    @Volatile
    private var destroyed = false

    private var activeRequestId: Long = 0L
    private var pendingResult: MethodChannel.Result? = null
    private var pendingOperation: PendingOperation? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingFileName: String = "granapaca-arquivo"
    private var pendingMaxBytes: Int = DEFAULT_MAX_BYTES

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFile" -> handlePickFile(call, result)
            "saveFile" -> handleSaveFile(call, result)
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val expectedOp = when (requestCode) {
            REQUEST_PICK_FILE -> PendingOperation.PICK
            REQUEST_SAVE_FILE -> PendingOperation.SAVE
            else -> return false
        }

        val requestId: Long
        val bytesToSave: ByteArray?
        val fallbackName: String
        val maxBytes: Int
        synchronized(stateLock) {
            if (pendingResult == null || pendingOperation != expectedOp) {
                return true
            }
            requestId = activeRequestId
            bytesToSave = pendingSaveBytes
            fallbackName = pendingFileName
            maxBytes = pendingMaxBytes
            pendingOperation = null
            pendingSaveBytes = null
        }

        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            finishWith(requestId, mapOf("status" to "cancelled"))
            return true
        }

        if (expectedOp == PendingOperation.PICK) {
            readPickedDocument(requestId, uri, maxBytes)
        } else {
            val payload = bytesToSave
            if (payload == null || payload.isEmpty()) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não há conteúdo para salvar no arquivo.",
                    ),
                )
                return true
            }
            writeDocument(requestId, uri, payload, fallbackName)
        }
        return true
    }

    fun onDestroy() {
        val requestId = synchronized(stateLock) {
            destroyed = true
            pendingSaveBytes = null
            activeRequestId
        }
        finishWith(requestId, mapOf("status" to "cancelled"))
        ioExecutor.shutdownNow()
        channel.setMethodCallHandler(null)
    }

    private fun handlePickFile(call: MethodCall, result: MethodChannel.Result) {
        cancelPendingOperation()
        val rawMax = call.argument<Number>("maxBytes")?.toInt() ?: DEFAULT_MAX_BYTES
        val maxBytes = if (rawMax > 0) rawMax else DEFAULT_MAX_BYTES

        val requestId: Long
        synchronized(stateLock) {
            activeRequestId += 1L
            requestId = activeRequestId
            pendingResult = result
            pendingOperation = PendingOperation.PICK
            pendingSaveBytes = null
            pendingMaxBytes = maxBytes
        }

        if (activity.isFinishing || activity.isDestroyed) {
            finishWith(requestId, mapOf("status" to "cancelled"))
            return
        }

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_FILE)
        } catch (_: ActivityNotFoundException) {
            finishWith(
                requestId,
                mapOf(
                    "status" to "picker_unavailable",
                    "message" to "Nenhum seletor de arquivos disponível neste dispositivo.",
                ),
            )
        } catch (_: SecurityException) {
            finishWith(
                requestId,
                mapOf(
                    "status" to "permission_denied",
                    "message" to "Permissão negada para abrir o seletor de arquivos.",
                ),
            )
        } catch (_: IllegalStateException) {
            finishWith(requestId, mapOf("status" to "cancelled"))
        }
    }

    private fun handleSaveFile(call: MethodCall, result: MethodChannel.Result) {
        cancelPendingOperation()
        val rawName = call.argument<String>("fileName") ?: "granapaca-arquivo"
        val safeName = sanitizeLeafName(rawName)
        val bytes = call.argument<ByteArray>("bytes")
        val rawMime = call.argument<String>("mimeType")?.trim()
        val mimeType = if (rawMime.isNullOrEmpty()) "application/octet-stream" else rawMime

        if (bytes == null || bytes.isEmpty()) {
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to "Não há conteúdo para salvar no arquivo.",
                ),
            )
            return
        }

        val requestId: Long
        synchronized(stateLock) {
            activeRequestId += 1L
            requestId = activeRequestId
            pendingResult = result
            pendingOperation = PendingOperation.SAVE
            pendingSaveBytes = bytes
            pendingFileName = safeName
        }

        if (activity.isFinishing || activity.isDestroyed) {
            finishWith(requestId, mapOf("status" to "cancelled"))
            return
        }

        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType.substringBefore(';').trim().ifEmpty { "application/octet-stream" }
            putExtra(Intent.EXTRA_TITLE, safeName)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_SAVE_FILE)
        } catch (_: ActivityNotFoundException) {
            finishWith(
                requestId,
                mapOf(
                    "status" to "save_unavailable",
                    "message" to "Nenhum gerenciador de arquivos disponível para salvar.",
                ),
            )
        } catch (_: SecurityException) {
            finishWith(
                requestId,
                mapOf(
                    "status" to "permission_denied",
                    "message" to "Permissão negada para salvar o arquivo neste dispositivo.",
                ),
            )
        } catch (_: IllegalStateException) {
            finishWith(requestId, mapOf("status" to "cancelled"))
        }
    }

    private fun readPickedDocument(requestId: Long, uri: Uri, maxBytes: Int) {
        ioExecutor.execute {
            if (!isRequestActive(requestId)) return@execute
            try {
                val metadata = queryMetadata(uri)
                val reportedSize = metadata.size
                if (reportedSize != null && reportedSize > maxBytes.toLong()) {
                    finishWith(
                        requestId,
                        mapOf(
                            "status" to "file_too_large",
                            "size" to reportedSize,
                        ),
                    )
                    return@execute
                }

                val stream = activity.contentResolver.openInputStream(uri)
                    ?: throw FileNotFoundException("Stream unavailable")
                val buffer = ByteArray(8192)
                val output = ByteArrayOutputStream()
                var totalRead = 0L
                stream.use { input ->
                    while (true) {
                        if (!isRequestActive(requestId)) return@execute
                        val read = input.read(buffer)
                        if (read < 0) break
                        totalRead += read.toLong()
                        if (totalRead > maxBytes.toLong()) {
                            finishWith(
                                requestId,
                                mapOf(
                                    "status" to "file_too_large",
                                    "size" to totalRead,
                                ),
                            )
                            return@execute
                        }
                        output.write(buffer, 0, read)
                    }
                }

                val fileName = sanitizeLeafName(metadata.displayName ?: uri.lastPathSegment ?: "arquivo")
                val mimeType = activity.contentResolver.getType(uri)
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "picked",
                        "fileName" to fileName,
                        "bytes" to output.toByteArray(),
                        "mimeType" to mimeType,
                    ),
                )
            } catch (_: SecurityException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "permission_denied",
                        "message" to "Permissão negada para ler o arquivo selecionado.",
                    ),
                )
            } catch (_: FileNotFoundException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "file_not_found",
                        "message" to "O arquivo selecionado não foi encontrado.",
                    ),
                )
            } catch (_: IOException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível ler o arquivo selecionado. Tente novamente.",
                    ),
                )
            } catch (_: RuntimeException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível ler o arquivo selecionado.",
                    ),
                )
            }
        }
    }

    private fun writeDocument(
        requestId: Long,
        uri: Uri,
        bytes: ByteArray,
        fallbackName: String,
    ) {
        ioExecutor.execute {
            if (!isRequestActive(requestId)) return@execute
            try {
                val stream = activity.contentResolver.openOutputStream(uri, "wt")
                    ?: throw IOException("Output stream unavailable")
                stream.use { output ->
                    output.write(bytes)
                    output.flush()
                }
                val savedName = sanitizeLeafName(queryMetadata(uri).displayName ?: fallbackName)
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "saved",
                        "fileName" to savedName,
                    ),
                )
            } catch (_: SecurityException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "permission_denied",
                        "message" to "Permissão negada para salvar o arquivo neste local.",
                    ),
                )
            } catch (_: FileNotFoundException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível criar o arquivo no destino escolhido.",
                    ),
                )
            } catch (_: IOException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível salvar o arquivo neste dispositivo.",
                    ),
                )
            } catch (_: RuntimeException) {
                finishWith(
                    requestId,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível salvar o arquivo neste dispositivo.",
                    ),
                )
            }
        }
    }

    private fun queryMetadata(uri: Uri): DocumentMetadata {
        var displayName: String? = null
        var size: Long? = null
        val projection = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        try {
            activity.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIndex >= 0 && !cursor.isNull(nameIndex)) {
                        displayName = cursor.getString(nameIndex)
                    }
                    val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                        val value = cursor.getLong(sizeIndex)
                        if (value >= 0L) {
                            size = value
                        }
                    }
                }
            }
        } catch (_: SecurityException) {
        } catch (_: RuntimeException) {
        }
        return DocumentMetadata(displayName, size)
    }

    private fun isRequestActive(requestId: Long): Boolean = synchronized(stateLock) {
        !destroyed && activeRequestId == requestId && pendingResult != null
    }

    private fun cancelPendingOperation() {
        val requestId = synchronized(stateLock) {
            if (pendingResult == null) return
            activeRequestId
        }
        finishWith(requestId, mapOf("status" to "cancelled"))
    }

    private fun finishWith(requestId: Long, payload: Map<String, Any?>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            finishOnMainThread(requestId, payload)
        } else {
            mainHandler.post { finishOnMainThread(requestId, payload) }
        }
    }

    private fun finishOnMainThread(requestId: Long, payload: Map<String, Any?>) {
        val result: MethodChannel.Result?
        synchronized(stateLock) {
            if (activeRequestId != requestId) {
                return
            }
            activeRequestId += 1L
            result = pendingResult
            pendingResult = null
            pendingOperation = null
            pendingSaveBytes = null
        }
        result?.success(payload)
    }

    private enum class PendingOperation {
        PICK,
        SAVE,
    }

    private data class DocumentMetadata(
        val displayName: String?,
        val size: Long?,
    )

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/file_transfer"
        private const val REQUEST_PICK_FILE = 4188
        private const val REQUEST_SAVE_FILE = 4189
        private const val DEFAULT_MAX_BYTES = 25 * 1024 * 1024

        internal fun sanitizeLeafName(raw: String): String {
            val normalized = raw.replace('\\', '/').trim()
            val withoutControl = buildString(normalized.length) {
                for (ch in normalized) {
                    val code = ch.code
                    if (code >= 0x20 && code != 0x7F) {
                        append(ch)
                    }
                }
            }
            val leaf = withoutControl.substringAfterLast('/').trim()
            return if (leaf.isEmpty() || leaf == "." || leaf == ".." || leaf == "/") {
                "granapaca-arquivo"
            } else {
                leaf
            }
        }
    }
}
