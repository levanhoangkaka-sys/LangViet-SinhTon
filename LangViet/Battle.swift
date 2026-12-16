import UIKit
import SceneKit
import simd

struct P {
    var x: Float; var z: Float
    static let zero = P(x: 0,z: 0)
    static func +(a: P,b: P) -> P { P(x:a.x+b.x,z:a.z+b.z) }
    static func -(a: P,b: P) -> P { P(x:a.x-b.x,z:a.z-b.z) }
    static func *(a: P,b: Float) -> P { P(x:a.x*b,z:a.z*b) }
    var length: Float { sqrt(x*x+z*z) }
    var normalized: P { length > 0.001 ? self * (1/length) : .zero }
    func dot(_ b: P) -> Float { x*b.x+z*b.z }
    var yaw: Float { atan2(x,-z) }
}
func clamp(_ v: Float,_ lo: Float,_ hi: Float) -> Float { min(hi,max(lo,v)) }
func lerp(_ a: Float,_ b: Float,_ t: Float) -> Float { a+(b-a)*t }
func random(_ a: Float,_ b: Float) -> Float { Float.random(in:a...b) }
func vec(_ p: P,_ y: Float = 0) -> SCNVector3 { SCNVector3(p.x,WorldHeight.at(p)+y,p.z) }
func rgb(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) -> UIColor { UIColor(red:r,green:g,blue:b,alpha:1) }
private var materialCache=[UIColor:SCNMaterial]()
func solid(_ color: UIColor, emission: UIColor? = nil) -> SCNMaterial {
    if emission==nil,let cached=materialCache[color] { return cached }
    let m = SCNMaterial(); m.diffuse.contents = color; m.lightingModel = .lambert
    if let e = emission { m.emission.contents = e } else { materialCache[color]=m }; return m
}
func block(_ w: CGFloat,_ h: CGFloat,_ l: CGFloat,_ color: UIColor, chamfer: CGFloat = 0) -> SCNNode {
    let g = SCNBox(width:w,height:h,length:l,chamferRadius:chamfer); g.materials = [solid(color)]; return SCNNode(geometry:g)
}
func place(_ n: SCNNode,_ parent: SCNNode,_ x: Float,_ y: Float,_ z: Float) { n.position = SCNVector3(x,y,z); parent.addChildNode(n) }

struct Obstacle {
    let center: P; let half: P; let height: Float
    func contains(_ p: P,_ r: Float) -> Bool { abs(p.x-center.x)<half.x+r && abs(p.z-center.z)<half.z+r }
    func ray(_ origin: P,_ dir: P,_ maxD: Float) -> Float? {
        var near: Float = 0; var far = maxD
        for (o,d,c,h) in [(origin.x,dir.x,center.x,half.x),(origin.z,dir.z,center.z,half.z)] {
            if abs(d)<0.0001 { if o<c-h || o>c+h { return nil } }
            else { let a=(c-h-o)/d; let b=(c+h-o)/d; near=max(near,min(a,b)); far=min(far,max(a,b)); if near>far { return nil } }
        }; return near
    }
}

