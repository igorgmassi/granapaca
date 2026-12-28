package io.github.igorgmassi.granapaca

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.graphics.drawable.GradientDrawable
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Size
import android.util.TypedValue
import android.view.Gravity
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.NotFoundException
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.EnumMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

class NfceQrScannerHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val stateLock = Any()
    private val frameLock = Any()
    private val qrReader = QRCodeReader()
    private val decodeHints = EnumMap<DecodeHintType, Any>(DecodeHintType::class.java).apply {
        put(DecodeHintType.TRY_HARDER, true)
        put(DecodeHintType.CHARACTER_SET, "UTF-8")
    }
    private val decoding = AtomicBoolean(false)

    @Volatile
    private var activeSessionId: Long = 0L

    @Volatile
    private var scanCompleted = true

    private var pendingResult: MethodChannel.Result? = null
    private var pendingConfig: ScanConfig? = null
    private var awaitingPermission = false
    private var dialog: Dialog? = null
    private var textureView: TextureView? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null
    private var backgroundThread: HandlerThread? = null
    private var backgroundHandler: Handler? = null
    private var previewSurface: Surface? = null
    private var chosenCameraId: String? = null
    private var sensorOrientation: Int = 90
    private var lensFacing: Int = CameraCharacteristics.LENS_FACING_BACK
    private var previewSize: Size = Size(1280, 720)
    private var analysisSize: Size = Size(1280, 720)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scanQrCode" -> handleScanRequest(call, result)
            "cancelScan" -> {
                cancelActiveScan()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CAMERA_PERMISSION) {
            return false
        }
        val sessionId: Long
        val config: ScanConfig?
        synchronized(stateLock) {
            awaitingPermission = false
            if (pendingResult == null || scanCompleted) {
                return true
            }
            sessionId = activeSessionId
            config = pendingConfig
        }
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            showScannerDialog(sessionId, config ?: ScanConfig.fromArguments(null))
        } else {
            val permanentlyDenied = !activity.shouldShowRequestPermissionRationale(
                Manifest.permission.CAMERA,
            )
            val message = if (permanentlyDenied) {
                "Permissão de câmera negada. Libere o acesso à câmera nas " +
                    "configurações do app ou cole o link manualmente."
            } else {
                "Permissão de câmera negada. Você ainda pode colar o link " +
                    "ou XML da nota no campo acima."
            }
            finishWith(sessionId, mapOf("status" to "permission_denied", "message" to message))
        }
        return true
    }

    fun onPause() {
        val shouldCancel = synchronized(stateLock) {
            !awaitingPermission && (pendingResult != null || dialog != null || cameraDevice != null)
        }
        if (shouldCancel) {
            cancelActiveScan()
        }
    }

    fun onDestroy() {
        cancelActiveScan()
        channel.setMethodCallHandler(null)
    }

    fun cancelActiveScan() {
        val currentSessionId = synchronized(stateLock) { activeSessionId }
        val hasPending = synchronized(stateLock) { pendingResult != null }
        if (hasPending) {
            finishWith(currentSessionId, mapOf("status" to "cancelled"))
        } else {
            cleanupOnMainThread(invalidateSession = true)
        }
    }

    private fun handleScanRequest(call: MethodCall, result: MethodChannel.Result) {
        cancelActiveScan()

        val cameraInfo = resolveCameraInfo()
        if (cameraInfo == null) {
            result.success(
                mapOf(
                    "status" to "unsupported",
                    "message" to "Nenhuma câmera disponível neste dispositivo. " +
                        "Aponte a câmera do celular para o QR Code da nota, " +
                        "copie o link e cole no campo acima.",
                ),
            )
            return
        }

        val config = ScanConfig.fromArguments(call.arguments as? Map<*, *>)
        val sessionId: Long
        synchronized(stateLock) {
            activeSessionId += 1L
            sessionId = activeSessionId
            pendingResult = result
            pendingConfig = config
            chosenCameraId = cameraInfo.cameraId
            sensorOrientation = cameraInfo.sensorOrientation
            lensFacing = cameraInfo.lensFacing
            scanCompleted = false
        }

        val hasPermission = activity.checkSelfPermission(Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        if (hasPermission) {
            showScannerDialog(sessionId, config)
        } else {
            synchronized(stateLock) {
                awaitingPermission = true
            }
            activity.requestPermissions(
                arrayOf(Manifest.permission.CAMERA),
                REQUEST_CAMERA_PERMISSION,
            )
        }
    }

    private fun resolveCameraInfo(): CameraInfo? {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
            return null
        }
        return try {
            val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            var fallback: CameraInfo? = null
            for (id in manager.cameraIdList) {
                val characteristics = manager.getCameraCharacteristics(id)
                val facing = characteristics.get(CameraCharacteristics.LENS_FACING)
                    ?: CameraCharacteristics.LENS_FACING_BACK
                val orientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
                val info = CameraInfo(id, orientation, facing)
                if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                    return info
                }
                if (fallback == null) {
                    fallback = info
                }
            }
            fallback
        } catch (_: CameraAccessException) {
            null
        } catch (_: RuntimeException) {
            null
        }
    }

    private fun isSessionActive(sessionId: Long): Boolean = synchronized(stateLock) {
        activeSessionId == sessionId && !scanCompleted && pendingResult != null
    }

    private fun showScannerDialog(sessionId: Long, config: ScanConfig) {
        if (activity.isFinishing || activity.isDestroyed) {
            finishWith(sessionId, mapOf("status" to "cancelled"))
            return
        }
        if (!isSessionActive(sessionId)) {
            return
        }

        cleanupOnMainThread(invalidateSession = false)
        startBackgroundThread()

        val root = FrameLayout(activity).apply {
            setBackgroundColor(Color.BLACK)
            fitsSystemWindows = true
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }

        val preview = TextureView(activity).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            contentDescription = "Prévia da câmera para leitura de QR Code"
        }
        synchronized(stateLock) {
            textureView = preview
        }
        root.addView(preview)

        val reticleSize = dp(240)
        val reticle = View(activity).apply {
            layoutParams = FrameLayout.LayoutParams(reticleSize, reticleSize, Gravity.CENTER)
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(20).toFloat()
                setColor(Color.TRANSPARENT)
                setStroke(dp(3), config.frameColor)
            }
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        root.addView(reticle)

        val controls = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(config.surfaceColor)
            setPadding(dp(20), dp(16), dp(20), dp(20))
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        val hintView = TextView(activity).apply {
            text = config.hint
            setTextColor(config.onSurfaceColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            gravity = Gravity.CENTER
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(12)
            }
        }
        controls.addView(hintView)

        val cancelButton = Button(activity).apply {
            text = config.cancelLabel
            contentDescription = config.cancelLabel
            isAllCaps = false
            setTextColor(config.onAccentColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            minHeight = dp(48)
            minimumHeight = dp(48)
            setPadding(dp(24), dp(12), dp(24), dp(12))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(999).toFloat()
                setColor(config.accentColor)
            }
            setOnClickListener {
                finishWith(sessionId, mapOf("status" to "cancelled"))
            }
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        controls.addView(cancelButton)
        root.addView(controls)

        val scannerDialog = Dialog(activity, android.R.style.Theme_Black_NoTitleBar_Fullscreen).apply {
            requestWindowFeature(Window.FEATURE_NO_TITLE)
            setContentView(root)
            setCancelable(true)
            setOnCancelListener {
                finishWith(sessionId, mapOf("status" to "cancelled"))
            }
            window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            window?.setLayout(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        synchronized(stateLock) {
            dialog = scannerDialog
        }

        preview.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                if (!isSessionActive(sessionId)) {
                    return
                }
                openCamera(sessionId, surface, width, height)
            }

            override fun onSurfaceTextureSizeChanged(
                surface: SurfaceTexture,
                width: Int,
                height: Int,
            ) {
                if (!isSessionActive(sessionId)) {
                    return
                }
                configureTransform(preview, width, height)
            }

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean = true

            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit
        }

        scannerDialog.show()
        if (preview.isAvailable && isSessionActive(sessionId)) {
            preview.surfaceTexture?.let {
                openCamera(sessionId, it, preview.width, preview.height)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun openCamera(
        sessionId: Long,
        surfaceTexture: SurfaceTexture,
        viewWidth: Int,
        viewHeight: Int,
    ) {
        if (!isSessionActive(sessionId)) {
            return
        }
        val cameraId = synchronized(stateLock) { chosenCameraId } ?: run {
            finishWith(sessionId, mapOf("status" to "unsupported"))
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            finishWith(
                sessionId,
                mapOf(
                    "status" to "permission_denied",
                    "message" to "Permissão de câmera negada. Libere o acesso nas configurações do app.",
                ),
            )
            return
        }

        val handler = synchronized(stateLock) { backgroundHandler } ?: return

        try {
            val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val characteristics = manager.getCameraCharacteristics(cameraId)
            val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            if (map != null) {
                val surfaceSizes = map.getOutputSizes(SurfaceTexture::class.java)
                val yuvSizes = map.getOutputSizes(ImageFormat.YUV_420_888)
                synchronized(stateLock) {
                    previewSize = chooseOptimalSize(surfaceSizes, 1280, 720)
                    analysisSize = chooseOptimalSize(yuvSizes, 1280, 720)
                }
            }
            val currentPreviewSize = synchronized(stateLock) { previewSize }
            val currentAnalysisSize = synchronized(stateLock) { analysisSize }
            surfaceTexture.setDefaultBufferSize(currentPreviewSize.width, currentPreviewSize.height)
            synchronized(stateLock) { textureView }?.let { configureTransform(it, viewWidth, viewHeight) }

            val reader = ImageReader.newInstance(
                currentAnalysisSize.width,
                currentAnalysisSize.height,
                ImageFormat.YUV_420_888,
                2,
            )
            reader.setOnImageAvailableListener({ availableReader ->
                val image = try {
                    availableReader.acquireLatestImage()
                } catch (_: IllegalStateException) {
                    null
                } ?: return@setOnImageAvailableListener
                processFrame(sessionId, image)
            }, handler)

            synchronized(stateLock) {
                if (activeSessionId != sessionId || scanCompleted) {
                    reader.setOnImageAvailableListener(null, null)
                    reader.close()
                    return
                }
                imageReader = reader
            }

            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        val accepted = synchronized(stateLock) {
                            if (activeSessionId != sessionId || scanCompleted || pendingResult == null) {
                                false
                            } else {
                                cameraDevice = camera
                                true
                            }
                        }
                        if (!accepted) {
                            camera.close()
                            return
                        }
                        createCaptureSession(sessionId, camera, surfaceTexture, reader)
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        val shouldFinish = synchronized(stateLock) {
                            if (cameraDevice === camera) {
                                cameraDevice = null
                            }
                            activeSessionId == sessionId && !scanCompleted
                        }
                        if (shouldFinish) {
                            finishWith(
                                sessionId,
                                mapOf(
                                    "status" to "error",
                                    "message" to "A câmera foi desconectada. Cole o link ou XML no campo acima.",
                                ),
                            )
                        }
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        val shouldFinish = synchronized(stateLock) {
                            if (cameraDevice === camera) {
                                cameraDevice = null
                            }
                            activeSessionId == sessionId && !scanCompleted
                        }
                        if (shouldFinish) {
                            finishWith(
                                sessionId,
                                mapOf(
                                    "status" to "error",
                                    "message" to "Não foi possível abrir a câmera para leitura do QR Code.",
                                ),
                            )
                        }
                    }
                },
                handler,
            )
        } catch (_: SecurityException) {
            finishWith(
                sessionId,
                mapOf(
                    "status" to "permission_denied",
                    "message" to "Permissão de câmera negada. Libere o acesso nas configurações do app.",
                ),
            )
        } catch (_: CameraAccessException) {
            finishWith(
                sessionId,
                mapOf(
                    "status" to "error",
                    "message" to "Não foi possível acessar a câmera deste aparelho.",
                ),
            )
        } catch (_: IllegalArgumentException) {
            finishWith(
                sessionId,
                mapOf(
                    "status" to "unsupported",
                    "message" to "Câmera indisponível neste dispositivo.",
                ),
            )
        }
    }

    private fun createCaptureSession(
        sessionId: Long,
        camera: CameraDevice,
        surfaceTexture: SurfaceTexture,
        reader: ImageReader,
    ) {
        val surface: Surface
        val handler: Handler
        synchronized(stateLock) {
            if (activeSessionId != sessionId || scanCompleted || cameraDevice !== camera) {
                return
            }
            val currentHandler = backgroundHandler ?: return
            surface = Surface(surfaceTexture)
            previewSurface = surface
            handler = currentHandler
        }

        try {
            val targets = listOf(surface, reader.surface)
            val callback = object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    val accepted = synchronized(stateLock) {
                        if (activeSessionId != sessionId || scanCompleted || cameraDevice !== camera) {
                            false
                        } else {
                            captureSession = session
                            true
                        }
                    }
                    if (!accepted) {
                        session.close()
                        return
                    }
                    try {
                        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                            addTarget(surface)
                            addTarget(reader.surface)
                            set(
                                CaptureRequest.CONTROL_AF_MODE,
                                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                            )
                        }
                        session.setRepeatingRequest(request.build(), null, handler)
                    } catch (_: CameraAccessException) {
                        finishWith(
                            sessionId,
                            mapOf(
                                "status" to "error",
                                "message" to "Não foi possível iniciar o preview da câmera.",
                            ),
                        )
                    } catch (_: IllegalStateException) {
                        finishWith(sessionId, mapOf("status" to "cancelled"))
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    session.close()
                    finishWith(
                        sessionId,
                        mapOf(
                            "status" to "error",
                            "message" to "Falha ao configurar a câmera para leitura de QR Code.",
                        ),
                    )
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val outputs = targets.map {
                    android.hardware.camera2.params.OutputConfiguration(it)
                }
                val executor = java.util.concurrent.Executor { command ->
                    synchronized(stateLock) { backgroundHandler }?.post(command)
                }
                val sessionConfig = android.hardware.camera2.params.SessionConfiguration(
                    android.hardware.camera2.params.SessionConfiguration.SESSION_REGULAR,
                    outputs,
                    executor,
                    callback,
                )
                camera.createCaptureSession(sessionConfig)
            } else {
                @Suppress("DEPRECATION")
                camera.createCaptureSession(targets, callback, handler)
            }
        } catch (_: CameraAccessException) {
            finishWith(
                sessionId,
                mapOf(
                    "status" to "error",
                    "message" to "Não foi possível criar a sessão da câmera.",
                ),
            )
        } catch (_: IllegalStateException) {
            finishWith(sessionId, mapOf("status" to "cancelled"))
        }
    }

    private fun processFrame(sessionId: Long, image: Image) {
        if (!decoding.compareAndSet(false, true)) {
            try {
                image.close()
            } catch (_: IllegalStateException) {
            }
            return
        }
        try {
            val luminance: ByteArray
            val width: Int
            val height: Int
            synchronized(frameLock) {
                if (activeSessionId != sessionId || scanCompleted) {
                    return
                }
                val plane = image.planes.firstOrNull() ?: return
                width = image.width
                height = image.height
                val buffer = plane.buffer
                val rowStride = plane.rowStride
                val pixelStride = plane.pixelStride

                luminance = ByteArray(width * height)
                if (rowStride == width && pixelStride == 1) {
                    buffer.rewind()
                    buffer.get(luminance, 0, luminance.size)
                } else {
                    val rowData = ByteArray(rowStride)
                    var destOffset = 0
                    for (row in 0 until height) {
                        val rowStart = row * rowStride
                        buffer.position(rowStart)
                        val remaining = buffer.remaining()
                        if (remaining <= 0) break
                        val toRead = minOf(rowStride, remaining)
                        buffer.get(rowData, 0, toRead)
                        var col = 0
                        while (col < width) {
                            val srcIndex = col * pixelStride
                            luminance[destOffset + col] =
                                if (srcIndex < toRead) rowData[srcIndex] else 0
                            col++
                        }
                        destOffset += width
                    }
                }
            }

            if (activeSessionId != sessionId || scanCompleted) {
                return
            }

            val source = PlanarYUVLuminanceSource(
                luminance,
                width,
                height,
                0,
                0,
                width,
                height,
                false,
            )
            val bitmap = BinaryBitmap(HybridBinarizer(source))
            val decoded = try {
                qrReader.decode(bitmap, decodeHints)
            } catch (_: NotFoundException) {
                null
            } finally {
                qrReader.reset()
            }

            val text = decoded?.text?.trim()
            if (!text.isNullOrEmpty() && isSessionActive(sessionId)) {
                finishWith(sessionId, mapOf("status" to "scanned", "rawValue" to text))
            }
        } catch (_: RuntimeException) {
            return
        } finally {
            try {
                image.close()
            } catch (_: IllegalStateException) {
            }
            decoding.set(false)
        }
    }

    private fun configureTransform(view: TextureView, viewWidth: Int, viewHeight: Int) {
        if (viewWidth <= 0 || viewHeight <= 0) return
        val bufferSize = synchronized(stateLock) { previewSize }
        val sensorDeg = synchronized(stateLock) { sensorOrientation }
        val facing = synchronized(stateLock) { lensFacing }

        val displayRotation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display?.rotation ?: Surface.ROTATION_0
        } else {
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay.rotation
        }
        val displayDegrees = when (displayRotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }

        val relativeRotation = if (facing == CameraCharacteristics.LENS_FACING_FRONT) {
            (sensorDeg + displayDegrees) % 360
        } else {
            (sensorDeg - displayDegrees + 360) % 360
        }

        val isRotated = relativeRotation == 90 || relativeRotation == 270
        val contentWidth = (if (isRotated) bufferSize.height else bufferSize.width).toFloat()
        val contentHeight = (if (isRotated) bufferSize.width else bufferSize.height).toFloat()

        val matrix = Matrix()
        val centerX = viewWidth / 2f
        val centerY = viewHeight / 2f
        val viewRect = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
        val bufferRect = RectF(0f, 0f, bufferSize.height.toFloat(), bufferSize.width.toFloat())

        if (Surface.ROTATION_90 == displayRotation || Surface.ROTATION_270 == displayRotation) {
            bufferRect.offset(centerX - bufferRect.centerX(), centerY - bufferRect.centerY())
            matrix.setRectToRect(viewRect, bufferRect, Matrix.ScaleToFit.FILL)
            val scale = maxOf(
                viewHeight.toFloat() / bufferSize.height.toFloat(),
                viewWidth.toFloat() / bufferSize.width.toFloat(),
            )
            matrix.postScale(scale, scale, centerX, centerY)
            matrix.postRotate((90 * (displayRotation - 2)).toFloat(), centerX, centerY)
        } else {
            val scaleX = viewWidth / contentWidth
            val scaleY = viewHeight / contentHeight
            val scale = maxOf(scaleX, scaleY)
            val scaledContentW = contentWidth * scale
            val scaledContentH = contentHeight * scale
            matrix.setScale(scaledContentW / viewWidth, scaledContentH / viewHeight, centerX, centerY)
            if (Surface.ROTATION_180 == displayRotation) {
                matrix.postRotate(180f, centerX, centerY)
            }
        }
        view.setTransform(matrix)
    }

    private fun chooseOptimalSize(sizes: Array<Size>?, targetW: Int, targetH: Int): Size {
        if (sizes.isNullOrEmpty()) return Size(targetW, targetH)
        val candidates = sizes.filter { it.width in 480..1920 && it.height in 360..1440 }
        val pool = if (candidates.isNotEmpty()) candidates else sizes.toList()
        return pool.minByOrNull { abs(it.width * it.height - targetW * targetH) }
            ?: Size(targetW, targetH)
    }

    private fun finishWith(sessionId: Long, payload: Map<String, Any?>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            finishOnMainThread(sessionId, payload)
        } else {
            mainHandler.post { finishOnMainThread(sessionId, payload) }
        }
    }

    private fun finishOnMainThread(sessionId: Long, payload: Map<String, Any?>) {
        val result: MethodChannel.Result?
        synchronized(stateLock) {
            if (activeSessionId != sessionId || scanCompleted) {
                return
            }
            scanCompleted = true
            awaitingPermission = false
            result = pendingResult
            pendingResult = null
            pendingConfig = null
        }
        cleanupOnMainThread(invalidateSession = true)
        result?.success(payload)
    }

    private fun cleanupOnMainThread(invalidateSession: Boolean) {
        val activeSession: CameraCaptureSession?
        val activeCamera: CameraDevice?
        val activeReader: ImageReader?
        val activeSurface: Surface?
        val activeTexture: TextureView?
        val activeDialog: Dialog?
        val threadToStop: HandlerThread?

        synchronized(stateLock) {
            if (invalidateSession) {
                activeSessionId += 1L
                scanCompleted = true
            }
            activeSession = captureSession
            captureSession = null
            activeCamera = cameraDevice
            cameraDevice = null
            activeReader = imageReader
            imageReader = null
            activeSurface = previewSurface
            previewSurface = null
            activeTexture = textureView
            textureView = null
            activeDialog = dialog
            dialog = null
            threadToStop = backgroundThread
            backgroundThread = null
            backgroundHandler = null
        }

        try {
            activeSession?.stopRepeating()
        } catch (_: Exception) {
        }
        try {
            activeSession?.close()
        } catch (_: Exception) {
        }

        try {
            activeCamera?.close()
        } catch (_: Exception) {
        }

        synchronized(frameLock) {
            try {
                activeReader?.setOnImageAvailableListener(null, null)
                activeReader?.close()
            } catch (_: Exception) {
            }
        }

        try {
            activeSurface?.release()
        } catch (_: Exception) {
        }

        activeTexture?.surfaceTextureListener = null

        try {
            if (activeDialog?.isShowing == true) {
                activeDialog.dismiss()
            }
        } catch (_: Exception) {
        }

        if (threadToStop != null) {
            threadToStop.quitSafely()
            try {
                threadToStop.join(500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
    }

    private fun startBackgroundThread() {
        synchronized(stateLock) {
            if (backgroundThread != null) return
            val thread = HandlerThread("granapaca-qr-scanner").apply { start() }
            backgroundThread = thread
            backgroundHandler = Handler(thread.looper)
        }
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            activity.resources.displayMetrics,
        ).toInt()

    private data class CameraInfo(
        val cameraId: String,
        val sensorOrientation: Int,
        val lensFacing: Int,
    )

    private data class ScanConfig(
        val hint: String,
        val cancelLabel: String,
        val surfaceColor: Int,
        val onSurfaceColor: Int,
        val accentColor: Int,
        val onAccentColor: Int,
        val frameColor: Int,
    ) {
        companion object {
            fun fromArguments(args: Map<*, *>?): ScanConfig {
                fun colorArg(key: String, fallback: Int): Int {
                    val value = args?.get(key)
                    return if (value is Number) value.toLong().toInt() else fallback
                }

                return ScanConfig(
                    hint = (args?.get("hint") as? String)?.takeIf { it.isNotBlank() }
                        ?: "Aponte a câmera para o QR Code no rodapé da NFC-e",
                    cancelLabel = (args?.get("cancelLabel") as? String)?.takeIf { it.isNotBlank() }
                        ?: "Cancelar",
                    surfaceColor = colorArg("surfaceColor", Color.parseColor("#181412")),
                    onSurfaceColor = colorArg("onSurfaceColor", Color.WHITE),
                    accentColor = colorArg("accentColor", Color.parseColor("#E84E10")),
                    onAccentColor = colorArg("onAccentColor", Color.WHITE),
                    frameColor = colorArg("frameColor", Color.parseColor("#FF7C38")),
                )
            }
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/nfce_qr_scanner"
        private const val REQUEST_CAMERA_PERMISSION = 4187
    }
}
