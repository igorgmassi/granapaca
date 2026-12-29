package io.github.igorgmassi.granapaca

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class NativeKeystoreHandler(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val stateLock = Any()
    private val storageDir: File
        get() = File(context.noBackupFilesDir, STORAGE_DIR_NAME)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> handleRead(call, result)
            "write" -> handleWrite(call, result)
            "delete" -> handleDelete(call, result)
            "deleteAll" -> handleDeleteAll(result)
            else -> result.notImplemented()
        }
    }

    fun onDestroy() {
        channel.setMethodCallHandler(null)
    }

    private fun sanitizeKey(rawKey: String?): String? {
        val trimmed = rawKey?.trim()
        if (trimmed.isNullOrEmpty()) return null
        return trimmed.replace(Regex("[^a-zA-Z0-9._-]"), "_")
    }

    private fun blobFileFor(sanitizedKey: String): File =
        File(storageDir, "$sanitizedKey.bin")

    private fun associatedDataFor(sanitizedKey: String): ByteArray =
        "granapaca.keystore.v1|$sanitizedKey".toByteArray(StandardCharsets.UTF_8)

    private fun loadKeyStore(): KeyStore =
        KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    private fun getExistingSecretKey(): SecretKey? {
        val keyStore = loadKeyStore()
        if (!keyStore.containsAlias(KEY_ALIAS)) return null
        return keyStore.getKey(KEY_ALIAS, null) as? SecretKey
            ?: throw IllegalStateException("Chave mestra existente no Android Keystore está inacessível.")
    }

    private fun hasExistingKeyBlobs(): Boolean {
        val dir = storageDir
        if (!dir.exists()) return false
        val entries = dir.listFiles()
            ?: throw IllegalStateException("Não foi possível listar blobs do keystore.")
        return entries.any { it.isFile && it.name.endsWith(".bin") }
    }

    private fun getOrCreateSecretKey(): SecretKey {
        getExistingSecretKey()?.let { return it }
        if (hasExistingKeyBlobs()) {
            throw IllegalStateException("Chave mestra ausente com blobs existentes no keystore.")
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun handleRead(call: MethodCall, result: MethodChannel.Result) {
        val key = sanitizeKey(call.argument<String>("key"))
        if (key == null) {
            result.error("KEYSTORE_INVALID_KEY", "Chave inválida.", null)
            return
        }
        synchronized(stateLock) {
            val file = blobFileFor(key)
            if (!file.exists()) {
                result.success(null)
                return
            }
            try {
                val secretKey = getExistingSecretKey()
                    ?: throw IllegalStateException("Chave mestra ausente no Android Keystore.")
                val envelope = file.readBytes()
                if (envelope.size < 3 || envelope[0] != ENVELOPE_VERSION) {
                    throw IllegalStateException("Envelope de chave inválido.")
                }
                val ivLength = envelope[1].toInt() and 0xFF
                val headerSize = 2 + ivLength
                if (ivLength <= 0 || envelope.size < headerSize + GCM_TAG_BYTES) {
                    throw IllegalStateException("Envelope de chave truncado.")
                }
                val iv = envelope.copyOfRange(2, headerSize)
                val ciphertext = envelope.copyOfRange(headerSize, envelope.size)
                val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
                cipher.init(
                    Cipher.DECRYPT_MODE,
                    secretKey,
                    GCMParameterSpec(GCM_TAG_BITS, iv),
                )
                cipher.updateAAD(associatedDataFor(key))
                val plaintext = cipher.doFinal(ciphertext)
                try {
                    result.success(plaintext.copyOf())
                } finally {
                    plaintext.fill(0)
                }
            } catch (_: Exception) {
                result.error(
                    "KEYSTORE_READ_FAILED",
                    "Não foi possível ler a chave no keystore seguro do Android.",
                    null,
                )
            }
        }
    }

    private fun handleWrite(call: MethodCall, result: MethodChannel.Result) {
        val key = sanitizeKey(call.argument<String>("key"))
        val data = call.argument<ByteArray>("value")
        if (key == null || data == null) {
            result.error("KEYSTORE_INVALID_ARG", "Argumentos inválidos.", null)
            return
        }
        val plaintextCopy = data.copyOf()
        synchronized(stateLock) {
            try {
                val dir = storageDir
                if (!dir.exists() && !dir.mkdirs()) {
                    throw IllegalStateException("Falha ao criar diretório seguro.")
                }
                val secretKey = getOrCreateSecretKey()
                val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
                cipher.init(Cipher.ENCRYPT_MODE, secretKey)
                cipher.updateAAD(associatedDataFor(key))
                val iv = cipher.iv
                if (iv == null || iv.isEmpty() || iv.size > 255) {
                    throw IllegalStateException("IV inválido retornado pelo keystore.")
                }
                val ciphertext = cipher.doFinal(plaintextCopy)
                val envelope = ByteArray(2 + iv.size + ciphertext.size)
                envelope[0] = ENVELOPE_VERSION
                envelope[1] = iv.size.toByte()
                System.arraycopy(iv, 0, envelope, 2, iv.size)
                System.arraycopy(ciphertext, 0, envelope, 2 + iv.size, ciphertext.size)

                val target = blobFileFor(key)
                val tmp = File(dir, "$key.bin.tmp")
                var renamed = false
                try {
                    FileOutputStream(tmp).use { fos ->
                        fos.write(envelope)
                        fos.flush()
                        fos.fd.sync()
                    }
                    if (!tmp.renameTo(target)) {
                        throw IllegalStateException("Falha ao concluir gravação atômica da chave.")
                    }
                    renamed = true
                } finally {
                    envelope.fill(0)
                    if (!renamed && tmp.exists()) {
                        tmp.delete()
                    }
                }
                result.success(null)
            } catch (_: Exception) {
                result.error(
                    "KEYSTORE_WRITE_FAILED",
                    "Não foi possível gravar a chave no keystore seguro do Android.",
                    null,
                )
            } finally {
                plaintextCopy.fill(0)
            }
        }
    }

    private fun handleDelete(call: MethodCall, result: MethodChannel.Result) {
        val key = sanitizeKey(call.argument<String>("key"))
        if (key == null) {
            result.error("KEYSTORE_INVALID_KEY", "Chave inválida.", null)
            return
        }
        synchronized(stateLock) {
            try {
                val target = blobFileFor(key)
                if (target.exists() && !target.delete()) {
                    throw IllegalStateException("Não foi possível remover o arquivo de chave.")
                }
                result.success(null)
            } catch (_: Exception) {
                result.error(
                    "KEYSTORE_DELETE_FAILED",
                    "Não foi possível remover a chave no keystore seguro do Android.",
                    null,
                )
            }
        }
    }

    private fun handleDeleteAll(result: MethodChannel.Result) {
        synchronized(stateLock) {
            try {
                val dir = storageDir
                if (dir.exists()) {
                    val entries = dir.listFiles()
                        ?: throw IllegalStateException("Não foi possível listar o keystore.")
                    for (child in entries) {
                        if (child.isFile && !child.delete()) {
                            throw IllegalStateException("Não foi possível remover um arquivo do keystore.")
                        }
                    }
                }
                result.success(null)
            } catch (_: Exception) {
                result.error(
                    "KEYSTORE_DELETE_FAILED",
                    "Não foi possível limpar o keystore seguro do Android.",
                    null,
                )
            }
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/secure_keystore"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "io.github.igorgmassi.granapaca.dek_wrapper.v1"
        private const val STORAGE_DIR_NAME = "granapaca_keystore"
        private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
        private const val ENVELOPE_VERSION: Byte = 1
        private const val GCM_TAG_BITS = 128
        private const val GCM_TAG_BYTES = 16
    }
}