final class Fighter {
    let node=SCNNode(); let torso=SCNNode(); let leftLeg=SCNNode(); let rightLeg=SCNNode(); let leftArm=SCNNode(); let rightArm=SCNNode()
    let name: String
    private var visual:RealActor?
    private let proxy=SCNNode()
    private let held=SCNNode()
    var armor:Float=0; var helmet:Float=0
    var botWeapon:Int?; var botAmmo=0; var lootThink:Float=0
    let modelKey:String
    var hasHDVisual:Bool { visual != nil }
    weak var opponent:Fighter?
    var scanTimer:Float=0
    var p: P; var hp: Float=100; var yaw: Float=0; var phase: Float=0; var cooldown: Float=0; var think: Float=0; var wander=P.zero
    var alive: Bool { hp>0 }
    init(p: P, player: Bool, variant: Int, displayName:String?=nil) {
        self.p=p
        modelKey=RealArt.modelKey(player:player,variant:variant)
        let names=["Minh","Huy","Linh","Nam","Ph\u{00fa}c","Quang","An","B\u{00ec}nh","Duy","Trang","Th\u{1ea3}o","Khoa","H\u{00e0}","Tu\u{1ea5}n","Long","Ng\u{1ecdc}","H\u{00f2}a","S\u{01a1}n"]
        name=displayName ?? names[variant%names.count]
        if player,let actor=RealArt.makeHero() {
            visual=actor; node.addChildNode(actor.node); node.position=vec(p); return
        }
        node.addChildNode(proxy)
        let shirts=[rgb(0.25,0.36,0.22),rgb(0.20,0.29,0.30),rgb(0.37,0.26,0.20),rgb(0.43,0.37,0.24)]
        let cloth=player ? rgb(0.14,0.30,0.22) : shirts[variant%shirts.count]
        let skin=[rgb(0.76,0.54,0.36),rgb(0.66,0.44,0.28),rgb(0.84,0.64,0.46)][variant%3]
        let pants=rgb(0.22,0.24,0.20); let boots=rgb(0.12,0.12,0.10)
        place(torso,proxy,0,0.96,0)
        place(block(0.49,0.56,0.29,cloth,chamfer:0.07),torso,0,0.20,0)
        place(block(0.43,0.39,0.12,rgb(0.32,0.35,0.21),chamfer:0.02),torso,0,0.20,-0.15)
        place(block(0.40,0.43,0.20,rgb(0.24,0.23,0.16),chamfer:0.05),torso,0,0.16,0.23)
        for i in [-1,1] { place(block(0.13,0.17,0.12,rgb(0.20,0.20,0.15)),torso,Float(i)*0.12,0.11,-0.24) }
        let head=SCNSphere(radius:0.20); head.segmentCount=12; head.materials=[solid(skin)]
        let face=SCNNode(geometry:head); face.scale=SCNVector3(0.86,1.08,0.88); place(face,torso,0,0.64,0)
        let hair=SCNSphere(radius:0.19); hair.segmentCount=10; hair.materials=[solid(rgb(0.10,0.09,0.08))]
        let cap=SCNNode(geometry:hair); cap.scale=SCNVector3(0.95,0.48,0.98); place(cap,torso,0,0.77,0.015)
        for i in [-1,1] { place(block(0.032,0.022,0.025,.black),torso,Float(i)*0.065,0.665,-0.152) }
        if variant%3==0 || player {
            let helmet=SCNSphere(radius:0.22); helmet.segmentCount=12; helmet.materials=[solid(rgb(0.28,0.32,0.20))]
            let hn=SCNNode(geometry:helmet); hn.scale=SCNVector3(1,0.55,1); place(hn,torso,0,0.78,0)
            place(block(0.43,0.045,0.46,rgb(0.26,0.30,0.19),chamfer:0.02),torso,0,0.745,-0.015)
        }
        for (i,leg) in [(-1,leftLeg),(1,rightLeg)] {
            place(leg,proxy,Float(i)*0.135,0.93,0)
            place(block(0.205,0.67,0.22,pants,chamfer:0.035),leg,0,-0.33,0)
            place(block(0.225,0.19,0.35,boots,chamfer:0.025),leg,0,-0.78,-0.055)
        }
        for (i,arm) in [(-1,leftArm),(1,rightArm)] {
            place(arm,torso,Float(i)*0.32,0.39,0)
            place(block(0.17,0.35,0.18,cloth,chamfer:0.03),arm,0,-0.14,-0.01)
            place(block(0.14,0.32,0.14,skin,chamfer:0.035),arm,0,-0.37,-0.04)
            arm.eulerAngles.x = 0.95
        }
        place(held,torso,0.19,0.17,-0.48)
        held.isHidden=true
        node.position=vec(p)
    }
    func setHDVisual(_ enabled:Bool) {
        guard modelKey != "hero" else{return}
        if enabled {
            guard visual==nil,alive,let actor=RealArt.borrowBot(modelKey) else{return}
            visual=actor; proxy.isHidden=true; node.addChildNode(actor.node)
            actor.equip(botWeapon)
        } else if let actor=visual {
            visual=nil
            RealArt.recycleBot(actor,key:modelKey)
            proxy.isHidden=false
        }
    }
    func equip(_ index:Int?) {
        held.childNodes.forEach{$0.removeFromParentNode()}
        if let i=index { held.addChildNode(WeaponArt.node(i)); held.isHidden=false }
        else { held.isHidden=true }
        visual?.equip(index)
        leftArm.eulerAngles.x=index==nil ? 0.08 : 0.95
        rightArm.eulerAngles.x=index==nil ? 0.08 : 0.95
    }
    func animate(dt: Float,speed: Float) {
        node.position=vec(p); node.eulerAngles.y = -yaw
        if let actor=visual { actor.update(dt:dt,speed:speed,aim:true); return }
        phase += dt * (4+speed*1.7)
        let a: Float = speed>0.2 ? min(0.72,speed*0.115) : 0
        leftLeg.eulerAngles.x=sin(phase)*a; rightLeg.eulerAngles.x = -sin(phase)*a
        torso.position.y = 0.96 + abs(sin(phase))*a*0.055
    }
    func fireAnimation() { visual?.event("fire") }
    func reloadAnimation() { visual?.event("reload") }
    func fall() { node.runAction(.sequence([.group([.rotateTo(x: .pi/2,y:CGFloat(-yaw),z:0,duration:0.28,usesShortestUnitArc:true),.moveBy(x:0,y:0.15,z:0,duration:0.28)]),.wait(duration:1.8),.fadeOut(duration:0.5),.removeFromParentNode()])) }
}

