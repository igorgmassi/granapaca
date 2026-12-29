package io.github.igorgmassi.granapaca

import android.app.Activity
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

class NativeBiometricAuthHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { command -> mainHandler.post(command) }
    private val stateLock = Any()

    private var destroyed = false
    private var activeSessionId: Long = 0L
    private var pendingResult: MethodChannel.Result? = null
    private var activeCancellationSignal: CancellationSignal? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(isBiometricAvailable())
            "authenticate" -> handleAuthenticate(call, result)
            "cancelAuthenticate" -> {
                cancelActiveAuthentication()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onDestroy() {
        val sessionId: Long
        val signal: CancellationSignal?
        synchronized(stateLock) {
            destroyed = true
            sessionId = activeSessionId
            signal = activeCancellationSignal
            activeCancellationSignal = null
        }
        finishWith(sessionId, "cancelled")
        cancelSignalSafely(signal)
        channel.setMethodCallHandler(null)
    }

    private fun isBiometricAvailable(): Boolean {
        val isDestroyed = synchronized(stateLock) { destroyed }
        if (isDestroyed || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return false
        }
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val manager = activity.getSystemService(BiometricManager::class.java)
                    ?: return false
                manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
                    BiometricManager.BIOMETRIC_SUCCESS
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val manager = activity.getSystemService(BiometricManager::class.java)
                    ?: return false
                @Suppress("DEPRECATION")
                manager.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
            } else {
                if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)) {
                    return false
                }
                @Suppress("DEPRECATION")
                val manager = activity.getSystemService(FingerprintManager::class.java)
                    ?: return false
                @Suppress("DEPRECATION")
                manager.isHardwareDetected && manager.hasEnrolledFingerprints()
            }
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun handleAuthenticate(call: MethodCall, result: MethodChannel.Result) {
        cancelActiveAuthentication()

        val isDestroyed = synchronized(stateLock) { destroyed }
        if (isDestroyed || activity.isFinishing || activity.isDestroyed) {
            result.success("cancelled")
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || !isBiometricAvailable()) {
            result.success("unavailable")
            return
        }

        val args = call.arguments as? Map<*, *>
        val title = (args?.get("title") as? String)?.trim().takeUnless { it.isNullOrEmpty() }
            ?: "Desbloquear GranaPaCá"
        val localizedReason =
            (args?.get("localizedReason") as? String)?.trim().takeUnless { it.isNullOrEmpty() }
                ?: "Confirme sua biometria para acessar suas finanças"
        val negativeButtonText =
            (args?.get("negativeButtonText") as? String)?.trim().takeUnless { it.isNullOrEmpty() }
                ?: "Usar PIN"

        val signal = CancellationSignal()
        val sessionId: Long
        synchronized(stateLock) {
            if (destroyed) {
                result.success("cancelled")
                return
            }
            activeSessionId += 1L
            sessionId = activeSessionId
            pendingResult = result
            activeCancellationSignal = signal
        }

        try {
            val builder = BiometricPrompt.Builder(activity)
                .setTitle(title)
                .setDescription(localizedReason)
                .setNegativeButton(negativeButtonText, mainExecutor) { _, _ ->
                    finishWith(sessionId, "cancelled")
                }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            }

            val prompt = builder.build()
            prompt.authenticate(
                signal,
                mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authResult: BiometricPrompt.AuthenticationResult?,
                    ) {
                        finishWith(sessionId, "authenticated")
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        finishWith(sessionId, mapErrorCode(errorCode))
                    }

                    override fun onAuthenticationFailed() {
                    }
                },
            )
        } catch (_: SecurityException) {
            finishWith(sessionId, "unavailable")
        } catch (_: IllegalStateException) {
            finishWith(sessionId, "failed")
        } catch (_: RuntimeException) {
            finishWith(sessionId, "failed")
        }
    }

    private fun cancelActiveAuthentication() {
        val sessionId: Long
        val signal: CancellationSignal?
        synchronized(stateLock) {
            sessionId = activeSessionId
            signal = activeCancellationSignal
            activeCancellationSignal = null
        }
        finishWith(sessionId, "cancelled")
        cancelSignalSafely(signal)
    }

    private fun finishWith(sessionId: Long, status: String) {
        val result = synchronized(stateLock) {
            if (activeSessionId != sessionId) {
                return
            }
            val current = pendingResult ?: return
            pendingResult = null
            activeCancellationSignal = null
            current
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            result.success(status)
        } else {
            mainHandler.post { result.success(status) }
        }
    }

    private fun cancelSignalSafely(signal: CancellationSignal?) {
        if (signal == null) return
        try {
            signal.cancel()
        } catch (_: RuntimeException) {
        }
    }

    private fun mapErrorCode(errorCode: Int): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return "unavailable"
        }
        return when (errorCode) {
            BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
            BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
            -> "cancelled"

            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
            BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
            BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE,
            -> "unavailable"

            else -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL
                ) {
                    "unavailable"
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                    errorCode == BiometricPrompt.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED
                ) {
                    "unavailable"
                } else {
                    "failed"
                }
            }
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/biometric_auth"
    }
}
