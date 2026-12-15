import UIKit
import SceneKit
import ImageIO

// Read only pre-baked, validated geometry. No GLTF runtime parser, skinner,
// morph targets, environment-map preprocessing or PBR shaders on this path.
private struct MobileMaterialSpec:Decodable {
    let indices:String
    let count:Int
    let texture:String?
    let color:[CGFloat]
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
}
private final class MobileMesh {
    let spec:MobileMeshSpec
    private let folder:URL
    private let uv:SCNGeometrySource
    private let elements:[SCNGeometryElement]
    private let materials:[SCNMaterial]
    private var frames=[String:SCNGeometry]()
    private var frameOrder=[String]()
    init?(folder:URL) {
        guard let metadata=try? Data(contentsOf:folder.appendingPathComponent("mesh.json")),
              let spec=try? JSONDecoder().decode(MobileMeshSpec.self,from:metadata),
              spec.version==1, spec.vertexCount>0, spec.vertexCount<=25000,
              spec.triangles>0,spec.triangles<=30000,
              let bytes=try? Data(contentsOf:folder.appendingPathComponent("uv.bin")),
              bytes.count==spec.vertexCount*8,
              !spec.materials.isEmpty,spec.materials.count<=24 else{return nil}
        var es=[SCNGeometryElement](),ms=[SCNMaterial]()
        for m in spec.materials {
            guard m.count>0,m.count%3==0,m.count<=90000,m.color.count==4,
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
            mat.diffuse.contents=UIColor(red:m.color[0],green:m.color[1],blue:m.color[2],alpha:1)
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
            mat.isDoubleSided=true
            ms.append(mat)
        }
        guard es.reduce(0,{$0+$1.primitiveCount})==spec.triangles else{return nil}
        self.spec=spec;self.folder=folder
        elements=es;materials=ms
        uv=SCNGeometrySource(data:bytes,semantic:.texcoord,vectorCount:spec.vertexCount,
            usesFloatComponents:true,componentsPerVector:2,bytesPerComponent:4,dataOffset:0,dataStride:8)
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
        let g=SCNGeometry(sources:[positions,normals,uv],elements:elements)
        g.materials=materials
        frames[file]=g;frameOrder.append(file)
        if frameOrder.count>20 {let old=frameOrder.removeFirst();frames.removeValue(forKey:old)}
        return g
    }
}
enum RealArt {
    private static var models=[String:MobileMesh]()
    private static var images=[String:UIImage]()
    private static var materials=[String:SCNMaterial]()
    private static var boxes=[String:SCNBox]()
    private static var environment=[String:MobileMesh]()
    static var enhanced=false
    static func prop(_ name:String)->SCNNode? {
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
        let base=resource.appendingPathComponent("Art/Mobile")
        for name in ["bot_a","bot_b"] where models[name]==nil {
            guard let model=autoreleasepool(invoking:{MobileMesh(folder:base.appendingPathComponent(name))}) else {
                completion("Không đọc được mô hình mobile "+name);return
            }
            models[name]=model
        }
        completion(nil)
    }
    static func modelKey(player:Bool,variant:Int)->String {
        player ? "hero" : (variant%2==0 ? "bot_a" : "bot_b")
    }
    static func makeHero()->RealActor? {
        guard let mesh=models["bot_a"] else{return nil}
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
        materials.removeAll();boxes.removeAll()
    }
    static func decodeImage(_ url:URL,maxSize:Int)->UIImage? {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:maxSize,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true]
        guard let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else{return nil}
        return UIImage(cgImage:cg)
    }
    static func image(_ name:String)->UIImage? {
        if let i=images[name] {return i}
        guard let url=file(name,"jpg"),let i=decodeImage(url,maxSize:1024) else{return nil}
        images[name]=i;return i
    }
    static func surface(_ id:String,u:CGFloat=1,v:CGFloat=1)->SCNMaterial {
        let repeatU=max(1,(u*2).rounded()/2),repeatV=max(1,(v*2).rounded()/2)
        let key="\(id)/\(repeatU)/\(repeatV)"
        if let m=materials[key] {return m}
        let m=SCNMaterial();m.lightingModel = .lambert
        m.diffuse.contents=(image(id+"_diff") as Any?) ?? UIColor(white:0.45,alpha:1)
        if enhanced && ["roof","wood","brick","plaster"].contains(id) {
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