// Original fictional weapon families and game-only balancing.
struct Gun {
    let name:String; let category:String; let ammo:Int; let capacity:Int
    let damage:Float; let interval:Float; let range:Float; let spread:Float
}
enum Arsenal {
    static let guns=[
        Gun(name:"VT-31",category:"Súng trường",ammo:0,capacity:30,damage:26,interval:0.125,range:65,spread:0.024),
        Gun(name:"SM-9",category:"Tiểu liên",ammo:1,capacity:35,damage:17,interval:0.085,range:36,spread:0.035),
        Gun(name:"DX-7",category:"Bắn tỉa",ammo:2,capacity:5,damage:72,interval:0.85,range:105,spread:0.008),
        Gun(name:"SG-12",category:"Shotgun",ammo:3,capacity:5,damage:65,interval:0.65,range:19,spread:0.075),
        Gun(name:"P-06",category:"Súng ngắn",ammo:1,capacity:12,damage:20,interval:0.28,range:26,spread:0.045),
        Gun(name:"MR-18",category:"Bán tự động",ammo:0,capacity:15,damage:40,interval:0.31,range:86,spread:0.015)
    ]
    static let ammoNames=["Đạn trường","Đạn nhẹ","Đạn tỉa","Đạn shotgun"]
    static let empty=Gun(name:"TAY KHÔNG",category:"Chưa có vũ khí",ammo:0,capacity:0,damage:0,interval:1,range:0,spread:0)
    static func label(_ kind:Int)->String {
        if (2...7).contains(kind) { return guns[kind-2].name+" • "+guns[kind-2].category }
        switch kind {
        case 0:return ammoNames[0]
        case 1:return "Túi cứu thương"
        case 8:return "Giáp cấp 1"
        case 9:return "Mũ bảo hộ"
        case 10:return "Ba lô"
        case 11:return ammoNames[1]
        case 12:return ammoNames[2]
        case 13:return ammoNames[3]
        default:return "Vật phẩm"
        }
    }
    static func ammoKind(_ ammo:Int)->Int { [0,11,12,13][ammo] }
    static func ammoIndex(_ kind:Int)->Int? { [0,11,12,13].firstIndex(of:kind) }
}
enum WeaponArt {
    private static var templates=[Int:SCNNode]()
    static func node(_ index:Int)->SCNNode {
        if let n=templates[index] {return n.clone()}
        let n=SCNNode()
        let dark=rgb(0.13,0.15,0.16),steel=rgb(0.27,0.30,0.30),poly=rgb(0.23,0.25,0.20),wood=rgb(0.36,0.22,0.11)
        let lengths:[CGFloat]=[0.75,0.46,0.98,0.82,0.25,0.88]
        let l=lengths[index]
        place(block(0.09,0.13,l*0.52,steel,chamfer:0.012),n,0,0,-Float(l)*0.05)
        place(block(0.11,0.10,l*0.28,index==3 ? wood:poly,chamfer:0.013),n,0,0,-Float(l)*0.33)
        let barrel=SCNCylinder(radius:index==3 ? 0.025:0.015,height:l*0.30)
        barrel.radialSegmentCount=10;barrel.materials=[solid(dark)]
        let barrelNode=SCNNode(geometry:barrel);barrelNode.eulerAngles.x = .pi/2
        place(barrelNode,n,0,0.025,-Float(l)*0.54)
        place(block(0.075,0.16,0.075,dark,chamfer:0.01),n,0,-0.09,0.10)
        if index != 4 {
            place(block(0.085,0.11,l*0.24,index==3 ? wood:poly,chamfer:0.02),n,0,0.015,Float(l)*0.36)
            if index != 3 {place(block(0.065,0.18,0.13,dark,chamfer:0.015),n,0,-0.13,-0.05)}
        }
        if index==2 || index==5 {
            let optic=SCNCylinder(radius:0.035,height:0.19);optic.radialSegmentCount=12;optic.materials=[solid(dark)]
            let on=SCNNode(geometry:optic);on.eulerAngles.x = .pi/2;place(on,n,0,0.105,-0.02)
        } else {
            place(block(0.035,0.04,0.03,dark),n,0,0.08,-Float(l)*0.38)
        }
        templates[index]=n;return n.clone()
    }
}
final class Loot {
    let node=SCNNode();let p:P;let kind:Int;let amount:Int
    init(p:P,kind:Int,amount:Int=0) {
        self.p=p;self.kind=kind
        self.amount=amount>0 ? amount : (Arsenal.ammoIndex(kind) != nil ? (kind==12 ? 10:kind==13 ? 12:30):1)
        if (2...7).contains(kind) {
            let model=WeaponArt.node(kind-2);model.eulerAngles.y=Float.random(in:0...6.28)
            place(model,node,0,0.12,0)
        } else {
            let color:UIColor=kind==1 ? rgb(0.88,0.87,0.82):kind==8 || kind==9 ? rgb(0.32,0.40,0.29):kind==10 ? rgb(0.43,0.31,0.19):rgb(0.72,0.55,0.23)
            place(block(0.43,0.19,0.33,color,chamfer:0.025),node,0,0.12,0)
            if kind==1 {
                place(block(0.26,0.016,0.075,rgb(0.74,0.13,0.10)),node,0,0.226,0)
                place(block(0.075,0.017,0.22,rgb(0.74,0.13,0.10)),node,0,0.227,0)
            } else {place(block(0.06,0.205,0.35,rgb(0.20,0.23,0.19)),node,0,0.12,0)}
        }
        // A subtle ground outline shows interactable loot; not floating cubes.
        let ring=SCNTorus(ringRadius:0.38,pipeRadius:0.012);ring.ringSegmentCount=24;ring.pipeSegmentCount=4
        ring.materials=[solid(rgb(0.90,0.76,0.30),emission:rgb(0.30,0.21,0.05))]
        place(SCNNode(geometry:ring),node,0,0.035,0)
        node.position=vec(p)
    }
}

