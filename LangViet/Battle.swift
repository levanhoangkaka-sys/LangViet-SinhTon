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
    // Relative to WorldHeight at center. Suspended walls/windows have a nonzero base.
    var baseY:Float=0
    func ray3D(_ origin:SIMD3<Float>,_ direction:SIMD3<Float>,_ limit:Float)->Float? {
        let ground=WorldHeight.at(center)+baseY
        return rayBox(origin,direction,
            SIMD3<Float>(center.x-half.x,ground,center.z-half.z),
            SIMD3<Float>(center.x+half.x,ground+height,center.z+half.z),limit)
    }
    func contains(_ p: P,_ r: Float) -> Bool { abs(p.x-center.x)<half.x+r && abs(p.z-center.z)<half.z+r }
    func ray(_ origin: P,_ dir: P,_ maxD: Float) -> Float? {
        var near: Float = 0; var far = maxD
        for (o,d,c,h) in [(origin.x,dir.x,center.x,half.x),(origin.z,dir.z,center.z,half.z)] {
            if abs(d)<0.0001 { if o<c-h || o>c+h { return nil } }
            else { let a=(c-h-o)/d; let b=(c+h-o)/d; near=max(near,min(a,b)); far=min(far,max(a,b)); if near>far { return nil } }
        }; return near
    }
}

private func rayBox(_ origin:SIMD3<Float>,_ direction:SIMD3<Float>,_ low:SIMD3<Float>,_ high:SIMD3<Float>,_ limit:Float)->Float? {
    var near:Float=0,far=limit
    for axis in 0..<3 {
        let o=origin[axis],d=direction[axis]
        if abs(d)<0.00001 {if o<low[axis] || o>high[axis] {return nil}}
        else {
            let a=(low[axis]-o)/d,b=(high[axis]-o)/d
            near=max(near,min(a,b));far=min(far,max(a,b))
            if near>far {return nil}
        }
    }
    return near<=limit ? near:nil
}
private func raySphere(_ origin:SIMD3<Float>,_ direction:SIMD3<Float>,_ center:SIMD3<Float>,_ radius:Float,_ limit:Float)->Float? {
    let offset=origin-center,b=simd_dot(offset,direction)
    let discriminant=b*b-simd_dot(offset,offset)+radius*radius
    guard discriminant>=0 else{return nil}
    let root=sqrt(discriminant),near = -b-root,far = -b+root
    let distance=near>=0 ? near:far>=0 ? 0:-1
    return distance>=0 && distance<=limit ? distance:nil
}

enum FighterStance:Equatable {
    case standing,crouching,prone
    var label:String {switch self {case .standing:return "ĐỨNG";case .crouching:return "NGỒI";case .prone:return "NẰM"}}
    var height:Float {switch self {case .standing:return 1.78;case .crouching:return 1.22;case .prone:return 0.48}}
    var eye:Float {switch self {case .standing:return 1.56;case .crouching:return 1.04;case .prone:return 0.39}}
    var muzzle:Float {switch self {case .standing:return 1.31;case .crouching:return 0.91;case .prone:return 0.38}}
}

