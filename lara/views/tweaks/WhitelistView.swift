//
//  WhitelistView.swift
//  lara
//
//  Created by ruter on 29.03.26.
//

import SwiftUI
import Darwin

private typealias SQLOpenV2 = @convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<OpaquePointer?>?, Int32, UnsafePointer<CChar>?) -> Int32
private typealias SQLClose = @convention(c) (OpaquePointer?) -> Int32
private typealias SQLErrmsg = @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
private typealias SQLFree = @convention(c) (UnsafeMutableRawPointer?) -> Void
private typealias SQLPrepareV2 = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Int32, UnsafeMutablePointer<OpaquePointer?>?, UnsafeMutablePointer<UnsafePointer<CChar>?>?) -> Int32
private typealias SQLStep = @convention(c) (OpaquePointer?) -> Int32
private typealias SQLFinalize = @convention(c) (OpaquePointer?) -> Int32
private typealias SQLColumnInt64 = @convention(c) (OpaquePointer?, Int32) -> Int64
private typealias SQLBusyTimeout = @convention(c) (OpaquePointer?, Int32) -> Int32

struct WhitelistView: View {
    @ObservedObject private var mgr = laramgr.shared

    private struct wlfile: Identifiable {
        let id = UUID()
        let name: String
        let path: String
    }

    private struct ElevatedPath {
        let path: String
        let st: stat
    }

    private let misDirectory = "/private/var/db/MobileIdentityData"
    private let files: [wlfile] = [
        .init(name: "Rejections.plist", path: "/private/var/db/MobileIdentityData/Rejections.plist"),
        .init(name: "AuthListBannedUpps.plist", path: "/private/var/db/MobileIdentityData/AuthListBannedUpps.plist"),
        .init(name: "AuthListBannedCdHashes.plist", path: "/private/var/db/MobileIdentityData/AuthListBannedCdHashes.plist"),
    ]
    private let misDBCandidates: [String] = [
        "/private/var/MobileDevice/ProvisioningProfiles/mis.db",
        "/private/var/mobile/Library/MobileDevice/ProvisioningProfiles/mis.db",
        "/private/var/db/MobileIdentityData/mis.db",
    ]

