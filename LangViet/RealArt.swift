import UIKit
import SceneKit
import ImageIO
import Metal
import MetalKit
import simd

// Read only pre-baked, validated geometry. No GLTF runtime parser, skinner,
// morph targets or environment-map preprocessing on this path. New static props
// may use PBR in enhanced mode, with explicit safe linear RGBA data textures.
private struct MobileMaterialSpec:Decodable {
    let indices:String
    let count:Int
    let texture:String?
    let color:[CGFloat]
    let normal:String?
    let roughness:String?
    let metalness:String?
    let metallicFactor:CGFloat?
    let roughnessFactor:CGFloat?
    let physicallyBased:Bool?
    let doubleSided:Bool?
}
private struct MobileClipSpec:Decodable {
    let duration:Float
    let frames:[String]
}
private struct MobileMeshSpec:Decodable {
    let version:Int
    let vertexCount:Int
    let triangles:Int
    let materials:[MobileMaterialSpec]
    let clips:[String:MobileClipSpec]
    let anchors:[String:[Float]]?
    let tangents:String?
}
private final class MobileMesh {
    let spec:MobileMeshSpec
    private let folder:URL
    private let uv:SCNGeometrySource
    private let tangent:SCNGeometrySource?
    private let elements:[SCNGeometryElement]
    private let materials:[SCNMaterial]
    private var frames=[String:SCNGeometry]()
    private var frameOrder=[String]()
    init?(folder:URL) {
        guard let metadata=try? Data(contentsOf:folder.appendingPathComponent("mesh.json")),
              let spec=try? JSONDecoder().decode(MobileMeshSpec.self,from:metadata),
              spec.version==1, spec.vertexCount>0, spec.vertexCount<=85000,
              spec.triangles>0,spec.triangles<=140000,
              let bytes=try? Data(contentsOf:folder.appendingPathComponent("uv.bin")),
              bytes.count==spec.vertexCount*8,
              !spec.materials.isEmpty,spec.materials.count<=24 else{return nil}
        var es=[SCNGeometryElement](),ms=[SCNMaterial]()
        for m in spec.materials {
            guard m.count>0,m.count%3==0,m.count<=420000,m.color.count==4,m.color.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),
                  (m.metallicFactor ?? 0).isFinite,(m.roughnessFactor ?? 1).isFinite,
                  let indices=try? Data(contentsOf:folder.appendingPathComponent(m.indices)),
                  indices.count==m.count*4 else{return nil}
            let valid=indices.withUnsafeBytes{raw -> Bool in
                for i in 0..<m.count {
                    if Int(UInt32(littleEndian:raw.loadUnaligned(fromByteOffset:i*4,as:UInt32.self)))>=spec.vertexCount {return false}
                }
                return true
            }
            guard valid else{return nil}
            es.append(SCNGeometryElement(data:indices,primitiveType:.triangles,primitiveCount:m.count/3,bytesPerIndex:4))
            let mat=SCNMaterial()
            mat.lightingModel = .lambert
            mat.diffuse.contents=UIColor(red:m.color[0],green:m.color[1],blue:m.color[2],alpha:m.color[3])
            if let texture=m.texture {
                if texture.hasPrefix("@") {
                    mat.diffuse.contents=RealArt.image(String(texture.dropFirst())+"_diff") as Any? ?? mat.diffuse.contents
                    mat.multiply.contents=UIColor(red:m.color[0],green:m.color[1],blue:m.color[2],alpha:1)
                } else if let img=RealArt.decodeImage(folder.appendingPathComponent(texture),maxSize:1024) {
                    mat.diffuse.contents=img
                }
            }
            mat.diffuse.wrapS = .repeat; mat.diffuse.wrapT = .repeat
            mat.diffuse.minificationFilter = .linear
            mat.diffuse.magnificationFilter = .linear
            mat.diffuse.mipFilter = .linear
            mat.isDoubleSided=m.doubleSided ?? true
            if m.physicallyBased==true {
                // Old character images already contain their baked factor.
                // New static models preserve it separately in native metadata.
                if m.texture != nil {mat.multiply.contents=UIColor(red:m.color[0],green:m.color[1],blue:m.color[2],alpha:m.color[3])}
                mat.lightingModel = .blinn
                mat.specular.contents=UIColor(white:0.10,alpha:1);mat.shininess=0.25
                if RealArt.enhanced {
                    mat.lightingModel = .physicallyBased
                    mat.roughness.contents=NSNumber(value:Double(max(0.04,min(1,m.roughnessFactor ?? 1))))
                    mat.metalness.contents=NSNumber(value:Double(max(0,min(1,m.metallicFactor ?? 0))))
                    if let name=m.normal,let texture=RealArt.linearTexture(folder.appendingPathComponent(name),maxSize:1024) {mat.normal.contents=texture}
                    if let name=m.roughness,let texture=RealArt.linearTexture(folder.appendingPathComponent(name),maxSize:1024) {mat.roughness.contents=texture;mat.roughness.intensity=m.roughnessFactor ?? 1}
                    if let name=m.metalness,let texture=RealArt.linearTexture(folder.appendingPathComponent(name),maxSize:1024) {mat.metalness.contents=texture;mat.metalness.intensity=m.metallicFactor ?? 0}
                    for property in [mat.normal,mat.roughness,mat.metalness] {property.wrapS = .repeat;property.wrapT = .repeat;property.mipFilter = .linear}
                }
            }
            ms.append(mat)
        }
        guard es.reduce(0,{$0+$1.primitiveCount})==spec.triangles else{return nil}
        self.spec=spec;self.folder=folder
        elements=es;materials=ms
        uv=SCNGeometrySource(data:bytes,semantic:.texcoord,vectorCount:spec.vertexCount,
            usesFloatComponents:true,componentsPerVector:2,bytesPerComponent:4,dataOffset:0,dataStride:8)
        if let name=spec.tangents,let data=try? Data(contentsOf:folder.appendingPathComponent(name)),data.count==spec.vertexCount*16 {
            tangent=SCNGeometrySource(data:data,semantic:.tangent,vectorCount:spec.vertexCount,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
        } else {tangent=nil}
        guard geometry(clip:"idle",index:0) != nil else{return nil}
    }
    func geometry(clip:String,index:Int)->SCNGeometry? {
        guard let c=spec.clips[clip],c.frames.indices.contains(index) else{return nil}
        let file=c.frames[index]
        if let g=frames[file] {return g}
        guard let data=try? Data(contentsOf:folder.appendingPathComponent(file)),
              data.count==spec.vertexCount*24 else{return nil}
        let positions=SCNGeometrySource(data:data,semantic:.vertex,vectorCount:spec.vertexCount,
            usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:0,dataStride:24)
        let normals=SCNGeometrySource(data:data,semantic:.normal,vectorCount:spec.vertexCount,
            usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:12,dataStride:24)
        var sources=[positions,normals,uv];if let tangent=tangent {sources.append(tangent)}
        let g=SCNGeometry(sources:sources,elements:elements)
        g.materials=materials
        frames[file]=g;frameOrder.append(file)
        if frameOrder.count>(spec.vertexCount>25000 ? 8:20) {let old=frameOrder.removeFirst();frames.removeValue(forKey:old)}
        return g
    }
}
enum RealArt {
    private static var models=[String:MobileMesh]()
    private static var images=[String:UIImage]()
    private static var materials=[String:SCNMaterial]()
    private static var boxes=[String:SCNBox]()
    private static var environment=[String:MobileMesh]()
    private static var combatModels=[String:MobileMesh]()
    private static var missingCombat=Set<String>()
    static var enhanced=false {
        didSet {
            if oldValue != enhanced {
                // Rebuild mode-dependent PBR materials for the next lobby/match.
                combatModels.removeAll();missingCombat.removeAll()
            }
        }
    }
    static let mapPreview:UIImage? = {
        guard let url=Bundle.main.resourceURL?.appendingPathComponent("Art/World/overview.jpg") else{return nil}
        return decodeImage(url,maxSize:768)
    }()
    // Static native props share geometry and material buffers across nodes.
    // Source GLB/KTX2 decoding happens in CI, never on the render thread.
    private static func combatGeometry(_ name:String)->SCNGeometry? {
        if let mesh=combatModels[name] {return mesh.geometry(clip:"idle",index:0)}
        guard !missingCombat.contains(name),let root=Bundle.main.resourceURL else{return nil}
        let folder=root.appendingPathComponent("Art/CombatModels").appendingPathComponent(name)
        guard let mesh=MobileMesh(folder:folder),let geometry=mesh.geometry(clip:"idle",index:0) else {missingCombat.insert(name);return nil}
        combatModels[name]=mesh;return geometry
    }
    static var combatAssetCount:Int {combatModels.count}
    static func weapon(_ index:Int)->SCNNode? {
        guard (0..<6).contains(index) else{return nil}
        let key=index==4 ? "pistol":index==3 ? "shotgun":"rifle"
        guard let geometry=combatGeometry(key) else{return nil}
        let node=SCNNode(geometry:geometry)
        if index==1 {node.scale=SCNVector3(0.86,0.86,0.86)}
        if index==2 || index==5,let optic=combatGeometry("scope") {
            let scope=SCNNode(geometry:optic);scope.position=SCNVector3(0,0.11,-0.08);node.addChildNode(scope)
        }
        if index==2 {node.scale=SCNVector3(1.12,1.12,1.12)}
        return node
    }
    static func item(_ kind:Int)->SCNNode? {
        let key:String
        switch kind {case 0,11,12,13:key="ammo";case 1:key="medkit";case 10:key="backpack";default:return nil}
        guard let geometry=combatGeometry(key) else{return nil}
        let node=SCNNode(geometry:geometry)
        let scale:Float=kind==10 ? 0.60:kind==1 ? 0.85:0.65
        node.scale=SCNVector3(scale,scale,scale);return node
    }
    static func prop(_ name:String)->SCNNode? {
        if let geometry=combatGeometry(name) {return SCNNode(geometry:geometry)}
        if let mesh=environment[name],let g=mesh.geometry(clip:"idle",index:0) {return SCNNode(geometry:g)}
        guard let base=Bundle.main.resourceURL?.appendingPathComponent("Art/Environment"),let mesh=MobileMesh(folder:base.appendingPathComponent(name)),let g=mesh.geometry(clip:"idle",index:0) else{return nil}
        environment[name]=mesh;return SCNNode(geometry:g)
    }
    private static var actorPool=[String:[RealActor]]()
    private static var actorCounts=[String:Int]()
    static let maxActorsPerBotModel=2
    static func file(_ name:String,_ ext:String)->URL? {
        Bundle.main.url(forResource:name,withExtension:ext,subdirectory:"Art")
    }
    static func prepare(_ completion:@escaping (String?)->Void) {
        guard let resource=Bundle.main.resourceURL else{completion("Không tìm thấy thư mục tài nguyên");return}
        guard WorldHeight.load() else{completion("Thiếu bản đồ địa hình 768m");return}
        let base=resource.appendingPathComponent("Art/Mobile")
        for name in ["bot_a","bot_b"] where models[name]==nil {
            guard let model=autoreleasepool(invoking:{MobileMesh(folder:base.appendingPathComponent(name))}) else {
                completion("Không đọc được mô hình mobile "+name);return
            }
            models[name]=model
        }
        if RealArt.enhanced && models["hero"]==nil {
            models["hero"]=autoreleasepool{MobileMesh(folder:base.appendingPathComponent("hero"))}
        }
        for key in ["rifle","pistol","shotgun","ammo","medkit","backpack","scope"] {_=combatGeometry(key)}
        completion(nil)
    }
    static func modelKey(player:Bool,variant:Int)->String {
        player ? "hero" : (variant%2==0 ? "bot_a" : "bot_b")
    }
    static func makeHero()->RealActor? {
        guard let mesh=(enhanced ? models["hero"] : nil) ?? models["bot_a"] else{return nil}
        return RealActor(mesh:mesh)
    }
    static func borrowBot(_ key:String)->RealActor? {
        if var free=actorPool[key],let actor=free.popLast() {
            actorPool[key]=free;return actor
        }
        guard (actorCounts[key] ?? 0)<maxActorsPerBotModel,let mesh=models[key] else{return nil}
        let actor=RealActor(mesh:mesh);actorCounts[key,default:0]+=1
        return actor
    }
    static func recycleBot(_ actor:RealActor,key:String) {
        actor.reset();actor.node.removeFromParentNode();actorPool[key,default:[]].append(actor)
    }
    static func resetActorPool() {
        actorPool.removeAll();actorCounts.removeAll()
        materials.removeAll();boxes.removeAll();environment.removeAll()
        combatModels.removeAll();missingCombat.removeAll()
    }
    static func decodeImage(_ url:URL,maxSize:Int)->UIImage? {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:maxSize,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true]
        guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let safe=rgbaImage(cg) else{return nil}
        return UIImage(cgImage:safe)
    }
    // SceneKit's implicit grayscale upload selected R8Unorm_sRGB (11)
    // and aborted on the Intel simulator. Never pass single-channel images
    // to the material system. RGB/normal/specular keep their full source detail.
    private static func rgbaImage(_ source:CGImage)->CGImage? {
        guard let space=CGColorSpace(name:CGColorSpace.sRGB) else{return nil}
        let w=source.width,h=source.height
        guard w>0,h>0,w<=8192,h<=8192 else{return nil}
        let bitmap=CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:bitmap) else{return nil}
        ctx.interpolationQuality = .none
        ctx.draw(source,in:CGRect(x:0,y:0,width:w,height:h))
        guard let output=ctx.makeImage(),output.bitsPerPixel==32,output.colorSpace?.model == .rgb else{return nil}
        return output
    }
    private static let metalDevice=MTLCreateSystemDefaultDevice()
    static func linearTexture(_ url:URL,maxSize:Int)->MTLTexture? {
        guard let device=metalDevice,let image=decodeImage(url,maxSize:maxSize)?.cgImage else{return nil}
        // Use an explicit four-channel, linear data texture for scalar maps
        // and normal maps. No device-dependent grayscale/sRGB inference.
        let loader=MTKTextureLoader(device:device)
        do {
            let texture=try loader.newTexture(cgImage:image,options:[.SRGB:false,.generateMipmaps:true,.textureUsage:NSNumber(value:MTLTextureUsage.shaderRead.rawValue)])
            guard texture.pixelFormat == .rgba8Unorm || texture.pixelFormat == .bgra8Unorm else {
                NSLog("LangViet texture format refused: %@",String(texture.pixelFormat.rawValue));return nil
            }
            return texture
        } catch {NSLog("LangViet data texture failed: %@",error.localizedDescription);return nil}
    }
    static func image(_ name:String)->UIImage? {
        if let i=images[name] {return i}
        guard let url=file(name,"jpg"),let i=decodeImage(url,maxSize:enhanced ? 2048:1024) else{return nil}
        images[name]=i;return i
    }
    static func surface(_ id:String,u:CGFloat=1,v:CGFloat=1)->SCNMaterial {
        let repeatU=max(1,(u*2).rounded()/2),repeatV=max(1,(v*2).rounded()/2)
        let key="\(id)/\(repeatU)/\(repeatV)"
        if let m=materials[key] {return m}
        let m=SCNMaterial();m.lightingModel = .lambert
        m.diffuse.contents=(image(id+"_diff") as Any?) ?? UIColor(white:0.45,alpha:1)
        if ["roof","wood","brick","plaster"].contains(id) {
            m.lightingModel = .blinn
            m.normal.contents=image(id+"_nor");m.normal.wrapS = .repeat;m.normal.wrapT = .repeat
            m.normal.contentsTransform=SCNMatrix4MakeScale(Float(repeatU),Float(repeatV),1)
            m.specular.contents=UIColor(white:0.08,alpha:1);m.shininess=0.15
        }
        m.diffuse.wrapS = .repeat;m.diffuse.wrapT = .repeat
        m.diffuse.minificationFilter = .linear;m.diffuse.magnificationFilter = .linear
        m.diffuse.mipFilter = .linear;m.diffuse.maxAnisotropy=2
        m.diffuse.contentsTransform=SCNMatrix4MakeScale(Float(repeatU),Float(repeatV),1)
        materials[key]=m;return m
    }
    static func sky(_ scene:SCNScene) {
        scene.background.contents=rgb(0.62,0.76,0.84)
        if let base=Bundle.main.resourceURL?.appendingPathComponent("Art/Environment") {
            let faces=(0..<6).compactMap{decodeImage(base.appendingPathComponent("sky\($0).jpg"),maxSize:512)}
            if faces.count==6 {scene.background.contents=faces}
        }
    }
    static func box(_ w:CGFloat,_ h:CGFloat,_ l:CGFloat,_ id:String,tile:CGFloat=2)->SCNNode {
        let key="\(id)/\(w)/\(h)/\(l)/\(tile)"
        if let g=boxes[key] {return SCNNode(geometry:g)}
        let g=SCNBox(width:w,height:h,length:l,chamferRadius:0)
        g.materials=[surface(id,u:max(w,l)/tile,v:h/tile)]
        boxes[key]=g;return SCNNode(geometry:g)
    }
}
final class RealActor {
    let node=SCNNode()
    private let mesh:MobileMesh
    private let held=SCNNode()
    private var clip="idle",frameIndex = -1
    private var time:Float=0
    private var action: String?
    private var armed=false
    fileprivate init(mesh:MobileMesh) {
        self.mesh=mesh
        node.geometry=mesh.geometry(clip:"idle",index:0);node.addChildNode(held)
        held.isHidden=true
    }
    func equip(_ index:Int?) {
        held.childNodes.forEach{$0.removeFromParentNode()}
        armed=index != nil
        if let i=index {held.addChildNode(WeaponArt.node(i))}
        held.isHidden = !armed;frameIndex = -1
    }
    func reset() {clip="idle";frameIndex = -1;time=0;action=nil;equip(nil);node.geometry=mesh.geometry(clip:"idle",index:0)}
    func update(dt:Float,speed:Float,aim:Bool) {
        if let a=action,let c=mesh.spec.clips[a],time+dt>=c.duration {action=nil}
        let next=action ?? (armed ? (speed>5.5 ? "armedRun":speed>0.25 ? "armedWalk":"armedIdle"):(speed>5.5 ? "run":speed>0.25 ? "walk":"idle"))
        if next != clip {clip=next;time=0;frameIndex = -1}
        guard let c=mesh.spec.clips[clip],!c.frames.isEmpty,c.duration>0 else{return}
        time=(time+dt).truncatingRemainder(dividingBy:c.duration)
        let index=min(c.frames.count-1,Int(time/c.duration*Float(c.frames.count)))
        if index != frameIndex,let g=mesh.geometry(clip:clip,index:index) {
            node.geometry=g;frameIndex=index
            if let a=mesh.spec.anchors?[c.frames[index]],a.count==3 {held.position=SCNVector3(a[0],a[1],a[2]-0.09)}
        }
    }
    func event(_ name:String) {
        guard armed,action==nil,mesh.spec.clips[name] != nil else{return}
        action=name;time=0;frameIndex = -1
    }
}

