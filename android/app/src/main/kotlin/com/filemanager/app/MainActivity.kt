package com.filemanager.app

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.net.Uri
import android.os.IBinder
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import rikka.shizuku.Shizuku
import java.io.File
import java.util.concurrent.Executors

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
        val destFile = File(previewDir, "${System.currentTimeMillis()}_$fileName")
        val ok = copyPrivileged(srcPath, destFile.absolutePath)
        return if (ok && destFile.exists()) destFile.absolutePath else null
    }
}
