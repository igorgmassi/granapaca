package io.github.igorgmassi.granapaca

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class ApkInstallerHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val stateLock = Any()

    @Volatile
    private var destroyed = false
    private var activeInstallPath: String? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(true)
            "getUpdatesCacheDir" -> handleGetUpdatesCacheDir(result)
            "canRequestPackageInstalls" -> result.success(canRequestPackageInstalls())
            "openInstallPermissionSettings" -> result.success(openInstallPermissionSettings())
            "cleanupUpdatesDir" -> handleCleanupUpdatesDir(result)
            "installApk" -> handleInstallApk(call, result)
            "openExternalUrl" -> handleOpenExternalUrl(call, result)
            else -> result.notImplemented()
        }
    }

    fun onDestroy() {
        synchronized(stateLock) {
            destroyed = true
            activeInstallPath = null
        }
        mainHandler.removeCallbacksAndMessages(null)
        ioExecutor.shutdownNow()
        channel.setMethodCallHandler(null)
    }

    private fun handleGetUpdatesCacheDir(result: MethodChannel.Result) {
        if (isDestroyed()) {
            result.success(null)
            return
        }
        try {
            val dir = ensureUpdatesDir()
            result.success(dir.canonicalPath)
        } catch (_: IOException) {
            result.success(null)
        } catch (_: SecurityException) {
            result.success(null)
        }
    }

    private fun handleCleanupUpdatesDir(result: MethodChannel.Result) {
        val submitted = submitIoTask {
            try {
                val protectedPath = synchronized(stateLock) { activeInstallPath }
                val dir = File(activity.cacheDir, UPDATES_DIR_NAME)
                if (dir.isDirectory) {
                    dir.listFiles()?.forEach { file ->
                        val canonical = try {
                            file.canonicalPath
                        } catch (_: IOException) {
                            file.absolutePath
                        }
                        if (file.isFile &&
                            file.name.endsWith(".apk", ignoreCase = true) &&
                            canonical != protectedPath
                        ) {
                            file.delete()
                        }
                    }
                }
            } catch (_: SecurityException) {
            } catch (_: RuntimeException) {
            }
            deliver(result, null)
        }
        if (!submitted) {
            result.success(null)
        }
    }

    private fun handleInstallApk(call: MethodCall, result: MethodChannel.Result) {
        if (isDestroyed() || activity.isFinishing || activity.isDestroyed) {
            result.success(mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
            return
        }

        val rawPath = call.argument<String>("filePath")?.trim()
        val rawExpectedSha = call.argument<String>("expectedSha256")?.trim()?.lowercase()
        if (rawPath.isNullOrEmpty() || rawExpectedSha.isNullOrEmpty() || !SHA256_REGEX.matches(rawExpectedSha)) {
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to "Parâmetros de verificação do APK inválidos.",
                ),
            )
            return
        }

        val submitted = submitIoTask {
            var targetFile: File? = null
            var keepFile = false
            try {
                if (isDestroyed()) {
                    deliver(result, mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
                    return@submitIoTask
                }

                val updatesDir = ensureUpdatesDir().canonicalFile
                val resolvedTarget = File(rawPath).canonicalFile
                val updatesPrefix = updatesDir.path + File.separator
                if (!resolvedTarget.path.startsWith(updatesPrefix) ||
                    !resolvedTarget.name.endsWith(".apk", ignoreCase = true)
                ) {
                    deliver(
                        result,
                        mapOf(
                            "status" to "error",
                            "message" to "Caminho do APK fora do diretório privado permitido.",
                        ),
                    )
                    return@submitIoTask
                }

                targetFile = resolvedTarget
                if (!resolvedTarget.isFile) {
                    deliver(
                        result,
                        mapOf(
                            "status" to "error",
                            "message" to "Arquivo de atualização não encontrado.",
                        ),
                    )
                    return@submitIoTask
                }

                val fileSize = resolvedTarget.length()
                if (fileSize <= 0L || fileSize > MAX_APK_BYTES) {
                    deliver(
                        result,
                        mapOf(
                            "status" to "error",
                            "message" to "Tamanho do APK inválido para instalação.",
                        ),
                    )
                    return@submitIoTask
                }

                val computedSha = computeSha256Hex(resolvedTarget)
                val expectedBytes = hexToBytes(rawExpectedSha)
                val computedBytes = hexToBytes(computedSha)
                if (expectedBytes == null || computedBytes == null || !MessageDigest.isEqual(expectedBytes, computedBytes)) {
                    deliver(
                        result,
                        mapOf(
                            "status" to "sha256_mismatch",
                            "computedSha256" to computedSha,
                            "message" to "Verificação de integridade SHA-256 falhou. O arquivo foi removido.",
                        ),
                    )
                    return@submitIoTask
                }

                if (!canRequestPackageInstalls()) {
                    keepFile = true
                    synchronized(stateLock) {
                        activeInstallPath = resolvedTarget.path
                    }
                    deliver(
                        result,
                        mapOf(
                            "status" to "permission_required",
                            "computedSha256" to computedSha,
                            "message" to "Autorize a instalação de apps desconhecidos para concluir a atualização.",
                        ),
                    )
                    return@submitIoTask
                }

                val posted = synchronized(stateLock) {
                    if (destroyed) {
                        false
                    } else {
                        activeInstallPath = resolvedTarget.path
                        mainHandler.post {
                            launchSystemInstaller(resolvedTarget, computedSha, result)
                        }
                    }
                }
                if (!posted) {
                    deliver(result, mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
                    return@submitIoTask
                }
                keepFile = true
            } catch (_: InterruptedException) {
                deliver(result, mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
            } catch (_: IOException) {
                deliver(
                    result,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível verificar a integridade do APK.",
                    ),
                )
            } catch (_: SecurityException) {
                deliver(
                    result,
                    mapOf(
                        "status" to "error",
                        "message" to "Acesso negado ao arquivo de atualização.",
                    ),
                )
            } catch (_: NoSuchAlgorithmException) {
                deliver(
                    result,
                    mapOf(
                        "status" to "error",
                        "message" to "Verificador SHA-256 indisponível neste dispositivo.",
                    ),
                )
            } catch (_: RuntimeException) {
                deliver(
                    result,
                    mapOf(
                        "status" to "error",
                        "message" to "Não foi possível validar o APK para instalação.",
                    ),
                )
            } finally {
                if (!keepFile) {
                    deleteQuietly(targetFile)
                }
            }
        }
        if (!submitted) {
            result.success(mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
        }
    }

    private fun launchSystemInstaller(
        targetFile: File,
        computedSha: String,
        result: MethodChannel.Result,
    ) {
        if (isDestroyed() || activity.isFinishing || activity.isDestroyed) {
            clearActivePathIfMatches(targetFile.path)
            deleteQuietly(targetFile)
            result.success(mapOf("status" to "cancelled", "message" to "Instalação cancelada."))
            return
        }
        try {
            val authority = "${activity.packageName}$PROVIDER_SUFFIX"
            val apkUri = FileProvider.getUriForFile(activity, authority, targetFile)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, APK_MIME_TYPE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            result.success(
                mapOf(
                    "status" to "installer_launched",
                    "computedSha256" to computedSha,
                    "message" to "Integridade SHA-256 confirmada. Siga as instruções do instalador do Android.",
                ),
            )
        } catch (_: IllegalArgumentException) {
            clearActivePathIfMatches(targetFile.path)
            deleteQuietly(targetFile)
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to "Não foi possível preparar o arquivo para o instalador do Android.",
                ),
            )
        } catch (_: ActivityNotFoundException) {
            clearActivePathIfMatches(targetFile.path)
            deleteQuietly(targetFile)
            result.success(
                mapOf(
                    "status" to "unavailable",
                    "message" to "Nenhum instalador de pacotes disponível neste dispositivo.",
                ),
            )
        } catch (_: SecurityException) {
            result.success(
                mapOf(
                    "status" to "permission_required",
                    "computedSha256" to computedSha,
                    "message" to "Permissão negada para iniciar a instalação do APK.",
                ),
            )
        } catch (_: RuntimeException) {
            clearActivePathIfMatches(targetFile.path)
            deleteQuietly(targetFile)
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to "Não foi possível abrir o instalador do Android.",
                ),
            )
        }
    }

    private fun handleOpenExternalUrl(call: MethodCall, result: MethodChannel.Result) {
        if (isDestroyed() || activity.isFinishing || activity.isDestroyed) {
            result.success(false)
            return
        }
        val rawUrl = call.argument<String>("url")?.trim()
        if (rawUrl.isNullOrEmpty() || !isTrustedHttpsUrl(rawUrl)) {
            result.success(false)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(rawUrl)).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        } catch (_: SecurityException) {
            result.success(false)
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    private fun canRequestPackageInstalls(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                activity.packageManager.canRequestPackageInstalls()
            } catch (_: SecurityException) {
                false
            }
        } else {
            true
        }
    }

    private fun openInstallPermissionSettings(): Boolean {
        if (isDestroyed() || activity.isFinishing || activity.isDestroyed) {
            return false
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return true
        }
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun ensureUpdatesDir(): File {
        val dir = File(activity.cacheDir, UPDATES_DIR_NAME)
        if (!dir.exists() && !dir.mkdirs()) {
            throw IOException("Could not create private APK update directory.")
        }
        return dir
    }

    private fun computeSha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        FileInputStream(file).use { input ->
            while (true) {
                if (isDestroyed() || Thread.currentThread().isInterrupted) {
                    throw InterruptedException("SHA-256 verification cancelled.")
                }
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        val hash = digest.digest()
        val sb = StringBuilder(hash.size * 2)
        for (byte in hash) {
            val v = byte.toInt() and 0xFF
            sb.append(HEX_CHARS[v ushr 4])
            sb.append(HEX_CHARS[v and 0x0F])
        }
        return sb.toString()
    }

    private fun hexToBytes(hex: String): ByteArray? {
        if (hex.length % 2 != 0) return null
        val out = ByteArray(hex.length / 2)
        for (i in out.indices) {
            val hi = hex[i * 2].digitToIntOrNull(16) ?: return null
            val lo = hex[i * 2 + 1].digitToIntOrNull(16) ?: return null
            out[i] = ((hi shl 4) or lo).toByte()
        }
        return out
    }

    private fun isTrustedHttpsUrl(rawUrl: String): Boolean {
        if (rawUrl.contains('\\') || rawUrl.any { it.code < 0x20 || it.code == 0x7F }) {
            return false
        }
        if (ENCODED_CONTROL_REGEX.containsMatchIn(rawUrl)) {
            return false
        }
        val uri = Uri.parse(rawUrl)
        if (!uri.scheme.equals("https", ignoreCase = true)) return false
        if (!uri.userInfo.isNullOrEmpty() || uri.encodedAuthority?.contains('@') == true) return false
        if (uri.port != -1 && uri.port != 443) return false
        val encodedPath = uri.encodedPath ?: ""
        if (ENCODED_TRAVERSAL_REGEX.containsMatchIn(encodedPath)) return false
        val segments = uri.pathSegments
        if (segments.any { it == "." || it == ".." }) return false

        val host = uri.host?.lowercase() ?: return false
        return when (host) {
            GITHUB_HOST ->
                segments.size >= 3 &&
                    segments[0].equals(REPO_OWNER, ignoreCase = true) &&
                    segments[1].equals(REPO_NAME, ignoreCase = true) &&
                    segments[2].isNotEmpty()
            GITHUB_OBJECTS_HOST -> segments.isNotEmpty() && segments[0].isNotEmpty()
            else -> false
        }
    }

    private fun submitIoTask(task: () -> Unit): Boolean {
        return synchronized(stateLock) {
            if (destroyed) return@synchronized false
            try {
                ioExecutor.execute(task)
                true
            } catch (_: RejectedExecutionException) {
                false
            }
        }
    }

    private fun clearActivePathIfMatches(path: String) {
        synchronized(stateLock) {
            if (activeInstallPath == path) {
                activeInstallPath = null
            }
        }
    }

    private fun deleteQuietly(file: File?) {
        if (file == null) return
        try {
            if (file.exists()) {
                file.delete()
            }
        } catch (_: SecurityException) {
        } catch (_: RuntimeException) {
        }
    }

    private fun isDestroyed(): Boolean = synchronized(stateLock) { destroyed }

    private fun deliver(result: MethodChannel.Result, value: Any?) {
        if (isDestroyed()) return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            result.success(value)
        } else {
            mainHandler.post {
                if (!isDestroyed()) {
                    result.success(value)
                }
            }
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/apk_installer"
        private const val UPDATES_DIR_NAME = "apk_updates"
        private const val PROVIDER_SUFFIX = ".apkprovider"
        private const val APK_MIME_TYPE = "application/vnd.android.package-archive"
        private const val MAX_APK_BYTES = 180L * 1024L * 1024L
        private const val GITHUB_HOST = "github.com"
        private const val GITHUB_OBJECTS_HOST = "objects.githubusercontent.com"
        private const val REPO_OWNER = "igorgmassi"
        private const val REPO_NAME = "granapaca"
        private const val HEX_CHARS = "0123456789abcdef"
        private val SHA256_REGEX = Regex("^[0-9a-f]{64}$")
        private val ENCODED_CONTROL_REGEX = Regex("%(?:00|0d|0a)", RegexOption.IGNORE_CASE)
        private val ENCODED_TRAVERSAL_REGEX = Regex("%(?:2e|2f|5c)", RegexOption.IGNORE_CASE)
    }
}
