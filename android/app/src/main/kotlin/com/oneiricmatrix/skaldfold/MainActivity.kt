package com.oneiricmatrix.skaldfold

import com.github.junrar.Archive
import com.github.junrar.exception.UnsupportedRarV5Exception
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val rarChannel = "com.oneiricmatrix.skaldfold/rar"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, rarChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "listEntries" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrEmpty()) {
                            result.error("INVALID_ARG", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val file = File(filePath)
                                if (!file.exists()) {
                                    runOnUiThread {
                                        result.error("NOT_FOUND", "Archive not found: $filePath", null)
                                    }
                                    return@Thread
                                }
                                Archive(file).use { archive ->
                                    val entries = archive.fileHeaders
                                        .filter { !it.isDirectory }
                                        .map { it.fileName.replace('\\', '/') }
                                    runOnUiThread { result.success(entries) }
                                }
                            } catch (e: UnsupportedRarV5Exception) {
                                runOnUiThread {
                                    result.error(
                                        "RAR5_UNSUPPORTED",
                                        "RAR5 .cbr archives are not supported by junrar yet.",
                                        null
                                    )
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("RAR_ERROR", e.message ?: "Failed to list RAR entries", null)
                                }
                            }
                        }.start()
                    }

                    "readEntry" -> {
                        val filePath = call.argument<String>("filePath")
                        val entryName = call.argument<String>("entryName")
                        if (filePath.isNullOrEmpty() || entryName.isNullOrEmpty()) {
                            result.error("INVALID_ARG", "filePath and entryName are required", null)
                            return@setMethodCallHandler
                        }
                        val targetNormalized = entryName.replace('\\', '/')
                        Thread {
                            try {
                                val file = File(filePath)
                                if (!file.exists()) {
                                    runOnUiThread {
                                        result.error("NOT_FOUND", "Archive not found: $filePath", null)
                                    }
                                    return@Thread
                                }
                                Archive(file).use { archive ->
                                    val header = archive.fileHeaders.firstOrNull {
                                        !it.isDirectory && it.fileName.replace('\\', '/') == targetNormalized
                                    }
                                    if (header == null) {
                                        runOnUiThread {
                                            result.error("ENTRY_NOT_FOUND", "Entry not found: $entryName", null)
                                        }
                                        return@Thread
                                    }
                                    val output = ByteArrayOutputStream()
                                    archive.extractFile(header, output)
                                    val bytes = output.toByteArray()
                                    runOnUiThread { result.success(bytes) }
                                }
                            } catch (e: UnsupportedRarV5Exception) {
                                runOnUiThread {
                                    result.error(
                                        "RAR5_UNSUPPORTED",
                                        "RAR5 .cbr archives are not supported by junrar yet.",
                                        null
                                    )
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("RAR_ERROR", e.message ?: "Failed to extract RAR entry", null)
                                }
                            }
                        }.start()
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
