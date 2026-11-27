package com.filemanager.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.util.ArrayDeque

object SafHelper {

    private const val EXTERNAL_STORAGE_AUTHORITY =
        "com.android.externalstorage.documents"

    data class SafEntry(
        val path: String,
        val name: String,
        val isDirectory: Boolean,
        val size: Long,
        val modified: Long,
        val itemCount: Int = -1
    )

    data class SafDocInfo(
        val treeUri: Uri,
        val docId: String,
        val docUri: Uri,
        val name: String,
        val isDirectory: Boolean,
        val size: Long,
        val modified: Long
    )

    fun normalizePath(rawPath: String): String {
        var path = rawPath.trim().replace('\\', '/')
        while (path.contains("//")) {
            path = path.replace("//", "/")
        }
        if (path.length > 1 && path.endsWith("/")) {
            path = path.substring(0, path.length - 1)
        }
        return path
    }

    fun pathToDocId(rawPath: String): String? {
        val path = normalizePath(rawPath)
        if (path == "/storage/emulated/0") {
            return "primary:"
        }
        if (path.startsWith("/storage/emulated/0/")) {
            val rel = path.removePrefix("/storage/emulated/0/")
            return "primary:$rel"
        }
        val emulatedMatch = Regex("^/storage/emulated/\\d+(/.*)?$").matchEntire(path)
        if (emulatedMatch != null) {
            val suffix = emulatedMatch.groupValues[1].removePrefix("/")
            return "primary:$suffix"
        }
        if (path.startsWith("/storage/")) {
            val rest = path.removePrefix("/storage/")
            val slash = rest.indexOf('/')
            if (slash == -1) {
                return if (rest.isNotEmpty() && rest != "emulated" && rest != "self") {
                    "$rest:"
                } else {
                    null
                }
            }
            val vol = rest.substring(0, slash)
            if (vol == "emulated" || vol == "self") return null
            val rel = rest.substring(slash + 1)
            return "$vol:$rel"
        }
        return null
    }

    fun docIdToPath(docId: String): String? {
        val colon = docId.indexOf(':')
        if (colon <= 0) return null
        val vol = docId.substring(0, colon)
        val rel = docId.substring(colon + 1)
        val root = if (vol == "primary") "/storage/emulated/0" else "/storage/$vol"
        return if (rel.isEmpty()) root else "$root/$rel"
    }

    fun buildInitialUriForPath(rawPath: String): Uri? {
        val docId = pathToDocId(rawPath) ?: return null
        return DocumentsContract.buildDocumentUri(EXTERNAL_STORAGE_AUTHORITY, docId)
    }