final class Battle {
    let scene=SCNScene(); let camera=SCNNode(); let world=SCNNode()
    let player:Fighter
    let mode:LocalMatchMode
    var bots=[Fighter](); var obstacles=[Obstacle](); var rooms=[Obstacle](); var loot=[Loot]()
    let worldHalf:Float=384
    let streamedWorld=StreamedWorld()
    var scenery=[SCNNode]()
    private var sceneryTimer:Float=0
    var recoil:Float=0
    private var hdRefresh:Float=0.5
    let guns=Arsenal.guns
    var weapon:Int?;var ownedWeapons=[Int]()
    var magazines=Array(repeating:0,count:Arsenal.guns.count)
    var reserves=Array(repeating:0,count:4)
    var meds=0;var backpack=false
    var ammoInMag:Int {weapon.map{magazines[$0]} ?? 0}
    var ammoReserve:Int {weapon.map{reserves[guns[$0].ammo]} ?? 0}
    var inventoryText:String {
        let slots=ownedWeapons.map{guns[$0].name}.joined(separator:" / ")
        return (slots.isEmpty ? "Chưa có súng":slots)+"  •  Giáp "+String(Int(player.armor))+"  •  Mũ "+String(Int(player.helmet))+(backpack ? "  •  Ba lô":"")
    }
    var nearLoot:Loot? {
        loot.filter{ item in
            if (2...7).contains(item.kind) && ownedWeapons.contains(item.kind-2) {return false}
            let delta=item.p-player.p,d=delta.length
            return d<=2.8 && (d<0.4 || visibleDistance(player.p,delta.normalized,d)>=d-0.25)
        }.min{($0.p-player.p).length<($1.p-player.p).length}
    }
    var pickupText:String {
        guard let l=nearLoot else{return ""}
        if (2...7).contains(l.kind),ownedWeapons.count>=2,!ownedWeapons.contains(l.kind-2) {return "ĐỔI: "+Arsenal.label(l.kind)}
        return "NHẶT: "+Arsenal.label(l.kind)+(Arsenal.ammoIndex(l.kind) != nil ? " ×\(l.amount)":"")
    }
    var kills=0; var elapsed:Float=0; var zoneRadius:Float=350; var zoneCenter=P.zero; var zoneStage=0; var zoneTime:Float=100
    var stamina:Float=100; var yaw:Float=0; var pitch:Float=0.04; var cameraReady=false; var fireTimer:Float=0; var reloadTimer:Float=0; var hitFlash:Float=0; var hurtFlash:Float=0
    var notice="Tìm súng và đạn trong làng!"; var noticeTimer:Float=7; var result:String?; var outside=false
    private let ring=SCNNode(); private let zoneRim=SCNNode(); private var lastRadius:Float = -1
    var aliveCount:Int { bots.filter{$0.alive}.count+(player.alive ? 1 : 0) }
    var gun:Gun { weapon.map{guns[$0]} ?? Arsenal.empty }
    var zoneCountdown:Int { max(0,Int(ceil(zoneTime))) }
    init(mode:LocalMatchMode = .classic,playerName:String="Khách",opponents:[String]=[]) {
        self.mode=mode
        self.player=Fighter(p:P(x:0,z:34),player:true,variant:0,displayName:playerName)
        zoneRadius=mode.initialRadius;zoneTime=mode.firstTime
        scene.rootNode.addChildNode(world)
        scene.background.contents=rgb(0.65,0.77,0.80)
        scene.fogColor=rgb(0.65,0.77,0.80); scene.fogStartDistance=145; scene.fogEndDistance=520
        RealArt.sky(scene)
        let amb=SCNNode(); amb.light=SCNLight(); amb.light?.type = .ambient; amb.light?.intensity=370; amb.light?.color=rgb(0.77,0.83,0.94); scene.rootNode.addChildNode(amb)
        let sun=SCNNode(); sun.light=SCNLight(); sun.light?.type = .directional; sun.light?.color=rgb(1,0.94,0.83); sun.light?.intensity=950; sun.light?.castsShadow=RealArt.enhanced; sun.light?.shadowMapSize=CGSize(width:1024,height:1024); sun.light?.shadowRadius=3; sun.light?.shadowSampleCount=4; sun.eulerAngles=SCNVector3(-0.9,-0.6,0); scene.rootNode.addChildNode(sun)
        camera.camera=SCNCamera(); camera.camera?.fieldOfView=64; camera.camera?.zNear=0.15; camera.camera?.zFar=650; camera.camera?.wantsHDR=false; camera.camera?.wantsExposureAdaptation=false; scene.rootNode.addChildNode(camera)
        streamedWorld.attach(world,near:player.p)
        makeMap();world.addChildNode(player.node)
        updateScenery(dt:1)
        for i in 0..<(mode.fighters-1) { let p=spawn(minDistance:13); let bot=Fighter(p:p,player:false,variant:i+1,displayName:opponents.indices.contains(i) ? opponents[i]:nil); bot.yaw=random(-.pi,.pi); bot.wander=P(x:random(-1,1),z:random(-1,1)).normalized; bot.cooldown=random(0.1,1.5); world.addChildNode(bot.node); bots.append(bot) }
        for i in 0..<90 {
            let p=spawn(minDistance:12);let w=i%guns.count
            addLoot(p,kind:2+w);addLoot(p+P(x:0.75,z:0.20),kind:Arsenal.ammoKind(guns[w].ammo))
            if i%3==0 {addLoot(p+P(x:-0.8,z:0.3),kind:[1,8,9,10][i%4])}
        }
        // Items are on the ground; the player must walk up and collect them.
        addLoot(P(x:0,z:29),kind:6);addLoot(P(x:0.8,z:28.7),kind:11)
        player.equip(nil)
        world.addChildNode(ring); world.addChildNode(zoneRim); updateRing(); updateCamera(dt:1,aim:false)
    }
    // The battle still simulates all 24 fighters. Only up to four nearby bots
    // use animated HD meshes at once; farther bots use cheap distance LODs.
    private func refreshBotVisuals(_ dt:Float) {
        hdRefresh-=dt
        guard hdRefresh<=0 else{return}
        hdRefresh=0.40
        let sorted=bots.filter{$0.alive && ($0.p-player.p).length<72}.sorted{($0.p-player.p).length<($1.p-player.p).length}
        var selected=[Fighter]()
        for key in ["bot_a","bot_b"] {
            selected.append(contentsOf:sorted.filter{$0.modelKey==key}.prefix(RealArt.maxActorsPerBotModel))
        }
        for b in bots where b.hasHDVisual && (!selected.contains(where:{$0 === b})) {
            if b.alive || b.node.parent==nil {b.setHDVisual(false)}
        }
        // At most one new scene import per refresh; never initialize 23 at launch.
        if let b=selected.first(where:{!$0.hasHDVisual}) {b.setHDVisual(true)}
    }
    func updateScenery(dt:Float) {
        sceneryTimer-=dt;guard sceneryTimer<=0 else{return};sceneryTimer=0.45
        for n in scenery {let p=P(x:n.position.x,z:n.position.z);n.isHidden=(p-player.p).length>(RealArt.enhanced ? 165:105)}
        for l in loot {l.node.isHidden=(l.p-player.p).length>80}
    }
    func obstacle(_ p:P,_ w:Float,_ l:Float,_ h:Float) { obstacles.append(Obstacle(center:p,half:P(x:w/2,z:l/2),height:h)) }
    func blocked(_ p:P,_ r:Float=0.43) -> Bool { abs(p.x)>379 || abs(p.z)>379 || obstacles.contains{$0.contains(p,r)} }
    func spawn(minDistance:Float) -> P {
        for _ in 0..<300 { let p=P(x:random(-335,335),z:random(-335,335)); if !blocked(p,1) && (p-player.p).length>minDistance && (p-zoneCenter).length<zoneRadius-5 && !bots.contains(where:{($0.p-p).length<3}) { return p } }; return P(x:0,z:0)
    }
    func move(_ a:Fighter,_ delta:P) {
        var p=a.p; let px=P(x:p.x+delta.x,z:p.z); if !blocked(px) && abs(WorldHeight.at(px)-WorldHeight.at(p))<0.6 { p=px }
        let pz=P(x:p.x,z:p.z+delta.z); if !blocked(pz) && abs(WorldHeight.at(pz)-WorldHeight.at(p))<0.6 { p=pz }; a.p=p
    }
    func look(dx:CGFloat,dy:CGFloat) { guard result==nil else{return}; yaw+=Float(dx)*0.007; pitch=clamp(pitch-Float(dy)*0.003,-0.28,0.46) }
    func show(_ s:String) { notice=s; noticeTimer=2.4 }
    func equip(_ index:Int) {weapon=index;reloadTimer=0;fireTimer=0.15;player.equip(index)}
    func switchWeapon() {
        guard result==nil,let current=weapon,!ownedWeapons.isEmpty else{return}
        let slot=ownedWeapons.firstIndex(of:current) ?? 0
        equip(ownedWeapons[(slot+1)%ownedWeapons.count]);show(gun.name)
    }
    func reload() {
        guard result==nil,let w=weapon,reloadTimer<=0,magazines[w]<gun.capacity,reserves[guns[w].ammo]>0 else{return}
        reloadTimer=1.55;player.reloadAnimation();GameAudio.shared.play("reload");show("Đang nạp đạn")
    }
    func removeLoot(_ item:Loot) {
        guard let i=loot.firstIndex(where:{$0 === item}) else{return}
        loot.remove(at:i);item.node.removeFromParentNode()
    }
    func pickup() {
        guard result==nil,let item=nearLoot else{return}
        let k=item.kind
        if (2...7).contains(k) {
            let index=k-2
            if ownedWeapons.contains(index) {equip(index);show("Đã có "+gun.name);return}
            if ownedWeapons.count==2,let old=weapon,let slot=ownedWeapons.firstIndex(of:old) {
                addLoot(player.p+P(x:0.9,z:0),kind:2+old)
                if magazines[old]>0 {addLoot(player.p+P(x:0.9,z:0.45),kind:Arsenal.ammoKind(guns[old].ammo),amount:magazines[old])}
                magazines[old]=0;ownedWeapons[slot]=index
            } else {ownedWeapons.append(index)}
            magazines[index]=0;equip(index)
        } else if let ammo=Arsenal.ammoIndex(k) {
            let limit=backpack ? 240:120
            if reserves[ammo]>=limit {show("Ba lô đầy đạn loại này");return}
            reserves[ammo]=min(limit,reserves[ammo]+item.amount)
        } else {
            switch k {
            case 1:if meds>=(backpack ? 8:4) {show("Đã đủ thuốc");return};meds+=1
            case 8:if player.armor>=100 {return};player.armor=100
            case 9:if player.helmet>=100 {return};player.helmet=100
            case 10:if backpack {return};backpack=true
            default:return
            }
        }
        removeLoot(item);GameAudio.shared.play("pickup");show("Đã nhặt "+Arsenal.label(k))
    }
    func heal() { guard result==nil,meds>0,player.hp<100 else{return}; meds-=1; player.hp=min(100,player.hp+40); show("Đã hồi máu +40") }
    func addLoot(_ p:P,kind:Int,amount:Int=0) { let l=Loot(p:p,kind:kind,amount:amount);world.addChildNode(l.node);loot.append(l) }
    func lootHouse(_ p:P,variant:Int) {
        let w=abs(variant)%guns.count
        addLoot(p,kind:2+w);addLoot(p+P(x:0.7,z:0.3),kind:Arsenal.ammoKind(guns[w].ammo))
        addLoot(p+P(x:-0.6,z:0.6),kind:[1,8,9,10][abs(variant)%4])
    }
    func visibleDistance(_ origin:P,_ dir:P,_ limit:Float) -> Float {
        var d=limit; for o in obstacles where o.height>0.85 { if let v=o.ray(origin,dir,d) { d=min(d,v) } }; return d
    }
    func trace(from:SCNVector3,to:SCNVector3,color:UIColor) {
        let a=SIMD3<Float>(from.x,from.y,from.z),b=SIMD3<Float>(to.x,to.y,to.z),v=b-a; let len=simd_length(v); guard len>0.05 else{return}
        let g=SCNCylinder(radius:0.023,height:CGFloat(len)); g.radialSegmentCount=5; let m=solid(color,emission:color); g.materials=[m]; let n=SCNNode(geometry:g); n.simdPosition=(a+b)*0.5; n.simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:simd_normalize(v)); world.addChildNode(n); n.runAction(.sequence([.fadeOut(duration:0.09),.removeFromParentNode()]))
    }
    func hit(_ target:Fighter,damage:Float,byPlayer:Bool) {
        guard target.alive else{return}; var remaining=damage
        if target.armor>0 {let absorbed=min(target.armor,remaining*0.35);target.armor-=absorbed;remaining-=absorbed}
        if target.helmet>0 {let absorbed=min(target.helmet,remaining*0.10);target.helmet-=absorbed;remaining-=absorbed}
        target.hp=max(0,target.hp-remaining)
        if target === player { hurtFlash=0.36 }
        if byPlayer { hitFlash=0.22; GameAudio.shared.play("hit") }
        if !target.alive {
            if target === player { result="BẠN ĐÃ BỊ LOẠI"; return }
            target.fall();addLoot(target.p,kind:1)
            if let w=target.botWeapon {addLoot(target.p+P(x:0.5,z:0),kind:2+w);if target.botAmmo>0 {addLoot(target.p+P(x:-0.5,z:0),kind:Arsenal.ammoKind(guns[w].ammo),amount:target.botAmmo)}}
            if byPlayer { kills+=1; show("Hạ gục \(target.name) +1") }
        }
    }
    func fire(aim:Bool) {
        guard fireTimer<=0,reloadTimer<=0 else{return}
        guard let w=weapon else{show("Hãy tìm và nhặt súng trước");fireTimer=0.6;return}
        if magazines[w]==0 {reload();if ammoReserve==0 {show("Hết đạn");fireTimer=0.35};return}
        magazines[w]-=1;fireTimer=gun.interval;player.fireAnimation();GameAudio.shared.play("shot")
        recoil=min(0.15,recoil+(weapon==2 ? 0.075 : 0.035)*(aim ? 0.65 : 1.0))
        let muzzle=SCNNode(); let flash=SCNSphere(radius:0.085)
        flash.segmentCount=8; flash.materials=[solid(rgb(1,0.65,0.12),emission:rgb(1,0.8,0.25))]
        muzzle.geometry=flash
        let forwardFlash=P(x:sin(yaw),z:-cos(yaw))
        muzzle.position=vec(player.p+forwardFlash*0.95,1.34)
        world.addChildNode(muzzle); muzzle.runAction(.sequence([.wait(duration:0.035),.removeFromParentNode()]))
        let spread=gun.spread*(aim ? 0.45 : 1.0)
        let forward=P(x:sin(yaw),z:-cos(yaw))
        let cameraP=P(x:camera.position.x,z:camera.position.z)
        let viewTarget=player.p+forward*14
        let viewDir=(viewTarget-cameraP).normalized
        let shotYaw=viewDir.yaw+random(-spread,spread)
        let dir=P(x:sin(shotYaw),z:-cos(shotYaw))
        let origin=player.p+forward*0.45
        let verticalSlope=(WorldHeight.at(viewTarget)+1.42+pitch*5-camera.position.y)/max(1,(viewTarget-cameraP).length)
        var maxD=gun.range; var target:Fighter?
        for b in bots where b.alive {
            let q=b.p-cameraP; let along=q.dot(dir); let shotY=camera.position.y+along*verticalSlope
            if along>0 && along<maxD && shotY>WorldHeight.at(b.p)+0.12 && shotY<WorldHeight.at(b.p)+1.86 && (q-dir*along).length < (aim ? 0.55 : 0.65) {
                let muzzleVector=b.p-origin; let d=muzzleVector.length
                if visibleDistance(origin,muzzleVector.normalized,d)>=d-0.25 { target=b; maxD=along }
            }
        }
        if let t=target { hit(t,damage:gun.damage,byPlayer:true); trace(from:vec(origin,1.25),to:vec(t.p,1.22),color:rgb(1,0.80,0.29)) }
        else { let d=visibleDistance(origin,dir,gun.range); trace(from:vec(origin,1.25),to:vec(origin+dir*d,max(0.08,1.25+verticalSlope*d)),color:rgb(1,0.80,0.29)) }

    }
    private func updateCamera(dt:Float,aim:Bool) {
        let f=P(x:sin(yaw),z:-cos(yaw)); let right=P(x:cos(yaw),z:sin(yaw))
        let inside=rooms.contains{$0.contains(player.p,0)}
        let dist:Float=inside ? (aim ? 1.25 : 2.20) : (aim ? 1.60 : 2.85)
        let offset=f * -dist+right*(aim ? 0.80 : 0.66); var cameraPos=player.p+offset
        // Pull the camera forward when a wall lies behind the player.
        let d=visibleDistance(player.p,offset.normalized,offset.length)
        if d<offset.length { cameraPos=player.p+offset.normalized*max(0.4,d-0.22) }
        let goal=vec(cameraPos,inside ? 1.65+pitch : (aim ? 1.72+pitch : 2.08+pitch*2))
        let t:Float=cameraReady ? min(1,dt*18) : 1; cameraReady=true
        let old=camera.position; camera.position=SCNVector3(lerp(old.x,goal.x,t),lerp(old.y,goal.y,t),lerp(old.z,goal.z,t))
        let target=player.p+f*14; camera.look(at:vec(target,1.42+(pitch+recoil)*5))
        camera.camera?.fieldOfView=CGFloat(lerp(Float(camera.camera?.fieldOfView ?? 64),aim ? (weapon==2 ? 24 : 37) : 69,t))
    }
    // Deterministic, CI-only gameplay check. No inventory is granted in real matches.
    func testLootFlow()->Bool {
        guard streamedWorld.count==144,streamedWorld.detailedCount>0,weapon==nil,ownedWeapons.isEmpty,meds==0,reserves.allSatisfy({$0==0}) else{return false}
        let original=player.p
        fire(aim:false);guard weapon==nil else{return false}
        guard let w=loot.first(where:{$0.kind==6 && ($0.p-P(x:0,z:29)).length<0.1}),
              let a=loot.first(where:{$0.kind==11 && ($0.p-P(x:0.8,z:28.7)).length<0.1}) else{return false}
        player.p=w.p;pickup()
        guard weapon==4,magazines[4]==0,ownedWeapons==[4] else{return false}
        player.p=a.p;pickup()
        guard reserves[1]>0 else{return false}
        reload();guard reloadTimer>0 else{return false}
        player.p=original;player.node.position=vec(original);return true
    }
    func updateRing() {
        if abs(zoneRadius-lastRadius)<0.3 { return }; lastRadius=zoneRadius
        ring.geometry=nil; zoneRim.geometry=nil
        let g=SCNTorus(ringRadius:CGFloat(zoneRadius),pipeRadius:0.15); g.ringSegmentCount=96; g.pipeSegmentCount=6; g.materials=[solid(rgb(0.19,0.75,1),emission:rgb(0.05,0.22,0.45))]; ring.geometry=g; ring.position=vec(zoneCenter,0.18)
        let wall=SCNCylinder(radius:CGFloat(zoneRadius),height:4); wall.radialSegmentCount=48
        let mat=SCNMaterial(); mat.diffuse.contents=rgb(0.12,0.62,1).withAlphaComponent(0.075); mat.lightingModel = .constant; mat.isDoubleSided=true; mat.writesToDepthBuffer=false
        let invisible=SCNMaterial(); invisible.transparency=0; invisible.writesToDepthBuffer=false; wall.materials=[mat,invisible,invisible]; zoneRim.geometry=wall; zoneRim.position=vec(zoneCenter,2)
    }
    func advanceZone(_ dt:Float) {
        let radii=mode.radii
        let durations=mode.durations
        zoneTime-=dt
        if zoneTime<=0 && zoneStage<radii.count-1 { zoneStage+=1; zoneTime=durations[zoneStage]; show("Vòng bo đang thu hẹp!") }
        if zoneStage>0 { let progress=clamp(1-zoneTime/durations[zoneStage],0,1); zoneRadius=lerp(radii[zoneStage-1],radii[zoneStage],progress) }
        outside=(player.p-zoneCenter).length>zoneRadius
        if outside { player.hp=max(0,player.hp-dt*(3+Float(zoneStage)*2)); hurtFlash=max(hurtFlash,0.12); if !player.alive { result="BẠN ĐÃ BỊ LOẠI" } }
        updateRing()
    }
    func step(dt:Float,move input:P,firing:Bool,sprint:Bool,aim:Bool) {
        guard result==nil else{return}
        elapsed+=dt; recoil=max(0,recoil-dt*0.45); fireTimer=max(0,fireTimer-dt); hitFlash=max(0,hitFlash-dt); hurtFlash=max(0,hurtFlash-dt); noticeTimer=max(0,noticeTimer-dt)
        if reloadTimer>0 {reloadTimer-=dt;if reloadTimer<=0 {reloadTimer=0;if let w=weapon {let ammo=guns[w].ammo;let n=min(gun.capacity-magazines[w],reserves[ammo]);magazines[w]+=n;reserves[ammo]-=n}}}
        let running=sprint && stamina>1 && input.length>0.1 && !aim
        stamina=clamp(stamina+dt*(running ? -19 : 13),0,100)
        let f=P(x:sin(yaw),z:-cos(yaw)),r=P(x:cos(yaw),z:sin(yaw)); let movement=r*input.x+f*input.z
        let speed:Float=(running ? 8.4 : aim ? 2.7 : 5.0)*min(1,input.length)
        move(player,movement.normalized*speed*dt); player.yaw=yaw; player.animate(dt:dt,speed:speed)
        updateCamera(dt:dt,aim:aim)
        streamedWorld.update(player.p,dt:dt)
        updateScenery(dt:dt)
        refreshBotVisuals(dt)
        if firing { fire(aim:aim) }
        advanceZone(dt)
        if result != nil { return }
        for b in bots where b.alive {
            if (b.p-zoneCenter).length>zoneRadius { hit(b,damage:dt*(3+Float(zoneStage)*2),byPlayer:false); if !b.alive { continue } }
            b.cooldown-=dt; b.think-=dt; b.lootThink-=dt
            if b.lootThink<=0 && (b.botWeapon==nil || b.botAmmo<3) {
                b.lootThink=random(0.5,0.9)
                let wanted=b.botWeapon.map{Arsenal.ammoKind(guns[$0].ammo)}
                let nearby=loot.filter{item in
                    let q=item.p-b.p,d=q.length
                    return d<55 && (wanted.map{item.kind==$0} ?? (2...7).contains(item.kind)) && (d<0.4 || visibleDistance(b.p,q.normalized,d)>=d-0.25)
                }.min{($0.p-b.p).length<($1.p-b.p).length}
                if let item=nearby {
                    if (item.p-b.p).length<1.8 {
                        if let _=b.botWeapon {b.botAmmo+=item.amount} else {b.botWeapon=item.kind-2;b.equip(b.botWeapon)}
                        removeLoot(item)
                    } else {b.wander=(item.p-b.p).normalized;b.think=1.0}
                }
            }
            b.scanTimer-=dt
            if b.scanTimer<=0 || (b.opponent != nil && b.opponent?.alive != true) {
                b.scanTimer=random(0.22,0.47)
                var selected:Fighter?; var closest:Float=60
                if player.alive {
                    let q=player.p-b.p,d=q.length
                    if d<closest && visibleDistance(b.p,q.normalized,d)>=d-0.25 { selected=player; closest=d }
                }
                for other in bots where other !== b && other.alive {
                    let q=other.p-b.p,d=q.length
                    if d<closest && d>0.01 && visibleDistance(b.p,q.normalized,d)>=d-0.25 { selected=other; closest=d }
                }
                b.opponent=selected
            }
            let target=b.opponent
            let nearest:Float=target.map{($0.p-b.p).length} ?? 60
            var dir=P.zero; var speed:Float=2.6
            if (b.p-zoneCenter).length>zoneRadius-5 { dir=(zoneCenter-b.p).normalized; speed=4.2 }
            else if b.botWeapon != nil,b.botAmmo>0,let t=target {
                let q=t.p-b.p; b.yaw=q.yaw
                if nearest>11 { dir=q.normalized; speed=3.0 } else if nearest<5 { dir=q.normalized * -0.65 } else { dir=P(x:q.z,z:-q.x).normalized*0.55 }
                if let w=b.botWeapon,b.botAmmo>0,b.cooldown<=0 && nearest<min(48,guns[w].range) && visibleDistance(b.p,q.normalized,nearest)>=nearest-0.25 {
                    b.cooldown=random(0.8,1.8); b.botAmmo-=1;b.fireAnimation()
                    let accuracy=clamp(0.78-nearest*0.012,0.18,0.75); let didHit=random(0,1)<accuracy
                    let end=didHit ? t.p : t.p+P(x:random(-2.3,2.3),z:random(-2.3,2.3))
                    trace(from:vec(b.p,1.26),to:vec(end,1.25),color:rgb(1,0.45,0.19))
                    if didHit {hit(t,damage:guns[w].damage*random(0.25,0.48),byPlayer:false)}
                }
            } else {
                if b.think<=0 { b.think=random(1,3); b.wander=(P(x:random(-1,1),z:random(-1,1))+(zoneCenter-b.p).normalized*0.5).normalized }
                dir=b.wander; b.yaw=dir.yaw
            }
            let old=b.p; move(b,dir*speed*dt)
            if dir.length>0.2 && (b.p-old).length<0.004 { let side=P(x:dir.z,z:-dir.x); move(b,side*speed*dt); b.wander=side; b.think=0.5 }
            if (target==nil || b.botWeapon==nil || b.botAmmo==0) && dir.length>0.1 { b.yaw=dir.yaw }; b.animate(dt:dt,speed:dir.length*speed)
        }
        if player.alive && bots.allSatisfy({!$0.alive}) { result="CHIẾN THẮNG!" }
    }
}
