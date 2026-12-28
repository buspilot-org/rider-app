import Flutter
import SQLite3

/// Reads a style or TileJSON from MapLibre's database, for
/// `savedTileAddress` in Dart. Reading only: MapLibre has the file open and
/// is the only one to write to it.
enum SavedMapText {
  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "org.buspilot.rider/map_store", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "read",
          let args = call.arguments as? [String: String],
          let path = args["path"], let url = args["url"]
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        DispatchQueue.global(qos: .utility).async {
          let row = read(path: path, url: url)
          DispatchQueue.main.async { result(row) }
        }
      }
  }

  private static func read(path: String, url: String) -> [String: Any]? {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
    sqlite3_busy_timeout(db, 1000)
    var query: OpaquePointer?
    defer { sqlite3_finalize(query) }
    let sql = "SELECT data, compressed FROM resources WHERE url = ?"
    // SQLITE_TRANSIENT: SQLite copies the text.
    let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
      sqlite3_bind_text(query, 1, url, -1, copy) == SQLITE_OK,
      sqlite3_step(query) == SQLITE_ROW,
      let bytes = sqlite3_column_blob(query, 0)
    else { return nil }
    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 0)))
    return [
      "data": FlutterStandardTypedData(bytes: data),
      "compressed": sqlite3_column_int(query, 1) != 0,
    ]
  }
}
