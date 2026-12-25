package app.best.best_app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.Manifest
import android.content.pm.PackageManager
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.lang.ref.WeakReference
import androidx.lifecycle.Lifecycle
import app.best.best_app.download.DownloadRuntime
import app.best.best_app.ext.ExtensionHost
import app.best.best_app.security.BiometricHost
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    private var pendingFileResult: MethodChannel.Result? = null

    companion object {
        private const val REQUEST_PICK_ARCHIVE = 9104
        private var foregroundActivity = WeakReference<MainActivity>(null)
        private var notificationPermissionRequested = false

        fun requestDownloadsPermission() {
            val activity = foregroundActivity.get() ?: return
            if (Build.VERSION.SDK_INT < 33 || notificationPermissionRequested ||
                !activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ||
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
            notificationPermissionRequested = true
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 8000)
        }
        /**
         * One host per process: it caches the loaded extension classes, which are
         * expensive to build and must stay valid while a chapter is open.
         */
        fun host(activity: MainActivity): ExtensionHost =
            BestEngine.extensions(activity.applicationContext)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        BestEngine.activityAttached = true
        foregroundActivity = WeakReference(this)
        super.onCreate(savedInstanceState)
        handleNotificationIntent(intent)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine =
        BestEngine.get(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BiometricHost(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.best/files"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickArchive" -> {
                    if (pendingFileResult != null) {
                        result.error("BUSY", "File picker already open", null)
                        return@setMethodCallHandler
                    }
                    pendingFileResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf(
                                "application/epub+zip",
                                "application/zip",
                                "application/x-cbz",
                                "application/vnd.comicbook+zip",
                                "application/octet-stream"
                            )
                        )
                    }
                    startActivityForResult(intent, REQUEST_PICK_ARCHIVE)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_ARCHIVE) return
        val callback = pendingFileResult ?: return
        pendingFileResult = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }
        val uri: Uri = data.data!!
        Thread {
            try {
                val displayName = resolveDisplayName(uri) ?: "archive.zip"
                val safeName = displayName.replace(Regex("[^a-zA-Z0-9._\\-\\u0600-\\u06FF ]"), "_")
                val dir = File(filesDir, "local_archives")
                if (!dir.exists()) dir.mkdirs()
                val dest = File(dir, "${System.currentTimeMillis()}_$safeName")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(dest).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Could not open selected archive stream")
                runOnUiThread {
                    callback.success(mapOf("path" to dest.absolutePath, "name" to displayName))
                }
            } catch (e: Exception) {
                runOnUiThread {
                    callback.error("PICK_FAILED", e.message ?: "Failed to copy archive", null)
                }
            }
        }.start()
    }

    private fun resolveDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return cursor.getString(idx)
            }
        }
        return uri.lastPathSegment
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleNotificationIntent(intent)
    }

    private fun handleNotificationIntent(intent: Intent?) {
        if (intent?.getBooleanExtra("best_open_downloads", false) == true) {
            intent.removeExtra("best_open_downloads")
            DownloadRuntime.dispatch("open", null)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (foregroundActivity.get() === this) {
            foregroundActivity.clear()
            BestEngine.activityAttached = false
        }
        BestEngine.releaseIfIdle()
    }
}
