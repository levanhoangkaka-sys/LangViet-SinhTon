import UIKit
import SceneKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = GameController()
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

final class GameController: UIViewController {
    private var game: Battle!
    private var display: CADisplayLink?
    private var last: CFTimeInterval = 0
    private let sceneView = SCNView()
    private let hud = BattleHUD()
    private let loading = UILabel()
    private let startButton = UIButton(type:.system)
    private var preparing=false
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.antialiasingMode = .multisampling2X
        sceneView.preferredFramesPerSecond = 30
        sceneView.isPlaying = false
        sceneView.rendersContinuously = false
        sceneView.backgroundColor = UIColor(red: 0.69, green: 0.79, blue: 0.76, alpha: 1)
        view.addSubview(sceneView)
        hud.frame = view.bounds
        hud.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hud)
        loading.frame=view.bounds
        loading.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        loading.backgroundColor=UIColor(red:0.05,green:0.08,blue:0.08,alpha:1)
        loading.textAlignment = .center
        loading.numberOfLines=0
        loading.textColor = .white
        loading.font=UIFont.systemFont(ofSize:17,weight:.semibold)
        loading.text="LÀNG VIỆT • CHIẾN TRƯỜNG\n\nĐang nạp mô hình và vật liệu HD…"
        view.addSubview(loading)
        hud.isHidden=true
        loading.text="LÀNG VIỆT • CHIẾN TRƯỜNG\n\nHD 0.2.1"
        startButton.frame=CGRect(x:view.bounds.midX-105,y:view.bounds.midY+42,width:210,height:48)
        startButton.autoresizingMask=[.flexibleLeftMargin,.flexibleRightMargin,.flexibleTopMargin,.flexibleBottomMargin]
        startButton.setTitle("VÀO TRẬN",for:.normal)
        startButton.setTitleColor(.white,for:.normal)
        startButton.titleLabel?.font=UIFont.systemFont(ofSize:17,weight:.bold)
        startButton.backgroundColor=UIColor(red:0.31,green:0.39,blue:0.18,alpha:1)
        startButton.layer.cornerRadius=8
        startButton.addTarget(self,action:#selector(startMatch),for:.touchUpInside)
        view.addSubview(startButton)
        if ProcessInfo.processInfo.arguments.contains("--ci-smoke") {
            DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in self?.startMatch() }
        }
        display = CADisplayLink(target: self, selector: #selector(tick(_:)))
        display?.add(to: .main, forMode: .common)
        display?.isPaused=true
        NotificationCenter.default.addObserver(self, selector: #selector(suspend), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    deinit { display?.invalidate(); NotificationCenter.default.removeObserver(self) }
    @objc private func suspend() { display?.isPaused = true; hud.clearInputs(); last = 0 }
    @objc private func resume() { last = 0; display?.isPaused = game==nil || preparing }
    @objc private func startMatch() {
        guard !preparing else{return}
        preparing=true
        startButton.isHidden=true
        loading.isHidden=false
        loading.text="Đang nạp nhân vật và vật liệu HD…"
        RealArt.prepare { [weak self] error in
            guard let self=self else{return}
            if let error=error {
                self.preparing=false
                self.loading.text="Không thể nạp tài nguyên HD\n"+error
                self.startButton.setTitle("THỬ LẠI",for:.normal)
                self.startButton.isHidden=false
                return
            }
            self.loading.text="Đang tạo bản đồ Việt Nam…"
            DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in self?.newGame() }
        }
    }
    private func newGame() {
        preparing=true
        display?.isPaused=true
        sceneView.isPlaying=false
        sceneView.rendersContinuously=false
        sceneView.pointOfView=nil
        sceneView.scene=nil
        hud.releaseGame()
        game=nil
        RealArt.resetActorPool()
        game=autoreleasepool { Battle() }
        sceneView.scene = game.scene
        sceneView.pointOfView = game.camera
        hud.clearInputs()
        hud.hideResult()
        hud.onLook = { [weak self] x,y in self?.game.look(dx: x, dy: y) }
        hud.onReload = { [weak self] in self?.game.reload() }
        hud.onWeapon = { [weak self] in self?.game.switchWeapon() }
        hud.onHeal = { [weak self] in self?.game.heal() }
        hud.onRestart = { [weak self] in self?.startMatch() }
        last=0
        hud.refresh(game)
        hud.isHidden=false
        loading.isHidden=true
        startButton.isHidden=true
        preparing=false
        sceneView.isPlaying=true
        sceneView.rendersContinuously=true
        display?.isPaused=UIApplication.shared.applicationState != .active
        if ProcessInfo.processInfo.arguments.contains("--ci-smoke") {
            let marker=FileManager.default.temporaryDirectory.appendingPathComponent("langviet-scene-ready.txt")
            try? "battle ready".write(to:marker,atomically:true,encoding:.utf8)
        }
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard let game = game else { return }
        let dt = last == 0 ? 0 : min(0.05, Float(link.timestamp-last))
        last = link.timestamp
        game.step(dt: dt, move: hud.movement, firing: hud.firing, sprint: hud.sprinting, aim: hud.aiming)
        hud.refresh(game)
    }
}
