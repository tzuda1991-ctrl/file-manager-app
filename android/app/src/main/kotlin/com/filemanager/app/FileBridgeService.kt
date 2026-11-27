package com.filemanager.app

import android.os.Process
import android.system.Os
import android.system.OsConstants
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.util.ArrayDeque
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

class FileBridgeService : IFileBridgeService.Stub() {

    override fun destroy() {
        System.exit(0)
    }

    override fun exit() {
        destroy()
    }

    override fun fetchUid(): Int {
        return Process.myUid()
    }

    private fun isAndroidAppSubpath(path: String): Boolean {
        val lower = path.lowercase()
        return lower.contains("/android/data/") || lower.contains("/android/obb/")
    }

    private fun formatMode(mode: Int): String {
        val typeChar = when {
            OsConstants.S_ISDIR(mode) -> 'd'
            OsConstants.S_ISLNK(mode) -> 'l'
            else -> '-'
        }
        val chars = charArrayOf(
            if ((mode and OsConstants.S_IRUSR) != 0) 'r' else '-',
            if ((mode and OsConstants.S_IWUSR) != 0) 'w' else '-',
            if ((mode and OsConstants.S_ISUID) != 0) {
                if ((mode and OsConstants.S_IXUSR) != 0) 's' else 'S'
            } else {
                if ((mode and OsConstants.S_IXUSR) != 0) 'x' else '-'
            },
            if ((mode and OsConstants.S_IRGRP) != 0) 'r' else '-',
            if ((mode and OsConstants.S_IWGRP) != 0) 'w' else '-',
            if ((mode and OsConstants.S_ISGID) != 0) {
                if ((mode and OsConstants.S_IXGRP) != 0) 's' else 'S'
            } else {
                if ((mode and OsConstants.S_IXGRP) != 0) 'x' else '-'
            },
            if ((mode and OsConstants.S_IROTH) != 0) 'r' else '-',
            if ((mode and OsConstants.S_IWOTH) != 0) 'w' else '-',
            if ((mode and OsConstants.S_ISVTX) != 0) {
                if ((mode and OsConstants.S_IXOTH) != 0) 't' else 'T'
            } else {
                if ((mode and OsConstants.S_IXOTH) != 0) 'x' else '-'
            }
        )
        return typeChar + String(chars)
    }

    private fun describePermissions(path: String): String {
        return try {
            val st = Os.lstat(path)
            val modeStr = formatMode(st.st_mode)
            val octal = Integer.toOctalString(st.st_mode and 0x0fff).padStart(4, '0')
            "$modeStr ($octal) • uid=${st.st_uid}, gid=${st.st_gid}"
        } catch (_: Throwable) {
            ""
        }
    }

    private fun applyAppStoragePermissions(file: File, isDir: Boolean) {
        if (!isAndroidAppSubpath(file.absolutePath)) return
        try {
            val parent = file.parentFile
            if (parent != null) {
                val parentStat = Os.lstat(parent.absolutePath)
                if (parentStat.st_gid == 1078 || parentStat.st_gid == 1079) {
                    try {
                        Os.chown(file.absolutePath, -1, parentStat.st_gid)
                    } catch (_: Throwable) {
                    }
                }
            }
            val mode = if (isDir) {
                OsConstants.S_ISGID or OsConstants.S_IRWXU or OsConstants.S_IRWXG
            } else {
                OsConstants.S_IRUSR or OsConstants.S_IWUSR or
                    OsConstants.S_IRGRP or OsConstants.S_IWGRP
            }
            Os.chmod(file.absolutePath, mode)
        } catch (_: Throwable) {
        }
    }

    private fun createDirsPreservingGroup(dir: File): Boolean {
        if (dir.exists()) return dir.isDirectory
        val parent = dir.parentFile
        if (parent != null && !parent.exists()) {
            if (!createDirsPreservingGroup(parent)) return false
        }
        val created = dir.mkdir()
        if (created || dir.isDirectory) {
            if (created) applyAppStoragePermissions(dir, isDir = true)
            return true
        }
        return false
    }

