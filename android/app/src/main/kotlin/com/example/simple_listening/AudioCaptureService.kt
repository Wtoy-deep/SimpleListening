package com.example.simple_listening

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat

/**
 * MediaProjection / AudioPlaybackCapture 依赖的前台服务
 * Android 14+ 要求 MediaProjection 必须绑定 FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
 */
class AudioCaptureService : Service() {

    companion object {
        private const val TAG = "AudioCaptureSvc"
        private const val CHANNEL_ID = "audio_capture_channel"
        private const val NOTIFICATION_ID = 10001

        const val ACTION_START = "com.example.simple_listening.ACTION_START"
        const val ACTION_STOP = "com.example.simple_listening.ACTION_STOP"

        /** startForeground() 是否已完成，供 MainActivity 等待服务就绪后再调用 getMediaProjection() */
        @Volatile
        var isForeground: Boolean = false

        /** 启动前台服务 */
        fun start(context: Context) {
            val intent = Intent(context, AudioCaptureService::class.java)
                .setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /** 停止前台服务 */
        fun stop(context: Context) {
            isForeground = false
            context.stopService(Intent(context, AudioCaptureService::class.java))
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        Log.d(TAG, "AudioCaptureService onCreate")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val notification = buildNotification("正在捕获系统音频...")
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, notification)
                    }
                    isForeground = true
                    Log.d(TAG, "前台服务已启动")
                } catch (e: Exception) {
                    Log.e(TAG, "启动前台服务失败", e)
                    isForeground = false
                    stopSelf()
                }
            }
            ACTION_STOP -> {
                isForeground = false
                stopSelf()
                Log.d(TAG, "前台服务已停止")
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        isForeground = false
        super.onDestroy()
        Log.d(TAG, "AudioCaptureService onDestroy")
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "音频捕获服务",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "用于系统音频捕获的前台服务"
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("音频直播中")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setSilent(true)
            .build()
    }
}