    fun createOpenDocumentTreeIntent(targetPath: String?): Intent {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
            )
        }
        if (!targetPath.isNullOrBlank()) {
            buildInitialUriForPath(targetPath)?.let { initialUri ->
                intent.putExtra(DocumentsContract.EXTRA_INITIAL_URI, initialUri)
            }
        }
        return intent
    }

    fun persistTreePermission(context: Context, treeUri: Uri): Boolean {
        return try {
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            context.contentResolver.takePersistableUriPermission(treeUri, flags)
            true
        } catch (_: SecurityException) {
            try {
                context.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
                true
            } catch (_: Throwable) {
                false
            }
        } catch (_: Throwable) {
            false
        }
    }

    fun findBestTreeUri(
        context: Context,
        rawPath: String,
        requireWrite: Boolean = false
    ): Uri? {
        val targetDocId = pathToDocId(rawPath) ?: return null
        var bestUri: Uri? = null
        var bestLen = -1

        for (perm in context.contentResolver.persistedUriPermissions) {
            if (!perm.isReadPermission) continue
            if (requireWrite && !perm.isWritePermission) continue
            val uri = perm.uri
            if (uri.authority != EXTERNAL_STORAGE_AUTHORITY) continue

            val treeDocId = try {
                DocumentsContract.getTreeDocumentId(uri)
            } catch (_: Throwable) {
                continue
            }

            val covers = if (treeDocId.endsWith(":")) {
                targetDocId.startsWith(treeDocId)
            } else {
                targetDocId == treeDocId || targetDocId.startsWith("$treeDocId/")
            }

            if (covers && treeDocId.length > bestLen) {
                bestLen = treeDocId.length
                bestUri = uri
            }
        }
        return bestUri
    }

    fun hasSafAccess(
        context: Context,
        rawPath: String,
        requireWrite: Boolean = false
    ): Boolean {
        if (findBestTreeUri(context, rawPath, requireWrite) != null) return true
        return getGrantedDirectChildEntries(context, rawPath).isNotEmpty()
    }

    fun getPersistedPaths(context: Context): List<String> {
        val list = mutableListOf<String>()
        for (perm in context.contentResolver.persistedUriPermissions) {
            if (!perm.isReadPermission) continue
            if (perm.uri.authority != EXTERNAL_STORAGE_AUTHORITY) continue
            val treeDocId = try {
                DocumentsContract.getTreeDocumentId(perm.uri)
            } catch (_: Throwable) {
                continue
            }
            docIdToPath(treeDocId)?.let { list.add(it) }
        }
        return list.distinct()
    }

    private fun getGrantedDirectChildEntries(
        context: Context,
        rawDirPath: String
    ): List<SafEntry> {
        val dirDocId = pathToDocId(rawDirPath) ?: return emptyList()
        val prefix = if (dirDocId.endsWith(":")) dirDocId else "$dirDocId/"
        val results = linkedMapOf<String, SafEntry>()

        for (perm in context.contentResolver.persistedUriPermissions) {
            if (!perm.isReadPermission) continue
            if (perm.uri.authority != EXTERNAL_STORAGE_AUTHORITY) continue
            val treeDocId = try {
                DocumentsContract.getTreeDocumentId(perm.uri)
            } catch (_: Throwable) {
                continue
            }
            if (!treeDocId.startsWith(prefix)) continue
            val rest = treeDocId.removePrefix(prefix)
            if (rest.isEmpty()) continue
            val firstSegment = rest.substringBefore('/')
            val childPath = normalizePath(rawDirPath) + "/" + firstSegment
            if (!results.containsKey(childPath)) {
                val info = queryDocInfo(context, perm.uri, "$prefix$firstSegment", childPath)
                results[childPath] = SafEntry(
                    path = childPath,
                    name = firstSegment,
                    isDirectory = info?.isDirectory ?: true,
                    size = info?.size ?: 0L,
                    modified = info?.modified ?: 0L,
                    itemCount = -1
                )
            }
        }
        return results.values.toList()
    }

    fun queryDocInfo(
        context: Context,
        treeUri: Uri,
        docId: String,
        path: String
    ): SafDocInfo? {
        return try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
            val projection = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED
            )
            context.contentResolver.query(docUri, projection, null, null, null)?.use { cursor ->
                if (!cursor.moveToFirst()) return null
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)

                val name = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                    cursor.getString(nameIdx)
                } else {
                    path.substringAfterLast('/')
                }
                val mime = if (mimeIdx >= 0 && !cursor.isNull(mimeIdx)) {
                    cursor.getString(mimeIdx)
                } else {
                    ""
                }
                val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                    cursor.getLong(sizeIdx)
                } else {
                    0L
                }
                val mod = if (modIdx >= 0 && !cursor.isNull(modIdx)) {
                    cursor.getLong(modIdx)
                } else {
                    0L
                }
                SafDocInfo(
                    treeUri = treeUri,
                    docId = docId,
                    docUri = docUri,
                    name = name,
                    isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR,
                    size = size,
                    modified = mod
                )
            }
        } catch (_: Throwable) {
            null
        }
    }

    fun statSaf(context: Context, rawPath: String): SafDocInfo? {
        val path = normalizePath(rawPath)
        val treeUri = findBestTreeUri(context, path) ?: return null
        val docId = pathToDocId(path) ?: return null
        return queryDocInfo(context, treeUri, docId, path)
    }

    fun listDirectory(
        context: Context,
        rawDirPath: String,
        showHidden: Boolean
    ): Pair<List<SafEntry>?, String?> {
        val dirPath = normalizePath(rawDirPath)
        val treeUri = findBestTreeUri(context, dirPath)

        if (treeUri == null) {
            val virtualChildren = getGrantedDirectChildEntries(context, dirPath)
            return if (virtualChildren.isNotEmpty()) {
                val filtered = if (showHidden) {
                    virtualChildren
                } else {
                    virtualChildren.filter { !it.name.startsWith(".") }
                }
                Pair(filtered, null)
            } else {
                Pair(null, "SAF permission not granted for $dirPath")
            }
        }

        val docId = pathToDocId(dirPath)
            ?: return Pair(null, "Unsupported path for SAF: $dirPath")

        return try {
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
            val projection = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED
            )
            val entries = mutableListOf<SafEntry>()
            context.contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)

                while (cursor.moveToNext()) {
                    val childDocId = if (idIdx >= 0) cursor.getString(idIdx) else continue
                    val name = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        cursor.getString(nameIdx)
                    } else {
                        childDocId.substringAfterLast('/')
                    }
                    if (!showHidden && name.startsWith(".")) continue
                    val mime = if (mimeIdx >= 0 && !cursor.isNull(mimeIdx)) {
                        cursor.getString(mimeIdx)
                    } else {
                        ""
                    }
                    val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                    val size = if (!isDir && sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        cursor.getLong(sizeIdx)
                    } else {
                        0L
                    }
                    val mod = if (modIdx >= 0 && !cursor.isNull(modIdx)) {
                        cursor.getLong(modIdx)
                    } else {
                        0L
                    }
                    val childPath = docIdToPath(childDocId) ?: "$dirPath/$name"
                    entries.add(
                        SafEntry(
                            path = childPath,
                            name = name,
                            isDirectory = isDir,
                            size = size,
                            modified = mod,
                            itemCount = -1
                        )
                    )
                }
            } ?: return Pair(null, "Could not query folder via SAF")

            Pair(entries, null)
        } catch (e: Throwable) {
            Pair(null, e.message ?: "SAF listing error")
        }
    }

    fun mkdirs(context: Context, rawPath: String): Boolean {
        val path = normalizePath(rawPath)
        val local = File(path)
        if (local.exists()) return local.isDirectory
        if (local.mkdirs()) return true

        val treeUri = findBestTreeUri(context, path, requireWrite = true) ?: return false
        val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val targetDocId = pathToDocId(path) ?: return false
        if (targetDocId == treeDocId) return true

        val prefix = if (treeDocId.endsWith(":")) treeDocId else "$treeDocId/"
        if (!targetDocId.startsWith(prefix)) return false
        val rel = targetDocId.removePrefix(prefix)
        val segments = rel.split('/').filter { it.isNotEmpty() }

        var currentDocId = treeDocId
        for (seg in segments) {
            val nextDocId = if (currentDocId.endsWith(":")) {
                "$currentDocId$seg"
            } else {
                "$currentDocId/$seg"
            }
            val nextPath = docIdToPath(nextDocId) ?: ""
            val existing = queryDocInfo(context, treeUri, nextDocId, nextPath)
            if (existing != null) {
                if (!existing.isDirectory) return false
                currentDocId = nextDocId
                continue
            }
            val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, currentDocId)
            val createdUri = DocumentsContract.createDocument(
                context.contentResolver,
                parentDocUri,
                DocumentsContract.Document.MIME_TYPE_DIR,
                seg
            ) ?: return false
            currentDocId = DocumentsContract.getDocumentId(createdUri)
        }
        return true
    }

    fun deletePath(context: Context, rawPath: String): Boolean {
        val path = normalizePath(rawPath)
        val local = File(path)
        if (local.exists()) {
            val deleted = if (local.isDirectory) local.deleteRecursively() else local.delete()
            if (deleted) return true
        }
        val info = statSaf(context, path) ?: return false
        return try {
            DocumentsContract.deleteDocument(context.contentResolver, info.docUri)
        } catch (_: Throwable) {
            false
        }
    }

    fun renamePath(context: Context, rawOldPath: String, newName: String): Boolean {
        val oldPath = normalizePath(rawOldPath)
        val parent = oldPath.substringBeforeLast('/', "")
        val newPath = if (parent.isEmpty()) "/$newName" else "$parent/$newName"

        val localSrc = File(oldPath)
        val localDst = File(newPath)
        if (localSrc.exists() && !localDst.exists() && localSrc.renameTo(localDst)) {
            return true
        }
        val info = statSaf(context, oldPath) ?: return false
        return try {
            DocumentsContract.renameDocument(context.contentResolver, info.docUri, newName) != null
        } catch (_: Throwable) {
            false
        }
    }

    private fun mimeTypeForName(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty()) return "application/octet-stream"
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "application/octet-stream"
    }

    private fun openReadableStream(context: Context, path: String): InputStream? {
        val local = File(path)
        if (local.exists() && local.isFile && local.canRead()) {
            return FileInputStream(local)
        }
        val info = statSaf(context, path) ?: return null
        if (info.isDirectory) return null
        return context.contentResolver.openInputStream(info.docUri)
    }

    private fun openWritableStream(context: Context, destPath: String): OutputStream? {
        val local = File(destPath)
        try {
            local.parentFile?.let { if (!it.exists()) it.mkdirs() }
            return FileOutputStream(local)
        } catch (_: Throwable) {
            // Fall through to SAF
        }

        val parentPath = destPath.substringBeforeLast('/', "")
        val fileName = destPath.substringAfterLast('/')
        if (parentPath.isEmpty()) return null
        if (!mkdirs(context, parentPath)) return null

        val parentInfo = statSaf(context, parentPath) ?: return null
        val existingDest = statSaf(context, destPath)
        if (existingDest != null && !existingDest.isDirectory) {
            return context.contentResolver.openOutputStream(existingDest.docUri, "wt")
        }

        val createdUri = DocumentsContract.createDocument(
            context.contentResolver,
            parentInfo.docUri,
            mimeTypeForName(fileName),
            fileName
        ) ?: return null
        return context.contentResolver.openOutputStream(createdUri, "wt")
    }

    private fun isDirectoryAny(context: Context, path: String): Boolean? {
        val local = File(path)
        if (local.exists()) return local.isDirectory
        val info = statSaf(context, path) ?: return null
        return info.isDirectory
    }

    private fun listChildrenPathsAny(context: Context, dirPath: String): List<Pair<String, Boolean>>? {
        val local = File(dirPath)
        val localList = local.listFiles()
        if (localList != null) {
            return localList.map { Pair(it.absolutePath, it.isDirectory) }
        }
        val (safList, err) = listDirectory(context, dirPath, showHidden = true)
        if (err != null || safList == null) return null
        return safList.map { Pair(it.path, it.isDirectory) }
    }

    fun copyPath(context: Context, rawSrc: String, rawDest: String): Boolean {
        val src = normalizePath(rawSrc)
        val dest = normalizePath(rawDest)
        val isDir = isDirectoryAny(context, src) ?: return false

        return if (isDir) {
            if (dest == src || dest.startsWith("$src/")) return false
            if (!mkdirs(context, dest)) return false
            val children = listChildrenPathsAny(context, src) ?: return false
            for ((childPath, _) in children) {
                val childName = childPath.substringAfterLast('/')
                if (!copyPath(context, childPath, "$dest/$childName")) {
                    return false
                }
            }
            true
        } else {
            try {
                openReadableStream(context, src)?.use { input ->
                    openWritableStream(context, dest)?.use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                        output.flush()
                        return true
                    }
                }
                false
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun movePath(context: Context, rawSrc: String, rawDest: String): Boolean {
        val src = normalizePath(rawSrc)
        val dest = normalizePath(rawDest)
        val localSrc = File(src)
        val localDst = File(dest)
        if (localSrc.exists()) {
            try {
                localDst.parentFile?.let { if (!it.exists()) it.mkdirs() }
                if (localSrc.renameTo(localDst)) return true
            } catch (_: Throwable) {
            }
        }
        if (copyPath(context, src, dest)) {
            return deletePath(context, src)
        }
        return false
    }

    fun searchFiles(
        context: Context,
        rawBasePath: String,
        query: String,
        recursive: Boolean,
        limit: Int
    ): List<SafEntry> {
        if (query.isEmpty()) return emptyList()
        val basePath = normalizePath(rawBasePath)
        val q = query.lowercase()
        val results = mutableListOf<SafEntry>()
        val queue = ArrayDeque<String>()
        queue.add(basePath)

        while (queue.isNotEmpty() && results.size < limit) {
            val dirPath = queue.removeFirst()
            val (children, _) = listDirectory(context, dirPath, showHidden = true)
            if (children == null) continue
            for (child in children) {
                if (child.name.lowercase().contains(q)) {
                    results.add(child)
                    if (results.size >= limit) break
                }
                if (recursive && child.isDirectory) {
                    queue.addLast(child.path)
                }
            }
        }
        return results
    }
}
