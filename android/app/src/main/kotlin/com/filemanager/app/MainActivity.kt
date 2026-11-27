package com.filemanager.app

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.StatFs
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import rikka.shizuku.Shizuku
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.ArrayDeque
import java.util.concurrent.Executors
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.filemanager.app/privileged_fs"
        private const val SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"
        private const val REQ_CODE_SHIZUKU = 2101
        private const val REQ_CODE_SAF_TREE = 2102
    }

    private val executor = Executors.newCachedThreadPool()
    private val shizukuLock = Any()

    @Volatile
    private var bridgeService: IFileBridgeService? = null

    @Volatile
    private var isBindingService = false

    private var pendingShizukuResult: MethodChannel.Result? = null
    private var pendingSafResult: MethodChannel.Result? = null

    private val userServiceArgs by lazy {
        Shizuku.UserServiceArgs(
            ComponentName(packageName, FileBridgeService::class.java.name)
        )
            .daemon(false)
            .processNameSuffix("shizuku_fs")
            .debuggable(false)
            .version(1)
            .tag("file_bridge_service")
    }

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            bridgeService = IFileBridgeService.Stub.asInterface(service)
            isBindingService = false
            completePendingShizuku()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            bridgeService = null
            isBindingService = false
        }
    }

    private fun completePendingShizuku() {
        val res = synchronized(shizukuLock) {
            val r = pendingShizukuResult
            pendingShizukuResult = null
            r
        } ?: return
        runOnUiThread {
            res.success(buildShizukuStatusMap())
        }
    }

    private val permissionResultListener =
        Shizuku.OnRequestPermissionResultListener { requestCode, grantResult ->
            if (requestCode == REQ_CODE_SHIZUKU) {
                if (grantResult == PackageManager.PERMISSION_GRANTED) {
                    bindShizukuServiceInternal()
                } else {
                    completePendingShizuku()
                }
            }
        }

    private val binderReceivedListener = Shizuku.OnBinderReceivedListener {
        if (isShizukuPermitted() && bridgeService == null) {
            bindShizukuServiceInternal()
        }
    }

    private val binderDeadListener = Shizuku.OnBinderDeadListener {
        bridgeService = null
        isBindingService = false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        Shizuku.addRequestPermissionResultListener(permissionResultListener)
        Shizuku.addBinderReceivedListenerSticky(binderReceivedListener)
        Shizuku.addBinderDeadListener(binderDeadListener)

        if (isShizukuRunning() && isShizukuPermitted() && bridgeService == null) {
            bindShizukuServiceInternal()
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }
    }

    override fun onDestroy() {
        try {
            Shizuku.removeRequestPermissionResultListener(permissionResultListener)
            Shizuku.removeBinderReceivedListener(binderReceivedListener)
            Shizuku.removeBinderDeadListener(binderDeadListener)
            if (bridgeService != null) {
                Shizuku.unbindUserService(userServiceArgs, serviceConnection, true)
            }
        } catch (_: Throwable) {
        }
        bridgeService = null
        executor.shutdownNow()
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CODE_SAF_TREE) {
            val res = pendingSafResult
            pendingSafResult = null
            val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
            val granted = if (uri != null) {
                SafHelper.persistTreePermission(this, uri)
            } else {
                false
            }
            res?.success(
                mapOf(
                    "granted" to granted,
                    "uri" to (uri?.toString() ?: ""),
                    "persistedPaths" to SafHelper.getPersistedPaths(this)
                )
            )
        }
    }

    private fun isShizukuInstalled(): Boolean {
        return try {
            packageManager.getPackageInfo(SHIZUKU_PACKAGE, 0)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun isShizukuRunning(): Boolean {
        return try {
            Shizuku.pingBinder()
        } catch (_: Throwable) {
            false
        }
    }

    private fun isShizukuPermitted(): Boolean {
        return try {
            if (!isShizukuRunning()) return false
            if (Shizuku.isPreV11()) return false
            Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }
    }

    private fun bindShizukuServiceInternal() {
        if (bridgeService != null) return
        if (!isShizukuRunning() || !isShizukuPermitted()) return
        if (isBindingService) return
        isBindingService = true
        try {
            Shizuku.bindUserService(userServiceArgs, serviceConnection)
        } catch (_: Throwable) {
            isBindingService = false
            completePendingShizuku()
        }
    }

    private fun buildShizukuStatusMap(): Map<String, Any> {
        val installed = isShizukuInstalled()
        val running = isShizukuRunning()
        val permitted = isShizukuPermitted()
        val connected = bridgeService != null
        val uid = try {
            bridgeService?.fetchUid() ?: -1
        } catch (_: Throwable) {
            bridgeService = null
            -1
        }
        return mapOf(
            "installed" to installed,
            "running" to running,
            "permitted" to permitted,
            "connected" to (connected && uid != -1),
            "uid" to uid
        )
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getShizukuStatus" -> {
                if (isShizukuRunning() && isShizukuPermitted() && bridgeService == null) {
                    bindShizukuServiceInternal()
                }
                result.success(buildShizukuStatusMap())
            }

            "connectShizuku" -> {
                if (!isShizukuRunning()) {
                    result.success(buildShizukuStatusMap())
                    return
                }
                if (bridgeService != null) {
                    result.success(buildShizukuStatusMap())
                    return
                }
                completePendingShizuku()
                synchronized(shizukuLock) {
                    pendingShizukuResult = result
                }

                if (!isShizukuPermitted()) {
                    try {
                        Shizuku.requestPermission(REQ_CODE_SHIZUKU)
                    } catch (_: Throwable) {
                        completePendingShizuku()
                    }
                } else {
                    bindShizukuServiceInternal()
                    // Safety timeout in case service binding stalls
                    executor.execute {
                        try {
                            Thread.sleep(4000)
                        } catch (_: InterruptedException) {
                            return@execute
                        }
                        completePendingShizuku()
                    }
                }
            }

            "openShizukuApp" -> {
                val launchIntent = packageManager.getLaunchIntentForPackage(SHIZUKU_PACKAGE)
                if (launchIntent != null) {
                    launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(launchIntent)
                    result.success(true)
                } else {
                    val storeIntent = Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse("https://shizuku.rikka.app/")
                    ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                    try {
                        startActivity(storeIntent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
            }

            "openWirelessDebugging" -> {
                try {
                    val intent = Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }

            "requestSafTree" -> {
                val targetPath = call.argument<String>("path")
                pendingSafResult?.success(mapOf("granted" to false, "uri" to ""))
                pendingSafResult = result
                try {
                    val intent = SafHelper.createOpenDocumentTreeIntent(targetPath)
                    startActivityForResult(intent, REQ_CODE_SAF_TREE)
                } catch (_: Throwable) {
                    pendingSafResult = null
                    result.success(mapOf("granted" to false, "uri" to ""))
                }
            }

            "hasSafAccess" -> {
                val path = call.argument<String>("path") ?: ""
                result.success(SafHelper.hasSafAccess(this, path))
            }

            "getSafPersistedPaths" -> {
                result.success(SafHelper.getPersistedPaths(this))
            }

            "listDir" -> {
                val path = call.argument<String>("path") ?: ""
                val showHidden = call.argument<Boolean>("showHidden") ?: false
                executor.execute {
                    val response = listDirPrivileged(path, showHidden)
                    runOnUiThread { result.success(response) }
                }
            }

            "statPath" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val response = statPrivileged(path)
                    runOnUiThread { result.success(response) }
                }
            }

            "exists" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val exists = existsPrivileged(path)
                    runOnUiThread { result.success(exists) }
                }
            }

            "isDirectory" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val isDir = isDirectoryPrivileged(path)
                    runOnUiThread { result.success(isDir) }
                }
            }

            "mkdirs" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val ok = mkdirsPrivileged(path)
                    runOnUiThread { result.success(ok) }
                }
            }

            "deletePath" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val ok = deletePrivileged(path)
                    runOnUiThread { result.success(ok) }
                }
            }

            "renamePath" -> {
                val oldPath = call.argument<String>("oldPath") ?: ""
                val newName = call.argument<String>("newName") ?: ""
                executor.execute {
                    val ok = renamePrivileged(oldPath, newName)
                    runOnUiThread { result.success(ok) }
                }
            }

            "copyPath" -> {
                val srcPath = call.argument<String>("srcPath") ?: ""
                val destPath = call.argument<String>("destPath") ?: ""
                executor.execute {
                    val ok = copyPrivileged(srcPath, destPath)
                    runOnUiThread { result.success(ok) }
                }
            }

            "movePath" -> {
                val srcPath = call.argument<String>("srcPath") ?: ""
                val destPath = call.argument<String>("destPath") ?: ""
                executor.execute {
                    val ok = movePrivileged(srcPath, destPath)
                    runOnUiThread { result.success(ok) }
                }
            }

            "searchFiles" -> {
                val basePath = call.argument<String>("basePath") ?: ""
                val query = call.argument<String>("query") ?: ""
                val recursive = call.argument<Boolean>("recursive") ?: false
                val limit = call.argument<Int>("limit") ?: 300
                executor.execute {
                    val list = searchPrivileged(basePath, query, recursive, limit)
                    runOnUiThread { result.success(list) }
                }
            }

            "prepareTempCopy" -> {
                val srcPath = call.argument<String>("srcPath") ?: ""
                executor.execute {
                    val tempPath = prepareTempCopyPrivileged(srcPath)
                    runOnUiThread { result.success(tempPath) }
                }
            }

            "getDiskSpace" -> {
                val path = call.argument<String>("path") ?: "/storage/emulated/0"
                executor.execute {
                    val info = computeDiskSpace(path)
                    runOnUiThread { result.success(info) }
                }
            }

            "zipPaths" -> {
                val srcPaths = call.argument<List<String>>("srcPaths") ?: emptyList()
                val destZipPath = call.argument<String>("destZipPath") ?: ""
                executor.execute {
                    val res = zipPathsAll(srcPaths, destZipPath)
                    runOnUiThread { result.success(res) }
                }
            }

            "unzipFile" -> {
                val zipPath = call.argument<String>("zipPath") ?: ""
                val destDirPath = call.argument<String>("destDirPath") ?: ""
                executor.execute {
                    val res = unzipFileAll(zipPath, destDirPath)
                    runOnUiThread { result.success(res) }
                }
            }

            "computeFileHashes" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val res = computeHashesAll(path)
                    runOnUiThread { result.success(res) }
                }
            }

            "getApkInfo" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val res = extractApkInfo(path)
                    runOnUiThread { result.success(res) }
                }
            }

            "listZipEntries" -> {
                val zipPath = call.argument<String>("zipPath") ?: ""
                executor.execute {
                    val res = listZipEntriesAll(zipPath)
                    runOnUiThread { result.success(res) }
                }
            }

            "extractZipEntries" -> {
                val zipPath = call.argument<String>("zipPath") ?: ""
                val entryNames = call.argument<List<String>>("entryNames") ?: emptyList()
                val destDirPath = call.argument<String>("destDirPath") ?: ""
                executor.execute {
                    val res = extractZipEntriesAll(zipPath, entryNames, destDirPath)
                    runOnUiThread { result.success(res) }
                }
            }

            "computeFolderStats" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    val res = computeFolderStatsAll(path)
                    runOnUiThread { result.success(res) }
                }
            }

            "readHexChunk" -> {
                val path = call.argument<String>("path") ?: ""
                val offset = (call.argument<Number>("offset"))?.toLong() ?: 0L
                val length = call.argument<Int>("length") ?: 4096
                executor.execute {
                    val res = readHexChunkAll(path, offset, length)
                    runOnUiThread { result.success(res) }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun getActiveBridge(): IFileBridgeService? {
        val svc = bridgeService ?: return null
        return try {
            if (svc.asBinder().isBinderAlive) svc else {
                bridgeService = null
                null
            }
        } catch (_: Throwable) {
            bridgeService = null
            null
        }
    }

    private fun listDirPrivileged(path: String, showHidden: Boolean): Map<String, Any?> {
        // 1. Try Shizuku first if connected
        getActiveBridge()?.let { svc ->
            try {
                val items = mutableListOf<Map<String, Any>>()
                var offset = 0
                val pageSize = 200
                while (true) {
                    val jsonStr = svc.listDirPage(path, showHidden, offset, pageSize)
                    val obj = JSONObject(jsonStr)
                    if (!obj.optBoolean("ok", false)) {
                        return mapOf(
                            "ok" to false,
                            "source" to "shizuku",
                            "error" to obj.optString("error", "Shizuku list failed")
                        )
                    }
                    val arr = obj.getJSONArray("items")
                    for (i in 0 until arr.length()) {
                        val item = arr.getJSONObject(i)
                        items.add(
                            mapOf(
                                "path" to item.getString("path"),
                                "name" to item.getString("name"),
                                "isDirectory" to item.getBoolean("isDirectory"),
                                "size" to item.getLong("size"),
                                "modified" to item.getLong("modified"),
                                "itemCount" to item.optInt("itemCount", -1),
                                "source" to "shizuku"
                            )
                        )
                    }
                    if (!obj.optBoolean("hasMore", false)) break
                    offset += pageSize
                }
                return mapOf("ok" to true, "source" to "shizuku", "items" to items)
            } catch (_: Throwable) {
                bridgeService = null
            }
        }

        // 2. Fallback to SAF
        val (safEntries, safError) = SafHelper.listDirectory(this, path, showHidden)
        if (safEntries != null) {
            val items = safEntries.map { entry ->
                mapOf(
                    "path" to entry.path,
                    "name" to entry.name,
                    "isDirectory" to entry.isDirectory,
                    "size" to entry.size,
                    "modified" to entry.modified,
                    "itemCount" to entry.itemCount,
                    "source" to "saf"
                )
            }
            return mapOf("ok" to true, "source" to "saf", "items" to items)
        }

        return mapOf(
            "ok" to false,
            "source" to "none",
            "error" to (safError ?: "Permission denied")
        )
    }

    private fun statPrivileged(path: String): Map<String, Any?> {
        getActiveBridge()?.let { svc ->
            try {
                val obj = JSONObject(svc.statPath(path))
                if (obj.optBoolean("exists", false)) {
                    return mapOf(
                        "exists" to true,
                        "path" to obj.optString("path", path),
                        "name" to obj.optString("name", ""),
                        "isDirectory" to obj.optBoolean("isDirectory", false),
                        "size" to obj.optLong("size", 0L),
                        "modified" to obj.optLong("modified", 0L),
                        "permissions" to obj.optString("permissions", "----"),
                        "source" to "shizuku"
                    )
                }
            } catch (_: Throwable) {
            }
        }

        SafHelper.statSaf(this, path)?.let { info ->
            return mapOf(
                "exists" to true,
                "path" to path,
                "name" to info.name,
                "isDirectory" to info.isDirectory,
                "size" to info.size,
                "modified" to info.modified,
                "permissions" to if (info.isDirectory) "drwx" else "-rw-",
                "source" to "saf"
            )
        }

        return mapOf("exists" to false)
    }

    private fun existsPrivileged(path: String): Boolean {
        if (File(path).exists()) return true
        getActiveBridge()?.let { svc ->
            try {
                if (svc.exists(path)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.statSaf(this, path) != null
    }

    private fun isDirectoryPrivileged(path: String): Boolean {
        val f = File(path)
        if (f.exists()) return f.isDirectory
        getActiveBridge()?.let { svc ->
            try {
                return svc.isDirectory(path)
            } catch (_: Throwable) {
            }
        }
        return SafHelper.statSaf(this, path)?.isDirectory ?: false
    }

    private fun mkdirsPrivileged(path: String): Boolean {
        getActiveBridge()?.let { svc ->
            try {
                if (svc.mkdirs(path)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.mkdirs(this, path)
    }

    private fun deletePrivileged(path: String): Boolean {
        getActiveBridge()?.let { svc ->
            try {
                if (svc.deletePath(path)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.deletePath(this, path)
    }

    private fun renamePrivileged(oldPath: String, newName: String): Boolean {
        val norm = SafHelper.normalizePath(oldPath)
        val parent = norm.substringBeforeLast('/', "")
        val newPath = if (parent.isEmpty()) "/$newName" else "$parent/$newName"

        getActiveBridge()?.let { svc ->
            try {
                if (svc.renamePath(norm, newPath)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.renamePath(this, norm, newName)
    }

    private fun copyPrivileged(srcPath: String, destPath: String): Boolean {
        getActiveBridge()?.let { svc ->
            try {
                if (svc.copyPath(srcPath, destPath)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.copyPath(this, srcPath, destPath)
    }

    private fun movePrivileged(srcPath: String, destPath: String): Boolean {
        getActiveBridge()?.let { svc ->
            try {
                if (svc.movePath(srcPath, destPath)) return true
            } catch (_: Throwable) {
            }
        }
        return SafHelper.movePath(this, srcPath, destPath)
    }

    private fun searchPrivileged(
        basePath: String,
        query: String,
        recursive: Boolean,
        limit: Int
    ): List<Map<String, Any>> {
        getActiveBridge()?.let { svc ->
            try {
                val arr = JSONArray(svc.searchFiles(basePath, query, recursive, limit))
                val out = mutableListOf<Map<String, Any>>()
                for (i in 0 until arr.length()) {
                    val obj = arr.getJSONObject(i)
                    out.add(
                        mapOf(
                            "path" to obj.getString("path"),
                            "name" to obj.getString("name"),
                            "isDirectory" to obj.getBoolean("isDirectory"),
                            "size" to obj.getLong("size"),
                            "modified" to obj.getLong("modified"),
                            "itemCount" to -1,
                            "source" to "shizuku"
                        )
                    )
                }
                return out
            } catch (_: Throwable) {
            }
        }

        return SafHelper.searchFiles(this, basePath, query, recursive, limit).map { entry ->
            mapOf(
                "path" to entry.path,
                "name" to entry.name,
                "isDirectory" to entry.isDirectory,
                "size" to entry.size,
                "modified" to entry.modified,
                "itemCount" to entry.itemCount,
                "source" to "saf"
            )
        }
    }

    private fun prepareTempCopyPrivileged(srcPath: String): String? {
        val fileName = SafHelper.normalizePath(srcPath).substringAfterLast('/')
        val previewDir = File(cacheDir, "preview_files")
        if (!previewDir.exists()) previewDir.mkdirs()
        // Clean up old temp files (> 1 hour)
        val cutoff = System.currentTimeMillis() - 3600_000L
        previewDir.listFiles()?.forEach { f ->
            if (f.lastModified() < cutoff) f.deleteRecursively()
        }
        val destFile = File(previewDir, "${System.currentTimeMillis()}_$fileName")
        val ok = copyPrivileged(srcPath, destFile.absolutePath)
        return if (ok && destFile.exists()) destFile.absolutePath else null
    }

    private fun isRestrictedPath(path: String): Boolean {
        val lower = SafHelper.normalizePath(path).lowercase()
        return lower.contains("/android/data") || lower.contains("/android/obb")
    }

    private fun computeDiskSpace(rawPath: String): Map<String, Long> {
        return try {
            var dir = File(SafHelper.normalizePath(rawPath))
            while (!dir.exists() && dir.parentFile != null) {
                dir = dir.parentFile!!
            }
            val stat = StatFs(if (dir.exists()) dir.absolutePath else "/storage/emulated/0")
            val total = stat.totalBytes
            val free = stat.availableBytes
            val used = (total - free).coerceAtLeast(0L)
            mapOf("totalBytes" to total, "freeBytes" to free, "usedBytes" to used)
        } catch (_: Throwable) {
            mapOf("totalBytes" to 0L, "freeBytes" to 0L, "usedBytes" to 0L)
        }
    }

    private fun zipPathsAll(srcPaths: List<String>, rawDestZipPath: String): Map<String, Any?> {
        if (srcPaths.isEmpty() || rawDestZipPath.isBlank()) {
            return mapOf("ok" to false, "error" to "Invalid source or destination zip path")
        }
        val destZipPath = SafHelper.normalizePath(rawDestZipPath)
        val needsPriv = isRestrictedPath(destZipPath) ||
            srcPaths.any { isRestrictedPath(it) || !File(it).canRead() }

        if (needsPriv) {
            getActiveBridge()?.let { svc ->
                try {
                    val res = svc.zipPaths(JSONArray(srcPaths).toString(), destZipPath)
                    return if (res == "OK") {
                        mapOf("ok" to true)
                    } else {
                        mapOf("ok" to false, "error" to res)
                    }
                } catch (_: Throwable) {
                }
            }
        }

        // Local direct zip if all readable & dest writable
        if (!needsPriv) {
            try {
                val destFile = File(destZipPath)
                destFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
                ZipOutputStream(BufferedOutputStream(FileOutputStream(destFile))).use { zos ->
                    for (rawSrc in srcPaths) {
                        val f = File(SafHelper.normalizePath(rawSrc))
                        if (!f.exists()) {
                            return mapOf("ok" to false, "error" to "Source not found: ${f.path}")
                        }
                        addLocalFileToZip(zos, f, f.name)
                    }
                }
                return mapOf("ok" to true)
            } catch (e: Throwable) {
                return mapOf("ok" to false, "error" to (e.message ?: e.toString()))
            }
        }

        // SAF staging fallback
        val stageDir = File(cacheDir, "zip_stage_${System.currentTimeMillis()}")
        return try {
            stageDir.mkdirs()
            val stagedZip = File(stageDir, "archive.zip")
            ZipOutputStream(BufferedOutputStream(FileOutputStream(stagedZip))).use { zos ->
                for (rawSrc in srcPaths) {
                    val norm = SafHelper.normalizePath(rawSrc)
                    val name = norm.substringAfterLast('/')
                    val localOrStaged = if (File(norm).exists() && File(norm).canRead()) {
                        File(norm)
                    } else {
                        val copyTarget = File(stageDir, name)
                        if (!copyPrivileged(norm, copyTarget.absolutePath)) {
                            return mapOf("ok" to false, "error" to "Cannot read source: $norm")
                        }
                        copyTarget
                    }
                    addLocalFileToZip(zos, localOrStaged, name)
                }
            }
            val copied = copyPrivileged(stagedZip.absolutePath, destZipPath)
            if (copied) {
                mapOf("ok" to true)
            } else {
                mapOf("ok" to false, "error" to "Could not write ZIP to $destZipPath")
            }
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            stageDir.deleteRecursively()
        }
    }

    private fun addLocalFileToZip(zos: ZipOutputStream, file: File, entryName: String) {
        if (file.isDirectory) {
            val dirEntryName = if (entryName.endsWith("/")) entryName else "$entryName/"
            val children = file.listFiles()
            if (children == null || children.isEmpty()) {
                zos.putNextEntry(ZipEntry(dirEntryName))
                zos.closeEntry()
            } else {
                for (child in children) {
                    addLocalFileToZip(zos, child, "$dirEntryName${child.name}")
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

    private fun unzipFileAll(rawZipPath: String, rawDestDirPath: String): Map<String, Any?> {
        val zipPath = SafHelper.normalizePath(rawZipPath)
        val destDirPath = SafHelper.normalizePath(rawDestDirPath)
        val needsPriv = isRestrictedPath(zipPath) ||
            isRestrictedPath(destDirPath) ||
            !File(zipPath).canRead()

        if (needsPriv) {
            getActiveBridge()?.let { svc ->
                try {
                    val res = svc.unzipFile(zipPath, destDirPath)
                    return if (res == "OK") {
                        mapOf("ok" to true)
                    } else {
                        mapOf("ok" to false, "error" to res)
                    }
                } catch (_: Throwable) {
                }
            }
        }

        if (!needsPriv) {
            return extractLocalZip(File(zipPath), File(destDirPath))
        }

        val stageDir = File(cacheDir, "unzip_stage_${System.currentTimeMillis()}")
        return try {
            stageDir.mkdirs()
            val readableZip = if (File(zipPath).canRead()) {
                File(zipPath)
            } else {
                val tmpZip = File(stageDir, "input.zip")
                if (!copyPrivileged(zipPath, tmpZip.absolutePath)) {
                    return mapOf("ok" to false, "error" to "Cannot read ZIP: $zipPath")
                }
                tmpZip
            }
            val extractDir = File(stageDir, "out")
            extractDir.mkdirs()
            val extractRes = extractLocalZip(readableZip, extractDir)
            if (extractRes["ok"] != true) return extractRes

            if (!mkdirsPrivileged(destDirPath)) {
                return mapOf("ok" to false, "error" to "Cannot create destination: $destDirPath")
            }
            extractDir.listFiles()?.forEach { child ->
                if (!copyPrivileged(child.absolutePath, "$destDirPath/${child.name}")) {
                    return mapOf("ok" to false, "error" to "Failed copying extracted ${child.name}")
                }
            }
            mapOf("ok" to true)
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            stageDir.deleteRecursively()
        }
    }

    private fun extractLocalZip(zipFile: File, destDir: File): Map<String, Any?> {
        return try {
            if (!destDir.exists()) destDir.mkdirs()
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
                        return mapOf("ok" to false, "error" to "Blocked unsafe zip path: ${entry.name}")
                    }
                    if (entry.isDirectory) {
                        outFile.mkdirs()
                    } else {
                        outFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
                        BufferedOutputStream(FileOutputStream(outFile)).use { bos ->
                            while (true) {
                                val read = zis.read(buffer)
                                if (read <= 0) break
                                bos.write(buffer, 0, read)
                            }
                            bos.flush()
                        }
                    }
                    zis.closeEntry()
                }
            }
            mapOf("ok" to true)
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        }
    }

    private fun computeHashesAll(rawPath: String): Map<String, Any?> {
        val path = SafHelper.normalizePath(rawPath)
        var tempFile: File? = null
        return try {
            val targetFile = if (!isRestrictedPath(path) && File(path).canRead()) {
                File(path)
            } else {
                val tmpPath = prepareTempCopyPrivileged(path)
                    ?: return mapOf("ok" to false, "error" to "Cannot read file")
                File(tmpPath).also { tempFile = it }
            }
            val md5 = MessageDigest.getInstance("MD5")
            val sha1 = MessageDigest.getInstance("SHA-1")
            val sha256 = MessageDigest.getInstance("SHA-256")
            val crc = CRC32()
            BufferedInputStream(FileInputStream(targetFile)).use { bis ->
                val buf = ByteArray(65536)
                while (true) {
                    val read = bis.read(buf)
                    if (read <= 0) break
                    md5.update(buf, 0, read)
                    sha1.update(buf, 0, read)
                    sha256.update(buf, 0, read)
                    crc.update(buf, 0, read)
                }
            }
            fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
            mapOf(
                "ok" to true,
                "md5" to md5.digest().toHex(),
                "sha1" to sha1.digest().toHex(),
                "sha256" to sha256.digest().toHex(),
                "crc32" to crc.value.toString(16).padStart(8, '0')
            )
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            tempFile?.delete()
        }
    }

    private fun extractApkInfo(rawPath: String): Map<String, Any?> {
        val path = SafHelper.normalizePath(rawPath)
        var tempFile: File? = null
        return try {
            val localPath = if (!isRestrictedPath(path) && File(path).canRead()) {
                path
            } else {
                val tmpPath = prepareTempCopyPrivileged(path)
                    ?: return mapOf("ok" to false, "error" to "Cannot read APK file")
                tempFile = File(tmpPath)
                tmpPath
            }
            val pm = packageManager
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageArchiveInfo(
                    localPath,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageArchiveInfo(localPath, 0)
            } ?: return mapOf("ok" to false, "error" to "Invalid or corrupt APK file")

            val appInfo = pkgInfo.applicationInfo?.apply {
                sourceDir = localPath
                publicSourceDir = localPath
            }
            val appName = appInfo?.loadLabel(pm)?.toString() ?: ""
            val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            mapOf(
                "ok" to true,
                "appName" to appName,
                "packageName" to pkgInfo.packageName,
                "versionName" to (pkgInfo.versionName ?: ""),
                "versionCode" to vCode,
                "minSdk" to (appInfo?.minSdkVersion ?: 0),
                "targetSdk" to (appInfo?.targetSdkVersion ?: 0)
            )
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            tempFile?.delete()
        }
    }

    private fun listZipEntriesAll(rawZipPath: String): Map<String, Any?> {
        val zipPath = SafHelper.normalizePath(rawZipPath)
        val needsPriv = isRestrictedPath(zipPath) || !File(zipPath).canRead()

        if (needsPriv) {
            getActiveBridge()?.let { svc ->
                try {
                    val obj = JSONObject(svc.listZipEntries(zipPath))
                    if (obj.optBoolean("ok", false)) {
                        val arr = obj.getJSONArray("entries")
                        val out = mutableListOf<Map<String, Any>>()
                        for (i in 0 until arr.length()) {
                            val item = arr.getJSONObject(i)
                            out.add(
                                mapOf(
                                    "name" to item.getString("name"),
                                    "isDirectory" to item.getBoolean("isDirectory"),
                                    "size" to item.getLong("size"),
                                    "compressedSize" to item.getLong("compressedSize"),
                                    "time" to item.getLong("time")
                                )
                            )
                        }
                        return mapOf("ok" to true, "entries" to out)
                    } else {
                        return mapOf(
                            "ok" to false,
                            "error" to obj.optString("error", "Could not read ZIP")
                        )
                    }
                } catch (_: Throwable) {
                }
            }
        }

        var tempFile: File? = null
        return try {
            val localFile = if (!needsPriv) {
                File(zipPath)
            } else {
                val tmpPath = prepareTempCopyPrivileged(zipPath)
                    ?: return mapOf("ok" to false, "error" to "Cannot read ZIP file")
                File(tmpPath).also { tempFile = it }
            }
            val out = mutableListOf<Map<String, Any>>()
            ZipFile(localFile).use { zf ->
                val entries = zf.entries()
                var count = 0
                while (entries.hasMoreElements() && count < 3000) {
                    val e = entries.nextElement()
                    out.add(
                        mapOf(
                            "name" to e.name,
                            "isDirectory" to e.isDirectory,
                            "size" to e.size,
                            "compressedSize" to e.compressedSize,
                            "time" to e.time
                        )
                    )
                    count++
                }
            }
            mapOf("ok" to true, "entries" to out)
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            tempFile?.delete()
        }
    }

    private fun extractZipEntriesAll(
        rawZipPath: String,
        entryNames: List<String>,
        rawDestDirPath: String
    ): Map<String, Any?> {
        if (entryNames.isEmpty()) {
            return unzipFileAll(rawZipPath, rawDestDirPath)
        }
        val zipPath = SafHelper.normalizePath(rawZipPath)
        val destDirPath = SafHelper.normalizePath(rawDestDirPath)
        val needsPriv = isRestrictedPath(zipPath) ||
            isRestrictedPath(destDirPath) ||
            !File(zipPath).canRead()

        if (needsPriv) {
            getActiveBridge()?.let { svc ->
                try {
                    val res = svc.extractZipEntries(
                        zipPath,
                        JSONArray(entryNames).toString(),
                        destDirPath
                    )
                    return if (res == "OK") {
                        mapOf("ok" to true)
                    } else {
                        mapOf("ok" to false, "error" to res)
                    }
                } catch (_: Throwable) {
                }
            }
        }

        val stageDir = File(cacheDir, "zip_part_${System.currentTimeMillis()}")
        return try {
            val readableZip = if (!needsPriv) {
                File(zipPath)
            } else {
                stageDir.mkdirs()
                val tmp = File(stageDir, "input.zip")
                if (!copyPrivileged(zipPath, tmp.absolutePath)) {
                    return mapOf("ok" to false, "error" to "Cannot read ZIP file")
                }
                tmp
            }

            val extractRoot = if (!needsPriv) {
                File(destDirPath)
            } else {
                File(stageDir, "out").apply { mkdirs() }
            }
            if (!extractRoot.exists()) extractRoot.mkdirs()

            val canonicalDest = extractRoot.canonicalPath
            ZipFile(readableZip).use { zf ->
                val entries = zf.entries()
                val buffer = ByteArray(65536)
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    val match = entryNames.any { t ->
                        entry.name == t ||
                            (t.endsWith("/") && entry.name.startsWith(t)) ||
                            (!t.endsWith("/") && entry.name.startsWith("$t/"))
                    }
                    if (!match) continue

                    val outFile = File(extractRoot, entry.name)
                    val outCanonical = outFile.canonicalPath
                    if (outCanonical != canonicalDest &&
                        !outCanonical.startsWith("$canonicalDest${File.separator}")
                    ) {
                        return mapOf("ok" to false, "error" to "Blocked unsafe zip path")
                    }
                    if (entry.isDirectory) {
                        outFile.mkdirs()
                    } else {
                        outFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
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
                    }
                }
            }

            if (needsPriv) {
                if (!mkdirsPrivileged(destDirPath)) {
                    return mapOf("ok" to false, "error" to "Cannot create destination folder")
                }
                extractRoot.listFiles()?.forEach { child ->
                    if (!copyPrivileged(child.absolutePath, "$destDirPath/${child.name}")) {
                        return mapOf("ok" to false, "error" to "Failed copying ${child.name}")
                    }
                }
            }
            mapOf("ok" to true)
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            stageDir.deleteRecursively()
        }
    }

    private fun computeFolderStatsAll(rawPath: String): Map<String, Any?> {
        val path = SafHelper.normalizePath(rawPath)
        val local = File(path)
        if (!isRestrictedPath(path) && local.exists() && local.isDirectory && local.canRead()) {
            return try {
                var totalBytes = 0L
                var fileCount = 0
                var folderCount = 0
                val queue = ArrayDeque<File>()
                queue.add(local)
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
                mapOf(
                    "ok" to true,
                    "totalBytes" to totalBytes,
                    "fileCount" to fileCount,
                    "folderCount" to folderCount
                )
            } catch (e: Throwable) {
                mapOf("ok" to false, "error" to (e.message ?: e.toString()))
            }
        }

        getActiveBridge()?.let { svc ->
            try {
                val obj = JSONObject(svc.computeFolderStats(path))
                if (obj.optBoolean("ok", false)) {
                    return mapOf(
                        "ok" to true,
                        "totalBytes" to obj.getLong("totalBytes"),
                        "fileCount" to obj.getInt("fileCount"),
                        "folderCount" to obj.getInt("folderCount")
                    )
                }
            } catch (_: Throwable) {
            }
        }

        // SAF fallback traversal
        return try {
            var totalBytes = 0L
            var fileCount = 0
            var folderCount = 0
            val queue = ArrayDeque<String>()
            queue.add(path)
            while (queue.isNotEmpty()) {
                val dirPath = queue.removeFirst()
                val (children, _) = SafHelper.listDirectory(this, dirPath, showHidden = true)
                if (children == null) continue
                for (child in children) {
                    if (child.isDirectory) {
                        folderCount++
                        queue.addLast(child.path)
                    } else {
                        fileCount++
                        totalBytes += child.size
                    }
                }
            }
            mapOf(
                "ok" to true,
                "totalBytes" to totalBytes,
                "fileCount" to fileCount,
                "folderCount" to folderCount
            )
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        }
    }

    private fun readHexChunkAll(rawPath: String, offset: Long, length: Int): Map<String, Any?> {
        val path = SafHelper.normalizePath(rawPath)
        val local = File(path)
        if (!isRestrictedPath(path) && local.exists() && local.isFile && local.canRead()) {
            return try {
                val totalSize = local.length()
                val safeOffset = offset.coerceIn(0L, totalSize)
                val safeLen = length.coerceIn(0, 16384)
                val buf = ByteArray(safeLen)
                var bytesRead = 0
                RandomAccessFile(local, "r").use { raf ->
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
                mapOf(
                    "ok" to true,
                    "totalSize" to totalSize,
                    "offset" to safeOffset,
                    "bytesHex" to sb.toString()
                )
            } catch (e: Throwable) {
                mapOf("ok" to false, "error" to (e.message ?: e.toString()))
            }
        }

        getActiveBridge()?.let { svc ->
            try {
                val obj = JSONObject(svc.readHexChunk(path, offset, length))
                if (obj.optBoolean("ok", false)) {
                    return mapOf(
                        "ok" to true,
                        "totalSize" to obj.getLong("totalSize"),
                        "offset" to obj.getLong("offset"),
                        "bytesHex" to obj.getString("bytesHex")
                    )
                }
            } catch (_: Throwable) {
            }
        }

        // SAF fallback
        var tempFile: File? = null
        return try {
            val tmpPath = prepareTempCopyPrivileged(path)
                ?: return mapOf("ok" to false, "error" to "Cannot read file")
            val tmp = File(tmpPath).also { tempFile = it }
            val totalSize = tmp.length()
            val safeOffset = offset.coerceIn(0L, totalSize)
            val safeLen = length.coerceIn(0, 16384)
            val buf = ByteArray(safeLen)
            var bytesRead = 0
            RandomAccessFile(tmp, "r").use { raf ->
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
            mapOf(
                "ok" to true,
                "totalSize" to totalSize,
                "offset" to safeOffset,
                "bytesHex" to sb.toString()
            )
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: e.toString()))
        } finally {
            tempFile?.delete()
        }
    }
}
