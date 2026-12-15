import UIKit
import SceneKit
import GLTFKit2
import ImageIO

// All assets are downloaded or generated at build time. Gameplay is offline.
enum RealArt {
    private static var assets=[String:GLTFAsset]()
    private static var images=[String:UIImage]()
    private static var materials=[String:SCNMaterial]()
    private static var actorPool=[String:[RealActor]]()
    private static var actorCounts=[String:Int]()
    static let maxActorsPerBotModel=2
    static let models=["hero","bot_a","bot_b"]
    static func file(_ name:String,_ ext:String)->URL? {
        Bundle.main.url(forResource:name,withExtension:ext,subdirectory:"Art")
    }
    // Load data serially and avoid building 3 full temporary SceneKit scenes.
    static func prepare(_ completion:@escaping (String?)->Void) {
        func next(_ index:Int) {
            if index>=models.count { completion(nil); return }
            let name=models[index]
            if assets[name] != nil { next(index+1); return }
            guard let url=file(name,"glb") else { completion("Thiếu mô hình "+name); return }
            var finished=false
            GLTFAsset.load(with:url,options:[:]) { _,status,asset,error,_ in
                guard status == .complete || status == .error else { return }
                DispatchQueue.main.async {
                    guard !finished else {return}
                    finished=true
                    guard status == .complete,let a=asset,a.defaultScene != nil,!a.animations.isEmpty else {
                        completion(error?.localizedDescription ?? ("Không đọc được mô hình "+name)); return
                    }
                    assets[name]=a
                    next(index+1)
                }
            }
        }
        next(0)
    }
    static func modelKey(player:Bool,variant:Int)->String {
        player ? "hero" : (variant%2==0 ? "bot_a" : "bot_b")
    }
    static func makeHero()->RealActor? {
        guard let asset=assets["hero"] else{return nil}
        return autoreleasepool { RealActor(asset:asset) }
    }
    static func borrowBot(_ key:String)->RealActor? {
        if var free=actorPool[key],let actor=free.popLast() {
            actorPool[key]=free
            return actor
        }
        guard (actorCounts[key] ?? 0)<maxActorsPerBotModel,let asset=assets[key] else{return nil}
        guard let actor=autoreleasepool(invoking:{RealActor(asset:asset)}) else{return nil}
        actorCounts[key,default:0]+=1
        return actor
    }
    static func recycleBot(_ actor:RealActor,key:String) {
        actor.reset()
        actor.node.removeFromParentNode()
        actorPool[key,default:[]].append(actor)
    }
    static func resetActorPool() {
        actorPool.removeAll()
        actorCounts.removeAll()
    }
    static func image(_ name:String)->UIImage? {
        if let i=images[name] {return i}
        guard let url=file(name,"jpg"),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        // Keep original 2K assets in the IPA; decode normal/roughness at 1K.
        let maxSize=name.hasSuffix("_diff") ? 2048 : 1024
        let options:[CFString:Any]=[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:maxSize,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true
        ]
        guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else{return nil}
        let i=UIImage(cgImage:cg)
        images[name]=i
        return i
    }
    static func surface(_ id:String,u:CGFloat=1,v:CGFloat=1)->SCNMaterial {
        let repeatU=max(1,(u*2).rounded()/2)
        let repeatV=max(1,(v*2).rounded()/2)
        let key="\(id)/\(repeatU)/\(repeatV)"
        if let m=materials[key] { return m }
        let m=SCNMaterial(); m.lightingModel = .physicallyBased
        m.diffuse.contents=(image(id+"_diff") as Any?) ?? UIColor(white:0.45,alpha:1)
        m.normal.contents=image(id+"_nor")
        m.roughness.contents=(image(id+"_rough") as Any?) ?? NSNumber(value:0.82)
        m.metalness.contents=NSNumber(value:0)
        for p in [m.diffuse,m.normal,m.roughness] {
            p.wrapS = .repeat; p.wrapT = .repeat
            p.minificationFilter = .linear; p.magnificationFilter = .linear; p.mipFilter = .linear
            p.maxAnisotropy=4
            p.contentsTransform=SCNMatrix4MakeScale(Float(repeatU),Float(repeatV),1)
        }
        materials[key]=m; return m
    }
    static func sky(_ scene:SCNScene) {
        if let url=file("sky","hdr") {
            scene.background.contents=url
            scene.lightingEnvironment.contents=url
            scene.lightingEnvironment.intensity=1.0
        }
    }
    static func box(_ w:CGFloat,_ h:CGFloat,_ l:CGFloat,_ id:String,tile:CGFloat=2)->SCNNode {
        let g=SCNBox(width:w,height:h,length:l,chamferRadius:0.012)
        let front=surface(id,u:w/tile,v:h/tile)
        let side=surface(id,u:l/tile,v:h/tile)
        let top=surface(id,u:w/tile,v:l/tile)
        g.materials=[front,side,front,side,top,top]
        return SCNNode(geometry:g)
    }
}
final class RealActor {
    let node=SCNNode()
    private let root=SCNNode()
    private var clips=[String:SCNAnimationPlayer]()
    private var playing:String?
    private var actionTime:Float=0
    private var actionName:String?
    init?(asset:GLTFAsset) {
        let source=GLTFSCNSceneSource(asset:asset)
        guard let scene=source.defaultScene,!scene.rootNode.childNodes.isEmpty else { return nil }
        for child in scene.rootNode.childNodes { root.addChildNode(child) }
        let (lo,hi)=root.boundingBox
        let height=hi.y-lo.y
        // Ara's exports use metres, Y-up, forward +Z. The game faces -Z.
        if height.isFinite && height>0.01 {
            let scale=1.78/height
            root.scale=SCNVector3(scale,scale,scale); root.position.y = -lo.y*scale
        }
        let pivot=SCNNode(); pivot.eulerAngles.y = .pi
        pivot.addChildNode(root); node.addChildNode(pivot)
        for entry in source.animations {
            let k=entry.name.lowercased().components(separatedBy:CharacterSet.alphanumerics.inverted).filter{!$0.isEmpty}.joined(separator:"_")
            let p=entry.animationPlayer
            p.animation.usesSceneTimeBase=false
            p.animation.blendInDuration=0.13
            p.animation.blendOutDuration=0.15
            p.animation.repeatCount = .greatestFiniteMagnitude
            clips[k]=p
        }
        play(["rifle_idle_low_ready","idle"],loop:true)
    }
    func reset() {
        if let previous=playing,let old=clips[previous] { old.stop(withBlendOutDuration:0) }
        root.removeAnimation(forKey:"motion",blendOutDuration:0)
        playing=nil; actionName=nil; actionTime=0
        play(["rifle_idle_low_ready","idle"],loop:true)
    }
    private func choose(_ candidates:[String])->String? {
        for n in candidates { if clips[n] != nil { return n } }
        for n in candidates { if let k=clips.keys.sorted().first(where:{$0.hasPrefix(n+"_")}) { return k } }
        return nil
    }
    private func play(_ options:[String],loop:Bool) {
        guard let k=choose(options),let p=clips[k] else{return}
        if playing==k && loop { return }
        if let previous=playing,let old=clips[previous] { old.stop(withBlendOutDuration:0.10) }
        root.removeAnimation(forKey:"motion",blendOutDuration:0.10)
        p.animation.repeatCount=loop ? .greatestFiniteMagnitude : 1
        root.addAnimationPlayer(p,forKey:"motion"); p.play(); playing=k
    }
    func update(dt:Float,speed:Float,aim:Bool) {
        actionTime=max(0,actionTime-dt)
        if actionTime>0 {return}
        if actionName != nil { actionName=nil; playing=nil }
        if speed>5.5 { play(["rifle_run","run"],loop:true) }
        else if speed>0.25 { play(aim ? ["rifle_walk","walk"] : ["rifle_walk","walk"],loop:true) }
        else { play(["rifle_idle","idle"],loop:true) }
    }
    func event(_ name:String) {
        if name=="fire" {
            if actionTime>0 { return }
            guard choose(["rifle_fire","rifle_shoot","shoot","fire"]) != nil else{return}
            actionName=name; actionTime=0.18; play(["rifle_fire","rifle_shoot","shoot","fire"],loop:false)
        } else if name=="reload" {
            guard choose(["rifle_reload","reload"]) != nil else{return}
            actionName=name; actionTime=1.45; play(["rifle_reload","reload"],loop:false)
        }
    }
}
