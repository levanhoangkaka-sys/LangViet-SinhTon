import UIKit
import SceneKit
import CryptoKit

// All profiles and rooms in this release are local, offline data.
// Do not present simulated opponents as connected network players.
enum LocalMatchMode:String,CaseIterable {
    case classic, quick
    var title:String {self == .classic ? "SINH TỒN SOLO":"ĐẤU NHANH"}
    var subtitle:String {self == .classic ? "32 chiến binh • Vòng bo tiêu chuẩn":"16 chiến binh • Vòng bo nhỏ"}
    var fighters:Int {self == .classic ? 32:16}
    var initialRadius:Float {self == .classic ? 350:190}
    var firstTime:Float {self == .classic ? 100:55}
    var radii:[Float] {self == .classic ? [350,255,155,90,42,15,6]:[190,135,75,35,15,6]}
    var durations:[Float] {self == .classic ? [100,80,65,55,45,35,28]:[55,45,35,28,22,18]}
}
struct LocalProfile:Codable {
    let id:String
    var name:String
    var matches:Int=0
    var wins:Int=0
    var kills:Int=0
    var xp:Int=0
    var level:Int {1+xp/500}
    static func make(_ name:String)->LocalProfile {LocalProfile(id:UUID().uuidString,name:name)}
    static func load()->LocalProfile? {
        guard let data=UserDefaults.standard.data(forKey:"langviet.local.profile") else{return nil}
        return try? JSONDecoder().decode(LocalProfile.self,from:data)
    }
    func save() {
        if let data=try? JSONEncoder().encode(self) {UserDefaults.standard.set(data,forKey:"langviet.local.profile")}
    }
    mutating func record(kills:Int,won:Bool,seconds:Int) {
        matches+=1;self.kills+=max(0,kills);wins+=won ? 1:0
        xp+=min(200,max(0,seconds/3))+max(0,kills)*25+(won ? 200:0)
        save()
    }
}
struct LocalRoom {
    let id:String=String(UUID().uuidString.prefix(8)).uppercased()
    let mode:LocalMatchMode
    let player:String
    let bots:[String]
    init(mode:LocalMatchMode,player:String) {
        self.mode=mode;self.player=player
        let names=["An","Bình","Chi","Duy","Giang","Hà","Hải","Hùng","Huy","Khánh","Khoa","Lan","Linh","Long","Mai","Minh","Nam","Nga","Ngọc","Nhân","Phong","Phúc","Quân","Quang","Sơn","Tâm","Thảo","Thắng","Trang","Trung","Tuấn","Việt","Vũ","Yến"].shuffled()
        bots=(0..<(mode.fighters-1)).map{"AI • "+names[$0%names.count]}
    }
}
private struct AuditEntry:Decodable {let bytes:Int64;let sha256:String}
private struct WorldAuditManifest:Decodable {let files:[String:AuditEntry];let tiles:Int;let grid:Int;let tileSize:Int}
private struct AuditFile {let url:URL;let entry:AuditEntry;let name:String}
enum GameAssets {
    private static func hex<D:Sequence>(_ digest:D)->String where D.Element==UInt8 {digest.map{String(format:"%02x",Int($0))}.joined()}
    private static func fail(_ message:String)->NSError {NSError(domain:"LangViet.AssetAudit",code:1,userInfo:[NSLocalizedDescriptionKey:message])}
    static func verify(progress:@escaping(Double,String)->Void,completion:@escaping(Result<Int64,Error>)->Void) {
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                guard let root=Bundle.main.resourceURL?.appendingPathComponent("Art") else{throw fail("Không tìm thấy thư mục Art.")}
                var files=[AuditFile]();var indexDigest=SHA256()
                for section in ["","Mobile","Environment","World"] {
                    let base=section.isEmpty ? root:root.appendingPathComponent(section)
                    let raw=try Data(contentsOf:base.appendingPathComponent("manifest.json"))
                    indexDigest.update(data:raw)
                    let entries:[String:AuditEntry]
                    if section=="World" {
                        let m=try JSONDecoder().decode(WorldAuditManifest.self,from:raw)
                        guard m.tiles==12,m.grid==385,m.tileSize==64,m.files.count==578 else{throw fail("Chỉ mục bản đồ không đúng phiên bản.")}
                        entries=m.files
                    } else {entries=try JSONDecoder().decode([String:AuditEntry].self,from:raw)}
                    guard !entries.isEmpty else{throw fail("Chỉ mục tài nguyên trống.")}
                    for name in entries.keys.sorted() {
                        guard let entry=entries[name],entry.bytes>0,entry.sha256.count==64,
                              !name.hasPrefix("/"),!name.split(separator:"/").contains("..") else{throw fail("Đường dẫn tài nguyên không hợp lệ.")}
                        files.append(AuditFile(url:base.appendingPathComponent(name),entry:entry,name:section+"/"+name))
                    }
                }
                let total=files.reduce(Int64(0)){$0+$1.entry.bytes}
                let version=(Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
                let fingerprint=version+":"+hex(indexDigest.finalize())
                let cached=UserDefaults.standard.string(forKey:"langviet.verified.assets")==fingerprint
                var checked:Int64=0
                var lastReport=Date.distantPast
                var lastBucket = -1
                for file in files {
                    try autoreleasepool {
                        let attributes=try FileManager.default.attributesOfItem(atPath:file.url.path)
                        guard let size=attributes[.size] as? NSNumber,size.int64Value==file.entry.bytes else{throw fail("Thiếu hoặc sai dung lượng: "+file.name)}
                        if !cached {
                            let handle=try FileHandle(forReadingFrom:file.url);defer{try? handle.close()}
                            var hash=SHA256()
                            while let chunk=try handle.read(upToCount:1024*1024),!chunk.isEmpty {
                                hash.update(data:chunk)
                            }
                            guard hex(hash.finalize())==file.entry.sha256.lowercased() else{throw fail("Dữ liệu lỗi: "+file.name)}
                        }
                    }
                    checked+=file.entry.bytes
                    if Date().timeIntervalSince(lastReport)>0.10 || checked==total {
                        lastReport=Date()
                        let ratio=Double(checked)/Double(max(1,total))
                        let prefix=cached ? "Kiểm tra file":"Xác minh SHA-256"
                        let text=String(format:"%@ • %.1f / %.1f MB",prefix,Double(checked)/1e6,Double(total)/1e6)
                        let bucket=Int(ratio*10)
                        if bucket != lastBucket {lastBucket=bucket;CITrace.event("asset audit "+String(bucket*10)+"%")}
                        DispatchQueue.main.async{progress(ratio,text)}
                    }
                }
                UserDefaults.standard.set(fingerprint,forKey:"langviet.verified.assets")
                DispatchQueue.main.async{completion(.success(total))}
            } catch {
                DispatchQueue.main.async{completion(.failure(error))}
            }
        }
    }
}