    private fun listCandidateFiles(path: String): Array<File>? {
        File(path).listFiles()?.let { return it }
        if (path.startsWith("/storage/emulated/0")) {
            val suffix = path.removePrefix("/storage/emulated/0")
            val alt = File("/mnt/user/0/emulated/0$suffix").listFiles()
            if (alt != null) {
                return alt.map { f ->
                    File("/storage/emulated/0$suffix/${f.name}")
                }.toTypedArray()
            }
        }
        return null
    }

    override fun listDirPage(
        path: String,
        showHidden: Boolean,
        offset: Int,
        limit: Int
    ): String {
        val result = JSONObject()
        return try {
            val dir = File(path)
            if (!dir.exists()) {
                result.put("ok", false)
                result.put("error", "Directory does not exist: $path")
                return result.toString()
            }
            if (!dir.isDirectory) {
                result.put("ok", false)
                result.put("error", "Not a directory: $path")
                return result.toString()
            }

            val rawList = listCandidateFiles(path)
            if (rawList == null) {
                val permInfo = describePermissions(path)
                val msg = if (permInfo.isNotEmpty()) {
                    "Permission denied by Android OS for UID ${Process.myUid()}.\n" +
                        "Folder info: $permInfo\n" +
                        "Android/Linux blocks non-root shells when an app-created subfolder lacks ext_data_rw group access."
                } else {
                    "Permission denied or cannot read: $path"
                }
                result.put("ok", false)
                result.put("error", msg)
                return result.toString()
            }

            val filtered = if (showHidden) {
                rawList.toList()
            } else {
                rawList.filter { !it.name.startsWith(".") }
            }

            val total = filtered.size
            val safeOffset = offset.coerceIn(0, total)
            val safeEnd = (safeOffset + limit).coerceAtMost(total)
            val countChildren = total <= 300

            val items = JSONArray()
            for (i in safeOffset until safeEnd) {
                val child = filtered[i]
                val isDir = child.isDirectory
                val obj = JSONObject()
                obj.put("path", child.absolutePath)
                obj.put("name", child.name)
                obj.put("isDirectory", isDir)
                obj.put("size", if (isDir) 0L else child.length())
                obj.put("modified", child.lastModified())
                obj.put(
                    "itemCount",
                    if (isDir && countChildren) (child.list()?.size ?: -1) else -1
                )
                items.put(obj)
            }

            result.put("ok", true)
            result.put("total", total)
            result.put("hasMore", safeEnd < total)
            result.put("items", items)
            result.toString()
        } catch (e: Throwable) {
            result.put("ok", false)
            result.put("error", e.message ?: e.toString())
            result.toString()
        }
    }

    override fun statPath(path: String): String {
        val obj = JSONObject()
        return try {
            val file = File(path)
            if (!file.exists()) {
                obj.put("exists", false)
                return obj.toString()
            }
            val isDir = file.isDirectory
            obj.put("exists", true)
            obj.put("path", file.absolutePath)
            obj.put("name", file.name)
            obj.put("isDirectory", isDir)
            obj.put("size", if (isDir) 0L else file.length())
            obj.put("modified", file.lastModified())
            val detailed = describePermissions(path)
            if (detailed.isNotEmpty()) {
                obj.put("permissions", detailed)
            } else {
                val perms = StringBuilder()
                perms.append(if (isDir) "d" else "-")
                perms.append(if (file.canRead()) "r" else "-")
                perms.append(if (file.canWrite()) "w" else "-")
                perms.append(if (file.canExecute()) "x" else "-")
                obj.put("permissions", perms.toString())
            }
            obj.toString()
        } catch (e: Throwable) {
            obj.put("exists", false)
            obj.put("error", e.message ?: e.toString())
            obj.toString()
        }
    }

    override fun exists(path: String): Boolean {
        return try {
            File(path).exists()
        } catch (_: Throwable) {
            false
        }
    }

    override fun isDirectory(path: String): Boolean {
        return try {
            File(path).isDirectory
        } catch (_: Throwable) {
            false
        }
    }

