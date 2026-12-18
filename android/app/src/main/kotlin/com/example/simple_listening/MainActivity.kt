package com.example.simple_listening

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "AudioLive"
        private const val METHOD_CHANNEL = "audio_capture"
        private const val EVENT_CHANNEL = "audio_capture/events"
        private const val REQUEST_AUDIO_PERMISSIONS = 1001
        private const val REQUEST_MEDIA_PROJECTION = 1002
    }

    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null
    private var isCapturing = false
    private var eventSink: EventChannel.EventSink? = null

    // 麦克风独立 AudioRecord
    private var micAudioRecord: AudioRecord? = null
    private var micThread: Thread? = null
    @Volatile private var micCapturing = false
    private var micEventSink: EventChannel.EventSink? = null

    private var mediaProjection: MediaProjection? = null
    private var mediaProjectionManager: MediaProjectionManager? = null

    private var captureSampleRate = 44100
    private var captureChannels = 2
    private var captureBitsPerSample = 16
    private var audioRecordBufferSize = 8192

    // captureSource: "system_playback" = 设备正在播放的声音 ✅
    //                "none" = 未启动
    // 不再返回 "microphone"
    private var captureSource = "none"

    private var pendingStartAfterProjection = false
    private var pendingStartAfterPermission = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startCapture" -> {
                        val args = call.arguments as? Map<String, Any>
                        captureSampleRate = (args?.get("sampleRate") as? Int) ?: 44100
                        captureChannels = (args?.get("channels") as? Int) ?: 2
                        captureBitsPerSample = (args?.get("bitsPerSample") as? Int) ?: 16
                        handleStartCapture(result)
                    }
                    "stopCapture" -> handleStopCapture(result)
                    "checkPermissions" -> result.success(checkAllPermissions())
                    "requestAudioPermission" -> handleRequestAudioPermission(result)
                    else -> result.notImplemented()
                }
            }

        // ---- 麦克风捕获（独立 MethodChannel + EventChannel）----
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mic_capture")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startMicCapture" -> startMicAudioRecord(result)
                    "stopMicCapture" -> stopMicAudioRecord(result)
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "mic_capture/events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    micEventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    micEventSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    private fun checkAllPermissions(): Map<String, Boolean> {
        return mapOf(
            "RECORD_AUDIO" to (ContextCompat.checkSelfPermission(
                this, Manifest.permission.RECORD_AUDIO
            ) == PackageManager.PERMISSION_GRANTED),
            "INTERNET" to (ContextCompat.checkSelfPermission(
                this, Manifest.permission.INTERNET
            ) == PackageManager.PERMISSION_GRANTED),
        )
    }

    /**
     * 应用进入时提前申请 RECORD_AUDIO 权限。
     * 该权限是 Android AudioPlaybackCapture 捕获系统播放声和麦克风录音共同需要的，
     * 这里只申请权限，不会启动任何 AudioRecord。
     */
    private fun handleRequestAudioPermission(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(
                this, Manifest.permission.RECORD_AUDIO
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            REQUEST_AUDIO_PERMISSIONS
        )
        result.success(false)
    }

    // ================================================================
    // 启动捕获 —— 只捕获系统播放声
    // ================================================================

    private fun handleStartCapture(result: MethodChannel.Result) {
        if (isCapturing) {
            result.success(true)
            return
        }

        // Android 11+ (API 30): MediaProjection + AudioPlaybackCapture
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            handleStartPlaybackCapture(result)
            return
        }

        // Android 10 及以下: 无法捕获系统播放声
        Log.e(TAG, "当前设备 API ${Build.VERSION.SDK_INT} 不支持捕获系统播放声")
        sendCaptureError("此 Android 版本 (API ${Build.VERSION.SDK_INT}) 无法捕获系统播放声音")
        result.success(false)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun handleStartPlaybackCapture(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(
                this, Manifest.permission.RECORD_AUDIO
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            // AudioPlaybackCapture 需要 RECORD_AUDIO 权限，但这里只捕获系统播放声，
            // 不会启动麦克风；授权后自动继续 MediaProjection 流程，无需再次点击“开启直播”
            pendingStartAfterPermission = true
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.RECORD_AUDIO),
                REQUEST_AUDIO_PERMISSIONS
            )
            result.success(false)
            return
        }

        result.success(startProjectionOrPlaybackCapture())
    }

    /**
     * 启动系统播放声捕获：
     *  - 已有 MediaProjection token → 确保前台服务就绪后直接启动 AudioRecord
     *  - 否则先请求 MediaProjection 授权；用户同意后再启动 mediaProjection 前台服务
     *
     * 注意：Android 14 要求 mediaProjection 类型前台服务必须在用户授权后启动，
     * 否则 startForeground() 会因缺少 PROJECT_MEDIA 授权而失败，导致首次开启直播失败。
     */
    @RequiresApi(Build.VERSION_CODES.R)
    private fun startProjectionOrPlaybackCapture(): Boolean {
        if (mediaProjection != null) {
            startForegroundServiceThen { tryStartPlaybackCaptureInternal() }
            return false
        }

        // 发起 MediaProjection 系统弹窗（此时先不启动 mediaProjection 前台服务）
        mediaProjectionManager = getSystemService(
            Context.MEDIA_PROJECTION_SERVICE
        ) as MediaProjectionManager
        val intent = mediaProjectionManager?.createScreenCaptureIntent()
        if (intent == null) {
            sendCaptureError("无法创建系统音频捕获授权请求")
            return false
        }
        pendingStartAfterProjection = true
        startActivityForResult(intent, REQUEST_MEDIA_PROJECTION)
        return false
    }

    /**
     * 启动 mediaProjection 前台服务，并等待 startForeground() 完成后再执行 action。
     * Android 14 要求调用 getMediaProjection() 前，mediaProjection 前台服务必须已经在前台。
     */
    private fun startForegroundServiceThen(action: () -> Unit) {
        Log.d(TAG, "启动 mediaProjection 前台服务并等待就绪")
        AudioCaptureService.start(this)
        val handler = Handler(Looper.getMainLooper())
        val deadline = System.currentTimeMillis() + 5000
        val check = object : Runnable {
            override fun run() {
                if (AudioCaptureService.isForeground) {
                    Log.d(TAG, "mediaProjection 前台服务已就绪")
                    action()
                } else if (System.currentTimeMillis() >= deadline) {
                    Log.e(TAG, "mediaProjection 前台服务启动超时")
                    sendCaptureError("音频捕获服务启动失败")
                } else {
                    handler.postDelayed(this, 20)
                }
            }
        }
        handler.post(check)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_MEDIA_PROJECTION) {
            if (resultCode == Activity.RESULT_OK && data != null) {
                val grantedResultCode = resultCode
                val grantedData = data
                // 用户已授权 MediaProjection：此时才能启动 mediaProjection 前台服务，
                // 等服务进入前台后再调用 getMediaProjection()
                startForegroundServiceThen {
                    val mp = try {
                        mediaProjectionManager?.getMediaProjection(
                            grantedResultCode, grantedData
                        )
                    } catch (e: Exception) {
                        Log.e(TAG, "getMediaProjection 失败", e)
                        null
                    }
                    if (mp != null) {
                        mediaProjection = mp
                        Log.d(TAG, "MediaProjection 授权成功")
                        mp.registerCallback(object : MediaProjection.Callback() {
                            override fun onStop() {
                                Log.d(TAG, "MediaProjection 已停止")
                                mediaProjection = null
                                isCapturing = false
                                captureSource = "none"
                                AudioCaptureService.stop(this@MainActivity)
                            }
                        }, null)

                        if (pendingStartAfterProjection) {
                            pendingStartAfterProjection = false
                            Thread { tryStartPlaybackCaptureInternal() }.start()
                        }
                    } else {
                        pendingStartAfterProjection = false
                        AudioCaptureService.stop(this)
                        Log.e(TAG, "MediaProjection token 无效")
                        sendCaptureError("MediaProjection 创建失败")
                    }
                }
            } else {
                val wasPending = pendingStartAfterProjection
                pendingStartAfterProjection = false
                AudioCaptureService.stop(this)
                Log.w(TAG, "用户拒绝 MediaProjection 授权")
                if (wasPending) {
                    sendCaptureError("需要您在系统弹窗中点击「允许」才能捕获系统播放声音")
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun tryStartPlaybackCaptureInternal(): Boolean {
        try {
            val channelConfig = if (captureChannels == 2)
                AudioFormat.CHANNEL_IN_STEREO else AudioFormat.CHANNEL_IN_MONO
            val audioFormat = AudioFormat.ENCODING_PCM_16BIT

            val minBuf = AudioRecord.getMinBufferSize(captureSampleRate, channelConfig, audioFormat)
            if (minBuf == AudioRecord.ERROR || minBuf == AudioRecord.ERROR_BAD_VALUE) {
                sendCaptureError("AudioRecord 缓冲区参数错误")
                return false
            }
            audioRecordBufferSize = (minBuf * 4).coerceAtLeast(8192)

            val playbackConfig = AudioPlaybackCaptureConfiguration.Builder(mediaProjection!!)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_ALARM)
                .addMatchingUsage(AudioAttributes.USAGE_NOTIFICATION)
                .build()

            // Android 12+ (API 31): AudioRecord.Builder + 只设 playbackCaptureConfig
            // ❌ 禁止同时 setAudioSource() 和 setAudioPlaybackCaptureConfig()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioRecord = AudioRecord.Builder()
                    .setAudioFormat(AudioFormat.Builder()
                        .setSampleRate(captureSampleRate)
                        .setChannelMask(channelConfig)
                        .setEncoding(audioFormat)
                        .build())
                    .setBufferSizeInBytes(audioRecordBufferSize)
                    .setAudioPlaybackCaptureConfig(playbackConfig)
                    .build()
            } else {
                // Android 11 (API 30): 旧构造 + REMOTE_SUBMIX
                audioRecord = AudioRecord(
                    MediaRecorder.AudioSource.REMOTE_SUBMIX,
                    captureSampleRate, channelConfig, audioFormat, audioRecordBufferSize
                )
            }

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                sendCaptureError("AudioPlaybackCapture 初始化失败")
                audioRecord?.release()
                audioRecord = null
                return false
            }

            audioRecord?.startRecording()
            isCapturing = true
            captureSource = "system_playback"

            captureThread = Thread { readAudioData() }
            captureThread?.name = "PlaybackCaptureThread"
            captureThread?.start()

            Log.d(TAG, "系统播放声捕获已启动: ${captureSampleRate}Hz, ${captureChannels}ch")
            notifyCaptureStarted()
            return true

        } catch (e: Exception) {
            Log.e(TAG, "tryStartPlaybackCaptureInternal 异常", e)
            sendCaptureError("捕获系统播放声失败: " + e.message)
            audioRecord?.release()
            audioRecord = null
            return false
        }
    }

    private fun notifyCaptureStarted() {
        runOnUiThread {
            try {
                eventSink?.success(mapOf(
                    "type" to "status",
                    "captureStarted" to true,
                    "captureSource" to captureSource,
                ))
            } catch (_: Exception) {}
        }
    }

    private fun sendCaptureError(message: String) {
        runOnUiThread {
            try {
                eventSink?.success(mapOf(
                    "type" to "status",
                    "captureStarted" to false,
                    "error" to message,
                ))
            } catch (_: Exception) {}
        }
    }

    private fun readAudioData() {
        val buffer = ByteArray(audioRecordBufferSize)
        while (isCapturing) {
            val read = audioRecord?.read(buffer, 0, buffer.size) ?: -1
            if (read > 0) {
                val intList = ArrayList<Int>(read)
                for (i in 0 until read) {
                    intList.add(buffer[i].toInt() and 0xFF)
                }
                runOnUiThread {
                    try { eventSink?.success(intList) } catch (_: Exception) {}
                }
            }
        }
    }

    private fun handleStopCapture(result: MethodChannel.Result) {
        try {
            pendingStartAfterPermission = false
            pendingStartAfterProjection = false
            isCapturing = false
            captureThread?.join(1500)
            captureThread = null
            try { audioRecord?.stop() } catch (_: Exception) {}
            audioRecord?.release()
            audioRecord = null
            mediaProjection?.stop()
            mediaProjection = null
            AudioCaptureService.stop(this)
            captureSource = "none"
            Log.d(TAG, "音频捕获已停止")
            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "停止捕获失败", e)
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            REQUEST_AUDIO_PERMISSIONS -> {
                val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
                Log.d(TAG, "RECORD_AUDIO: $granted")
                if (!granted) {
                    val wasPending = pendingStartAfterPermission
                    pendingStartAfterPermission = false
                    // 仅在“开启直播”触发的权限请求被拒绝时通知捕获失败；
                    // 启动时提前申请被拒绝不报错，用户之后仍可再次开启直播并授权。
                    if (wasPending) {
                        sendCaptureError("需要录音权限才能捕获系统播放声音（仅用于系统音频捕获，不会使用麦克风）")
                    }
                } else if (pendingStartAfterPermission) {
                    pendingStartAfterPermission = false
                    // 权限授予后自动继续 MediaProjection 授权，无需再次点击“开启直播”。
                    // 延迟到权限弹窗完全关闭后再启动 Activity，避免首次启动授权失败。
                    Handler(Looper.getMainLooper()).post {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            startProjectionOrPlaybackCapture()
                        }
                    }
                }
            }
        }
    }

    // ================================================================
    // 麦克风独立 AudioRecord（混音用）
    // ================================================================

    fun startMicAudioRecord(result: MethodChannel.Result) {
        try {
            if (micCapturing) { result.success(true); return; }

            if (ContextCompat.checkSelfPermission(
                    this, Manifest.permission.RECORD_AUDIO
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                result.success(false); return;
            }

            val channelConfig = if (captureChannels == 2)
                AudioFormat.CHANNEL_IN_STEREO else AudioFormat.CHANNEL_IN_MONO
            val audioFormat = AudioFormat.ENCODING_PCM_16BIT
            val minBuf = AudioRecord.getMinBufferSize(captureSampleRate, channelConfig, audioFormat)
            if (minBuf == AudioRecord.ERROR || minBuf == AudioRecord.ERROR_BAD_VALUE) {
                result.success(false); return
            }
            val bufSize = (minBuf * 4).coerceAtLeast(8192)

            micAudioRecord = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                captureSampleRate, channelConfig, audioFormat, bufSize
            )
            if (micAudioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                micAudioRecord?.release(); micAudioRecord = null
                result.success(false); return
            }

            micAudioRecord?.startRecording()
            micCapturing = true
            micThread = Thread {
                val buffer = ByteArray(bufSize)
                while (micCapturing) {
                    val read = micAudioRecord?.read(buffer, 0, buffer.size) ?: -1
                    if (read > 0) {
                        val intList = ArrayList<Int>(read)
                        for (i in 0 until read) intList.add(buffer[i].toInt() and 0xFF)
                        runOnUiThread {
                            try { micEventSink?.success(intList) } catch (_: Exception) {}
                        }
                    }
                }
            }
            micThread?.name = "MicOnlyThread"
            micThread?.start()
            Log.d(TAG, "麦克风 AudioRecord 启动成功")
            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "startMicAudioRecord 失败", e)
            result.success(false)
        }
    }

    fun stopMicAudioRecord(result: MethodChannel.Result) {
        try {
            micCapturing = false
            micThread?.join(1000); micThread = null
            try { micAudioRecord?.stop() } catch (_: Exception) {}
            micAudioRecord?.release(); micAudioRecord = null
            Log.d(TAG, "麦克风 AudioRecord 已停止")
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }
}
