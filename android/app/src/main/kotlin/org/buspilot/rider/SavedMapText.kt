package org.buspilot.rider

import android.database.sqlite.SQLiteDatabase
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

/// Reads a style or TileJSON from MapLibre's database, for
/// `savedTileAddress` in Dart. Reading only: MapLibre has the file open and
/// is the only one to write to it.
object SavedMapText {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "org.buspilot.rider/map_store",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            val url = call.argument<String>("url")
            if (call.method != "read" || path == null || url == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                result.success(read(path, url))
            } catch (e: Exception) {
                result.error("unreadable", e.message, null)
            }
        }
    }

    private fun read(path: String, url: String): Map<String, Any>? {
        if (!File(path).exists()) return null
        // Never open this for writing: MapLibre brings its own SQLite, and
        // the two do not see each other's locks. A bad read only means "not
        // known". Without a handler of our own, Android deletes a database it takes
        // for damaged, for example when it is read in the middle of a write.
        val db = SQLiteDatabase.openDatabase(path, null, SQLiteDatabase.OPEN_READONLY) { }
        db.use {
            it.rawQuery("SELECT data, compressed FROM resources WHERE url = ?", arrayOf(url)).use { row ->
                if (!row.moveToFirst() || row.isNull(0)) return null
                return mapOf("data" to row.getBlob(0), "compressed" to (row.getInt(1) != 0))
            }
        }
    }
}