// Original streamed world. Keep the large source textures on disk,
// 256px previews for distant chunks, and only a few detailed tiles resident.
enum WorldHeight {
    private static var values=[Float]()
    static func load()->Bool {
        guard let url=Bundle.main.resourceURL?.appendingPathComponent("Art/World/height.f32"),
              let d=try? Data(contentsOf:url),d.count==385*385*4 else{return false}
        values=d.withUnsafeBytes{Array($0.bindMemory(to:Float.self))}
        return values.allSatisfy{$0.isFinite}
    }
    static func at(_ p:P)->Float {
        guard values.count==385*385 else{return 0}
        let x=clamp((p.x+384)/2,0,383.999),z=clamp((p.z+384)/2,0,383.999)
        let ix=Int(x),iz=Int(z);let a=x-Float(ix),b=z-Float(iz)
        return lerp(lerp(values[iz*385+ix],values[iz*385+ix+1],a),lerp(values[(iz+1)*385+ix],values[(iz+1)*385+ix+1],a),b)
    }
}
final class WorldTile {
    let x:Int,z:Int;let node=SCNNode();let material=SCNMaterial()
    let folder:URL;let preview:UIImage?
    var level=0
    var materialReady=false
    var center:P { P(x:Float(x*64-352),z:Float(z*64-352)) }
    init(x:Int,z:Int,base:URL) {
        self.x=x;self.z=z
        folder=base.appendingPathComponent("\(x)_\(z)")
        preview=RealArt.decodeImage(folder.appendingPathComponent("preview.jpg"),maxSize:256)
        let n=32
        var vs=[SCNVector3](),ns=[SCNVector3](),uv=[CGPoint](),idx=[Int32]()
        vs.reserveCapacity(1089);ns.reserveCapacity(1089);uv.reserveCapacity(1089)
        for iz in 0...n {for ix in 0...n {
            let p=P(x:Float(x*64-384+ix*2),z:Float(z*64-384+iz*2))
            let h=WorldHeight.at(p)
            vs.append(SCNVector3(Float(ix*2),h,Float(iz*2)))
            let dx=WorldHeight.at(p+P(x:1,z:0))-WorldHeight.at(p-P(x:1,z:0))
            let dz=WorldHeight.at(p+P(x:0,z:1))-WorldHeight.at(p-P(x:0,z:1))
            let normal=simd_normalize(SIMD3<Float>(-dx,2,-dz))
            ns.append(SCNVector3(normal.x,normal.y,normal.z))
            uv.append(CGPoint(x:CGFloat(ix)/CGFloat(n),y:CGFloat(iz)/CGFloat(n)))
        }}
        for row in 0..<n {for col in 0..<n {
            let a=Int32(row*(n+1)+col),b=a+1,c=a+Int32(n+1),d=c+1
            idx += [a,c,b,b,c,d]
        }}
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:vs),SCNGeometrySource(normals:ns),SCNGeometrySource(textureCoordinates:uv)],elements:[SCNGeometryElement(indices:idx,primitiveType:.triangles)])
        material.lightingModel = .lambert
        material.diffuse.contents=preview as Any? ?? rgb(0.32,0.43,0.22)
        material.diffuse.wrapS = .clamp;material.diffuse.wrapT = .clamp
        material.diffuse.mipFilter = .linear;material.diffuse.maxAnisotropy=4
        g.materials=[material];node.geometry=g;node.position=SCNVector3(Float(x*64-384),0,Float(z*64-384))
        node.castsShadow=false
    }
    func downgrade() {
        material.diffuse.contents=preview as Any? ?? rgb(0.32,0.43,0.22)
        material.normal.contents=nil;material.specular.contents=nil
        material.lightingModel = .lambert;level=0;materialReady=false
    }
}
final class StreamedWorld {
    private var tiles=[WorldTile]();private var busy=false
    private var nextUpdate:Float=0
    private var center=P.zero
    private let io=DispatchQueue(label:"vn.langviet.world-textures",qos:.userInitiated)
    func attach(_ root:SCNNode,near p:P) {
        guard let base=Bundle.main.resourceURL?.appendingPathComponent("Art/World") else{return}
        center=p
        for z in 0..<12 {for x in 0..<12 {
            let t=autoreleasepool{WorldTile(x:x,z:z,base:base)}
            tiles.append(t);root.addChildNode(t.node)
        }}
        // Load the spawn tile before presenting the first frame.
        if let t=tiles.min(by:{($0.center-p).length<($1.center-p).length}) {
            if let img=RealArt.decodeImage(t.folder.appendingPathComponent("color.jpg"),maxSize:RealArt.enhanced ? 2048:1024) {t.material.diffuse.contents=img;t.level=1}
        }
    }
    func update(_ p:P,dt:Float) {
        center=p
        nextUpdate-=dt;guard nextUpdate<=0 else{return};nextUpdate=0.23
        let sorted=tiles.sorted{($0.center-p).length<($1.center-p).length}
        let near=Array(sorted.prefix(5))
        for t in tiles where t.level>0 {
            if !near.contains(where:{$0 === t}) || (t.level==2 && t !== near.first) {t.downgrade()}
        }
        guard !busy,let t=near.first(where:{$0.level==0 || !$0.materialReady || ($0.level==1 && RealArt.enhanced && $0 === near.first)}) else{return}
        let level=RealArt.enhanced && t === near.first ? 2:1
        let hi=RealArt.enhanced;let folder=t.folder;busy=true
        io.async{[weak self,weak t] in
            let data=autoreleasepool{() -> (UIImage?,MTLTexture?,MTLTexture?) in
                let color=RealArt.decodeImage(folder.appendingPathComponent("color.jpg"),maxSize:level==2 ? 4096:(hi ? 2048:1024))
                let normal=RealArt.linearTexture(folder.appendingPathComponent("normal.jpg"),maxSize:level==2 ? 2048:(hi ? 1024:512))
                let spec=RealArt.linearTexture(folder.appendingPathComponent("spec.jpg"),maxSize:512)
                return (color,normal,spec)
            }
            DispatchQueue.main.async{[weak self,weak t] in
                guard let self=self else{return};self.busy=false
                guard let t=t,let color=data.0 else{return}
                let near=self.tiles.sorted{($0.center-self.center).length<($1.center-self.center).length}.prefix(5)
                guard near.contains(where:{$0 === t}),level != 2 || t === near.first else{return}
                guard let normal=data.1,let spec=data.2 else {
                    CITrace.fail("Terrain material decode failed: \(t.x)_\(t.z)")
                    // On a real device preserve color even if a data map fails.
                    t.material.diffuse.contents=color
                    t.material.normal.contents=nil;t.material.specular.contents=nil
                    t.material.lightingModel = .lambert;t.level=level
                    return
                }
                t.material.diffuse.contents=color
                t.material.normal.contents=normal
                t.material.specular.contents=spec;t.material.shininess=0.12
                t.material.lightingModel = .blinn
                t.material.normal.wrapS = .clamp;t.material.normal.wrapT = .clamp
                t.material.specular.wrapS = .clamp;t.material.specular.wrapT = .clamp
                t.material.normal.mipFilter = .linear;t.material.specular.mipFilter = .linear
                t.level=level;t.materialReady=true
                CITrace.event("terrain \(t.x)_\(t.z) material ready: normal \(normal.pixelFormat.rawValue), spec \(spec.pixelFormat.rawValue)")
            }
        }
    }
    var detailedCount:Int {tiles.filter{$0.level>0}.count}
    var fullMaterialCount:Int {tiles.filter{$0.materialReady}.count}
    var count:Int {tiles.count}
}