    override fun mkdirs(path: String): Boolean {
        return try {
            createDirsPreservingGroup(File(path))
        } catch (_: Throwable) {
            false
        }
    }

    override fun deletePath(path: String): Boolean {
        return try {
            val file = File(path)
            if (!file.exists()) return true
            if (file.isDirectory) {
                file.deleteRecursively()
            } else {
                file.delete()
            }
        } catch (_: Throwable) {
            false
        }
    }

    override fun renamePath(oldPath: String, newPath: String): Boolean {
        return try {
            val src = File(oldPath)
            val dst = File(newPath)
            if (!src.exists()) return false
            if (dst.exists()) return false
            src.renameTo(dst)
        } catch (_: Throwable) {
            false
        }
    }

    override fun copyPath(srcPath: String, destPath: String): Boolean {
        return try {
            val src = File(srcPath)
            val dst = File(destPath)
            if (!src.exists()) return false

            if (src.isDirectory) {
                val srcCanonical = src.canonicalPath
                val dstCanonical = dst.canonicalPath
                if (dstCanonical == srcCanonical ||
                    dstCanonical.startsWith("$srcCanonical/")
                ) {
                    return false
                }
                if (!createDirsPreservingGroup(dst)) return false
                val children = src.listFiles() ?: return false
                for (child in children) {
                    val ok = copyPath(
                        child.absolutePath,
                        File(dst, child.name).absolutePath
                    )
                    if (!ok) return false
                }
                true
            } else {
                dst.parentFile?.let { parent ->
                    if (!parent.exists()) createDirsPreservingGroup(parent)
                }
                FileInputStream(src).use { input ->
                    FileOutputStream(dst).use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                        output.flush()
                    }
                }
                applyAppStoragePermissions(dst, isDir = false)
                true
            }
        } catch (_: Throwable) {
            false
        }
    }

    override fun movePath(srcPath: String, destPath: String): Boolean {
        return try {
            val src = File(srcPath)
            val dst = File(destPath)
            if (!src.exists()) return false
            dst.parentFile?.let { parent ->
                if (!parent.exists()) createDirsPreservingGroup(parent)
            }
            if (src.renameTo(dst)) {
                applyAppStoragePermissions(dst, isDir = dst.isDirectory)
                return true
            }
            if (copyPath(srcPath, destPath)) {
                return deletePath(srcPath)
            }
            false
        } catch (_: Throwable) {
            false
        }
    }

    override fun searchFiles(
        basePath: String,
        query: String,
        recursive: Boolean,
        limit: Int
    ): String {
        val result = JSONArray()
        return try {
            val root = File(basePath)
            if (!root.exists() || !root.isDirectory || query.isEmpty()) {
                return result.toString()
            }

            val q = query.lowercase()
            val queue = ArrayDeque<File>()
            queue.add(root)

            while (queue.isNotEmpty() && result.length() < limit) {
                val dir = queue.removeFirst()
                val children = dir.listFiles() ?: continue
                for (child in children) {
                    if (child.name.lowercase().contains(q)) {
                        val isDir = child.isDirectory
                        val obj = JSONObject()
                        obj.put("path", child.absolutePath)
                        obj.put("name", child.name)
                        obj.put("isDirectory", isDir)
                        obj.put("size", if (isDir) 0L else child.length())
                        obj.put("modified", child.lastModified())
                        result.put(obj)
                        if (result.length() >= limit) break
                    }
                    if (recursive && child.isDirectory) {
                        queue.addLast(child)
                    }
                }
            }
            result.toString()
        } catch (_: Throwable) {
            result.toString()
        }
    }

    override fun zipPaths(srcPathsJson: String, destZipPath: String): String {
        return try {
            val arr = JSONArray(srcPathsJson)
            val destFile = File(destZipPath)
            destFile.parentFile?.let { parent ->
                if (!parent.exists()) createDirsPreservingGroup(parent)
            }
            ZipOutputStream(BufferedOutputStream(FileOutputStream(destFile))).use { zos ->
                for (i in 0 until arr.length()) {
                    val srcFile = File(arr.getString(i))
                    if (!srcFile.exists()) {
                        return "Source not found: ${srcFile.absolutePath}"
                    }
                    addFileToZip(zos, srcFile, srcFile.name)
                }
            }
            applyAppStoragePermissions(destFile, isDir = false)
            "OK"
        } catch (e: Throwable) {
            e.message ?: e.toString()
        }
    }

    private fun addFileToZip(zos: ZipOutputStream, file: File, entryName: String) {
        if (file.isDirectory) {
            val dirEntryName = if (entryName.endsWith("/")) entryName else "$entryName/"
            val children = file.listFiles()
            if (children == null || children.isEmpty()) {
                zos.putNextEntry(ZipEntry(dirEntryName))
                zos.closeEntry()
            } else {
                for (child in children) {
                    addFileToZip(zos, child, "$dirEntryName${child.name}")
                }
            }
        } else {
            zos.putNextEntry(ZipEntry(entryName))
            BufferedInputStream(FileInputStream(file)).use { bis ->
                val buffer = ByteArray(65536)
                while (true) {
                    val read = bis.read(buffer)
                    if (read <= 0) break
                    zos.write(buffer, 0, read)
                }
            }
            zos.closeEntry()
        }
    }

    override fun unzipFile(zipPath: String, destDirPath: String): String {
        return try {
            val zipFile = File(zipPath)
            if (!zipFile.exists() || !zipFile.isFile) {
                return "ZIP file not found: $zipPath"
            }
            val destDir = File(destDirPath)
            if (!createDirsPreservingGroup(destDir)) {
                return "Could not create destination folder: $destDirPath"
            }
            val canonicalDest = destDir.canonicalPath
            ZipInputStream(BufferedInputStream(FileInputStream(zipFile))).use { zis ->
                val buffer = ByteArray(65536)
                while (true) {
                    val entry = zis.nextEntry ?: break
                    val outFile = File(destDir, entry.name)
                    val outCanonical = outFile.canonicalPath
                    if (outCanonical != canonicalDest &&
                        !outCanonical.startsWith("$canonicalDest${File.separator}")
                    ) {
                        return "Blocked unsafe zip path: ${entry.name}"
                    }
                    if (entry.isDirectory) {
                        createDirsPreservingGroup(outFile)
                    } else {
                        outFile.parentFile?.let { parent ->
                            if (!parent.exists()) createDirsPreservingGroup(parent)
                        }
                        BufferedOutputStream(FileOutputStream(outFile)).use { bos ->
                            while (true) {
                                val read = zis.read(buffer)
                                if (read <= 0) break
                                bos.write(buffer, 0, read)
                            }
                            bos.flush()
                        }
                        applyAppStoragePermissions(outFile, isDir = false)
                    }
                    zis.closeEntry()
                }
            }
            "OK"
        } catch (e: Throwable) {
            e.message ?: e.toString()
        }
    }

    override fun listZipEntries(zipPath: String): String {
        val result = JSONObject()
        return try {
            val file = File(zipPath)
            if (!file.exists() || !file.isFile) {
                result.put("ok", false)
                result.put("error", "ZIP file not found")
                return result.toString()
            }
            val arr = JSONArray()
            ZipFile(file).use { zf ->
                val entries = zf.entries()
                var count = 0
                while (entries.hasMoreElements() && count < 3000) {
                    val e = entries.nextElement()
                    val obj = JSONObject()
                    obj.put("name", e.name)
                    obj.put("isDirectory", e.isDirectory)
                    obj.put("size", e.size)
                    obj.put("compressedSize", e.compressedSize)
                    obj.put("time", e.time)
                    arr.put(obj)
                    count++
                }
            }
            result.put("ok", true)
            result.put("entries", arr)
            result.toString()
        } catch (e: Throwable) {
            result.put("ok", false)
            result.put("error", e.message ?: e.toString())
            result.toString()
        }
    }

    override fun extractZipEntries(
        zipPath: String,
        entryNamesJson: String,
        destDirPath: String
    ): String {
        return try {
            val file = File(zipPath)
            if (!file.exists() || !file.isFile) return "ZIP file not found"
            val destDir = File(destDirPath)
            if (!createDirsPreservingGroup(destDir)) {
                return "Could not create destination folder"
            }
            val canonicalDest = destDir.canonicalPath
            val targets = mutableSetOf<String>()
            val arr = JSONArray(entryNamesJson)
            for (i in 0 until arr.length()) {
                targets.add(arr.getString(i))
            }

            ZipFile(file).use { zf ->
                val entries = zf.entries()
                val buffer = ByteArray(65536)
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    val match = targets.isEmpty() || targets.any { t ->
                        entry.name == t ||
                            (t.endsWith("/") && entry.name.startsWith(t)) ||
                            (!t.endsWith("/") && entry.name.startsWith("$t/"))
                    }
                    if (!match) continue

                    val outFile = File(destDir, entry.name)
                    val outCanonical = outFile.canonicalPath
                    if (outCanonical != canonicalDest &&
                        !outCanonical.startsWith("$canonicalDest${File.separator}")
                    ) {
                        return "Blocked unsafe zip path: ${entry.name}"
                    }
                    if (entry.isDirectory) {
                        createDirsPreservingGroup(outFile)
                    } else {
                        outFile.parentFile?.let { p ->
                            if (!p.exists()) createDirsPreservingGroup(p)
                        }
                        zf.getInputStream(entry).use { input ->
                            BufferedOutputStream(FileOutputStream(outFile)).use { bos ->
                                while (true) {
                                    val read = input.read(buffer)
                                    if (read <= 0) break
                                    bos.write(buffer, 0, read)
                                }
                                bos.flush()
                            }
                        }
                        applyAppStoragePermissions(outFile, isDir = false)
                    }
                }
            }
            "OK"
        } catch (e: Throwable) {
            e.message ?: e.toString()
        }
    }

    override fun computeFolderStats(path: String): String {
        val obj = JSONObject()
        return try {
            val root = File(path)
            if (!root.exists() || !root.isDirectory) {
                obj.put("ok", false)
                obj.put("error", "Not a directory")
                return obj.toString()
            }
            var totalBytes = 0L
            var fileCount = 0
            var folderCount = 0
            val queue = ArrayDeque<File>()
            queue.add(root)
            while (queue.isNotEmpty()) {
                val dir = queue.removeFirst()
                val children = dir.listFiles() ?: continue
                for (child in children) {
                    if (child.isDirectory) {
                        folderCount++
                        queue.addLast(child)
                    } else {
                        fileCount++
                        totalBytes += child.length()
                    }
                }
            }
            obj.put("ok", true)
            obj.put("totalBytes", totalBytes)
            obj.put("fileCount", fileCount)
            obj.put("folderCount", folderCount)
            obj.toString()
        } catch (e: Throwable) {
            obj.put("ok", false)
            obj.put("error", e.message ?: e.toString())
            obj.toString()
        }
    }

    override fun readHexChunk(path: String, offset: Long, length: Int): String {
        val obj = JSONObject()
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile) {
                obj.put("ok", false)
                obj.put("error", "File not found")
                return obj.toString()
            }
            val totalSize = file.length()
            val safeOffset = offset.coerceIn(0L, totalSize)
            val safeLen = length.coerceIn(0, 16384)
            val buf = ByteArray(safeLen)
            var bytesRead = 0
            RandomAccessFile(file, "r").use { raf ->
                raf.seek(safeOffset)
                while (bytesRead < safeLen) {
                    val r = raf.read(buf, bytesRead, safeLen - bytesRead)
                    if (r <= 0) break
                    bytesRead += r
                }
            }
            val sb = StringBuilder(bytesRead * 2)
            for (i in 0 until bytesRead) {
                sb.append("%02x".format(buf[i]))
            }
            obj.put("ok", true)
            obj.put("totalSize", totalSize)
            obj.put("offset", safeOffset)
            obj.put("bytesHex", sb.toString())
            obj.toString()
        } catch (e: Throwable) {
            obj.put("ok", false)
            obj.put("error", e.message ?: e.toString())
            obj.toString()
        }
    }
}
