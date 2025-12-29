package com.example.untitled

import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "safe_notepad/permissions"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                // ✅ 1. Persist SAF permission
                "takePersistableUriPermission" -> {
                    val uriString = call.argument<String>("uri")
                    if (uriString != null) {
                        val uri = Uri.parse(uriString)
                        try {
                            contentResolver.takePersistableUriPermission(
                                uri,
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            )
                            result.success(null)
                        } catch (e: Exception) {
                            result.error(
                                "ERROR",
                                "Failed to persist URI permission",
                                e.message
                            )
                        }
                    } else {
                        result.error("ERROR", "URI is null", null)
                    }
                }

                // ✅ 2. Create Folder
                "createFolder" -> {
                    val parentUriString = call.argument<String>("parentUri")
                    val folderName = call.argument<String>("folderName")

                    if (parentUriString == null || folderName == null) {
                        result.error("ERROR", "Missing arguments", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val parentUri = Uri.parse(parentUriString)

                        DocumentsContract.createDocument(
                            contentResolver,
                            parentUri,
                            DocumentsContract.Document.MIME_TYPE_DIR,
                            folderName
                        )

                        result.success(null)
                    } catch (e: Exception) {
                        result.error(
                            "ERROR",
                            "Failed to create folder",
                            e.message
                        )
                    }
                }

                // ✏️ 3. Rename Folder / File
                "renameFolder" -> {
                    val uriString = call.argument<String>("uri")
                    val newName = call.argument<String>("newName")

                    if (uriString == null || newName == null) {
                        result.error("ERROR", "Missing arguments", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val uri = Uri.parse(uriString)

                        DocumentsContract.renameDocument(
                            contentResolver,
                            uri,
                            newName
                        )

                        result.success(null)
                    } catch (e: Exception) {
                        result.error(
                            "ERROR",
                            "Failed to rename document",
                            e.message
                        )
                    }
                }

                // 🗑️ 4. Delete Folder / File
                "deleteFolder" -> {
                    val uriString = call.argument<String>("uri")

                    if (uriString == null) {
                        result.error("ERROR", "Missing uri", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val uri = Uri.parse(uriString)

                        DocumentsContract.deleteDocument(
                            contentResolver,
                            uri
                        )

                        result.success(null)
                    } catch (e: Exception) {
                        result.error(
                            "ERROR",
                            "Failed to delete document",
                            e.message
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }
    }
}
