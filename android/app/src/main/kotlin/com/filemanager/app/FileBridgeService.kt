package com.filemanager.app

import android.os.Process
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.ArrayDeque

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

            val rawList = dir.listFiles()
            if (rawList == null) {
                result.put("ok", false)
                result.put("error", "Permission denied or cannot read: $path")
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
            val perms = StringBuilder()
            perms.append(if (isDir) "d" else "-")
            perms.append(if (file.canRead()) "r" else "-")
            perms.append(if (file.canWrite()) "w" else "-")
            perms.append(if (file.canExecute()) "x" else "-")
            obj.put("permissions", perms.toString())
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
            val dir = File(path)
            if (dir.exists()) dir.isDirectory else dir.mkdirs()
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
                if (!dst.exists() && !dst.mkdirs()) return false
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
                    if (!parent.exists()) parent.mkdirs()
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
                if (!parent.exists()) parent.mkdirs()
            }
            if (src.renameTo(dst)) {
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
}
