package com.example.wordterm_gui

import android.app.Activity
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException

private const val SAF_CHANNEL = "wordterm_gui/android_saf"
private const val PICK_PROJECT_FOLDER_REQUEST = 49031

private data class DocumentChild(
	val name: String,
	val id: String,
	val mimeType: String,
)

class MainActivity : FlutterActivity() {
	private var folderPickerResult: MethodChannel.Result? = null

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SAF_CHANNEL)
			.setMethodCallHandler { call, result ->
				try {
					when (call.method) {
						"pickProjectFolder" -> pickProjectFolder(result)
						"listFiles" -> {
							val (treeUri, segments) = locationArguments(call.arguments)
							result.success(listFiles(treeUri, segments))
						}
						"readFile" -> {
							val (treeUri, segments) = locationArguments(call.arguments)
							result.success(readFile(treeUri, segments))
						}
						else -> result.notImplemented()
					}
				} catch (error: FileNotFoundException) {
					result.error("not_found", error.message, null)
				} catch (error: Exception) {
					result.error("saf_error", error.message ?: "Storage access failed.", null)
				}
			}
	}

	private fun pickProjectFolder(result: MethodChannel.Result) {
		if (folderPickerResult != null) {
			result.error("picker_busy", "A folder picker is already open.", null)
			return
		}
		folderPickerResult = result
		val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
			addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
			addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
		}
		try {
			startActivityForResult(intent, PICK_PROJECT_FOLDER_REQUEST)
		} catch (error: Exception) {
			folderPickerResult = null
			result.error("picker_error", error.message ?: "Could not open folder picker.", null)
		}
	}

	@Deprecated("Deprecated in Android, retained for FlutterActivity result routing")
	override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
		if (requestCode == PICK_PROJECT_FOLDER_REQUEST) {
			val pendingResult = folderPickerResult
			folderPickerResult = null
			val treeUri = data?.data
			if (resultCode != Activity.RESULT_OK || treeUri == null) {
				pendingResult?.success(null)
				return
			}
			try {
				val readPermission = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
				contentResolver.takePersistableUriPermission(treeUri, readPermission)
				pendingResult?.success(treeUri.toString())
			} catch (error: Exception) {
				pendingResult?.error(
					"permission_error",
					error.message ?: "Could not retain folder read permission.",
					null,
				)
			}
			return
		}
		super.onActivityResult(requestCode, resultCode, data)
	}

	private fun locationArguments(arguments: Any?): Pair<Uri, List<String>> {
		val values = arguments as? Map<*, *>
			?: throw IllegalArgumentException("Invalid document location.")
		val treeUri = Uri.parse(values["treeUri"] as? String
			?: throw IllegalArgumentException("Missing document tree URI."))
		val segments = (values["segments"] as? List<*>)?.map {
			it as? String ?: throw IllegalArgumentException("Invalid path segment.")
		} ?: throw IllegalArgumentException("Missing path segments.")
		return treeUri to segments
	}

	private fun listFiles(treeUri: Uri, segments: List<String>): List<String> {
		val directoryId = findDocumentId(treeUri, segments)
		return queryChildren(treeUri, directoryId)
			.filter { it.mimeType != DocumentsContract.Document.MIME_TYPE_DIR }
			.map { it.name }
	}

	private fun readFile(treeUri: Uri, segments: List<String>): ByteArray {
		if (segments.isEmpty()) throw FileNotFoundException("A file name is required.")
		val parentId = findDocumentId(treeUri, segments.dropLast(1))
		val child = queryChildren(treeUri, parentId)
			.firstOrNull { it.name == segments.last() }
			?: throw FileNotFoundException(segments.last())
		if (child.mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
			throw FileNotFoundException("The selected document is a folder.")
		}
		val documentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, child.id)
		return contentResolver.openInputStream(documentUri)?.use { it.readBytes() }
			?: throw FileNotFoundException(segments.last())
	}

	private fun findDocumentId(treeUri: Uri, segments: List<String>): String {
		var documentId = DocumentsContract.getTreeDocumentId(treeUri)
		for (segment in segments) {
			val child = queryChildren(treeUri, documentId)
				.firstOrNull { it.name == segment }
				?: throw FileNotFoundException(segment)
			if (child.mimeType != DocumentsContract.Document.MIME_TYPE_DIR) {
				throw FileNotFoundException("A path component is not a folder.")
			}
			documentId = child.id
		}
		return documentId
	}

	private fun queryChildren(treeUri: Uri, parentId: String): List<DocumentChild> {
		val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
		val projection = arrayOf(
			DocumentsContract.Document.COLUMN_DOCUMENT_ID,
			OpenableColumns.DISPLAY_NAME,
			DocumentsContract.Document.COLUMN_MIME_TYPE,
		)
		val children = mutableListOf<DocumentChild>()
		contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor: Cursor ->
			val idColumn = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
			val nameColumn = cursor.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME)
			val mimeColumn = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_MIME_TYPE)
			while (cursor.moveToNext()) {
				val name = cursor.getString(nameColumn) ?: continue
				val id = cursor.getString(idColumn) ?: continue
				val mimeType = cursor.getString(mimeColumn) ?: "application/octet-stream"
				children += DocumentChild(name, id, mimeType)
			}
		} ?: throw FileNotFoundException("The selected folder is unavailable.")
		return children
	}
}
