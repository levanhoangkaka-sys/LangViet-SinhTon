import AVFoundation

private struct RecordedAudioCatalog: Decodable {
    let version: Int
    let groups: [String: [String]]
}

final class GameAudio {
    static let shared = GameAudio()
    private var players = [String: [AVAudioPlayer]]()
    private var indices = [String: Int]()
    private var ambient: AVAudioPlayer?
    private var stepClock: Float = 0
    private(set) var recordedClipCount = 0

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        var loaded = Set<String>()
        if let root = Bundle.main.resourceURL?.appendingPathComponent("Art/Audio", isDirectory: true),
           let data = try? Data(contentsOf: root.appendingPathComponent("catalog.json")),
           let catalog = try? JSONDecoder().decode(RecordedAudioCatalog.self, from: data), catalog.version == 1 {
            for (group, filenames) in catalog.groups {
                let safe = filenames.filter { !$0.contains("/") && !$0.contains("\\") && $0.hasSuffix(".wav") }
                if group == "ambient" {
                    if let filename = safe.first, let player = try? AVAudioPlayer(contentsOf: root.appendingPathComponent(filename)) {
                        player.numberOfLoops = -1
                        player.volume = 0.085
                        player.prepareToPlay()
                        ambient = player
                        loaded.insert(filename)
                    }
                    continue
                }
                var pool = [AVAudioPlayer]()
                var valid = [URL]()
                for filename in safe {
                    let url = root.appendingPathComponent(filename)
                    guard let player = try? AVAudioPlayer(contentsOf: url) else { continue }
                    player.volume = volume(group)
                    player.prepareToPlay()
                    pool.append(player)
                    valid.append(url)
                    loaded.insert(filename)
                }
                let voices = group == "rifle" || group == "smg" ? 8 : (group == "footsteps" ? 4 : 3)
                if !valid.isEmpty, pool.count < voices {
                    for index in pool.count..<voices {
                        if let player = try? AVAudioPlayer(contentsOf: valid[index % valid.count]) {
                            player.volume = volume(group)
                            player.prepareToPlay()
                            pool.append(player)
                        }
                    }
                }
                if !pool.isEmpty { players[group] = pool }
            }
        }
        recordedClipCount = loaded.count
        // The older small build remains playable when optional Art is absent.
        for name in ["shot", "hit", "pickup", "reload"] where players[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
            var pool = [AVAudioPlayer]()
            for _ in 0..<(name == "shot" ? 5 : 2) {
                if let player = try? AVAudioPlayer(contentsOf: url) {
                    player.volume = volume(name)
                    player.prepareToPlay()
                    pool.append(player)
                }
            }
            players[name] = pool
        }
    }

    private func volume(_ group: String) -> Float {
        switch group {
        case "rifle", "smg", "pistol", "shotgun", "sniper", "shot": return 0.38
        case "footsteps": return 0.30
        case "hit": return 0.44
        default: return 0.52
        }
    }

    private func playGroup(_ name: String, gain: Float = 1) {
        guard let pool = players[name], !pool.isEmpty else { return }
        let index = (indices[name] ?? 0) % pool.count
        indices[name] = index + 1
        let player = pool[index]
        player.currentTime = 0
        player.volume = volume(name) * max(0, min(1, gain))
        player.play()
    }

    func play(_ name: String) {
        if name == "shot" { playShot(0) } else { playGroup(name) }
    }

    func playShot(_ weapon: Int) {
        let group: String
        switch weapon {
        case 1: group = "smg"
        case 2: group = "sniper"
        case 3: group = "shotgun"
        case 4: group = "pistol"
        default: group = "rifle"
        }
        playGroup(players[group] == nil ? "shot" : group)
    }

    func updateMovement(dt: Float, speed: Float, grounded: Bool) {
        guard dt.isFinite, speed.isFinite, dt >= 0, grounded, speed > 1.35 else {
            stepClock = 0
            return
        }
        let interval = max(0.21, min(0.62, 1.55 / speed))
        stepClock += min(dt, 0.1)
        if stepClock >= interval {
            stepClock.formTruncatingRemainder(dividingBy: interval)
            playGroup("footsteps", gain: max(0.35, min(1, speed / 6)))
        }
    }

    func setAmbient(_ enabled: Bool) {
        if enabled {
            if ambient?.isPlaying == false { ambient?.play() }
        } else {
            ambient?.pause()
            stepClock = 0
            for pool in players.values { for player in pool where player.isPlaying { player.stop() } }
        }
    }
}
