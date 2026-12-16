import UIKit
import SceneKit

// iOS 27 SDK requires the UIScene lifecycle. The scene owns the window;
// no application-level UIWindow or deprecated UIScreen.main dependency.
enum CITrace {
    static let enabled=ProcessInfo.processInfo.arguments.contains("--ci-smoke") ||
        ProcessInfo.processInfo.environment["LANGVIET_CI_SMOKE"]=="1"
    static var directory:URL? {
        guard enabled,let docs=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else{return nil}
        let dir=docs.appendingPathComponent("LangVietCI",isDirectory:true)
        do {try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:nil);return dir}
        catch {NSLog("LangVietCI directory error: %@",error.localizedDescription);return nil}
    }
    static func write(_ file:String,_ value:String) {
        guard let dir=directory else{return}
        do {try value.write(to:dir.appendingPathComponent(file),atomically:true,encoding:.utf8)}
        catch {NSLog("LangVietCI write error: %@",error.localizedDescription)}
    }
    static func event(_ message:String) {
        if enabled {NSLog("LangVietCI: %@",message);write("event.txt",message)}
    }
    static func fail(_ message:String) {event(message);write("failure.txt",message)}
}

@main
final class AppDelegate:UIResponder,UIApplicationDelegate {
    func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool {
        CITrace.event("application didFinishLaunching")
        return true
    }
    func application(_ application:UIApplication,configurationForConnecting connectingSceneSession:UISceneSession,options:UIScene.ConnectionOptions)->UISceneConfiguration {
        CITrace.event("application configurationForConnecting")
        let configuration=UISceneConfiguration(name:"Game Scene",sessionRole:connectingSceneSession.role)
        configuration.delegateClass=GameSceneDelegate.self
        return configuration
    }
}
final class GameSceneDelegate:UIResponder,UIWindowSceneDelegate {
    var window:UIWindow?
    func scene(_ scene:UIScene,willConnectTo session:UISceneSession,options connectionOptions:UIScene.ConnectionOptions) {
        guard let windowScene=scene as? UIWindowScene else{return}
        CITrace.event("scene willConnect")
        let w=UIWindow(windowScene:windowScene)
        w.rootViewController=GameController()
        window=w
        w.makeKeyAndVisible()
    }
    func sceneDidBecomeActive(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(true)}
    func sceneWillResignActive(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
    func sceneDidEnterBackground(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
    func sceneDidDisconnect(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
}
final class GameController:UIViewController,SCNSceneRendererDelegate,UITextFieldDelegate {
    private enum Stage {case boot,login,lobby,mode,profile,settings,queue,loading,waiting,battle,results}
    private var stage=Stage.boot
    private var game:Battle?
    private var profile:LocalProfile?
    private var room:LocalRoom?
    private var mode:LocalMatchMode = .classic
    private var display:CADisplayLink?
    private var last:CFTimeInterval=0
    private var lastHUD:CFTimeInterval=0
    private let sceneView=SCNView()
    private let hud=BattleHUD()
    private let menu=FrontPage()
    private var lobbyActor:RealActor?
    private var lobbyAngle:Float=0
    private var firstFrame=false
    private var smokeWritten=false
    private var savedResult=false
    private var queueToken=UUID()
    private var assembled=0
    private var totalBytes:Int64=0
    private weak var nameField:UITextField?
    private var waitRemaining:Float=0
    private var waitLabel:UILabel?
    private var trace=[String]()
    private let smoke=CITrace.enabled
    private var sceneActive=false
    override var prefersStatusBarHidden:Bool {true}
    override var prefersHomeIndicatorAutoHidden:Bool {true}
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame=view.bounds;sceneView.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        sceneView.antialiasingMode = .none;sceneView.contentScaleFactor=1.5
        sceneView.preferredFramesPerSecond=30;sceneView.isPlaying=false;sceneView.rendersContinuously=false;sceneView.delegate=self
        view.addSubview(sceneView)
        hud.frame=view.bounds;hud.autoresizingMask=[.flexibleWidth,.flexibleHeight];hud.isHidden=true;view.addSubview(hud)
        menu.frame=view.bounds;menu.autoresizingMask=[.flexibleWidth,.flexibleHeight];view.addSubview(menu)
        RealArt.enhanced=UserDefaults.standard.bool(forKey:"langviet.quality.ultra")
        if smoke {RealArt.enhanced=false}
        display=CADisplayLink(target:self,selector:#selector(tick(_:)));display?.preferredFramesPerSecond=30;display?.add(to:.main,forMode:.common);display?.isPaused=true
        boot()
    }
    deinit {display?.invalidate()}
    func setSceneActive(_ active:Bool) {
        sceneActive=active;last=0
        if !active {hud.clearInputs()}
        display?.isPaused = !active || stage == .boot || stage == .loading || stage == .login
        CITrace.event(active ? "scene active" : "scene inactive")
    }
    private func stamp(_ name:String) {
        trace.append(name)
        UserDefaults.standard.set(name,forKey:"launchStage")
        guard smoke else{return}
        CITrace.event("stage "+name)
        CITrace.write("langviet-stage.txt",name)
        CITrace.write("langviet-flow.txt",trace.joined(separator:"\n"))
    }
    private func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->CGRect {CGRect(x:x,y:y,width:w,height:h)}
    private func title(_ subtitle:String,back:Bool=false) {
        if back {menu.button("‹ SẢNH",rect(16,12,82,35)){[weak self] in self?.showLobby()}}
        _=menu.label("LÀNG VIỆT",rect(back ? 112:22,11,300,33),size:23,color:FrontPage.gold,weight:.black)
        _=menu.label(subtitle,rect(back ? 113:23,43,340,23),size:11,color:FrontPage.muted,weight:.semibold)
    }
    private func boot() {
        stage = .boot;stamp("data");menu.isHidden=false;menu.reset(dark:true)
        _=menu.label("LV",rect(322,40,200,100),size:78,color:FrontPage.gold,weight:.black,align:.center)
        _=menu.label("LÀNG VIỆT • CHIẾN TRƯỜNG",rect(120,137,604,50),size:31,weight:.black,align:.center)
        _=menu.label("WORLD HD  /  KIỂM TRA TÀI NGUYÊN",rect(120,187,604,30),size:13,color:FrontPage.muted,weight:.semibold,align:.center)
        let p=menu.bar(rect(110,309,624,8))
        let status=menu.label("Đang đọc chỉ mục dữ liệu…",rect(110,277,624,27),size:15,align:.center)
        _=menu.label("Tài nguyên được đóng gói sẵn • Không cần tải mạng",rect(50,343,744,24),size:11,color:FrontPage.muted,align:.center)
        GameAssets.verify(progress:{ratio,message in p.setProgress(Float(ratio),animated:true);status.text=message}){[weak self] result in
            guard let self=self,self.stage == .boot else{return}
            switch result {
            case .failure(let e):
                CITrace.fail("Asset audit: "+e.localizedDescription)
                status.text=e.localizedDescription;status.numberOfLines=2
                self.menu.button("THỬ LẠI",self.rect(322,225,200,42),primary:true){[weak self] in self?.boot()}
            case .success(let bytes):
                self.totalBytes=bytes;p.setProgress(1,animated:false);status.text="Dữ liệu đã sẵn sàng"
                RealArt.prepare{[weak self] error in
                    guard let self=self else{return}
                    if let error=error {CITrace.fail("Native model preparation: "+error);status.text=error;self.menu.button("THỬ LẠI",self.rect(322,225,200,42),primary:true){[weak self] in self?.boot()};return}
                    self.profile=self.smoke ? nil:LocalProfile.load()
                    if self.profile == nil {self.showLogin()}else{self.showLobby()}
                }
            }
        }
    }
    private func showLogin() {
        stage = .login;stamp("login");menu.isHidden=false;menu.reset(dark:true)
        _=menu.label("LÀNG VIỆT",rect(50,37,744,58),size:43,color:FrontPage.gold,weight:.black,align:.center)
        _=menu.label("TẠO HỒ SƠ CHIẾN BINH",rect(80,100,684,34),size:18,weight:.heavy,align:.center)
        _=menu.panel(rect(226,146,392,182))
        _=menu.label("ĐĂNG NHẬP KHÁCH",rect(248,155,348,27),size:15,weight:.bold,align:.center)
        let t=menu.field(smoke ? "SmokeTester":"",rect(248,190,348,45));t.delegate=self;nameField=t
        menu.button("TIẾP TỤC",rect(248,249,348,48),primary:true){[weak self] in self?.signIn()}
        _=menu.label("Hồ sơ lưu trên thiết bị. Không có tài khoản máy chủ.",rect(30,337,784,29),size:12,color:FrontPage.muted,align:.center)
        if smoke {DispatchQueue.main.asyncAfter(deadline:.now()+1.8){[weak self] in self?.signIn()}}
    }
    func textFieldShouldReturn(_ textField:UITextField)->Bool {signIn();return true}
    private func signIn() {
        guard stage == .login else{return}
        let name=(nameField?.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.count>=2,name.count<=20,!name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{
            nameField?.text="";nameField?.placeholder="Nhập 2–20 ký tự";return
        }
        view.endEditing(true);profile=LocalProfile.make(name);profile?.save();showLobby()
    }
    private func createLobby() {
        hud.isHidden=true;hud.releaseGame();sceneView.isPlaying=false;sceneView.rendersContinuously=false
        sceneView.pointOfView=nil;sceneView.scene=nil;game=nil;lobbyActor=nil;RealArt.resetActorPool()
        let (scene,camera,actor)=autoreleasepool{makeLobbyScene(armed:true)}
        lobbyActor=actor;lobbyAngle=0
        sceneView.contentScaleFactor=RealArt.enhanced ? 2.0:1.5
        sceneView.scene=scene;sceneView.pointOfView=camera;sceneView.isPlaying=true;sceneView.rendersContinuously=true
        last=0;display?.isPaused = !sceneActive
    }
    private func showLobby() {
        guard profile != nil else{showLogin();return}
        queueToken=UUID()
        if lobbyActor==nil || game != nil {createLobby()}
        stage = .lobby;stamp("lobby");menu.isHidden=false;menu.reset()
        title("CHIẾN TRƯỜNG SÔNG HỒNG  •  OFFLINE")
        let p=profile!
        _=menu.panel(rect(20,80,212,100))
        _=menu.label(p.name,rect(32,88,188,32),size:20,weight:.black)
        _=menu.label("CẤP \(p.level)  •  \(p.xp) XP",rect(32,123,188,21),size:12,color:FrontPage.gold,weight:.bold)
        _=menu.label("Thắng \(p.wins)  /  Trận \(p.matches)",rect(32,148,188,22),size:12,color:FrontPage.muted)
        menu.button("HỒ SƠ",rect(20,192,104,42)){[weak self] in self?.showProfile()}
        menu.button("CÀI ĐẶT",rect(128,192,104,42)){[weak self] in self?.showSettings()}
        _=menu.label("BATTLE ROYALE",rect(20,278,214,29),size:14,color:FrontPage.gold,weight:.heavy)
        _=menu.label("Solo • AI • Không cần mạng",rect(20,305,245,23),size:12,color:FrontPage.muted)
        _=menu.panel(rect(600,72,224,208))
        menu.photo(RealArt.mapPreview,rect(610,82,204,102))
        _=menu.label("SÔNG HỒNG",rect(610,187,204,29),size:18,weight:.heavy)
        _=menu.label(mode.subtitle,rect(610,220,204,24),size:12,color:FrontPage.muted)
        menu.button(mode.title+"  ›",rect(610,247,204,29)){[weak self] in self?.showModes()}
        menu.button("TÌM TRẬN",rect(600,294,224,64),primary:true){[weak self] in self?.beginQueue()}
        _=menu.label("v0.5.2  •  \(String(format:"%.2f",Double(totalBytes)/1e9)) GB dữ liệu",rect(20,354,260,22),size:10,color:FrontPage.muted)
        if smoke {DispatchQueue.main.asyncAfter(deadline:.now()+2.8){[weak self] in guard let self=self,self.stage == .lobby else{return};self.beginQueue()}}
    }
    private func showModes() {
        stage = .mode;menu.reset(dark:true);title("CHỌN CHẾ ĐỘ",back:true)
        for (i,m) in LocalMatchMode.allCases.enumerated() {
            let x:CGFloat=44+CGFloat(i)*389
            _=menu.panel(rect(x,85,365,243))
            menu.photo(RealArt.mapPreview,rect(x+10,95,345,115))
            _=menu.label(m.title,rect(x+14,213,337,33),size:23,color:FrontPage.gold,weight:.black)
            _=menu.label(m.subtitle,rect(x+14,248,337,24),size:14,color:FrontPage.muted)
            menu.button(mode==m ? "ĐANG CHỌN":"CHỌN",rect(x+14,279,337,38),primary:mode==m){[weak self] in self?.mode=m;self?.showLobby()}
        }
        _=menu.label("Cả hai chế độ hiện sử dụng bot điều khiển bằng AI, chưa ghép người chơi qua Internet.",rect(30,344,784,26),size:12,color:FrontPage.muted,align:.center)
    }
    private func showProfile() {
        guard let p=profile else{return}
        stage = .profile;menu.reset(dark:true);title("HỒ SƠ CHIẾN BINH",back:true)
        _=menu.panel(rect(38,81,768,250))
        _=menu.label(p.name,rect(58,99,728,50),size:31,weight:.black)
        _=menu.label("ID CỤC BỘ  "+String(p.id.prefix(12)),rect(58,148,728,24),size:12,color:FrontPage.muted)
        let stats=[("CẤP",p.level),("TRẬN",p.matches),("CHIẾN THẮNG",p.wins),("HẠ GỤC",p.kills)]
        for (i,s) in stats.enumerated(){
            let x:CGFloat=58+CGFloat(i)*180
            _=menu.panel(rect(x,187,162,95))
            _=menu.label(String(s.1),rect(x,193,162,48),size:31,color:FrontPage.gold,weight:.black,align:.center)
            _=menu.label(s.0,rect(x,243,162,29),size:12,weight:.heavy,align:.center)
        }
        _=menu.label("Thành tích được lưu trên iPhone này.",rect(58,293,728,25),size:12,color:FrontPage.muted)
    }
    private func showSettings() {
        stage = .settings;menu.reset(dark:true);title("CÀI ĐẶT",back:true)
        _=menu.panel(rect(42,84,760,235))
        _=menu.label("ĐỒ HỌA",rect(62,99,220,36),size:20,weight:.heavy)
        menu.button("HD CÂN BẰNG",rect(288,99,237,50),primary:!RealArt.enhanced){[weak self] in self?.setQuality(false)}
        menu.button("ULTRA (THỬ NGHIỆM)",rect(537,99,245,50),primary:RealArt.enhanced){[weak self] in self?.setQuality(true)}
        _=menu.label("TỐC ĐỘ KHUNG HÌNH",rect(62,166,345,31),size:16,weight:.bold)
        _=menu.label("30 FPS mục tiêu",rect(468,166,314,31),size:16,color:FrontPage.gold,align:.right)
        _=menu.label("DỮ LIỆU ĐÃ KIỂM TRA",rect(62,216,345,31),size:16,weight:.bold)
        _=menu.label(String(format:"%.2f GB",Double(totalBytes)/1e9),rect(468,216,314,31),size:16,color:FrontPage.gold,align:.right)
        _=menu.label("ULTRA cần kiểm thử hiệu năng trên thiết bị thật.",rect(62,272,720,29),size:12,color:FrontPage.muted)
    }
    private func setQuality(_ high:Bool) {
        RealArt.enhanced=high;UserDefaults.standard.set(high,forKey:"langviet.quality.ultra")
        RealArt.prepare{[weak self] error in
            guard let self=self else{return}
            if error != nil {RealArt.enhanced=false;UserDefaults.standard.set(false,forKey:"langviet.quality.ultra")}
            self.createLobby();self.showSettings()
        }
    }
    private func beginQueue() {
        guard stage == .lobby,let p=profile else{return}
        stage = .queue;stamp("queue");let newRoom=LocalRoom(mode:mode,player:p.name);room=newRoom
        assembled=1;queueToken=UUID();let token=queueToken
        menu.reset();title("GHÉP PHÒNG CỤC BỘ")
        _=menu.panel(rect(242,89,360,222))
        _=menu.label("ĐANG TẠO TRẬN",rect(253,100,338,36),size:22,color:FrontPage.gold,weight:.black,align:.center)
        let number=menu.label("1 / \(mode.fighters)",rect(254,141,336,59),size:40,weight:.black,align:.center)
        let progress=menu.bar(rect(274,204,296,8))
        let status=menu.label("Đang chuẩn bị đối thủ AI",rect(254,218,336,32),size:12,color:FrontPage.muted,align:.center)
        menu.button("HỦY",rect(264,259,316,38)){[weak self] in self?.queueToken=UUID();self?.room=nil;self?.showLobby()}
        func assemble() {
            guard self.stage == .queue,self.queueToken==token else{return}
            self.assembled=min(newRoom.mode.fighters,self.assembled+4)
            number.text="\(self.assembled) / \(newRoom.mode.fighters)"
            progress.setProgress(Float(self.assembled)/Float(newRoom.mode.fighters),animated:true)
            status.text="Đã tạo \(self.assembled-1) đối thủ AI"
            if self.assembled==newRoom.mode.fighters {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.6){[weak self] in guard let self=self,self.stage == .queue,self.queueToken==token else{return};self.loadMatch(newRoom)}
            } else {DispatchQueue.main.asyncAfter(deadline:.now()+0.25){assemble()}}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3){assemble()}
    }
    private func loadMatch(_ room:LocalRoom) {
        stage = .loading;stamp("match-loading");menu.reset(dark:true)
        menu.photo(RealArt.mapPreview,rect(280,45,284,188))
        _=menu.label("SÔNG HỒNG  /  "+room.mode.title,rect(80,241,684,48),size:26,color:FrontPage.gold,weight:.black,align:.center)
        _=menu.label("Đang dựng 144 ô địa hình và nạp \(room.mode.fighters) chiến binh…",rect(50,306,744,36),size:14,align:.center)
        display?.isPaused=true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.1){[weak self] in
            guard let self=self,self.stage == .loading else{return}
            self.sceneView.isPlaying=false;self.sceneView.rendersContinuously=false
            self.sceneView.pointOfView=nil;self.sceneView.scene=nil;self.lobbyActor=nil
            self.hud.releaseGame();self.game=nil;RealArt.resetActorPool()
            self.firstFrame=false;self.smokeWritten=false;self.savedResult=false
            CITrace.event("constructing battle scene")
            let battle=autoreleasepool{Battle(mode:room.mode,playerName:room.player,opponents:room.bots)}
            CITrace.event("battle scene constructed")
            self.game=battle
            self.sceneView.scene=battle.scene;self.sceneView.pointOfView=battle.camera
            self.hud.clearInputs();self.hud.hideResult();self.hud.refresh(battle);self.hud.isHidden=true
            self.hud.onLook={[weak self] x,y in self?.game?.look(dx:x,dy:y)}
            self.hud.onReload={[weak self] in self?.game?.reload()}
            self.hud.onWeapon={[weak self] in self?.game?.switchWeapon()}
            self.hud.onPickup={[weak self] in self?.game?.pickup()}
            self.hud.onHeal={[weak self] in self?.game?.heal()}
            self.hud.onRestart={[weak self] in self?.showLobby()}
            self.sceneView.contentScaleFactor=RealArt.enhanced ? 2:1.5
            self.sceneView.isPlaying=true;self.sceneView.rendersContinuously=true
        }
    }
    nonisolated func renderer(_ renderer:SCNSceneRenderer,didRenderScene scene:SCNScene,atTime time:TimeInterval) {
        DispatchQueue.main.async{[weak self] in
            guard let self=self,self.stage == .loading,!self.firstFrame,let g=self.game,g.scene === scene else{return}
            self.firstFrame=true;self.showWaiting()
        }
    }
    private func showWaiting() {
        guard let g=game,let r=room else{return}
        stage = .waiting;stamp("waiting");menu.reset()
        _=menu.label("KHU CHỜ  •  "+r.id,rect(20,12,550,38),size:17,weight:.heavy)
        _=menu.panel(rect(260,68,324,119))
        _=menu.label("TRẬN ĐẤU SẼ BẮT ĐẦU",rect(272,77,300,34),size:17,color:FrontPage.gold,weight:.black,align:.center)
        waitLabel=menu.label("5",rect(272,113,300,60),size:45,weight:.black,align:.center)
        _=menu.label("\(g.aliveCount) / \(r.mode.fighters) • \(r.bots.count) BOT AI",rect(20,332,360,40),size:14,color:FrontPage.gold,weight:.bold)
        menu.button("RỜI PHÒNG",rect(650,330,174,42)){[weak self] in self?.showLobby()}
        waitRemaining=5;last=0;display?.isPaused = !sceneActive
    }
    private func beginBattle() {
        guard let g=game else{return}
        if smoke && !g.testLootFlow() {CITrace.fail("Loot flow failed");preconditionFailure("Loot flow failed")}
        stage = .battle;stamp("battle");menu.isHidden=true;hud.isHidden=false;hud.refresh(g);last=0
    }
    private func showResults(_ g:Battle) {
        guard !savedResult else{return}
        savedResult=true;stage = .results;stamp("results");hud.isHidden=true;menu.isHidden=false;menu.reset()
        let won=g.result=="CHIẾN THẮNG!"
        profile?.record(kills:g.kills,won:won,seconds:Int(g.elapsed))
        _=menu.panel(rect(182,45,480,295))
        _=menu.label(won ? "CHIẾN THẮNG!":"KẾT THÚC TRẬN",rect(196,61,452,61),size:35,color:FrontPage.gold,weight:.black,align:.center)
        _=menu.label("#\(won ? 1:max(2,g.aliveCount+1))  /  \(room?.mode.fighters ?? 32)",rect(196,128,452,39),size:24,weight:.heavy,align:.center)
        _=menu.label("Hạ gục  \(g.kills)   •   Sinh tồn  \(Int(g.elapsed)) giây",rect(196,178,452,44),size:17,align:.center)
        menu.button("VỀ SẢNH",rect(204,267,208,50)){[weak self] in self?.showLobby()}
        menu.button("CHƠI TIẾP",rect(430,267,210,50),primary:true){[weak self] in self?.showLobby();self?.beginQueue()}
    }
    @objc private func tick(_ link:CADisplayLink) {
        let dt=last==0 ? 0:min(0.05,Float(link.timestamp-last));last=link.timestamp
        if stage == .waiting {
            waitRemaining-=dt;waitLabel?.text=String(max(0,Int(ceil(waitRemaining))))
            if waitRemaining<=0 {beginBattle()};return
        }
        if stage != .battle {
            if let actor=lobbyActor {actor.update(dt:dt,speed:0,aim:false);lobbyAngle+=dt;actor.node.eulerAngles.y=sin(lobbyAngle*0.45)*0.22-0.15}
            return
        }
        guard let g=game else{return}
        g.step(dt:dt,move:hud.movement,firing:hud.firing,sprint:hud.sprinting,aim:hud.aiming)
        if link.timestamp-lastHUD>=1.0/15.0 {hud.refresh(g);lastHUD=link.timestamp}
        if !smokeWritten && g.elapsed>=5 && (!smoke || g.streamedWorld.fullMaterialCount>=5) {
            smokeWritten=true;stamp("running")
            if smoke {
                guard g.ammoInMag>0,g.streamedWorld.count==144,g.streamedWorld.fullMaterialCount>=5 else {CITrace.fail("Loot reload/world test failed");preconditionFailure("Loot reload/world test failed")}
                let expected=["data","login","lobby","queue","match-loading","waiting","battle","running"]
                guard trace==expected else {CITrace.fail("Unexpected front-end flow: "+trace.joined(separator:","));preconditionFailure("Unexpected front-end flow")}
                CITrace.write("langviet-scene-ready.txt","full local flow passed; 144 world chunks; 5 HD materials loaded; loot flow passed; rendered and simulated 5 seconds")
            }
        }
        if g.result != nil {if smoke && !smokeWritten {CITrace.fail("Match ended before verified material streaming")};showResults(g)}
    }
}
