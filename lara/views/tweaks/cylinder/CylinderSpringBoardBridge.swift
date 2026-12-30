//
//  CylinderSpringBoardBridge.swift
//  lara-f2 — Cylinder port (MIT, ryannair05/Cylinder-Reborn)
//
//  Swift wrapper for the RemoteCall-only SpringBoard probe + visibility hook
//  (lara/classes/cylinder/CLSpringBoardBridge.m) and for Cylinder Live
//  (lara/classes/cylinder/CLLiveBridge.m). Uses lara's existing RemoteCall
//  through the Cyanide Home CHRemote helper layer.
//

import Foundation

struct CylinderHookProbe: Identifiable, Decodable {
    let cls: String
    let selector: String
    let classFound: Bool
    let methodFound: Bool
    let imp: String

    var id: String { "\(cls).\(selector)" }
    var label: String { selector.isEmpty ? cls : "\(cls).\(selector)" }

    enum CodingKeys: String, CodingKey {
        case cls = "class"
        case selector, classFound, methodFound, imp
    }
}

@_silgen_name("cl_sb_probe_hooks_json")
private func cl_sb_probe_hooks_json(_ out: UnsafeMutablePointer<CChar>?, _ cap: Int32) -> Int32
@_silgen_name("cl_sb_visibility_install")
private func cl_sb_visibility_install(_ msg: UnsafeMutablePointer<CChar>?, _ cap: Int32) -> Int32
@_silgen_name("cl_sb_visibility_restore")
private func cl_sb_visibility_restore(_ msg: UnsafeMutablePointer<CChar>?, _ cap: Int32) -> Int32
@_silgen_name("cl_sb_visibility_installed")
private func cl_sb_visibility_installed() -> Int32
@_silgen_name("cl_live_apply")
private func cl_live_apply(_ paths: UnsafePointer<UnsafePointer<CChar>?>?, _ count: Int32,
                           _ randomize: Int32, _ samplesPerSide: Int32, _ turnSpeed: Double,
                           _ msg: UnsafeMutablePointer<CChar>?, _ cap: Int32,
                           _ log: UnsafeMutablePointer<CChar>?, _ logCap: Int32) -> Int32
@_silgen_name("cl_live_remove")
private func cl_live_remove(_ msg: UnsafeMutablePointer<CChar>?, _ cap: Int32) -> Int32
@_silgen_name("cl_live_installed")
private func cl_live_installed() -> Int32

enum CylinderSpringBoardBridge {
    static func probe() -> [CylinderHookProbe] {
        var buf = [CChar](repeating: 0, count: 32768)
        let rc = buf.withUnsafeMutableBufferPointer { b in
            cl_sb_probe_hooks_json(b.baseAddress, Int32(b.count))
        }
        guard rc == 0 else { return [] }
        let data = Data(String(cString: buf).utf8)
        return (try? JSONDecoder().decode([CylinderHookProbe].self, from: data)) ?? []
    }

    static func installVisibilityHook() -> (code: Int32, message: String) {
        var buf = [CChar](repeating: 0, count: 512)
        let rc = buf.withUnsafeMutableBufferPointer { b in
            cl_sb_visibility_install(b.baseAddress, Int32(b.count))
        }
        return (rc, String(cString: buf))
    }

    static func restoreVisibilityHook() -> (code: Int32, message: String) {
        var buf = [CChar](repeating: 0, count: 512)
        let rc = buf.withUnsafeMutableBufferPointer { b in
            cl_sb_visibility_restore(b.baseAddress, Int32(b.count))
        }
        return (rc, String(cString: buf))
    }

    static var visibilityInstalled: Bool {
        cl_sb_visibility_installed() != 0
    }

    /// Bakes the scripts at `paths` for the current home screen and installs
    /// them in SpringBoard. `log` lists the steps taken.
    static func applyLive(paths: [String], randomize: Bool, turnSpeed: Double) -> (ok: Bool, message: String, log: String) {
        let cPaths: [UnsafeMutablePointer<CChar>?] = paths.map { strdup($0) }
        defer { cPaths.forEach { free($0) } }
        var msg = [CChar](repeating: 0, count: 1024)
        var log = [CChar](repeating: 0, count: 8192)
        let constPaths = cPaths.map { UnsafePointer<CChar>($0) }
        let rc = constPaths.withUnsafeBufferPointer { p in
            msg.withUnsafeMutableBufferPointer { m in
                log.withUnsafeMutableBufferPointer { l in
                    cl_live_apply(p.baseAddress, Int32(p.count), randomize ? 1 : 0, 40, turnSpeed,
                                  m.baseAddress, Int32(m.count), l.baseAddress, Int32(l.count))
                }
            }
        }
        return (rc == 1, String(cString: msg), String(cString: log))
    }

    /// `code` is 1 when removed, 2 when nothing was installed, 0 on failure.
    static func removeLive() -> (code: Int32, message: String) {
        var buf = [CChar](repeating: 0, count: 512)
        let rc = buf.withUnsafeMutableBufferPointer { b in
            cl_live_remove(b.baseAddress, Int32(b.count))
        }
        return (rc, String(cString: buf))
    }

    static var liveInstalled: Bool {
        cl_live_installed() != 0
    }
}
