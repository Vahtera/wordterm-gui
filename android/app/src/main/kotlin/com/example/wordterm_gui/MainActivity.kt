package com.example.wordterm_gui

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.Executors

private const val SAF_CHANNEL = "wordterm_gui/folder_store"
private const val PICK_FOLDER_REQUEST = 49031
private const val DIR_MIME = DocumentsContract.Document.MIME_TYPE_DIR

private data class Child(val name: String, val id: String, val mime: String) {
    val isDir: Boolean get() = mime == DIR_MIME
}

/**
 * Minimal storage bridge over the Storage Access Framework. Every path is
 * relative to a picked tree URI and uses "/" separators. The Dart side
 * (lib/app/saf_store.dart) copies a whole project into app storage and syncs
 * it back, so only these dumb operations are needed:
 * pickProjectFolder, list, read, write, mkdir, delete.
 */
class MainActivity : FlutterActivity() {
    private var pickResult: MethodChannel.Result? = null

    // ContentResolver calls can be slow (cloud providers): keep them off the UI thread.
    private val io = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SAF_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickProjectFolder") {
                    pickFolder(result)
                    return@setMethodCallHandler
                }
                io.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "list" -> list(tree(call), path(call), call.argument<Boolean>("recursive") ?: true)
                            "displayName" -> displayName(tree(call), path(call))
                            "read" -> read(tree(call), path(call))
                            "write" -> {
                                val data = call.argument<ByteArray>("data")
                                    ?: throw IllegalArgumentException("Missing data.")
                                write(tree(call), path(call), data)
                                true
                            }
                            "mkdir" -> {
                                mkdir(tree(call), path(call))
                                true
                            }
                            "delete" -> {
                                delete(tree(call), path(call))
                                true
                            }
                            else -> {
                                runOnUiThread { result.notImplemented() }
                                return@execute
                            }
                        }
                        runOnUiThread { result.success(value) }
                    } catch (e: FileNotFoundException) {
                        runOnUiThread { result.error("not_found", e.message, null) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("saf_error", e.message ?: e.toString(), null) }
                    }
                }
            }
    }

    override fun onDestroy() {
        io.shutdown()
        super.onDestroy()
    }

    // ------------------------------------------------------------ folder picker

    private fun pickFolder(result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("picker_busy", "A folder picker is already open.", null)
            return
        }
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
            )
        }
        try {
            startActivityForResult(intent, PICK_FOLDER_REQUEST)
        } catch (e: Exception) {
            pickResult = null
            result.error("picker_error", e.message ?: "Could not open the folder picker.", null)
        }
    }

    @Deprecated("Deprecated in Android, kept for FlutterActivity result routing")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_FOLDER_REQUEST) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val pending = pickResult
        pickResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending?.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            pending?.success(uri.toString())
        } catch (e: Exception) {
            pending?.error("permission_error", e.message ?: "Could not keep access to the folder.", null)
        }
    }

    // ------------------------------------------------------------ helpers

    private fun tree(call: MethodCall): Uri =
        Uri.parse(call.argument<String>("treeUri") ?: throw IllegalArgumentException("Missing treeUri."))

    private fun path(call: MethodCall): String = call.argument<String>("path") ?: ""

    private fun segs(path: String): List<String> = path.split('/').filter { it.isNotEmpty() }

    private fun queryChildren(tree: Uri, parentId: String): List<Child> {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val out = mutableListOf<Child>()
        val cursor: Cursor = contentResolver.query(childrenUri, projection, null, null, null)
            ?: throw FileNotFoundException("The folder is not available.")
        cursor.use {
            while (it.moveToNext()) {
                val id = it.getString(0) ?: continue
                val name = it.getString(1) ?: continue
                val mime = it.getString(2) ?: "application/octet-stream"
                out.add(Child(name, id, mime))
            }
        }
        return out
    }

    private fun findChild(tree: Uri, parentId: String, name: String): Child? =
        queryChildren(tree, parentId).firstOrNull { it.name == name }

    /** Document id of the folder at [segments] below the tree root. */
    private fun findDirId(tree: Uri, segments: List<String>): String {
        var id = DocumentsContract.getTreeDocumentId(tree)
        for (seg in segments) {
            val child = findChild(tree, id, seg) ?: throw FileNotFoundException(seg)
            if (!child.isDir) throw FileNotFoundException("$seg is not a folder")
            id = child.id
        }
        return id
    }

    private fun mimeFor(name: String): String = when (name.substringAfterLast('.', "").lowercase()) {
        "txt" -> "text/plain"
        "json" -> "application/json"
        else -> "application/octet-stream"
    }

    // ------------------------------------------------------------ operations

    /** Every file and folder below [path] (relative paths), folders flagged. */
    private fun list(tree: Uri, path: String, recursive: Boolean): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        fun walk(parentId: String, prefix: String) {
            for (c in queryChildren(tree, parentId)) {
                val p = if (prefix.isEmpty()) c.name else "$prefix/${c.name}"
                out.add(mapOf("path" to p, "isDir" to c.isDir))
                if (c.isDir && recursive) walk(c.id, p)
            }
        }
        walk(findDirId(tree, segs(path)), "")
        return out
    }

    /** The folder's real name as the provider shows it (the URI often only has an id). */
    private fun displayName(tree: Uri, path: String): String {
        val s = segs(path)
        if (s.isNotEmpty()) return s.last()
        val id = DocumentsContract.getTreeDocumentId(tree)
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, id)
        val cursor = contentResolver.query(
            uri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null
        ) ?: return ""
        cursor.use {
            if (it.moveToFirst()) return it.getString(0) ?: ""
        }
        return ""
    }

    private fun read(tree: Uri, path: String): ByteArray {
        val s = segs(path)
        if (s.isEmpty()) throw FileNotFoundException("A file name is required.")
        val parentId = findDirId(tree, s.dropLast(1))
        val child = findChild(tree, parentId, s.last()) ?: throw FileNotFoundException(path)
        if (child.isDir) throw FileNotFoundException("$path is a folder")
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, child.id)
        return contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw FileNotFoundException(path)
    }

    /** Creates or replaces a file. The parent folder must already exist. */
    private fun write(tree: Uri, path: String, data: ByteArray) {
        val s = segs(path)
        if (s.isEmpty()) throw FileNotFoundException("A file name is required.")
        val parentId = findDirId(tree, s.dropLast(1))
        val name = s.last()
        val existing = findChild(tree, parentId, name)
        val target: Uri = if (existing != null) {
            if (existing.isDir) throw IOException("$path is a folder")
            DocumentsContract.buildDocumentUriUsingTree(tree, existing.id)
        } else {
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(tree, parentId)
            DocumentsContract.createDocument(contentResolver, parentUri, mimeFor(name), name)
                ?: throw IOException("Could not create $path")
        }
        // "wt" = write and truncate, so a shorter text never keeps old bytes.
        val stream = contentResolver.openOutputStream(target, "wt")
            ?: throw IOException("Could not open $path for writing")
        stream.use { it.write(data) }
    }

    /** Creates the folder and any missing parents. */
    private fun mkdir(tree: Uri, path: String) {
        var id = DocumentsContract.getTreeDocumentId(tree)
        for (seg in segs(path)) {
            val child = findChild(tree, id, seg)
            id = if (child != null) {
                if (!child.isDir) throw IOException("$seg exists and is not a folder")
                child.id
            } else {
                val parentUri = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                val created = DocumentsContract.createDocument(contentResolver, parentUri, DIR_MIME, seg)
                    ?: throw IOException("Could not create folder $seg")
                DocumentsContract.getDocumentId(created)
            }
        }
    }

    /** Deletes a file or an empty folder. */
    private fun delete(tree: Uri, path: String) {
        val s = segs(path)
        if (s.isEmpty()) throw FileNotFoundException("A name is required.")
        val parentId = findDirId(tree, s.dropLast(1))
        val child = findChild(tree, parentId, s.last()) ?: throw FileNotFoundException(path)
        if (child.isDir && queryChildren(tree, child.id).isNotEmpty()) {
            throw IOException("$path is not empty")
        }
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, child.id)
        if (!DocumentsContract.deleteDocument(contentResolver, uri)) {
            throw IOException("Could not delete $path")
        }
    }
}
