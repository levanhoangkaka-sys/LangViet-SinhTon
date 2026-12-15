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
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 60
        sceneView.isPlaying = true
        sceneView.rendersContinuously = true
        sceneView.backgroundColor = UIColor(red: 0.69, green: 0.79, blue: 0.76, alpha: 1)
        view.addSubview(sceneView)
        hud.frame = view.bounds
        hud.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hud)
        newGame()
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
