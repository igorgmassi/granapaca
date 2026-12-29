package io.github.igorgmassi.granapaca

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class SensitiveClipboardHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setSensitiveText" -> handleSetSensitiveText(call, result)
            "clearIfMatches" -> handleClearIfMatches(call, result)
            else -> result.notImplemented()
        }
    }

    fun onDestroy() {
        channel.setMethodCallHandler(null)
    }

    private fun handleSetSensitiveText(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")
        if (text == null) {
            result.success(false)
            return
        }
        val label = call.argument<String>("label")?.takeIf { it.isNotBlank() } ?: "GranaPaCá"
        val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        if (clipboard == null) {
            result.success(false)
            return
        }
        try {
            val clip = ClipData.newPlainText(label, text)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                clip.description.extras = PersistableBundle().apply {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                }
            }
            clipboard.setPrimaryClip(clip)
            result.success(true)
        } catch (_: SecurityException) {
            result.success(false)
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    private fun handleClearIfMatches(call: MethodCall, result: MethodChannel.Result) {
        val expectedText = call.argument<String>("expectedText")
        if (expectedText == null) {
            result.success(false)
            return
        }
        val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        if (clipboard == null) {
            result.success(false)
            return
        }
        try {
            val clip = clipboard.primaryClip
            val currentText = if (clip != null && clip.itemCount > 0) {
                clip.getItemAt(0).text?.toString()
            } else {
                null
            }
            if (currentText != expectedText) {
                result.success(false)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                clipboard.clearPrimaryClip()
            } else {
                clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
            }
            result.success(true)
        } catch (_: SecurityException) {
            result.success(false)
        } catch (_: RuntimeException) {
            result.success(false)
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/sensitive_clipboard"
    }
}