final class Fighter {
    let node=SCNNode(); let torso=SCNNode(); let leftLeg=SCNNode(); let rightLeg=SCNNode(); let leftArm=SCNNode(); let rightArm=SCNNode()
    let name: String
    private var visual:RealActor?
    private let proxy=SCNNode()
    private let held=SCNNode()
    var armor:Float=0; var helmet:Float=0
    var stance:FighterStance = .standing
    var verticalOffset:Float=0
    private var poseTilt:Float=0,poseScale:Float=1,poseLift:Float=0
    var forward:P {P(x:sin(yaw),z:-cos(yaw))}
    var headCenter:SIMD3<Float> {
        let p=stance == .prone ? self.p+forward*1.44:self.p
        return SIMD3<Float>(p.x,WorldHeight.at(self.p)+verticalOffset+stance.height-0.16,p.z)
    }
    func rayHit(_ origin:SIMD3<Float>,_ direction:SIMD3<Float>,_ limit:Float)->(distance:Float,headshot:Bool)? {
        let base=WorldHeight.at(p)+verticalOffset
        var center=p
        var half=P(x:0.25,z:0.23)
        if stance == .prone {
            center=p+forward*0.70
            half=P(x:abs(forward.x)*0.63+abs(forward.z)*0.24,z:abs(forward.z)*0.63+abs(forward.x)*0.24)
        }
        let body=rayBox(origin,direction,
            SIMD3<Float>(center.x-half.x,base+0.14,center.z-half.z),
            SIMD3<Float>(center.x+half.x,base+max(0.32,stance.height-0.31),center.z+half.z),limit)
        let head=raySphere(origin,direction,headCenter,0.18,limit)
        if let h=head,h<(body ?? (limit+1)) {return (h,true)}
        if let b=body {return (b,false)}
        return nil
    }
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
        let blend=min(1,max(0,dt)*16)
        poseTilt=lerp(poseTilt,stance == .prone ? -.pi/2:0,blend)
        poseScale=lerp(poseScale,stance == .crouching ? 0.69:1,blend)
        poseLift=lerp(poseLift,stance == .prone ? 0.25:0,blend)
        node.position=vec(p,verticalOffset+poseLift)
        node.eulerAngles=SCNVector3(poseTilt,-yaw,0);node.scale=SCNVector3(1,poseScale,1)
        // Pose fallback until dedicated crouch/crawl clips are baked. Gameplay height is independent.
        if let actor=visual {actor.update(dt:dt,speed:stance == .prone ? 0:speed,aim:true);return}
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
        Gun(name:"VT-31",category:"Súng trường",ammo:0,capacity:30,damage:26,interval:0.125,range:160,spread:0.021),
        Gun(name:"SM-9",category:"Tiểu liên",ammo:1,capacity:35,damage:17,interval:0.085,range:85,spread:0.031),
        Gun(name:"DX-7",category:"Bắn tỉa",ammo:2,capacity:5,damage:72,interval:0.85,range:300,spread:0.004),
        Gun(name:"SG-12",category:"Shotgun",ammo:3,capacity:5,damage:65,interval:0.65,range:38,spread:0.075),
        Gun(name:"P-06",category:"Súng ngắn",ammo:1,capacity:12,damage:20,interval:0.28,range:60,spread:0.036),
        Gun(name:"MR-18",category:"Bán tự động",ammo:0,capacity:15,damage:40,interval:0.31,range:220,spread:0.010)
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
        guard Arsenal.guns.indices.contains(index) else{return SCNNode()}
        if let model=RealArt.weapon(index) {return model}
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
        if let model=RealArt.item(kind) {
            place(model,node,0,0.04,0)
        } else if (2...7).contains(kind) {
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
    var doors=[WorldDoor]()
    let worldHalf:Float=384
    let streamedWorld=StreamedWorld()
    var scenery=[SCNNode]()
    private var sceneryTimer:Float=0
    var recoil:Float=0
    private(set) var shoulderRight=true
    private var shoulderBlend:Float=1
    private var jumpHeight:Float=0,jumpVelocity:Float=0,jumpCooldown:Float=0,jumpWorldY:Float=0
    private let healDuration:Float=3.5
    private var healRemaining:Float=0
    private var healStart=P.zero
    private var movementSpeed:Float=0
    private var aimingLastFrame=false,triggerWasHeld=false
    private(set) var lastHitHeadshot=false
    var stanceLabel:String {player.stance.label}
    var isAirborne:Bool {jumpHeight>0.001 || jumpVelocity>0}
    var isHealing:Bool {healRemaining>0}
    var healingProgress:Float {isHealing ? clamp(1-healRemaining/healDuration,0,1):0}
    var fireModeLabel:String {weapon.map{[0,1].contains($0) ? "TỰ ĐỘNG":"TỪNG VIÊN"} ?? "TAY KHÔNG"}
    func toggleCrouch() {changeStance(player.stance == .crouching ? .standing:.crouching)}
    func toggleProne() {changeStance(player.stance == .prone ? .standing:.prone)}
    private func changeStance(_ next:FighterStance) {
        guard result==nil,player.alive,!isAirborne else{return}
        if next.height>player.stance.height && blocked(player.p,0.40,feet:WorldHeight.at(player.p),height:next.height) {
            show("Không đủ khoảng trống để "+(next == .standing ? "đứng":"ngồi"));return
        }
        player.stance=next
    }
    func switchShoulder() {guard result==nil else{return};shoulderRight.toggle()}
    func jump() {
        guard result==nil,player.alive,!isAirborne,jumpCooldown<=0,stamina>=10 else{return}
        if player.stance == .prone {changeStance(.standing);return}
        if player.stance != .standing {changeStance(.standing)}
        guard player.stance == .standing else{return}
        cancelHealing(false);reloadTimer=0
        jumpVelocity=5.7;jumpHeight=0.005;jumpWorldY=WorldHeight.at(player.p)+jumpHeight;stamina-=10;jumpCooldown=0.72
    }
    private func updateJump(_ dt:Float) {
        jumpCooldown=max(0,jumpCooldown-dt)
        if isAirborne {
            jumpVelocity-=18.0*dt
            var nextY=jumpWorldY+jumpVelocity*dt
            if nextY>jumpWorldY {
                func clampUnder(_ o:Obstacle) {
                    guard o.contains(player.p,0.35) else{return}
                    let bottom=WorldHeight.at(o.center)+o.baseY
                    if bottom>=jumpWorldY+player.stance.height-0.025 && nextY+player.stance.height>=bottom {
                        nextY=min(nextY,max(jumpWorldY,bottom-player.stance.height-0.015));jumpVelocity=min(0,jumpVelocity)
                    }
                }
                for o in obstacles {clampUnder(o)}
                for door in doors {if let o=door.collider {clampUnder(o)}}
            }
            jumpWorldY=nextY
            jumpHeight=jumpWorldY-WorldHeight.at(player.p)
            if jumpHeight<=0 {jumpHeight=0;jumpVelocity=0;jumpWorldY=WorldHeight.at(player.p)}
        } else {jumpWorldY=WorldHeight.at(player.p)}
        player.verticalOffset=jumpHeight
    }
    private func cancelHealing(_ inform:Bool=true) {
        guard isHealing else{return}
        healRemaining=0
        if inform {show("Đã hủy hồi máu")}
    }
    private func updateHealing(_ dt:Float,moving:Bool,firing:Bool) {
        guard isHealing else{return}
        if moving || firing || isAirborne || (player.p-healStart).length>0.25 {cancelHealing();return}
        healRemaining=max(0,healRemaining-dt)
        if healRemaining<=0 {
            guard meds>0,player.alive else{return}
            meds-=1;player.hp=min(100,player.hp+40);show("Đã hồi máu +40")
        }
    }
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
    func blocked(_ p:P,_ r:Float=0.43) -> Bool {
        blocked(p,r,feet:WorldHeight.at(p),height:1.78)
    }
    private func blocked(_ p:P,_ radius:Float,feet:Float,height:Float)->Bool {
        if abs(p.x)>379 || abs(p.z)>379 {return true}
        func intersects(_ o:Obstacle)->Bool {
            let bottom=WorldHeight.at(o.center)+o.baseY
            return bottom+o.height>feet+0.10 && bottom<feet+height && o.contains(p,radius)
        }
        return obstacles.contains(where:intersects) || doors.contains{door in
            guard door.blocks(p,radius),let o=door.collider else{return false}
            return intersects(o)
        }
    }
    func spawn(minDistance:Float) -> P {
        for _ in 0..<300 { let p=P(x:random(-335,335),z:random(-335,335)); if !blocked(p,1) && (p-player.p).length>minDistance && (p-zoneCenter).length<zoneRadius-5 && !bots.contains(where:{($0.p-p).length<3}) { return p } }; return P(x:0,z:0)
    }
    func move(_ a:Fighter,_ delta:P) {
        var p=a.p
        let originalGround=WorldHeight.at(p)
        func clear(_ target:P)->Bool {
            let feet=WorldHeight.at(p)+a.verticalOffset
            guard !blocked(target,0.40,feet:feet,height:a.stance.height),
                  WorldHeight.at(target)-WorldHeight.at(p)<max(0.6,a.verticalOffset+0.25) else{return false}
            if a.stance == .prone {
                return !blocked(target+a.forward*0.85,0.30,feet:feet,height:a.stance.height)
            }
            return true
        }
        let px=P(x:p.x+delta.x,z:p.z);if clear(px) {p=px}
        let pz=P(x:p.x,z:p.z+delta.z);if clear(pz) {p=pz}
        a.p=p
        if a === player,!isAirborne,originalGround-WorldHeight.at(p)>0.35 {
            jumpWorldY=originalGround;jumpHeight=originalGround-WorldHeight.at(p);jumpVelocity=0
            player.verticalOffset=jumpHeight
        }
    }
    func look(dx:CGFloat,dy:CGFloat) {
        guard result==nil else{return}
        let sensitivity:Float=aimingLastFrame ? 0.0033:0.0060
        yaw+=Float(dx)*sensitivity
        pitch=clamp(pitch-Float(dy)*sensitivity*0.65,-0.92,0.88)
    }
    func show(_ s:String) { notice=s; noticeTimer=2.4 }
    func equip(_ index:Int) {
        guard result==nil,guns.indices.contains(index),ownedWeapons.contains(index) else{return}
        cancelHealing(false);weapon=index;reloadTimer=0;fireTimer=0.15;player.equip(index)
    }
    func switchWeapon() {
        guard result==nil,let current=weapon,!ownedWeapons.isEmpty else{return}
        let slot=ownedWeapons.firstIndex(of:current) ?? 0
        equip(ownedWeapons[(slot+1)%ownedWeapons.count]);show(gun.name)
    }
    func reload() {
        guard result==nil,let w=weapon,reloadTimer<=0,magazines[w]<gun.capacity,reserves[guns[w].ammo]>0 else{return}
        cancelHealing(false)
        reloadTimer=w==2 ? 2.30:w==3 ? 2.10:w==4 ? 1.35:1.85
        player.reloadAnimation();GameAudio.shared.play("reload");show("Đang nạp đạn")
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
    func heal() {
        guard result==nil,player.alive else{return}
        if isHealing {cancelHealing();return}
        guard meds>0,player.hp<100,!isAirborne else{return}
        reloadTimer=0;healStart=player.p;healRemaining=healDuration
        show("Đang hồi máu • Di chuyển để hủy")
    }
    func addLoot(_ p:P,kind:Int,amount:Int=0) { let l=Loot(p:p,kind:kind,amount:amount);world.addChildNode(l.node);loot.append(l) }
    func lootHouse(_ p:P,variant:Int) {
        let w=abs(variant)%guns.count
        addLoot(p,kind:2+w);addLoot(p+P(x:0.7,z:0.3),kind:Arsenal.ammoKind(guns[w].ammo))
        addLoot(p+P(x:-0.6,z:0.6),kind:[1,8,9,10][abs(variant)%4])
    }
    func visibleDistance(_ origin:P,_ dir:P,_ limit:Float) -> Float {
        var d=limit
        for o in obstacles where o.baseY+o.height>0.85 {if let v=o.ray(origin,dir,d) {d=min(d,v)}}
        for door in doors {if let o=door.collider,let v=o.ray(origin,dir,d) {d=min(d,v)}}
        return d
    }
    func trace(from:SCNVector3,to:SCNVector3,color:UIColor) {
        let a=SIMD3<Float>(from.x,from.y,from.z),b=SIMD3<Float>(to.x,to.y,to.z),v=b-a; let len=simd_length(v); guard len>0.05 else{return}
        let g=SCNCylinder(radius:0.008,height:CGFloat(len)); g.radialSegmentCount=5; let m=solid(color,emission:color); g.materials=[m]; let n=SCNNode(geometry:g); n.simdPosition=(a+b)*0.5; n.simdOrientation=simd_quatf(from:SIMD3<Float>(0,1,0),to:simd_normalize(v)); world.addChildNode(n); n.runAction(.sequence([.fadeOut(duration:0.09),.removeFromParentNode()]))
    }
    func hit(_ target:Fighter,damage:Float,byPlayer:Bool,headshot:Bool=false) {
        guard target.alive,damage>0 else{return}
        var remaining=damage*(headshot ? 2.15:1)
        if headshot {
            let absorbed=min(target.helmet,remaining*0.55);target.helmet-=absorbed;remaining-=absorbed
        } else {
            let absorbed=min(target.armor,remaining*0.35);target.armor-=absorbed;remaining-=absorbed
        }
        target.hp=max(0,target.hp-remaining)
        if target === player {cancelHealing(false);hurtFlash=0.36}
        if byPlayer {lastHitHeadshot=headshot;hitFlash=0.22;GameAudio.shared.play("hit")}

        if !target.alive {
            if target === player { result="BẠN ĐÃ BỊ LOẠI"; return }
            target.fall();addLoot(target.p,kind:1)
            if let w=target.botWeapon {addLoot(target.p+P(x:0.5,z:0),kind:2+w);if target.botAmmo>0 {addLoot(target.p+P(x:-0.5,z:0),kind:Arsenal.ammoKind(guns[w].ammo),amount:target.botAmmo)}}
            if byPlayer { kills+=1; show("Hạ gục \(target.name) +1") }
        }
    }
    // Analytic 3D cover checks keep bullets and the camera on the same collision model.
    private func worldRayDistance(_ origin:SIMD3<Float>,_ direction:SIMD3<Float>,_ limit:Float)->Float {
        var distance=limit
        for o in obstacles {if let d=o.ray3D(origin,direction,distance) {distance=min(distance,d)}}
        for door in doors {if let o=door.collider,let d=o.ray3D(origin,direction,distance) {distance=min(distance,d)}}
        let stride=min(1.0,max(0.20,limit/120))
        var d:Float=0.10
        while d<distance {
            let sample=origin+direction*d
            if sample.y<=WorldHeight.at(P(x:sample.x,z:sample.z))+0.025 {distance=d;break}
            d+=stride
        }
        return distance
    }
    private func clearMuzzle(anchor:SIMD3<Float>,requested:SIMD3<Float>)->(origin:SIMD3<Float>,impact:SIMD3<Float>,blocked:Bool) {
        let barrel=requested-anchor,length=simd_length(barrel)
        guard length>0.001 else{return (anchor,anchor,false)}
        let direction=barrel/length
        let clear=worldRayDistance(anchor,direction,length)
        if clear<length {
            // Never start a bullet on the far side of a thin wall merely because
            // the visual weapon projects past the player's movement capsule.
            return (anchor+direction*max(0,clear-0.025),anchor+direction*clear,true)
        }
        return (requested,requested,false)
    }
    private func resolveShot(cameraOrigin:SIMD3<Float>,cameraDirection:SIMD3<Float>,muzzleAnchor:SIMD3<Float>,muzzle:SIMD3<Float>,range:Float)->(fighter:Fighter?,origin:SIMD3<Float>,point:SIMD3<Float>,headshot:Bool,distance:Float) {
        let barrel=clearMuzzle(anchor:muzzleAnchor,requested:muzzle)
        if barrel.blocked {return (nil,barrel.origin,barrel.impact,false,simd_distance(barrel.origin,barrel.impact))}
        // First obtain the visible point beneath the central reticle. There is no target snapping.
        var sightDistance=worldRayDistance(cameraOrigin,cameraDirection,range+4)
        for b in bots where b.alive {
            if let h=b.rayHit(cameraOrigin,cameraDirection,sightDistance) {sightDistance=h.distance}
        }
        let aimPoint=cameraOrigin+cameraDirection*sightDistance
        // Close camera cover remains an obstruction, even if the shoulder camera
        // sees a surface behind the muzzle. Do not replace it with a distant aim point.
        guard simd_dot(aimPoint-barrel.origin,cameraDirection)>0.025 else{return (nil,barrel.origin,barrel.origin,false,0)}
        let offset=aimPoint-barrel.origin
        guard simd_length_squared(offset)>0.0001 else{return (nil,barrel.origin,barrel.origin,false,0)}
        let direction=simd_normalize(offset)
        var distance=worldRayDistance(barrel.origin,direction,min(range,simd_length(offset)+0.12))
        var target:Fighter?,headshot=false
        // A muzzle blocked by cover cannot shoot an enemy visible over the shoulder.
        for b in bots where b.alive {
            if let h=b.rayHit(barrel.origin,direction,distance),h.distance<distance {target=b;headshot=h.headshot;distance=h.distance}
        }
        return (target,barrel.origin,barrel.origin+direction*distance,headshot,distance)
    }
    func fire(aim:Bool) {
        guard result==nil,player.alive,fireTimer<=0,reloadTimer<=0 else{return}
        guard let w=weapon,guns.indices.contains(w) else{show("Hãy tìm và nhặt súng trước");fireTimer=0.6;return}
        cancelHealing(false)
        if magazines[w]==0 {reload();if ammoReserve==0 {show("Hết đạn");fireTimer=0.35};return}
        magazines[w]-=1;fireTimer=gun.interval;player.fireAnimation();GameAudio.shared.playShot(w)
        let cameraTransform=camera.simdWorldTransform
        let cameraOrigin=SIMD3<Float>(cameraTransform.columns.3.x,cameraTransform.columns.3.y,cameraTransform.columns.3.z)
        let forward3=simd_normalize(-SIMD3<Float>(cameraTransform.columns.2.x,cameraTransform.columns.2.y,cameraTransform.columns.2.z))
        let right3=SIMD3<Float>(cameraTransform.columns.0.x,cameraTransform.columns.0.y,cameraTransform.columns.0.z)
        let up3=SIMD3<Float>(cameraTransform.columns.1.x,cameraTransform.columns.1.y,cameraTransform.columns.1.z)
        let forward=P(x:sin(yaw),z:-cos(yaw)),right=P(x:cos(yaw),z:sin(yaw))
        let anchorP=player.p+right*0.12
        let muzzleAnchor=SIMD3<Float>(anchorP.x,WorldHeight.at(player.p)+jumpHeight+player.stance.muzzle,anchorP.z)
        let muzzleP=player.p+forward*(player.stance == .prone ? 1.65:0.64)+right*0.12
        let muzzle=SIMD3<Float>(muzzleP.x,WorldHeight.at(player.p)+jumpHeight+player.stance.muzzle,muzzleP.z)
        var visibleMuzzle=muzzle
        let stanceFactor:Float=player.stance == .prone ? 0.48:player.stance == .crouching ? 0.70:1
        let movementFactor:Float=isAirborne ? 2.7:1+min(1,movementSpeed/6)*0.6
        let spread=gun.spread*(aim ? 0.32:1)*stanceFactor*movementFactor
        let pellets=w==3 ? 8:1
        for i in 0..<pellets {
            let theta=random(0,2*Float.pi),radius=sqrt(random(0,1))*spread
            let direction=simd_normalize(forward3+right3*(cos(theta)*radius)+up3*(sin(theta)*radius))
            let shot=resolveShot(cameraOrigin:cameraOrigin,cameraDirection:direction,muzzleAnchor:muzzleAnchor,muzzle:muzzle,range:gun.range)
            if i==0 {visibleMuzzle=shot.origin}
            if let target=shot.fighter {
                let falloff=clamp(1-shot.distance/max(1,gun.range)*0.38,0.55,1)
                let damage=gun.damage*falloff/(w==3 ? 6.0:1)
                hit(target,damage:damage,byPlayer:true,headshot:shot.headshot)
            }
            if i<2 {
                trace(from:SCNVector3(shot.origin.x,shot.origin.y,shot.origin.z),to:SCNVector3(shot.point.x,shot.point.y,shot.point.z),color:rgb(1,0.82,0.45))
            }
        }
        recoil=min(0.16,recoil+(w==2 ? 0.075:w==3 ? 0.065:0.030)*(aim ? 0.65:1)*stanceFactor)
        let flash=SCNSphere(radius:0.055);flash.segmentCount=6
        flash.materials=[solid(rgb(1,0.78,0.30),emission:rgb(1,0.88,0.55))]
        let node=SCNNode(geometry:flash);node.position=SCNVector3(visibleMuzzle.x,visibleMuzzle.y,visibleMuzzle.z)
        node.scale=SCNVector3(0.55,0.55,1.6);node.eulerAngles.y = -yaw
        world.addChildNode(node);node.runAction(.sequence([.wait(duration:0.035),.removeFromParentNode()]))
    }
    private func updateCamera(dt:Float,aim:Bool) {
        let cp=cos(pitch+recoil),sp=sin(pitch+recoil)
        let forward=SIMD3<Float>(sin(yaw)*cp,sp,-cos(yaw)*cp)
        let right=SIMD3<Float>(cos(yaw),0,sin(yaw))
        let base=WorldHeight.at(player.p)+jumpHeight
        let focus=SIMD3<Float>(player.p.x,base+player.stance.eye,player.p.z)
        let inside=rooms.contains{$0.contains(player.p,0)}
        let distance:Float=inside ? (aim ? 1.15:2.15):(aim ? 1.50:3.15)
        let alpha=cameraReady ? min(1,max(0,dt)*13):1
        shoulderBlend=lerp(shoulderBlend,shoulderRight ? 1:-1,alpha)
        var goal=focus-forward*distance+right*(aim ? 0.60:0.63)*shoulderBlend
        if !aim {goal.y+=0.20}
        let offset=goal-focus,length=simd_length(offset)
        if length>0.01 {
            let clear=worldRayDistance(focus,offset/length,length)
            if clear<length {goal=focus+offset/length*max(0.16,clear-0.16)}
        }
        let old=camera.simdPosition
        var position=old+(goal-old)*alpha
        let blended=position-focus,blendedLength=simd_length(blended)
        if blendedLength>0.01 {
            let clear=worldRayDistance(focus,blended/blendedLength,blendedLength)
            if clear<blendedLength {position=focus+blended/blendedLength*max(0.16,clear-0.16)}
        }
        camera.simdPosition=position;cameraReady=true
        let target=focus+forward*50
        camera.look(at:SCNVector3(target.x,target.y,target.z))
        let fieldOfView:Float=aim ? (weapon==2 ? 21:weapon==5 ? 31:40):68
        camera.camera?.fieldOfView=CGFloat(lerp(Float(camera.camera?.fieldOfView ?? 64),fieldOfView,alpha))
    }
    // Deterministic helper checks run only by the CI controller; restore all touched match state.
    func testCombatFlow()->Bool {
        let oldStance=player.stance,oldHP=player.hp,oldArmor=player.armor,oldHelmet=player.helmet
        let oldVertical=player.verticalOffset,oldTransform=player.node.transform
        let oldJump=jumpHeight,oldVelocity=jumpVelocity,oldJumpCooldown=jumpCooldown,oldJumpY=jumpWorldY
        let oldShoulder=shoulderRight,oldShoulderBlend=shoulderBlend
        let oldStamina=stamina,oldMeds=meds,oldHeal=healRemaining,oldHealStart=healStart
        let oldReload=reloadTimer,oldFire=fireTimer,oldHurt=hurtFlash
        let oldNotice=notice,oldNoticeTimer=noticeTimer
        let oldWeapon=weapon,oldOwned=ownedWeapons,oldMagazines=magazines,oldReserves=reserves
        let oldObstacles=obstacles,oldDoors=doors,oldBots=bots
        defer {
            obstacles=oldObstacles;doors=oldDoors;bots=oldBots
            player.stance=oldStance;player.hp=oldHP;player.armor=oldArmor;player.helmet=oldHelmet
            player.verticalOffset=oldVertical;player.node.transform=oldTransform
            jumpHeight=oldJump;jumpVelocity=oldVelocity;jumpCooldown=oldJumpCooldown;jumpWorldY=oldJumpY
            shoulderRight=oldShoulder;shoulderBlend=oldShoulderBlend;stamina=oldStamina
            meds=oldMeds;healRemaining=oldHeal;healStart=oldHealStart
            reloadTimer=oldReload;fireTimer=oldFire;hurtFlash=oldHurt
            notice=oldNotice;noticeTimer=oldNoticeTimer
            weapon=oldWeapon;ownedWeapons=oldOwned;magazines=oldMagazines;reserves=oldReserves
            player.equip(oldWeapon)
        }
        guard result==nil,player.alive else{return false}
        obstacles=[];doors=[]
        jumpHeight=0;jumpVelocity=0;jumpCooldown=0;player.verticalOffset=0
        player.stance = .standing;stamina=100
        toggleCrouch();guard stanceLabel=="NGỒI" else{return false}
        toggleProne();guard stanceLabel=="NẰM" else{return false}
        toggleProne();guard stanceLabel=="ĐỨNG" else{return false}
        let initialShoulder=shoulderRight
        switchShoulder();guard shoulderRight != initialShoulder else{return false}
        switchShoulder();guard shoulderRight==initialShoulder else{return false}
        jump();guard isAirborne,stamina==90 else{return false}
        toggleProne();guard player.stance == .standing else{return false}
        for _ in 0..<90 {updateJump(1.0/120.0)}
        guard !isAirborne,jumpHeight==0,player.verticalOffset==0 else{return false}
        obstacles=[Obstacle(center:player.p,half:P(x:2,z:2),height:0.2,baseY:2.05)]
        jumpCooldown=0;stamina=100;jump()
        var ceilingPeak:Float=0
        for _ in 0..<90 {updateJump(1.0/120.0);ceilingPeak=max(ceilingPeak,jumpHeight)}
        guard ceilingPeak>0.05,ceilingPeak<=2.05-player.stance.height+0.001,!isAirborne else{return false}
        obstacles=[Obstacle(center:player.p,half:P(x:2,z:2),height:0.2,baseY:0.90)]
        player.stance = .prone
        toggleCrouch();guard player.stance == .prone else{return false}
        toggleProne();guard player.stance == .prone else{return false}
        obstacles=[];player.stance = .standing
        player.hp=40;player.armor=0;player.helmet=0;meds=2;healRemaining=0
        heal();guard isHealing,meds==2 else{return false}
        updateHealing(1,moving:false,firing:false)
        guard isHealing,healingProgress>0.2,healingProgress<0.4,player.hp==40 else{return false}
        updateHealing(0.1,moving:true,firing:false)
        guard !isHealing,meds==2,player.hp==40 else{return false}
        heal();updateHealing(healDuration+0.1,moving:false,firing:false)
        guard !isHealing,meds==1,player.hp==80 else{return false}
        heal();hit(player,damage:1,byPlayer:false)
        guard !isHealing,meds==1,player.hp==79 else{return false}
        heal();updateHealing(0.1,moving:false,firing:true)
        guard !isHealing,meds==1 else{return false}
        player.hp=95;reloadTimer=1
        heal();guard isHealing,reloadTimer==0 else{return false}
        updateHealing(healDuration+0.1,moving:false,firing:false)
        guard player.hp==100,meds==0,!isHealing else{return false}
        player.hp=90;heal();guard !isHealing else{return false}
        equip(-1);equip(guns.count)
        guard weapon==oldWeapon,ownedWeapons==oldOwned else{return false}
        let fighterBase=WorldHeight.at(player.p)
        let headRay=SIMD3<Float>(player.p.x-3,fighterBase+1.62,player.p.z)
        let bodyRay=SIMD3<Float>(player.p.x-3,fighterBase+0.9,player.p.z)
        guard player.rayHit(headRay,SIMD3<Float>(1,0,0),6)?.headshot==true,
              player.rayHit(bodyRay,SIMD3<Float>(1,0,0),6)?.headshot==false else{return false}
        player.stance = .crouching
        guard player.rayHit(headRay,SIMD3<Float>(1,0,0),6)==nil else{return false}
        player.stance = .prone
        let proneHead=player.headCenter
        guard player.rayHit(proneHead+SIMD3<Float>(0,2,0),SIMD3<Float>(0,-1,0),4)?.headshot==true else{return false}
        player.stance = .standing
        let base=WorldHeight.at(P.zero)
        let cover=Obstacle(center:P.zero,half:P(x:1,z:1),height:1,baseY:0.4)
        guard cover.ray3D(SIMD3<Float>(-3,base+2,0),SIMD3<Float>(1,0,0),6)==nil,
              let top=cover.ray3D(SIMD3<Float>(0,base+3,0),SIMD3<Float>(0,-1,0),6),
              abs(top-1.6)<0.01 else{return false}
        // Movement stops the body near this thin wall, but an unclamped 0.64 m
        // muzzle would already protrude through it. The shot must stop at cover.
        let wallCenter=P(x:0,z:-0.51)
        obstacles=[Obstacle(center:wallCenter,half:P(x:0.8,z:0.025),height:3,baseY:base-WorldHeight.at(wallCenter))]
        doors=[];bots=[]
        let anchor=SIMD3<Float>(0.12,base+1.31,0),muzzle=SIMD3<Float>(0.12,base+1.31,-0.64)
        let barrel=clearMuzzle(anchor:anchor,requested:muzzle)
        guard barrel.blocked,barrel.origin.z>barrel.impact.z,
              abs(barrel.impact.z+0.485)<0.001 else{return false}
        let blockedShot=resolveShot(cameraOrigin:SIMD3<Float>(0.12,base+1.31,2),cameraDirection:SIMD3<Float>(0,0,-1),muzzleAnchor:anchor,muzzle:muzzle,range:160)
        guard blockedShot.fighter==nil,blockedShot.point.z>muzzle.z,
              blockedShot.distance<0.03 else{return false}
        // A shoulder-camera obstruction can be behind an otherwise clear muzzle.
        // That reticle point must not silently turn into a full-range shot either.
        let sideWall=P(x:0.20,z:0)
        obstacles=[Obstacle(center:sideWall,half:P(x:0.025,z:0.05),height:3,baseY:base-WorldHeight.at(sideWall))]
        let sideAnchor=SIMD3<Float>(0,base+1.31,0.5),sideMuzzle=SIMD3<Float>(0.64,base+1.31,0.5)
        guard !clearMuzzle(anchor:sideAnchor,requested:sideMuzzle).blocked else{return false}
        let behindShot=resolveShot(cameraOrigin:SIMD3<Float>(-1,base+1.31,0),cameraDirection:SIMD3<Float>(1,0,0),muzzleAnchor:sideAnchor,muzzle:sideMuzzle,range:160)
        guard behindShot.fighter==nil,behindShot.distance==0,
              simd_distance(behindShot.point,sideMuzzle)<0.001 else{return false}
        return true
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
        if outside {cancelHealing(false);player.hp=max(0,player.hp-dt*(3+Float(zoneStage)*2)); hurtFlash=max(hurtFlash,0.12); if !player.alive { result="BẠN ĐÃ BỊ LOẠI" } }
        updateRing()
    }
    func step(dt:Float,move input:P,firing:Bool,sprint:Bool,aim:Bool) {
        guard result==nil else{return}
        elapsed+=dt; recoil=max(0,recoil-dt*0.45); fireTimer=max(0,fireTimer-dt); hitFlash=max(0,hitFlash-dt); hurtFlash=max(0,hurtFlash-dt); noticeTimer=max(0,noticeTimer-dt)
        if reloadTimer>0 {reloadTimer-=dt;if reloadTimer<=0 {reloadTimer=0;if let w=weapon {let ammo=guns[w].ammo;let n=min(gun.capacity-magazines[w],reserves[ammo]);magazines[w]+=n;reserves[ammo]-=n}}}
        aimingLastFrame=aim
        updateHealing(dt,moving:input.length>0.14,firing:firing)
        updateJump(dt)
        let running=sprint && stamina>1 && input.length>0.1 && !aim && player.stance == .standing && !isHealing
        stamina=clamp(stamina+dt*(running ? -19:13),0,100)
        let f=P(x:sin(yaw),z:-cos(yaw)),r=P(x:cos(yaw),z:sin(yaw))
        let movement=r*input.x+f*input.z
        let stanceSpeed:Float=player.stance == .prone ? 1.05:player.stance == .crouching ? (aim ? 1.5:2.25):(running ? 8.1:aim ? 2.65:4.8)
        let speed=stanceSpeed*min(1,input.length)*(isHealing ? 0:1)
        let oldPlayerP=player.p
        player.yaw=yaw;move(player,movement.normalized*speed*dt)
        updateJump(0)
        movementSpeed=dt>0 ? (player.p-oldPlayerP).length/dt:0
        player.animate(dt:dt,speed:movementSpeed)
        GameAudio.shared.updateMovement(dt:dt,speed:player.stance == .prone ? 0:movementSpeed,grounded:!isAirborne)
        updateCamera(dt:dt,aim:aim)
        streamedWorld.update(player.p,dt:dt)
        updateScenery(dt:dt)
        refreshBotVisuals(dt)
        let automatic=weapon.map{[0,1].contains($0)} ?? false
        if firing && (automatic || !triggerWasHeld) {fire(aim:aim)}
        triggerWasHeld=firing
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
                    let accuracy=clamp(0.78-nearest*0.012,0.18,0.75)
                    let accurate=random(0,1)<accuracy
                    let originP=b.p+b.forward*0.65
                    let anchor=SIMD3<Float>(b.p.x,WorldHeight.at(b.p)+b.verticalOffset+b.stance.muzzle,b.p.z)
                    let barrel=clearMuzzle(anchor:anchor,requested:SIMD3<Float>(originP.x,anchor.y,originP.z))
                    let origin=barrel.origin
                    let targetP=t.stance == .prone ? t.p+t.forward*0.72:t.p
                    let jitter:Float=accurate ? 0.04:1.8
                    let point=SIMD3<Float>(targetP.x+random(-jitter,jitter),WorldHeight.at(t.p)+t.verticalOffset+t.stance.height*0.61+random(-jitter*0.25,jitter*0.25),targetP.z+random(-jitter,jitter))
                    let delta=point-origin
                    if !barrel.blocked && simd_length_squared(delta)>0.001 {
                        let direction=simd_normalize(delta)
                        var distance=worldRayDistance(origin,direction,min(guns[w].range,simd_length(delta)+3))
                        var struck:Fighter?,head=false
                        for candidate in [player]+bots where candidate !== b && candidate.alive {
                            if let h=candidate.rayHit(origin,direction,distance),h.distance<distance {
                                distance=h.distance;struck=candidate;head=h.headshot
                            }
                        }
                        let end=origin+direction*distance
                        if (b.p-player.p).length<110 {
                            trace(from:SCNVector3(origin.x,origin.y,origin.z),to:SCNVector3(end.x,end.y,end.z),color:rgb(1,0.52,0.26))
                        }
                        if let victim=struck {hit(victim,damage:guns[w].damage*random(0.25,0.48),byPlayer:false,headshot:head)}
                    }
                }
            } else {
                if b.think<=0 { b.think=random(1,3); b.wander=(P(x:random(-1,1),z:random(-1,1))+(zoneCenter-b.p).normalized*0.5).normalized }
                dir=b.wander; b.yaw=dir.yaw
            }
            let old=b.p; move(b,dir*speed*dt)
            if dir.length>0.2 && (b.p-old).length<0.004 {
                if let door=doors.first(where:{!$0.isOpen && ($0.center-b.p).length<1.8}) {
                    _=door.toggle(occupied:[player.p]+bots.filter{$0.alive}.map{$0.p})
                }
                let side=P(x:dir.z,z:-dir.x);move(b,side*speed*dt);b.wander=side;b.think=0.5
            }
            if (target==nil || b.botWeapon==nil || b.botAmmo==0) && dir.length>0.1 { b.yaw=dir.yaw }; b.animate(dt:dt,speed:dir.length*speed)
        }
        if player.alive && bots.allSatisfy({!$0.alive}) { result="CHIẾN THẮNG!" }
    }
}
