import AVFoundation

final class GameAudio {
    static let shared=GameAudio()
    private var players=[String:[AVAudioPlayer]]()
    private var indices=[String:Int]()
    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient,mode:.default,options:[.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        for name in ["shot","hit","pickup","reload"] {
            guard let url=Bundle.main.url(forResource:name,withExtension:"wav") else { continue }
            var pool=[AVAudioPlayer]()
            for _ in 0..<(name=="shot" ? 5 : 2) { if let p=try? AVAudioPlayer(contentsOf:url) { p.volume=name=="shot" ? 0.38 : 0.55; p.prepareToPlay(); pool.append(p) } }
            players[name]=pool
        }
    }
    func play(_ name:String) {
        guard let pool=players[name],!pool.isEmpty else{return}; let i=(indices[name] ?? 0)%pool.count; indices[name]=i+1; let p=pool[i]; p.currentTime=0; p.play()
    }
}
