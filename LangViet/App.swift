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
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.antialiasingMode = .multisampling2X
        sceneView.preferredFramesPerSecond = 60
        sceneView.isPlaying = true
        sceneView.rendersContinuously = true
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
        RealArt.prepare { [weak self] error in
            guard let self=self else{return}
            if let error=error {
                self.loading.text="Không thể nạp tài nguyên HD\n"+error
                return
            }
            self.newGame()
            self.loading.removeFromSuperview()
            self.hud.isHidden=false
        }
        display = CADisplayLink(target: self, selector: #selector(tick(_:)))
        display?.add(to: .main, forMode: .common)
        NotificationCenter.default.addObserver(self, selector: #selector(suspend), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    deinit { display?.invalidate(); NotificationCenter.default.removeObserver(self) }
    @objc private func suspend() { display?.isPaused = true; hud.clearInputs(); last = 0 }
    @objc private func resume() { last = 0; display?.isPaused = false }
    private func newGame() {
        game = Battle()
        sceneView.scene = game.scene
        sceneView.pointOfView = game.camera
        hud.clearInputs()
        hud.hideResult()
        hud.onLook = { [weak self] x,y in self?.game.look(dx: x, dy: y) }
        hud.onReload = { [weak self] in self?.game.reload() }
        hud.onWeapon = { [weak self] in self?.game.switchWeapon() }
        hud.onHeal = { [weak self] in self?.game.heal() }
        hud.onRestart = { [weak self] in self?.newGame() }
        last = 0
        hud.refresh(game)
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard let game = game else { return }
        let dt = last == 0 ? 0 : min(0.05, Float(link.timestamp-last))
        last = link.timestamp
        game.step(dt: dt, move: hud.movement, firing: hud.firing, sprint: hud.sprinting, aim: hud.aiming)
        hud.refresh(game)
    }
}