// Responsive landscape layout. The 3D scene remains visible behind the lobby.
final class FrontPage:UIView {
    static let gold=rgb(0.93,0.72,0.32)
    static let muted=rgb(0.71,0.77,0.73)
    private let gradient=CAGradientLayer()
    private var items=[(UIView,CGRect)]()
    private var fontItems=[(UILabel,CGFloat,UIFont.Weight)]()
    override init(frame:CGRect) {
        super.init(frame:frame)
        backgroundColor = .clear
        gradient.colors=[UIColor(white:0.03,alpha:0.92).cgColor,UIColor(white:0.03,alpha:0.10).cgColor,UIColor(white:0.03,alpha:0.83).cgColor]
        gradient.startPoint=CGPoint(x:0,y:0.5);gradient.endPoint=CGPoint(x:1,y:0.5)
        layer.insertSublayer(gradient,at:0)
    }
    required init?(coder:NSCoder){fatalError()}
    func reset(dark:Bool=false) {
        subviews.forEach{$0.removeFromSuperview()};items.removeAll();fontItems.removeAll()
        backgroundColor=dark ? rgb(0.035,0.065,0.06):.clear
        gradient.opacity=dark ? 0.45:1
    }
    private func put(_ view:UIView,_ rect:CGRect) {items.append((view,rect));addSubview(view);setNeedsLayout()}
    func label(_ text:String,_ rect:CGRect,size:CGFloat=15,color:UIColor = .white,weight:UIFont.Weight = .medium,align:NSTextAlignment = .left,lines:Int=1)->UILabel {
        let v=UILabel();v.text=text;v.textColor=color;v.textAlignment=align;v.numberOfLines=lines
        v.adjustsFontSizeToFitWidth=true;v.minimumScaleFactor=0.65
        fontItems.append((v,size,weight));put(v,rect);return v
    }
    func panel(_ rect:CGRect,color:UIColor=UIColor(red:0.06,green:0.10,blue:0.09,alpha:0.86))->UIView {
        let v=UIView();v.backgroundColor=color;v.layer.cornerRadius=7;v.layer.borderWidth=1
        v.layer.borderColor=UIColor.white.withAlphaComponent(0.13).cgColor;v.isUserInteractionEnabled=false
        put(v,rect);return v
    }
    @discardableResult func button(_ text:String,_ rect:CGRect,primary:Bool=false,action:@escaping()->Void)->UIButton {
        let b=UIButton(type:.system)
        b.setTitle(text,for:.normal);b.setTitleColor(primary ? rgb(0.08,0.10,0.07):.white,for:.normal)
        b.backgroundColor=primary ? Self.gold:UIColor(red:0.10,green:0.15,blue:0.13,alpha:0.96)
        b.layer.cornerRadius=5;b.layer.borderWidth=1
        b.layer.borderColor=(primary ? Self.gold:UIColor.white.withAlphaComponent(0.18)).cgColor
        b.titleLabel?.numberOfLines=2;b.titleLabel?.textAlignment = .center
        b.titleLabel?.font=UIFont.systemFont(ofSize:14,weight:.heavy);b.titleLabel?.adjustsFontSizeToFitWidth=true
        b.addAction(UIAction{_ in action()},for:.touchUpInside)
        put(b,rect);return b
    }
    func field(_ text:String,_ rect:CGRect)->UITextField {
        let t=UITextField();t.text=text;t.placeholder="Tên chiến binh"
        t.backgroundColor=UIColor(white:1,alpha:0.10);t.layer.cornerRadius=5;t.layer.borderWidth=1
        t.layer.borderColor=Self.muted.withAlphaComponent(0.5).cgColor
        t.textColor = .white;t.tintColor=Self.gold;t.font=UIFont.systemFont(ofSize:18,weight:.medium)
        t.autocorrectionType = .no;t.autocapitalizationType = .none;t.clearButtonMode = .whileEditing
        t.returnKeyType = .done
        t.leftView=UIView(frame:CGRect(x:0,y:0,width:12,height:1));t.leftViewMode = .always
        put(t,rect);return t
    }
    func bar(_ rect:CGRect)->UIProgressView {
        let p=UIProgressView(progressViewStyle:.default);p.progressTintColor=Self.gold;p.trackTintColor=UIColor.white.withAlphaComponent(0.15)
        put(p,rect);return p
    }
    func photo(_ image:UIImage?,_ rect:CGRect) {
        let v=UIImageView(image:image);v.contentMode = .scaleAspectFill;v.clipsToBounds=true;v.layer.cornerRadius=5
        v.backgroundColor=rgb(0.13,0.20,0.16);put(v,rect)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame=bounds
        let safe=bounds.inset(by:safeAreaInsets)
        let scale=max(0.1,min(safe.width/844,safe.height/390))
        let x=safe.midX-422*scale,y=safe.midY-195*scale
        for (v,r) in items {v.frame=CGRect(x:x+r.minX*scale,y:y+r.minY*scale,width:r.width*scale,height:r.height*scale)}
        for (v,size,weight) in fontItems {v.font=UIFont.systemFont(ofSize:size*scale,weight:weight)}
    }
}
func makeLobbyScene(armed:Bool)->(SCNScene,SCNNode,RealActor?) {
    let scene=SCNScene();RealArt.sky(scene)
    scene.fogColor=rgb(0.66,0.75,0.76);scene.fogStartDistance=16;scene.fogEndDistance=65
    let root=scene.rootNode
    let ground=SCNPlane(width:42,height:42);ground.materials=[RealArt.surface("plaster",u:18,v:18)]
    let floor=SCNNode(geometry:ground);floor.eulerAngles.x = -.pi/2;root.addChildNode(floor)
    let platform=SCNCylinder(radius:1.15,height:0.12);platform.radialSegmentCount=48;platform.materials=[RealArt.surface("wood",u:2,v:2)]
    place(SCNNode(geometry:platform),root,0,0.06,0)
    let actor=RealArt.makeHero()
    if let actor=actor {actor.equip(armed ? 0:nil);place(actor.node,root,0,0.13,0);actor.node.eulerAngles.y = -0.15}
    if let gate=RealArt.prop("gate") {place(gate,root,0,0,8)}
    for x:Float in [-5,5] {
        if let tree=RealArt.prop("bamboo") {place(tree,root,x,0,5)}
        if let jar=RealArt.prop("jar") {place(jar,root,x*0.53,0,2.5)}
        place(RealArt.box(3.0,1.1,1.0,"brick"),root,x,0.55,3)
    }
    let amb=SCNNode();amb.light=SCNLight();amb.light?.type = .ambient;amb.light?.intensity=480;amb.light?.color=rgb(0.76,0.81,0.91);root.addChildNode(amb)
    let key=SCNNode();key.light=SCNLight();key.light?.type = .directional;key.light?.intensity=1100;key.light?.color=rgb(1,0.91,0.77);key.eulerAngles=SCNVector3(-0.75,-0.8,0)
    key.light?.castsShadow=RealArt.enhanced;key.light?.shadowMapSize=CGSize(width:1024,height:1024);root.addChildNode(key)
    let rim=SCNNode();rim.light=SCNLight();rim.light?.type = .directional;rim.light?.intensity=350;rim.light?.color=rgb(0.55,0.72,1);rim.eulerAngles=SCNVector3(-0.5,2.2,0);root.addChildNode(rim)
    let camera=SCNNode();camera.camera=SCNCamera();camera.camera?.fieldOfView=39;camera.camera?.zFar=80
    camera.position=SCNVector3(0.15,1.30,-4.2);camera.look(at:SCNVector3(0,1.05,0));root.addChildNode(camera)
    return (scene,camera,actor)
}
