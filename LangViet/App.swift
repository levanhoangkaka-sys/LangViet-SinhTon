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
        let controller=GameController();controller.deviceRefreshRate=windowScene.screen.maximumFramesPerSecond
        w.rootViewController=controller
        window=w
        w.makeKeyAndVisible()
    }
    func sceneDidBecomeActive(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(true)}
    func sceneWillResignActive(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
    func sceneDidEnterBackground(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
    func sceneDidDisconnect(_ scene:UIScene) {(window?.rootViewController as? GameController)?.setSceneActive(false)}
}
final class GameController:UIViewController,SCNSceneRendererDelegate,UITextFieldDelegate {
    private enum Stage {case boot,login,lobby,mode,profile,settings,armory,queue,loading,waiting,battle,results}
    private var stage=Stage.boot
    private var game:Battle?
    private var profile:LocalProfile?
    private var room:LocalRoom?
    private var mode:LocalMatchMode = .classic
    private var previewWeapon=0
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
    var deviceRefreshRate=0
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
        let savedQuality=UserDefaults.standard.object(forKey:"langviet.quality.ultra") as? Bool
        let capable=ProcessInfo.processInfo.physicalMemory>=5*1024*1024*1024 && deviceRefreshRate>=120
        RealArt.enhanced=savedQuality ?? capable
        if smoke {RealArt.enhanced=ProcessInfo.processInfo.environment["LANGVIET_CI_HD"]=="1"}
        sceneView.contentScaleFactor=RealArt.enhanced ? 2.0:1.5
        display=CADisplayLink(target:self,selector:#selector(tick(_:)));display?.preferredFramesPerSecond=30;display?.add(to:.main,forMode:.common);display?.isPaused=true
        boot()
    }
    deinit {display?.invalidate()}
    func setSceneActive(_ active:Bool) {
        sceneActive=active;last=0
        if !active {hud.clearInputs()}
        GameAudio.shared.setAmbient(active && stage == .battle)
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
        _=menu.label("BATTLE ROYALE  /  ĐANG CHUẨN BỊ",rect(120,187,604,30),size:13,color:FrontPage.muted,weight:.semibold,align:.center)
        let p=menu.bar(rect(110,309,624,8))
        let status=menu.label("Đang chuẩn bị chiến trường…",rect(110,277,624,27),size:15,align:.center)
        _=menu.label("SÔNG HỒNG  •  CHIẾN TRƯỜNG SINH TỒN",rect(50,343,744,24),size:11,color:FrontPage.muted,align:.center)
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
        _=menu.label("LÀNG VIỆT",rect(54,39,710,61),size:44,color:FrontPage.gold,weight:.black)
        _=menu.label("CHIẾN TRƯỜNG SINH TỒN",rect(58,103,710,25),size:14,color:FrontPage.muted,weight:.heavy)
        _=menu.panel(rect(440,150,350,181))
        _=menu.label("HỒ SƠ CHIẾN BINH",rect(460,164,310,26),size:16,weight:.heavy)
        let t=menu.field(smoke ? "SmokeTester":"",rect(460,202,310,45));t.delegate=self;nameField=t
        menu.button("VÀO CHIẾN TRƯỜNG",rect(460,266,310,45),primary:true){[weak self] in self?.signIn()}
        _=menu.label("Một người sống sót.\nMột vùng đất để làm chủ.",rect(58,178,338,90),size:29,weight:.black,lines:2)
        _=menu.label("Chơi offline cùng AI · Hồ sơ được lưu trên thiết bị",rect(58,337,730,29),size:12,color:FrontPage.muted)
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
        GameAudio.shared.setAmbient(false)
        queueToken=UUID()
        if lobbyActor==nil || game != nil {createLobby()}
        stage = .lobby;stamp("lobby");menu.isHidden=false;menu.reset()
        title("SÔNG HỒNG  ·  SINH TỒN OFFLINE")
        let p=profile!
        _=menu.panel(rect(22,79,220,104))
        _=menu.label(p.name,rect(36,88,192,30),size:21,weight:.black)
        _=menu.label("CẤP \(p.level)",rect(36,122,100,20),size:12,color:FrontPage.gold,weight:.heavy)
        _=menu.label("\(p.xp%500) / 500 XP",rect(132,122,96,20),size:10,color:FrontPage.muted,align:.right)
        let xp=menu.bar(rect(36,150,192,3));xp.progress=Float(p.xp%500)/500
        _=menu.label("\(p.wins) chiến thắng  ·  \(p.kills) hạ gục",rect(36,160,192,17),size:10,color:FrontPage.muted)
        menu.button("HỒ SƠ",rect(22,199,105,45)){[weak self] in self?.showProfile()}
        menu.button("CÀI ĐẶT",rect(137,199,105,45)){[weak self] in self?.showSettings()}
        menu.button("KHO VŨ KHÍ",rect(22,256,220,45)){[weak self] in self?.showArmory()}
        _=menu.label("BATTLE ROYALE",rect(22,322,260,25),size:14,color:FrontPage.gold,weight:.heavy)
        _=menu.label("Nhặt đồ · Giữ vị trí · Sống sót",rect(22,349,282,21),size:11,color:FrontPage.muted)
        _=menu.panel(rect(604,78,218,214))
        menu.photo(RealArt.mapPreview,rect(614,88,198,92))
        _=menu.label("SÔNG HỒNG",rect(617,186,192,27),size:20,weight:.black)
        _=menu.label(mode.subtitle,rect(617,216,192,21),size:10,color:FrontPage.muted)
        menu.button("CHỌN CHẾ ĐỘ  ›",rect(610,246,206,44)){[weak self] in self?.showModes()}
        menu.button("BẮT ĐẦU",rect(604,307,218,61),primary:true){[weak self] in self?.beginQueue()}
        if smoke {DispatchQueue.main.asyncAfter(deadline:.now()+8){[weak self] in guard let self=self,self.stage == .lobby else{return};self.beginQueue()}}
    }
    private func showArmory() {
        stage = .armory;hud.isHidden=true;menu.isHidden=false;menu.reset()
        lobbyActor=nil;sceneView.isPlaying=false;sceneView.pointOfView=nil;sceneView.scene=nil
        let (scene,camera)=makeWeaponPreviewScene(index:previewWeapon)
        sceneView.scene=scene;sceneView.pointOfView=camera;sceneView.isPlaying=true;sceneView.rendersContinuously=true
        display?.isPaused = !sceneActive
        title("KHO VŨ KHÍ",back:true)
        _=menu.panel(rect(22,79,214,259))
        for (i,gun) in Arsenal.guns.enumerated() {
            menu.button(gun.name,rect(32+CGFloat(i%2)*99,99+CGFloat(i/2)*72,94,52),primary:previewWeapon==i){[weak self] in self?.previewWeapon=i;self?.showArmory()}
        }
        let gun=Arsenal.guns[previewWeapon]
        _=menu.panel(rect(612,94,210,236))
        _=menu.label(gun.name,rect(628,109,178,41),size:31,color:FrontPage.gold,weight:.black)
        _=menu.label(gun.category.uppercased(),rect(628,151,178,21),size:12,color:FrontPage.muted,weight:.bold)
        _=menu.label("SÁT THƯƠNG   \(Int(gun.damage))",rect(628,191,178,24),size:13,weight:.heavy)
        _=menu.label("BĂNG ĐẠN      \(gun.capacity)",rect(628,227,178,24),size:13,weight:.heavy)
        _=menu.label("TẦM BẮN         \(Int(gun.range)) m",rect(628,263,178,24),size:13,weight:.heavy)
        _=menu.label("Tìm vũ khí và đạn trong trận đấu.",rect(270,343,538,24),size:12,color:FrontPage.muted,align:.right)
    }
    private func showModes() {
        stage = .mode;menu.reset(dark:true);title("CHỌN CHẾ ĐỘ",back:true)
        for (i,m) in LocalMatchMode.allCases.enumerated() {
            let x:CGFloat=44+CGFloat(i)*389
            _=menu.panel(rect(x,81,365,250))
            menu.photo(RealArt.mapPreview,rect(x+10,91,345,105))
            _=menu.label(m.title,rect(x+15,204,335,31),size:22,color:FrontPage.gold,weight:.black)
            _=menu.label(m.subtitle,rect(x+15,240,335,23),size:12,color:FrontPage.muted)
            menu.button(mode==m ? "ĐANG CHỌN":"CHỌN CHẾ ĐỘ",rect(x+15,279,335,44),primary:mode==m){[weak self] in self?.mode=m;self?.showLobby()}
        }
        _=menu.label("SOLO  ·  ĐỐI THỦ AI  ·  CHƠI OFFLINE",rect(30,346,784,26),size:11,color:FrontPage.muted,weight:.heavy,align:.center)
    }
    private func showProfile() {
        guard let p=profile else{return}
        stage = .profile;menu.reset(dark:true);title("HỒ SƠ CHIẾN BINH",back:true)
        _=menu.panel(rect(34,81,776,254))
        _=menu.label(p.name,rect(55,96,560,44),size:32,weight:.black)
        _=menu.label("CẤP \(p.level)",rect(650,103,134,30),size:20,color:FrontPage.gold,weight:.heavy,align:.right)
        _=menu.label("TIẾN TRÌNH CHIẾN BINH",rect(56,148,520,20),size:10,color:FrontPage.muted,weight:.heavy)
        let progress=menu.bar(rect(56,176,728,4));progress.progress=Float(p.xp%500)/500
        let stats=[("TRẬN ĐẤU",String(p.matches)),("CHIẾN THẮNG",String(p.wins)),("HẠ GỤC",String(p.kills)),("TỈ LỆ THẮNG",String(format:"%.0f%%",p.matches>0 ? Double(p.wins)*100/Double(p.matches):0))]
        for (i,stat) in stats.enumerated() {
            let x:CGFloat=55+CGFloat(i)*185
            _=menu.panel(rect(x,205,174,87))
            _=menu.label(stat.1,rect(x,209,174,42),size:29,color:FrontPage.gold,weight:.black,align:.center)
            _=menu.label(stat.0,rect(x,258,174,20),size:10,color:FrontPage.muted,weight:.heavy,align:.center)
        }
        _=menu.label("Hồ sơ offline trên thiết bị này",rect(56,306,728,20),size:11,color:FrontPage.muted)
    }
    private func showSettings() {
        stage = .settings;menu.reset(dark:true);title("CÀI ĐẶT",back:true)
        _=menu.panel(rect(42,82,760,251))
        _=menu.label("ĐỒ HỌA",rect(62,96,214,35),size:17,weight:.heavy)
        menu.button("MƯỢT",rect(288,96,237,46),primary:!RealArt.enhanced){[weak self] in self?.setQuality(false)}
        menu.button("HD",rect(537,96,245,46),primary:RealArt.enhanced){[weak self] in self?.setQuality(true)}
        _=menu.label("ĐỘ NHẠY XOAY",rect(62,164,214,35),size:17,weight:.heavy)
        let sensitivity=lookSensitivity
        for (i,pair) in [("THẤP",Float(0.75)),("VỪA",Float(1)),("CAO",Float(1.25))].enumerated() {
            menu.button(pair.0,rect(288+CGFloat(i)*168,164,158,46),primary:abs(sensitivity-pair.1)<0.01){[weak self] in UserDefaults.standard.set(pair.1,forKey:"langviet.look.sensitivity");self?.showSettings()}
        }
        _=menu.label("MỤC TIÊU KHUNG HÌNH",rect(62,237,420,29),size:13,color:FrontPage.muted,weight:.bold)
        _=menu.label("30 FPS",rect(578,237,204,29),size:17,color:FrontPage.gold,weight:.heavy,align:.right)
        _=menu.label("Chọn Mượt nếu máy nóng hoặc chuyển động chưa ổn định.",rect(62,288,720,28),size:12,color:FrontPage.muted)
        menu.button("NGUỒN TÀI NGUYÊN",rect(536,338,246,34)){[weak self] in self?.showCredits()}
    }
    private func showCredits() {
        let credits="Mô hình môi trường: tevy và Poly Haven (CC0). Nhân vật: MakeHuman và Ara 3D Gen (CC0, công cụ MIT).\n\nỐng ngắm: vinish.dev, CC BY 4.0; đã chuyển hệ tọa độ và texture.\nhttps://vinish.dev/free-3d-models/ammo-scopes-and-attachments\nhttps://creativecommons.org/licenses/by/4.0/\n\nÂm thanh: Kenney, TinyWorlds, domasx2; Ben Jaszczak, Brian Nelson, Kevin Heras, Matthew Nanney (CC0). Chuyển động dùng trong game: CMU Graphics Lab, tài trợ NSF EIA-0196217.\n\nThông báo đầy đủ được lưu kèm tài nguyên trong ứng dụng."
        let alert=UIAlertController(title:"Nguồn tài nguyên",message:credits,preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"ĐÓNG",style:.default))
        present(alert,animated:true)
    }
    private var lookSensitivity:Float {
        let value=UserDefaults.standard.float(forKey:"langviet.look.sensitivity")
        return value>=0.5 && value<=1.5 ? value:1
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
        _=menu.label("Đang vào chiến trường…",rect(50,306,744,36),size:14,color:FrontPage.muted,align:.center)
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
            self.hud.onLook={[weak self] x,y in guard let self=self else{return};let scale=CGFloat(self.lookSensitivity);self.game?.look(dx:x*scale,dy:y*scale)}
            self.hud.onReload={[weak self] in self?.game?.reload()}
            self.hud.onWeapon={[weak self] in self?.game?.switchWeapon()}
            self.hud.onEquip={[weak self] index in guard let g=self?.game,g.ownedWeapons.contains(index) else{return};g.equip(index)}
            self.hud.onCrouch={[weak self] in self?.game?.toggleCrouch()}
            self.hud.onProne={[weak self] in self?.game?.toggleProne()}
            self.hud.onJump={[weak self] in self?.game?.jump()}
            self.hud.onShoulder={[weak self] in self?.game?.switchShoulder()}
            self.hud.onInteract={[weak self] in self?.game?.interact()}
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
        waitRemaining=smoke ? 10:5;last=0;display?.isPaused = !sceneActive
    }
    private func beginBattle() {
        guard let g=game else{return}
        if smoke {
            CITrace.event("checking combat, doors and HUD input")
            guard g.testCombatFlow() else {CITrace.fail("Combat flow failed");preconditionFailure("Combat flow failed")}
            guard g.testDoorFlow() else {CITrace.fail("Door flow failed");preconditionFailure("Door flow failed")}
            hud.layoutIfNeeded()
            guard hud.testHUDFlow(g) else {CITrace.fail("HUD input flow failed");preconditionFailure("HUD input flow failed")}
            guard RealArt.combatAssetCount>=7,GameAudio.shared.recordedClipCount>=7 else {
                CITrace.fail("Native model/audio resources did not load");preconditionFailure("Native resources failed")
            }
            guard g.testLootFlow() else {CITrace.fail("Loot flow failed");preconditionFailure("Loot flow failed")}
            CITrace.write("gameplay-checks.txt","combat, doors, HUD, native models, recorded audio and loot checks passed")
        }
        stage = .battle;stamp("battle");menu.isHidden=true;hud.isHidden=false;hud.refresh(g);last=0
        GameAudio.shared.setAmbient(sceneActive)
    }
    private func showResults(_ g:Battle) {
        guard !savedResult else{return}
        savedResult=true;stage = .results;stamp("results");hud.clearInputs();hud.isHidden=true;menu.isHidden=false;menu.reset()
        GameAudio.shared.setAmbient(false)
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
                let quality=RealArt.enhanced ? "HD":"balanced"
                CITrace.write("langviet-scene-ready.txt","full local flow passed; 144 world chunks; 5 HD materials loaded; loot flow passed; rendered and simulated 5 seconds; v0.6 combat/doors/HUD/native/audio passed; quality="+quality)
            }
        }
        if g.result != nil {if smoke && !smokeWritten {CITrace.fail("Match ended before verified material streaming")};showResults(g)}
    }
}