    @State private var contents: [String: String] = [:]
    @State private var status: String?
    @State private var misStatus: String = "(not checked)"
    @State private var misPath: String = "/private/var/MobileDevice/ProvisioningProfiles/mis.db"
    @State private var patching = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        loadall()
                    } label: {
                        if patching {
                            HStack {
                                ProgressView()
                                Text("Working...")
                            }
                        } else {
                            Text("Refresh")
                        }
                    }
                    .disabled(!mgr.sbxready || patching)

                    Button("Patch (Empty Plist)") {
                        patchall()
                    }
                    .disabled(!mgr.sbxready || patching)
                } header: {
                    Text("Actions")
                } footer: {
                    Text("Clears legacy MobileIdentityData plists and the banned profile/CDHash tables in mis.db (iOS 26+).")
                }.laraCardRow()

                Section {
                    ScrollView {
                        Text(misStatus)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .frame(minHeight: 90)
                } header: {
                    Text("mis.db (iOS 26+)")
                } footer: {
                    Text(misPath)
                }.laraCardRow()

                ForEach(files) { f in
                    Section {
                        ScrollView {
                            Text(contents[f.path] ?? L("(not loaded)"))
                                .font(.system(size: 13, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        .frame(minHeight: 120)
                    } header: {
                        Text(f.name)
                    } footer: {
                        Text(f.path)
                    }.laraCardRow()
                }
            }
            .navigationTitle("Whitelist")
            .alert("Status", isPresented: .constant(status != nil)) {
                Button("OK") { status = nil }
            } message: {
                Text(L(status ?? ""))
            }
            .onAppear {
                if mgr.sbxready {
                    loadall()
                }
            }
        }
    }

    // MARK: - MobileIdentityData access ladder

    private func log(_ message: String) {
        print("[unblacklist] \(message)")
        fflush(stdout)
    }

    private func statPath(_ path: String) -> (stat, Int32)? {
        var st = stat()
        errno = 0
        if lstat(path, &st) == 0 { return (st, 0) }
        return (st, errno)
    }

    private func fileTypeName(_ mode: mode_t) -> String {
        switch mode & S_IFMT {
        case S_IFREG: return "regular"
        case S_IFDIR: return "directory"
        case S_IFLNK: return "symlink"
        case S_IFCHR: return "char"
        case S_IFBLK: return "block"
        case S_IFIFO: return "fifo"
        case S_IFSOCK: return "socket"
        default: return "other"
        }
    }

    private func describeStat(_ st: stat) -> String {
        "type=\(fileTypeName(st.st_mode)) mode=\(String(format: "0%o", st.st_mode)) size=\(st.st_size) uid=\(st.st_uid) gid=\(st.st_gid)"
    }

    private func listDirectory(_ path: String) -> String {
        errno = 0
        guard let dir = opendir(path) else {
            let e = errno
            return "opendir errno=\(e) \(String(cString: strerror(e)))"
        }
        defer { closedir(dir) }
        var entries: [String] = []
        while let ent = readdir(dir) {
            var nameBuf = ent.pointee.d_name
            let name = withUnsafePointer(to: &nameBuf) {
                $0.withMemoryRebound(to: CChar.self, capacity: 1024) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." { continue }
            let child = path + "/" + name
            var cst = stat()
            let kind: String
            if lstat(child, &cst) == 0 {
                kind = "\(name)(\(fileTypeName(cst.st_mode)),\(String(format: "0%o", cst.st_mode & 0o7777)),\(cst.st_size)B)"
            } else {
                kind = name
            }
            entries.append(kind)
        }
        entries.sort()
        if entries.count > 64 {
            return entries.prefix(64).joined(separator: ", ") + ", ... (\(entries.count) entries)"
        }
        return entries.isEmpty ? "(empty)" : entries.joined(separator: ", ")
    }

    /// /private/var/db/MobileIdentityData and its files are root-owned; the
    /// sandbox escape drops the seatbelt profile but does not grant DAC
    /// permission. Hand the vnode to mobile through apfs_own/apfs_mod so the
    /// app can actually read and patch it, then restore the original owner.
    private func elevate(_ path: String, st: stat, requiredBits: mode_t) -> Bool {
        let uid = getuid()
        let gid = getgid()
        if st.st_uid != uid || st.st_gid != gid {
            guard mgr.apfsown(path: path, uid: UInt32(uid), gid: UInt32(gid)) else {
                log("chown failed: \(path)")
                return false
            }
        }
        let current = statPath(path)?.0 ?? st
        if (current.st_mode & requiredBits) != requiredBits {
            let typeBits = current.st_mode & S_IFMT
            let wanted = typeBits | (current.st_mode & 0o777) | requiredBits
            _ = path.withCString { apfs_mod($0, wanted) }
            let after = statPath(path)?.0
            if let after, (after.st_mode & requiredBits) != requiredBits {
                log("chmod failed: \(path) \(describeStat(after)) wanted=\(String(format: "0%o", wanted))")
                return false
            }
        }
        return true
    }

    private func restore(_ path: String, st: stat) {
        _ = mgr.apfsown(path: path, uid: UInt32(st.st_uid), gid: UInt32(st.st_gid))
        _ = path.withCString { apfs_mod($0, st.st_mode) }
    }

    private func withMISDirectory<T>(_ body: () -> T) -> T? {
        guard let (st, err) = statPath(misDirectory) else { return nil }
        if err != 0 {
            log("lstat \(misDirectory) failed: errno=\(err) \(String(cString: strerror(err)))")
            return nil
        }
        log("\(misDirectory): lstat \(describeStat(st))")
        if st.st_mode & S_IFMT != S_IFDIR {
            log("\(misDirectory) is not a directory (\(describeStat(st)))")
            return nil
        }
        let elevated = elevate(misDirectory, st: st, requiredBits: 0o700)
        if elevated {
            log("\(misDirectory) contents: \(listDirectory(misDirectory))")
        }
        let result = body()
        if elevated || st.st_uid != getuid() || st.st_gid != getgid() {
            restore(misDirectory, st: st)
        }
        return result
    }

    private func readFileWithAccess(_ path: String) -> (data: Data?, missing: Bool, error: String?) {
        guard let (lst, err) = statPath(path) else {
            return (nil, false, "stat returned nil")
        }
        if err == ENOENT {
            return (nil, true, nil)
        }
        if err != 0 {
            return (nil, false, "lstat errno=\(err) \(String(cString: strerror(err)))")
        }
        log("\(path): lstat \(describeStat(lst))")

        var st = lst
        if (lst.st_mode & S_IFMT) == S_IFLNK {
            var linkBuf = [CChar](repeating: 0, count: 1024)
            let n = readlink(path, &linkBuf, linkBuf.count - 1)
            let target = n > 0 ? String(cString: linkBuf) : "?"
            log("\(path): symlink -> \(target)")
            var sst = stat()
            if stat(path, &sst) == 0 {
                st = sst
                log("\(path): symlink target \(describeStat(sst))")
            }
        }

        let isDir = (st.st_mode & S_IFMT) == S_IFDIR
        let isReg = (st.st_mode & S_IFMT) == S_IFREG
        let elevated = elevate(path, st: lst, requiredBits: isDir ? 0o700 : 0o600)
        defer { restore(path, st: lst) }
        guard elevated else {
            return (nil, false, "could not make path accessible")
        }

        if isDir {
            let listing = listDirectory(path)
            log("\(path): directory contents: \(listing)")
            return (nil, false, "path is a directory, not a plist file (entries: \(listing))")
        }
        if !isReg {
            return (nil, false, "path is \(fileTypeName(st.st_mode)), not a regular file")
        }

        errno = 0
        let fd = open(path, O_RDONLY)
        if fd < 0 {
            let e = errno
            log("\(path): open O_RDONLY errno=\(e) \(String(cString: strerror(e)))")
            return (nil, false, "open errno=\(e) \(String(cString: strerror(e)))")
        }
        defer { close(fd) }

        let limit = 2 * 1024 * 1024
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 65536)
        while data.count < limit {
            let want = min(buf.count, limit - data.count)
            let n = read(fd, &buf, want)
            if n < 0 {
                let e = errno
                log("\(path): read errno=\(e) \(String(cString: strerror(e)))")
                return (nil, false, "read errno=\(e) \(String(cString: strerror(e)))")
            }
            if n == 0 { break }
            data.append(buf, count: n)
        }
        log("\(path): read \(data.count) bytes")
        return (data, false, nil)
    }

    // MARK: - mis.db (iOS 26+)

    private func existingMISDBPath() -> String? {
        for p in misDBCandidates {
            if let (st, err) = statPath(p), err == 0, (st.st_mode & S_IFMT) == S_IFREG {
                return p
            }
        }
        return nil
    }

    private func elevateMISDB(_ path: String) -> [ElevatedPath] {
        var saved: [ElevatedPath] = []
        let dirChain = [
            "/private/var/MobileDevice",
            "/private/var/MobileDevice/ProvisioningProfiles",
        ]
        for d in dirChain {
            if let (st, err) = statPath(d), err == 0 {
                guard elevate(d, st: st, requiredBits: 0o700) else {
                    restoreElevated(saved)
                    return []
                }
                saved.append(ElevatedPath(path: d, st: st))
            }
        }
        for p in [path, path + "-wal", path + "-shm"] {
            if let (st, err) = statPath(p), err == 0 {
                guard elevate(p, st: st, requiredBits: 0o600) else {
                    restoreElevated(saved)
                    return []
                }
                saved.append(ElevatedPath(path: p, st: st))
            }
        }
        return saved
    }

    private func restoreElevated(_ saved: [ElevatedPath]) {
        for item in saved.reversed() {
            restore(item.path, st: item.st)
        }
    }

    private func withMISDBAccess<T>(_ path: String, _ body: () -> T) -> T? {
        let saved = elevateMISDB(path)
        guard !saved.isEmpty || statPath(path)?.1 == 0 else { return nil }
        defer { restoreElevated(saved) }
        return body()
    }

    private struct SQLiteAPI {
        let handle: UnsafeMutableRawPointer
        let openV2: SQLOpenV2
        let close: SQLClose
        let errmsg: SQLErrmsg
        let free: SQLFree
        let prepareV2: SQLPrepareV2
        let step: SQLStep
        let finalize: SQLFinalize
        let columnInt64: SQLColumnInt64
        let busyTimeout: SQLBusyTimeout

        static func load() -> SQLiteAPI? {
            guard let h = dlopen("/usr/lib/libsqlite3.dylib", RTLD_NOW) else {
                return nil
            }
            func sym<T>(_ name: String, _ type: T.Type) -> T? {
                guard let p = dlsym(h, name) else { return nil }
                return unsafeBitCast(p, to: T.self)
            }
            guard let o = sym("sqlite3_open_v2", SQLOpenV2.self),
                  let c = sym("sqlite3_close", SQLClose.self),
                  let e = sym("sqlite3_errmsg", SQLErrmsg.self),
                  let f = sym("sqlite3_free", SQLFree.self),
                  let p = sym("sqlite3_prepare_v2", SQLPrepareV2.self),
                  let s = sym("sqlite3_step", SQLStep.self),
                  let fin = sym("sqlite3_finalize", SQLFinalize.self),
                  let col = sym("sqlite3_column_int64", SQLColumnInt64.self),
                  let bt = sym("sqlite3_busy_timeout", SQLBusyTimeout.self) else {
                dlclose(h)
                return nil
            }
            return SQLiteAPI(handle: h, openV2: o, close: c, errmsg: e, free: f,
                             prepareV2: p, step: s, finalize: fin,
                             columnInt64: col, busyTimeout: bt)
        }
    }

    private func sqlRun(_ db: OpaquePointer, _ api: SQLiteAPI, _ sql: String) -> String? {
        var stmt: OpaquePointer?
        let rc = sql.withCString { api.prepareV2(db, $0, -1, &stmt, nil) }
        if rc != 0 {
            return "prepare rc=\(rc) \(api.errmsg(db).map { String(cString: $0) } ?? "unknown")"
        }
        defer { _ = api.finalize(stmt) }
        while true {
            let r = api.step(stmt)
            if r == 100 { continue } // SQLITE_ROW
            if r == 101 { return nil } // SQLITE_DONE
            return "step rc=\(r) \(api.errmsg(db).map { String(cString: $0) } ?? "unknown")"
        }
    }

    private func sqlScalar(_ db: OpaquePointer, _ api: SQLiteAPI, _ sql: String) -> Int64? {
        var stmt: OpaquePointer?
        let rc = sql.withCString { api.prepareV2(db, $0, -1, &stmt, nil) }
        if rc != 0 { return nil }
        defer { _ = api.finalize(stmt) }
        if api.step(stmt) == 100 {
            return api.columnInt64(stmt, 0)
        }
        return nil
    }

    private func openMISDB(_ path: String, _ api: SQLiteAPI) -> (OpaquePointer?, String?) {
        var db: OpaquePointer?
        let flags: Int32 = 0x00000002 | 0x00010000 // READWRITE | FULLMUTEX
        let rc = path.withCString { api.openV2($0, &db, flags, nil) }
        if rc != 0 {
            let msg = db.flatMap { api.errmsg($0) }.map { String(cString: $0) } ?? "rc=\(rc)"
            if let d = db { _ = api.close(d) }
            return (nil, "open rc=\(rc) \(msg)")
        }
        _ = api.busyTimeout(db, 2000)
        return (db, nil)
    }

    private func misDBSummary(_ db: OpaquePointer, _ api: SQLiteAPI) -> String {
        let prof = sqlScalar(db, api, "SELECT COUNT(*) FROM banned_profile_uuids")
        let cdh = sqlScalar(db, api, "SELECT COUNT(*) FROM banned_cdhashes")
        let rej = sqlScalar(db, api, "SELECT COUNT(*) FROM online_auth WHERE is_rejected != 0 OR is_rejected_by_whole_profile != 0")
        func fmt(_ v: Int64?) -> String { v.map(String.init) ?? "n/a" }
        return "banned_profile_uuids=\(fmt(prof)) banned_cdhashes=\(fmt(cdh)) online_auth_rejected=\(fmt(rej))"
    }

    private func loadMISDBStatus() -> String {
        guard let path = existingMISDBPath() else {
            let tried = misDBCandidates.joined(separator: ", ")
            log("mis.db not found; tried \(tried)")
            return "mis.db not found. Tried: \(tried)"
        }
        misPath = path
        log("mis.db using \(path)")
        guard let api = SQLiteAPI.load() else {
            log("libsqlite3.dylib unavailable")
            return "mis.db found at \(path) but libsqlite3.dylib unavailable"
        }
        defer { dlclose(api.handle) }
        let result = withMISDBAccess(path) { () -> String in
            let opened = openMISDB(path, api)
            guard let db = opened.0 else {
                return "mis.db open failed: \(opened.1 ?? "unknown")"
            }
            defer { _ = api.close(db) }
            let summary = misDBSummary(db, api)
            log("mis.db status: \(summary)")
            return "\(path)\n\(summary)"
        }
        return result ?? "mis.db access failed (could not elevate \(path))"
    }

    private func clearMISDB() -> String {
        guard let path = existingMISDBPath() else {
            log("mis.db clear: not found")
            return "mis.db not found"
        }
        misPath = path
        guard let api = SQLiteAPI.load() else {
            return "libsqlite3.dylib unavailable"
        }
        defer { dlclose(api.handle) }
        let result = withMISDBAccess(path) { () -> String in
            let opened = openMISDB(path, api)
            guard let db = opened.0 else {
                return "mis.db open failed: \(opened.1 ?? "unknown")"
            }
            defer { _ = api.close(db) }
            let before = misDBSummary(db, api)
            log("mis.db before: \(before)")

            var errors: [String] = []
            let statements = [
                "DELETE FROM banned_profile_uuids;",
                "DELETE FROM banned_cdhashes;",
                "UPDATE online_auth SET is_rejected=0, is_rejected_by_whole_profile=0 WHERE is_rejected != 0 OR is_rejected_by_whole_profile != 0;",
                "PRAGMA wal_checkpoint(TRUNCATE);",
            ]
            for sql in statements {
                if let err = sqlRun(db, api, sql) {
                    // Older schemas may not have all tables; keep going.
                    log("mis.db statement failed: \(sql) -> \(err)")
                    if !err.contains("no such table") && !sql.hasPrefix("PRAGMA") {
                        errors.append(err)
                    }
                }
            }
            let after = misDBSummary(db, api)
            log("mis.db after: \(after)")
            if !errors.isEmpty {
                return "mis.db clear had errors: \(errors.joined(separator: "; ")); before: \(before); after: \(after)"
            }
            return "mis.db cleared (\(before) -> \(after))"
        }
        let msg = result ?? "mis.db access failed (could not elevate \(path))"
        log("mis.db clear result: \(msg)")
        return msg
    }

    // MARK: - Actions

    private func loadall() {
        guard mgr.sbxready else {
            status = "sandbox escape not ready"
            return
        }
        patching = true
        defer { patching = false }
        let next = withMISDirectory { () -> [String: String] in
            var result: [String: String] = [:]
            for f in files {
                let read = readFileWithAccess(f.path)
                if read.missing {
                    result[f.path] = "(missing on this iOS build)"
                    log("\(f.name): missing (ENOENT)")
                } else if let data = read.data {
                    result[f.path] = render(data: data)
                } else if let err = read.error, err.contains("path is a directory") {
                    result[f.path] = "(legacy plist path is a directory on this iOS build — cleared via mis.db below)"
                } else {
                    result[f.path] = "(failed to read: \(read.error ?? "unknown"))"
                }
            }
            return result
        }
        if let next {
            contents = next
        } else {
            var missing: [String: String] = [:]
            for f in files {
                missing[f.path] = "(MobileIdentityData directory not found or inaccessible)"
            }
            contents = missing
        }
        misStatus = loadMISDBStatus()
    }

    private func writeRegularFile(path: String, data: Data) -> String {
        let clearRC = path.withCString { apfs_clear_immutable($0) }
        if clearRC != 0 {
            log("clear immutable \(path) rc=\(clearRC)")
        }
        errno = 0
        let fd = open(path, O_WRONLY | O_TRUNC)
        if fd < 0 {
            let e = errno
            log("\(path): open O_WRONLY errno=\(e) \(String(cString: strerror(e)))")
            return "open errno=\(e) \(String(cString: strerror(e)))"
        }
        defer { close(fd) }

        var total = 0
        let wroteAll = data.withUnsafeBytes { ptr -> Bool in
            guard let base = ptr.baseAddress else { return ptr.count == 0 }
            while total < ptr.count {
                let n = write(fd, base.advanced(by: total), ptr.count - total)
                if n <= 0 { return false }
                total += n
            }
            return true
        }
        if !wroteAll {
            let e = errno
            log("\(path): write errno=\(e) \(String(cString: strerror(e)))")
            return "write errno=\(e) \(String(cString: strerror(e)))"
        }
        if ftruncate(fd, off_t(data.count)) != 0 {
            let e = errno
            log("\(path): ftruncate errno=\(e) \(String(cString: strerror(e)))")
            return "truncate errno=\(e) \(String(cString: strerror(e)))"
        }
        return "ok (\(data.count) bytes)"
    }

    private func patchall() {
        guard mgr.sbxready else {
            status = "sandbox escape not ready"
            return
        }
        patching = true
        defer { patching = false }

        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: [:],
            format: .xml,
            options: 0
        ) else {
            status = "failed to build empty plist"
            return
        }

        var failures: [String] = []
        var patched = 0
        var missing = 0
        var legacyDirs = 0
        var misMessage = ""

        if let (dirStat, dirErr) = statPath(misDirectory), dirErr == 0 {
            log("patch: \(misDirectory): lstat \(describeStat(dirStat))")
            if dirStat.st_mode & S_IFMT != S_IFDIR {
                failures.append("MobileIdentityData is not a directory")
            } else if elevate(misDirectory, st: dirStat, requiredBits: 0o700) {
                log("patch: \(misDirectory) contents: \(listDirectory(misDirectory))")
                for f in files {
                    guard let (lst, err) = statPath(f.path) else {
                        failures.append("\(f.name): stat failed")
                        continue
                    }
                    if err == ENOENT {
                        missing += 1
                        log("\(f.name): missing, skipped")
                        continue
                    }
                    if err != 0 {
                        failures.append("\(f.name): lstat errno=\(err)")
                        continue
                    }
                    log("patch: \(f.name): lstat \(describeStat(lst))")

                    var st = lst
                    if (lst.st_mode & S_IFMT) == S_IFLNK {
                        var sst = stat()
                        if stat(f.path, &sst) == 0 { st = sst }
                    }
                    if (st.st_mode & S_IFMT) == S_IFDIR {
                        legacyDirs += 1
                        log("\(f.name): legacy path is a directory on this iOS build, skipped (using mis.db)")
                        continue
                    }
                    if (st.st_mode & S_IFMT) != S_IFREG {
                        let msg = "path is \(fileTypeName(st.st_mode)), not a regular file"
                        log("\(f.name): \(msg)")
                        failures.append("\(f.name): \(msg)")
                        continue
                    }
                    guard elevate(f.path, st: lst, requiredBits: 0o600) else {
                        failures.append("\(f.name): could not chown/chmod")
                        continue
                    }
                    var result = writeRegularFile(path: f.path, data: data)
                    if !result.hasPrefix("ok") {
                        log("\(f.name): direct write failed (\(result)); trying vfs")
                        let vfsOK = mgr.vfsoverwritewithdata(target: f.path, data: data)
                        result = vfsOK ? "ok (vfs overwrite)" : "\(result), vfs overwrite failed"
                    }
                    restore(f.path, st: lst)
                    if result.hasPrefix("ok") {
                        patched += 1
                        log("\(f.name): patched (\(result))")
                    } else {
                        failures.append("\(f.name): \(result)")
                        log("\(f.name): patch failed (\(result))")
                    }
                }
                restore(misDirectory, st: dirStat)
            } else {
                failures.append("MobileIdentityData: could not chown/chmod")
            }
        } else {
            log("patch: \(misDirectory) not found, trying mis.db only")
        }

        misMessage = clearMISDB()

        if failures.isEmpty {
            if patched > 0 {
                status = "Patched \(patched) legacy plist(s). \(misMessage)"
            } else if legacyDirs > 0 || missing > 0 || !misMessage.hasPrefix("mis.db not found") {
                status = misMessage
            } else {
                status = "No MobileIdentityData plist files exist on this iOS build. \(misMessage)"
            }
        } else {
            status = "Failed to patch: \(failures.joined(separator: ", ")) | \(misMessage)"
        }

        loadall()
    }

    private func render(data: Data) -> String {
        if let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let xmlData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
           let xml = String(data: xmlData, encoding: .utf8) {
            return xml
        }

        if let s = String(data: data, encoding: .utf8) {
            return s
        }

        let maxBytes = min(data.count, 4096)
        let hex = data.prefix(maxBytes).map { String(format: "%02x", $0) }.joined(separator: " ")
        if data.count > maxBytes {
            return hex + "\n... (\(data.count) bytes total)"
        }
        return hex
    }
}
