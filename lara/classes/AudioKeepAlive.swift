//
//  AudioKeepAlive.swift
//  lara-f2
//
//  Silent audio keep-alive (same method as Cyanide's DSKeepAlive, AGPL-3.0):
//  plays a looping silent WAV with the audio background mode so iOS keeps lara
//  running while a live tweak (Axon Lite) is active in the background.
//

import AVFoundation
import Foundation

final class AudioKeepAlive {
    static let shared = AudioKeepAlive()

    private let lock = NSLock()
    private var player: AVAudioPlayer?
    private var running = false
    private var users = 0
    private var observersInstalled = false

    private init() {}

    func start() {
        lock.lock()
        users += 1
        if running {
            lock.unlock()
            return
        }
        running = true
        lock.unlock()
        installObserversOnce()
        if !armLocked() {
            print("[keepalive] silent audio failed to start; background hold will pause when iOS suspends lara")
        }
    }

    func stop() {
        lock.lock()
        if users > 0 { users -= 1 }
        if users > 0 || !running {
            lock.unlock()
            return
        }
        running = false
        player?.stop()
        player = nil
        lock.unlock()
        if let session = try? AVAudioSession.sharedInstance() {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Private

    private func armLocked() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            print("[keepalive] audio session failed: \(error.localizedDescription)")
            return false
        }

        if player == nil {
            let url = wavURL()
            guard ensureWav(url) else {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                return false
            }
            guard let p = try? AVAudioPlayer(contentsOf: url) else {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                return false
            }
            p.numberOfLoops = -1
            p.volume = 0
            p.prepareToPlay()
            player = p
        }

        if player?.isPlaying != true, player?.play() != true {
            print("[keepalive] audio player refused to start")
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            return false
        }
        return true
    }

    private func revive(reason: String) {
        lock.lock()
        defer { lock.unlock() }
        guard running, player?.isPlaying != true else { return }
        if armLocked() {
            print("[keepalive] revived (\(reason))")
        } else {
            print("[keepalive] revive failed (\(reason))")
        }
    }

    private func rebuild(reason: String) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        player?.stop()
        player = nil
        if armLocked() {
            print("[keepalive] rebuilt (\(reason))")
        } else {
            print("[keepalive] rebuild failed (\(reason))")
        }
    }

    private func installObserversOnce() {
        lock.lock()
        let need = !observersInstalled
        observersInstalled = true
        lock.unlock()
        guard need else { return }
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .ended { self?.revive(reason: "interruption ended") }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { [weak self] _ in
            self?.rebuild(reason: "media services reset")
        }
    }

    private func wavURL() -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return dir.appendingPathComponent("lara_keepalive_silence.wav")
    }

    private func ensureWav(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        let sampleRate: UInt32 = 44100
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = sampleRate * UInt32(blockAlign)
        let byteRate = sampleRate * UInt32(blockAlign)

        var wav = Data(capacity: 44 + Int(dataSize))
        wav.append("RIFF".data(using: .ascii)!)
        wav.appendLE(UInt32(36 + dataSize))
        wav.append("WAVEfmt ".data(using: .ascii)!)
        wav.appendLE(UInt32(16))
        wav.appendLE(UInt16(1))
        wav.appendLE(channels)
        wav.appendLE(sampleRate)
        wav.appendLE(byteRate)
        wav.appendLE(blockAlign)
        wav.appendLE(bitsPerSample)
        wav.append("data".data(using: .ascii)!)
        wav.appendLE(dataSize)
        wav.append(Data(count: Int(dataSize)))
        do {
            try wav.write(to: url, options: Data.WritingOptions.atomic)
            return true
        } catch {
            print("[keepalive] could not write silent wav: \(error.localizedDescription)")
            return false
        }
    }
}

private extension Data {
    mutating func appendLE(_ v: UInt16) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    mutating func appendLE(_ v: UInt32) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
