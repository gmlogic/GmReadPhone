package com.gm.readphone.gm_read_phone

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.CallLog
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity(), MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "gm_read_phone/call_log",
        )
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasCallLogPermission" -> result.success(hasCallLogPermission())
            "requestCallLogPermission" -> requestCallLogPermission(result)
            "getCallLogs" -> {
                if (!hasCallLogPermission()) {
                    result.error(
                        "permission_denied",
                        "READ_CALL_LOG permission is required before querying call history.",
                        null,
                    )
                    return
                }
                result.success(readCallLog())
            }
            "saveFileToDownloads" -> {
                val fileName = call.argument<String>("fileName")
                val mimeType = call.argument<String>("mimeType")
                val bytes = call.argument<ByteArray>("bytes")
                if (fileName.isNullOrBlank() || mimeType.isNullOrBlank() || bytes == null) {
                    result.error("bad_args", "fileName, mimeType and bytes are required.", null)
                    return
                }
                try {
                    result.success(saveFileToDownloads(fileName, mimeType, bytes))
                } catch (error: Exception) {
                    result.error("export_failed", error.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun requestCallLogPermission(result: MethodChannel.Result) {
        if (hasCallLogPermission()) {
            result.success(true)
            return
        }
        permissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.READ_CALL_LOG),
            REQUEST_READ_CALL_LOG,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_READ_CALL_LOG) {
            return
        }
        val granted =
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        permissionResult?.success(granted)
        permissionResult = null
    }

    private fun hasCallLogPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_CALL_LOG,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun readCallLog(): List<Map<String, Any?>> {
        val projection = arrayOf(
            CallLog.Calls._ID,
            CallLog.Calls.NUMBER,
            CallLog.Calls.CACHED_NAME,
            CallLog.Calls.TYPE,
            CallLog.Calls.DATE,
            CallLog.Calls.DURATION,
        )

        val entries = mutableListOf<Map<String, Any?>>()
        val cursor = contentResolver.query(
            CallLog.Calls.CONTENT_URI,
            projection,
            null,
            null,
            "${CallLog.Calls.DATE} DESC",
        )

        cursor?.use {
            val idIndex = it.getColumnIndexOrThrow(CallLog.Calls._ID)
            val numberIndex = it.getColumnIndexOrThrow(CallLog.Calls.NUMBER)
            val cachedNameIndex = it.getColumnIndexOrThrow(CallLog.Calls.CACHED_NAME)
            val typeIndex = it.getColumnIndexOrThrow(CallLog.Calls.TYPE)
            val dateIndex = it.getColumnIndexOrThrow(CallLog.Calls.DATE)
            val durationIndex = it.getColumnIndexOrThrow(CallLog.Calls.DURATION)

            while (it.moveToNext()) {
                entries.add(
                    mapOf(
                        "id" to it.getString(idIndex),
                        "number" to (it.getString(numberIndex) ?: ""),
                        "cachedName" to (it.getString(cachedNameIndex) ?: ""),
                        "type" to it.getInt(typeIndex),
                        "date" to it.getLong(dateIndex),
                        "duration" to it.getLong(durationIndex),
                    ),
                )
            }
        }
        return entries
    }

    private fun saveFileToDownloads(fileName: String, mimeType: String, bytes: ByteArray): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create downloads entry.")

            resolver.openOutputStream(uri)?.use { stream ->
                stream.write(bytes)
                stream.flush()
            } ?: throw IllegalStateException("Could not open CSV output stream.")

            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Downloads/$fileName"
        }

        val downloadsDir =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!downloadsDir.exists()) {
            downloadsDir.mkdirs()
        }
        val outputFile = File(downloadsDir, fileName)
        FileOutputStream(outputFile).use { stream ->
            stream.write(bytes)
            stream.flush()
        }
        return outputFile.absolutePath
    }

    companion object {
        private const val REQUEST_READ_CALL_LOG = 4011
    }
}
