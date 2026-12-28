import Foundation
import AVFoundation

/// 闹钟铃声：内置铃声随 App 打包（bundle 根目录 wav），
/// 本地铃声导入后转码存到 Library/Sounds（AlarmKit 官方要求：
/// 声音文件在 app bundle 或 Library/Sounds，时长 <30 秒）。
enum AlarmSounds {
    struct Builtin: Identifiable {
        var id: String { file }
        let file: String
        let label: String
    }
    /// 内置铃声均为自合成音频（多音色合成+混响），非系统铃声原文件
    static let builtins: [Builtin] = [
        Builtin(file: "paiban-gentle-wake.wav", label: "柔和唤醒"),
        Builtin(file: "paiban-piano.wav", label: "清晨钢琴"),
        Builtin(file: "paiban-marimba.wav", label: "木琴晨光"),
        Builtin(file: "paiban-waves.wav", label: "海浪轻拍"),
        Builtin(file: "paiban-birds.wav", label: "林间鸟鸣"),
        Builtin(file: "paiban-sunrise.wav", label: "日出旋律"),
        Builtin(file: "paiban-crystal.wav", label: "水晶铃音"),
        Builtin(file: "paiban-classic.wav", label: "经典双铃"),
        Builtin(file: "paiban-beep.wav", label: "电子节拍"),
        Builtin(file: "paiban-focus.wav", label: "清醒脉冲"),
    ]
    static func label(file: String?, storedLabel: String?) -> String {
        guard let file else { return "系统默认" }
        if let b = builtins.first(where: { $0.file == file }) { return b.label }
        return storedLabel ?? "本地铃声"
    }
    static var librarySoundsDir: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let dir = lib.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    /// 试听/校验用文件 URL：先找 Library/Sounds，再找 bundle
    static func fileURL(for name: String) -> URL? {
        let local = librarySoundsDir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        let ns = name as NSString
        return Bundle.main.url(forResource: ns.deletingPathExtension,
                               withExtension: ns.pathExtension)
    }

    /// 导入本地音频：转码为 m4a 存 Library/Sounds，截取前 29 秒。
    /// 返回 (文件名, 显示名)；失败返回 nil。
    static func importLocalSound(from picked: URL) async -> (String, String)? {
        let accessed = picked.startAccessingSecurityScopedResource()
        defer { if accessed { picked.stopAccessingSecurityScopedResource() } }
        let display = picked.deletingPathExtension().lastPathComponent
        let fileName = "custom-\(UUID().uuidString).m4a"
        let dest = librarySoundsDir.appendingPathComponent(fileName)
        let asset = AVURLAsset(url: picked)
        guard let exporter = AVAssetExportSession(asset: asset,
                                                  presetName: AVAssetExportPresetAppleM4A) else {
            return copyIfSupported(picked, display: display)
        }
        exporter.outputURL = dest
        exporter.outputFileType = .m4a
        exporter.timeRange = CMTimeRange(start: .zero,
                                         duration: CMTime(seconds: 29, preferredTimescale: 600))
        await exporter.export()
        if exporter.status == .completed,
           FileManager.default.fileExists(atPath: dest.path) {
            return (fileName, display)
        }
        try? FileManager.default.removeItem(at: dest)
        return copyIfSupported(picked, display: display)
    }

    private static func copyIfSupported(_ picked: URL, display: String) -> (String, String)? {
        let ext = picked.pathExtension.lowercased()
        guard ["wav", "caf", "aiff", "aif", "m4a"].contains(ext) else { return nil }
        let fileName = "custom-\(UUID().uuidString).\(ext)"
        let dest = librarySoundsDir.appendingPathComponent(fileName)
        do {
            try FileManager.default.copyItem(at: picked, to: dest)
            return (fileName, display)
        } catch { return nil }
    }
}

/// 铃声试听
@MainActor
final class SoundPreview: ObservableObject {
    static let shared = SoundPreview()
    private var player: AVAudioPlayer?
    @Published var playingFile: String?

    func toggle(file: String?) {
        if playingFile == (file ?? "") { stop(); return }
        stop()
        guard let file, let url = AlarmSounds.fileURL(for: file) else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = 1
            player?.play()
            playingFile = file
        } catch { playingFile = nil }
    }
    func stop() {
        player?.stop()
        player = nil
        playingFile = nil
    }
}
