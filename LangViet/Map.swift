import UIKit
import SceneKit
import simd

// Hinged, original wood doors. The closed panel participates in movement
// and shot collision; the open panel clears the doorway.
final class WorldDoor {
    let node=SCNNode()
    let center:P
    let width:Float
    let floorY:Float
    private let hinge=SCNNode()
    private(set) var isOpen=true
    init(x:Float,z:Float,width:Float,floorY:Float=0.075) {
        self.center=P(x:x,z:z);self.width=width;self.floorY=floorY
        node.name="door/hinge";node.position=SCNVector3(x-width/2,floorY,z)
        node.addChildNode(hinge)
        let leaf=SCNNode()
        place(RealArt.box(CGFloat(width-0.08),2.12,0.075,"wood",tile:1.2),leaf,width/2,1.06,0)
        // Raised panels catch side light without adding a texture set.
        for y:Float in [0.49,1.52] {
            for side:Float in [-1,1] {
                place(RealArt.box(CGFloat(width-0.28),0.69,0.025,"wood",tile:1.2),leaf,width/2,y,side*0.048)
            }
        }
        let metal=SCNMaterial();metal.lightingModel = .blinn
        metal.diffuse.contents=rgb(0.36,0.38,0.35);metal.specular.contents=UIColor(white:0.55,alpha:1);metal.shininess=0.65
        let handle=SCNBox(width:0.18,height:0.035,length:0.035,chamferRadius:0.01);handle.materials=[metal]
        for side:Float in [-1,1] {
            let n=SCNNode(geometry:handle);place(n,leaf,width-0.23,1.04,side*0.085)
        }
        hinge.addChildNode(leaf.flattenedClone())
        hinge.eulerAngles.y = .pi*0.49
    }
    private var closedCollider:Obstacle {
        Obstacle(center:center,half:P(x:(width-0.06)/2,z:0.07),height:2.15,baseY:floorY-WorldHeight.at(center))
    }
    var collider:Obstacle? {isOpen ? nil:closedCollider}
    func blocks(_ p:P,_ radius:Float)->Bool {collider?.contains(p,radius) ?? false}
    @discardableResult func toggle(occupied:[P],animated:Bool=true)->Bool {
        // Do not close a solid panel through a fighter standing in the opening.
        if isOpen && occupied.contains(where:{closedCollider.contains($0,0.47)}) {return false}
        isOpen.toggle();hinge.removeAllActions()
        let angle:CGFloat=isOpen ? .pi*0.49:0
        if animated {
            let a=SCNAction.rotateTo(x:0,y:angle,z:0,duration:0.28,usesShortestUnitArc:true)
            a.timingMode = .easeInEaseOut;hinge.runAction(a)
        } else {hinge.eulerAngles.y=Float(angle)}
        return true
    }
}

private enum VillageFurniture {
    private static var templates=[String:SCNNode]()
    static func node(_ kind:String)->SCNNode {
        if let n=templates[kind] {return n.clone()}
        let root=SCNNode()
        if kind=="bed" {
            place(RealArt.box(1.4,0.25,2.06,"wood"),root,0,0.34,0)
            let cloth=SCNMaterial();cloth.lightingModel = .lambert;cloth.diffuse.contents=rgb(0.64,0.69,0.61)
            let mattress=SCNBox(width:1.34,height:0.18,length:1.96,chamferRadius:0.05);mattress.materials=[cloth]
            place(SCNNode(geometry:mattress),root,0,0.54,0)
            place(block(1.03,0.14,0.35,rgb(0.82,0.82,0.74),chamfer:0.035),root,0,0.70,-0.67)
            for x:Float in [-0.56,0.56] {for z:Float in [-0.84,0.84] {place(RealArt.box(0.10,0.27,0.10,"wood"),root,x,0.135,z)}}
            place(RealArt.box(1.42,0.81,0.09,"wood"),root,0,0.55,-1.02)
        } else if kind=="cabinet" {
            place(RealArt.box(0.86,1.65,0.46,"wood"),root,0,0.825,0)
            for x:Float in [-0.21,0.21] {
                place(RealArt.box(0.39,1.49,0.045,"wood"),root,x,0.85,0.25)
                place(block(0.025,0.13,0.03,rgb(0.20,0.22,0.20)),root,x<0 ? -0.065:0.065,0.83,0.285)
            }
        } else {
            place(RealArt.box(1.3,0.10,0.76,"wood"),root,0,0.77,0)
            for x:Float in [-0.53,0.53] {for z:Float in [-0.27,0.27] {place(RealArt.box(0.08,0.72,0.08,"wood"),root,x,0.36,z)}}
            for x:Float in [-0.9,0.9] {
                place(RealArt.box(0.35,0.08,0.35,"wood"),root,x,0.43,0)
                for dx:Float in [-0.12,0.12] {for dz:Float in [-0.12,0.12] {place(RealArt.box(0.055,0.40,0.055,"wood"),root,x+dx,0.20,dz)}}
            }
        }
        let flattened=root.flattenedClone();templates[kind]=flattened;return flattened.clone()
    }
}

extension Battle {
    private var nearestDoor:WorldDoor? {
        doors.filter{door in
            let q=door.center-player.p,d=q.length
            return d<2.6 && (d<0.2 || visibleDistance(player.p,q.normalized,d)>=d-0.22)
        }.min{($0.center-player.p).length<($1.center-player.p).length}
    }
    var interactionText:String {
        guard let door=nearestDoor else{return ""}
        return door.isOpen ? "ĐÓNG CỬA":"MỞ CỬA"
    }
    func interact() {
        guard result==nil,let door=nearestDoor else{return}
        let occupied=[player.p]+bots.filter{$0.alive}.map{$0.p}
        if door.toggle(occupied:occupied) {show(door.isOpen ? "Đã mở cửa":"Đã đóng cửa")}
        else {show("Có người chắn cửa")}
    }
    // Called only by CI; exercises both collision states and the close guard.
    func testDoorFlow()->Bool {
        guard let door=doors.first,door.isOpen else{return false}
        guard door.toggle(occupied:[],animated:false),!door.isOpen,let collision=door.collider,door.blocks(door.center,0.43),
              let distance=collision.ray(door.center+P(x:0,z:2),P(x:0,z:-1),4),distance<2.1 else{return false}
        guard door.toggle(occupied:[],animated:false),door.isOpen,door.collider==nil,!door.blocks(door.center,0.43) else{return false}
        guard !door.toggle(occupied:[door.center],animated:false),door.isOpen else{return false}
        return true
    }
    private func architectureStart()->Set<ObjectIdentifier> {Set(world.childNodes.map{ObjectIdentifier($0)})}
    private func finishArchitecture(_ before:Set<ObjectIdentifier>,at center:P,farSize:P?=nil,height:Float=3.4) {
        let nodes=world.childNodes.filter{!before.contains(ObjectIdentifier($0)) && !($0.name?.hasPrefix("door/") ?? false)}
        guard !nodes.isEmpty else{return}
        let baseY=WorldHeight.at(center),group=SCNNode();group.position=SCNVector3(center.x,baseY,center.z)
        for n in nodes {
            let p=n.position;n.removeFromParentNode()
            n.position=SCNVector3(p.x-center.x,p.y-baseY,p.z-center.z);group.addChildNode(n)
        }
        let finished=group.flattenedClone();finished.name="village/architecture"
        if let size=farSize,let geometry=finished.geometry {
            let proxy=SCNNode()
            place(RealArt.box(CGFloat(size.x),CGFloat(height),CGFloat(size.z),"plaster"),proxy,0,height/2-baseY,0)
            place(RealArt.box(CGFloat(size.x+0.5),0.18,CGFloat(size.z+0.5),"roof"),proxy,0,height+0.09-baseY,0)
            if let low=proxy.flattenedClone().geometry {geometry.levelsOfDetail=[SCNLevelOfDetail(geometry:low,worldSpaceDistance:88)]}
        }
        world.addChildNode(finished);scenery.append(finished)
    }
    private func furnish(_ key:String?,fallback:String,x:Float,z:Float,yaw:Float=0) {
        let n=key.flatMap{RealArt.prop($0)} ?? VillageFurniture.node(fallback)
        n.eulerAngles.y=yaw;place(n,world,x,0.075,z)
        let b=n.boundingBox
        let w=max(0.4,b.max.x-b.min.x),l=max(0.35,b.max.z-b.min.z),h=max(0.4,b.max.y-b.min.y)
        let swapped=abs(sin(yaw))>0.7
        obstacles.append(Obstacle(center:P(x:x,z:z),half:P(x:(swapped ? l:w)/2,z:(swapped ? w:l)/2),height:h,baseY:0.075-WorldHeight.at(P(x:x,z:z))))
    }

    func ground(_ w:CGFloat,_ l:CGFloat,_ x:Float,_ z:Float,_ y:Float,_ material:String,tile:CGFloat=3) {
        let plane=SCNPlane(width:w,height:l)
        plane.materials=[RealArt.surface(material,u:w/tile,v:l/tile)]
        let node=SCNNode(geometry:plane); node.eulerAngles.x = -.pi/2
        place(node,world,x,y,z)
    }
    func wall(_ w:Float,_ h:Float,_ d:Float,_ x:Float,_ y:Float,_ z:Float,_ material:String,collide:Bool=true) {
        place(RealArt.box(CGFloat(w),CGFloat(h),CGFloat(d),material),world,x,y,z)
        if collide {let p=P(x:x,z:z);obstacles.append(Obstacle(center:p,half:P(x:w/2,z:d/2),height:h,baseY:y-h/2-WorldHeight.at(p)))}
    }
    func makeMap() {
        // A continuous 768m terrain mesh now provides all soil and road surfaces.
        // Flat town pads are baked into the same heightfield.
        let water=SCNPlane(width:13,height:768)
        let wm=SCNMaterial();wm.lightingModel = .blinn;wm.diffuse.contents=rgb(0.17,0.35,0.32)
        wm.specular.contents=rgb(0.42,0.50,0.46);wm.shininess=0.6
        water.materials=[wm];let river=SCNNode(geometry:water);river.eulerAngles.x = -.pi/2
        place(river,world,64,0.08,0)
        let bridges:[Float]=[-260,-145,7,170,280]
        var edge:Float = -384
        for z in bridges {
            let stop=z-4
            if stop>edge {obstacle(P(x:64,z:(edge+stop)/2),13,stop-edge,0.2)}
            ground(18,8,64,z,0.12,"plaster",tile:2)
            for s:Float in [-3.8,3.8] {wall(18,0.85,0.22,64,0.53,z+s,"plaster")}
            edge=z+4
        }
        obstacle(P(x:64,z:(edge+384)/2),13,384-edge,0.2)
        let districts:[(Float,Float,String)]=[(0,0,"LÀNG TRUNG TÂM"),(-180,-145,"XÓM ĐÌNH"),(160,-170,"KHO HÀNG"),(160,170,"CHỢ SÔNG"),(-175,170,"LÀNG TRE")]
        for (d,town) in districts.enumerated() {
            let (cx,cz,name)=town
            for (i,z) in ([-43,-22,22,43] as [Float]).enumerated() {
                for (j,x) in ([-42,-20,19,40] as [Float]).enumerated() {
                    if abs(x)+abs(z)>78 || (i+j+d)%7==0 {continue}
                    let p=P(x:cx+x,z:cz+z)
                    if (p-P(x:0,z:31)).length<12 || abs(p.x-64)<18 {continue}
                    house(x:p.x,z:p.z,large:(i+j+d)%2==0,variant:d*31+i*5+j)
                }
            }
            sign(text:name,x:cx-6,z:cz+10,w:5.4)
            if d==2 {warehouse(x:cx-22,z:cz+5)}
            else if d==3 {market(x:cx+22,z:cz+3)}
            else {communalHouse(x:cx+24,z:cz+4)}
            for ox:Float in [-55,54] {for oz:Float in [-26,28] {if (d != 0 || ox != 54) && abs(cx+ox-64)>15 {paddy(x:cx+ox,z:cz+oz)}}}
            for dz:Float in [-48,-30,-11,12,32,50] {
                if let n=RealArt.prop("pole") {place(n,world,cx-7,0,cz+dz)}
            }
        }
        // Spawn lane intentionally has an unobstructed route to the first loot.
        if let gate=RealArt.prop("gate") {place(gate,world,-3,0,48);obstacle(P(x:-5.05,z:48),0.9,0.9,3);obstacle(P(x:-0.95,z:48),0.9,0.9,3)}
        for _ in 0..<460 {
            let p=P(x:random(-365,365),z:random(-365,365))
            if abs(p.x-64)<12 || blocked(p,1.7) || (p-player.p).length<10 {continue}
            let roads=[abs(p.x+175),abs(p.x+3),abs(p.x-160),abs(p.z+145),abs(p.z-7),abs(p.z-170)]
            if (roads.min() ?? 0) < 5 {continue}
            let kind=Int.random(in:0...5)
            if let n=RealArt.prop(kind==0 ? "bamboo":kind==1 ? "banana":kind<4 ? "tree":"bush") {
                let scale=random(0.8,1.35);n.scale=SCNVector3(scale,scale,scale);n.eulerAngles.y=random(0,6.28)
                n.position=vec(p);world.addChildNode(n);scenery.append(n)
                if kind<4 {obstacle(p,0.62,0.62,5)}
            }
        }
        for i in 0..<110 {
            let p=P(x:random(-355,355),z:random(-355,355))
            if blocked(p,1) || abs(p.x-64)<12 || (p-player.p).length<10 {continue}
            let n=RealArt.box(CGFloat(random(0.75,1.5)),0.75,0.72,i%2==0 ? "wood":"brick")
            n.position=vec(p,0.375);world.addChildNode(n);scenery.append(n);obstacle(p,1.0,0.72,0.75)
        }
        grassPatch()
    }
    func warehouse(x:Float,z:Float) {
        let batch=architectureStart()
        ground(17,12,x,z,0.055,"plaster")
        wall(17,4.5,0.24,x,2.25,z-6,"brick")
        for side:Float in [-1,1] {
            wall(0.24,4.5,12,x+side*8.5,2.25,z,"plaster")
            wall(6.5,4.5,0.25,x+side*5.25,2.25,z+6,"brick")
        }
        wall(4,1,0.25,x,4,z+6,"plaster",collide:false)
        wall(17.5,0.22,12.5,x,4.62,z,"roof",collide:false)
        for dx:Float in [-5,4] {for dz:Float in [-3,0,3] {wall(1.6,1.5,1.6,x+dx,0.75,z+dz,"wood")}}
        rooms.append(Obstacle(center:P(x:x,z:z),half:P(x:8.5,z:6),height:4.5))
        finishArchitecture(batch,at:P(x:x,z:z),farSize:P(x:17,z:12),height:4.5)
        lootHouse(P(x:x,z:z),variant:2)
        lootHouse(P(x:x+2,z:z-3),variant:5)
    }

    func decorateVillage() {
        if let gate=RealArt.prop("gate") {place(gate,world,-3,0,47);obstacle(P(x:-5.05,z:47),0.9,0.9,3);obstacle(P(x:-0.95,z:47),0.9,0.9,3)}
        for z in stride(from:-135,through:135,by:25) {
            if let n=RealArt.prop("pole") {place(n,world,-8,0,Float(z))}
        }
        for _ in 0..<70 {
            let p=P(x:random(-150,150),z:random(-150,150))
            if blocked(p,1.2) || abs(p.x+3)<7 || abs(p.z-7)<6 || abs(p.x-64)<11 {continue}
            if let n=RealArt.prop(Bool.random() ? "banana":"bush") {n.eulerAngles.y=random(0,6.28);place(n,world,p.x,0,p.z)}
        }
    }
    func roof(w:Float,l:Float,h:Float)->SCNNode {
        if let n=RealArt.prop("roof") {
            n.scale=SCNVector3((w+0.9)/7.6,h/1.65,(l+0.84)/6.3)
            return n
        }
        let a=w/2+0.45,b=l/2+0.42
        let v:[SCNVector3]=[SCNVector3(-a,0,-b),SCNVector3(0,h,-b),SCNVector3(a,0,-b),SCNVector3(-a,0,b),SCNVector3(0,h,b),SCNVector3(a,0,b)]
        let triangles=[0,4,3,0,1,4,1,5,4,1,2,5,0,2,1,3,4,5,0,3,5,0,5,2]
        var points=[SCNVector3](),normals=[SCNVector3](),uv=[CGPoint]()
        for i in stride(from:0,to:triangles.count,by:3) {
            let p=v[triangles[i]],q=v[triangles[i+1]],r=v[triangles[i+2]]
            let x=SIMD3<Float>(q.x-p.x,q.y-p.y,q.z-p.z),y=SIMD3<Float>(r.x-p.x,r.y-p.y,r.z-p.z)
            let n=simd_normalize(simd_cross(x,y))
            for p0 in [p,q,r] {
                points.append(p0);normals.append(SCNVector3(n.x,n.y,n.z))
                uv.append(CGPoint(x:CGFloat((p0.x+a)/(2*a)),y:CGFloat((p0.z+b)/(2*b))))
            }
        }
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:points),SCNGeometrySource(normals:normals),SCNGeometrySource(textureCoordinates:uv)],elements:[SCNGeometryElement(indices:points.indices.map{Int32($0)},primitiveType:.triangles)])
        let material=RealArt.surface("roof",u:CGFloat(w/2),v:CGFloat(l/2)).copy() as! SCNMaterial
        material.isDoubleSided=true;g.materials=[material];return SCNNode(geometry:g)
    }

    func house(x:Float,z:Float,large:Bool,variant:Int) {
        let batch=architectureStart()
        let w:Float=large ? 8.6 : 6.5,l:Float=large ? 7.2 : 5.8,h:Float=large ? 3.7 : 3.1
        let material=variant%4==0 ? "brick" : "plaster"
        let front=z+l/2,back=z-l/2,t:Float=0.23,door:Float=1.45
        ground(CGFloat(w),CGFloat(l),x,z,0.075,"plaster",tile:2)
        wall(t,h,l,x-w/2,h/2, z,material)
        wall(t,h,l,x+w/2,h/2, z,material)
        wall(w,h,t,x,h/2,back,material)
        // Hinged central door; front wings retain real window apertures.
        let wing=(w-door)/2
        for side:Float in [-1,1] {
            let center=x+side*(door/2+wing/2)
            wall(wing,1.04,t,center,0.52,front,material)
            wall(wing,h-2.18,t,center,2.18+(h-2.18)/2,front,material)
            let pier:Float=0.42
            wall(pier,1.14,t,center-wing/2+pier/2,1.61,front,material)
            wall(pier,1.14,t,center+wing/2-pier/2,1.61,front,material)
            // Add visual lintels and wooden frames around the openings.
            wall(wing,0.11,0.34,center,1.06,front,"wood",collide:false)
            wall(wing,0.11,0.34,center,2.19,front,"wood",collide:false)
            wall(0.09,1.18,0.30,center,1.62,front,"wood",collide:false)
        }
        for side:Float in [-1,1] {wall(0.10,2.22,0.30,x+side*(door/2+0.015),1.18,front,"wood",collide:false)}
        let entry=WorldDoor(x:x,z:front,width:door);world.addChildNode(entry.node);doors.append(entry);scenery.append(entry.node)
        // Small over-door beam is above head height: no ground collision.
        wall(door,h-2.20,t,x,2.20+(h-2.20)/2,front,material,collide:false)
        if variant%5==0 {
            wall(w+0.45,0.20,l+0.45,x,h+0.10,z,"plaster",collide:false)
            for side:Float in [-1,1] {wall(w+0.3,0.35,0.17,x,h+0.35,z+side*l/2,"plaster",collide:false)}
        } else {
            place(roof(w:w,l:l,h:1.42),world,x,h,z)
            // Close the gable ends; the original roofs showed open triangular gaps.
            for side:Float in [-1,1] {
                let a=w/2
                let points=[SCNVector3(-a,0,0),SCNVector3(a,0,0),SCNVector3(0,1.42,0)]
                let normals=Array(repeating:SCNVector3(0,0,side),count:3)
                let indices:[Int32]=side>0 ? [0,1,2]:[0,2,1]
                let g=SCNGeometry(sources:[SCNGeometrySource(vertices:points),SCNGeometrySource(normals:normals),SCNGeometrySource(textureCoordinates:[CGPoint(x:0,y:0),CGPoint(x:3,y:0),CGPoint(x:1.5,y:1)])],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
                let m=RealArt.surface(material).copy() as! SCNMaterial;m.isDoubleSided=true;g.materials=[m]
                place(SCNNode(geometry:g),world,x,h,z+side*l/2)
            }
        }
        ground(CGFloat(w+0.6),1.6,x,front+0.78,0.065,"plaster",tile:2)
        for side:Float in [-1,1] {
            wall(0.16,2.45,0.16,x+side*(w/2-0.25),1.23,front+1.22,"wood",collide:false)
        }
        wall(w+0.6,0.14,1.55,x,2.48,front+0.70,"roof",collide:false)
        // Interior partition with a doorway and a few useful cover objects.
        if large {
            wall(0.17,2.7,l*0.56,x+0.7,1.35,back+l*0.28,"plaster")
        }
        // Furnish the rear half and keep a clear path from the door to loot.
        if large && variant%3==0 {
            furnish("furniture_sofa",fallback:"bed",x:x-w*0.29,z:back+1.13)
        } else {
            furnish(nil,fallback:"bed",x:x-w*0.29,z:back+1.18)
        }
        furnish(nil,fallback:"cabinet",x:x+w*0.30,z:back+0.38)
        if large && variant%2==0 {
            furnish("furniture_table",fallback:"table",x:x+w*0.26,z:z+0.30)
        }
        // Continuous skirting and a shallow threshold give interiors scale.
        wall(w-0.3,0.13,0.06,x,0.14,back+0.15,"wood",collide:false)
        for side:Float in [-1,1] {wall(0.06,0.13,l-0.3,x+side*(w/2-0.14),0.14,z,"wood",collide:false)}
        wall(door+0.10,0.05,0.38,x,0.08,front,"plaster",collide:false)
        rooms.append(Obstacle(center:P(x:x,z:z),half:P(x:w/2,z:l/2),height:h))
        if let jar=RealArt.prop("jar") {place(jar,world,x-w*0.40,0,front+1.0)}
        if variant%3==0,let fence=RealArt.prop("fence") {place(fence,world,x+w*0.55,0,front+2.5);obstacle(P(x:x+w*0.55,z:front+2.5),3.8,0.30,1.3)}
        // Window shutters, plaster plinth, shelves and covered doorway.
        for side:Float in [-1,1] {
            let xx=x+side*(door/2+wing/2)
            wall(wing+0.10,0.12,0.46,xx,0.98,front+0.06,"plaster",collide:false)
            for off:Float in [-0.24,0.24] {wall(0.19,0.95,0.07,xx+off,1.62,front+0.18,"wood",collide:false)}
            wall(0.38,1.10,0.30,x+side*(door/2+0.18),0.55,front,"plaster",collide:false)
        }
        wall(1.25,0.09,0.65,x-w*0.28,1.12,z-0.5,"wood",collide:false)
        finishArchitecture(batch,at:P(x:x,z:z),farSize:P(x:w,z:l),height:h)
        lootHouse(P(x:x-0.65,z:z+0.4),variant:variant)
    }
    func communalHouse(x:Float,z:Float) {
        let batch=architectureStart()
        ground(13,10,x,z,0.10,"plaster")
        wall(11,3.4,0.30,x,1.7,z-4,"brick")
        for side:Float in [-1,1] { wall(0.3,3.4,8,x+side*5.5,1.7,z,"brick") }
        for dx:Float in [-5,-2.5,2.5,5] { wall(0.30,3.4,0.30,x+dx,1.7,z+3.8,"wood") }
        place(roof(w:13,l:10,h:2.1),world,x,3.55,z)
        for dx:Float in [-4,4] { wall(2.0,1,0.75,x+dx,0.5,z-2,"wood") }
        rooms.append(Obstacle(center:P(x:x,z:z),half:P(x:5.5,z:4),height:3.5))
        finishArchitecture(batch,at:P(x:x,z:z),farSize:P(x:13,z:10),height:3.5)
    }
    func paddy(x:Float,z:Float) {
        ground(15,18,x,z,0.015,"earth",tile:3)
        for side:Float in [-1,1] {
            ground(16,0.85,x,z+side*9.2,0.045,"path")
            ground(0.85,18,x+side*7.8,z,0.045,"path")
        }
        // Crossed, tapered rice blades in a single mesh per field.
        var points=[SCNVector3](),indices=[Int32]()
        for row in 0..<14 { for col in 0..<12 {
            let xx=x-6.6+Float(col)*1.2+random(-0.12,0.12)
            let zz=z-8.2+Float(row)*1.23+random(-0.13,0.13)
            for i in 0..<5 {
                let a=Float(i)*1.256+random(-0.2,0.2),length=random(0.37,0.66)
                let base=Int32(points.count)
                points += [SCNVector3(xx-0.045*cos(a),0.025,zz-0.045*sin(a)),SCNVector3(xx+0.045*cos(a),0.025,zz+0.045*sin(a)),SCNVector3(xx+sin(a)*0.24,length,zz+cos(a)*0.24)]
                indices += [base,base+1,base+2]
            }
        }}
        let m=SCNMaterial();m.diffuse.contents=rgb(0.27,0.43,0.12);m.lightingModel = .lambert;m.isDoubleSided=true
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:points)],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)]);g.materials=[m]
        world.addChildNode(SCNNode(geometry:g))
    }
    func tree(x:Float,z:Float,bamboo:Bool) {
        let p=P(x:x,z:z)
        if let n=RealArt.prop(bamboo ? "bamboo":"tree") {
            let s=random(0.82,1.2);n.scale=SCNVector3(s,s,s);n.eulerAngles.y=random(0,6.28)
            place(n,world,x,0,z);obstacle(p,bamboo ? 0.75:0.52,bamboo ? 0.75:0.52,5);return
        }
        let count=bamboo ? 5:1
        for i in 0..<count {
            let dx=bamboo ? Float(i%3)*0.32-0.32:0,dz=bamboo ? Float(i/3)*0.36-0.18:0
            let h=random(4.3,7.4)
            let stem=SCNCylinder(radius:bamboo ? 0.07:0.24,height:CGFloat(h));stem.radialSegmentCount=12
            stem.materials=[RealArt.surface("wood",u:1,v:3)]
            place(SCNNode(geometry:stem),world,x+dx,h/2,z+dz)
            // Layered foliage; nonuniform leaves rather than single geometric cones.
            for j in 0..<(bamboo ? 2:6) {
                let angle=Float(j)*2.399
                let leaf=SCNSphere(radius:CGFloat(bamboo ? random(0.45,0.8):random(0.85,1.65)))
                leaf.segmentCount=10
                let c=j%3==0 ? rgb(0.24,0.40,0.15):rgb(0.18,0.33,0.13)
                leaf.materials=[solid(c)]
                let n=SCNNode(geometry:leaf)
                n.scale=SCNVector3(1,random(0.52,0.92),random(0.75,1.2))
                let radius:Float=bamboo ? 0.42:1.28
                place(n,world,x+dx+sin(angle)*radius,h-0.7+random(-0.5,1.0),z+dz+cos(angle)*radius)
            }
        }
        obstacle(p,bamboo ? 0.75:0.52,bamboo ? 0.75:0.52,5)
    }
    func grassPatch() {
        // Multiple batched clumps at ground level. Each patch is distance-culled.
        // Concentrate vegetation along the five villages, not in buildings or roads.
        let centers:[P]=[P(x:0,z:0),P(x:-180,z:-145),P(x:160,z:-170),P(x:160,z:170),P(x:-175,z:170)]
        let mats=[rgb(0.29,0.43,0.13),rgb(0.40,0.50,0.17),rgb(0.21,0.36,0.12)].map{c -> SCNMaterial in
            let m=SCNMaterial();m.lightingModel = .lambert;m.diffuse.contents=c;m.isDoubleSided=true;return m
        }
        for center in centers {
            for dz in -2...2 {for dx in -2...2 {
                let origin=center+P(x:Float(dx*26),z:Float(dz*26))
                var verts=[SCNVector3]();var normals=[SCNVector3]();var idx=[[Int32]](repeating:[],count:3)
                for k in 0..<430 {
                    let p=origin+P(x:random(-13,13),z:random(-13,13))
                    if abs(p.x-64)<10 || blocked(p,0.2) || rooms.contains(where:{$0.contains(p,0.5)}) {continue}
                    let roads=[abs(p.x+175),abs(p.x+3),abs(p.x-160),abs(p.z+145),abs(p.z-7),abs(p.z-170)]
                    if (roads.min() ?? 0)<4.8 {continue}
                    let baseY=WorldHeight.at(p)
                    for j in 0..<4 {
                        let angle=random(0,6.283),h=random(0.18,0.57),w=random(0.022,0.052)
                        let x=p.x-origin.x,z=p.z-origin.z
                        let start=Int32(verts.count)
                        verts += [SCNVector3(x-w*cos(angle),baseY,z-w*sin(angle)),
                                  SCNVector3(x+w*cos(angle),baseY,z+w*sin(angle)),
                                  SCNVector3(x+sin(angle)*h*0.32,baseY+h,z+cos(angle)*h*0.32)]
                        normals += [SCNVector3(0,1,0),SCNVector3(0,1,0),SCNVector3(0,1,0)]
                        idx[(k+j)%3] += [start,start+1,start+2]
                    }
                }
                guard !verts.isEmpty else{continue}
                let elements=idx.map{SCNGeometryElement(indices:$0,primitiveType:.triangles)}
                let g=SCNGeometry(sources:[SCNGeometrySource(vertices:verts),SCNGeometrySource(normals:normals)],elements:elements)
                g.materials=mats;let n=SCNNode(geometry:g);n.position=SCNVector3(origin.x,0,origin.z);n.castsShadow=false
                world.addChildNode(n);scenery.append(n)
            }}
        }
    }
    func sign(text:String,x:Float,z:Float,w:Float) {
        for side:Float in [-1,1] { wall(0.09,2.0,0.09,x+side*w*0.35,1,z,"wood",collide:false) }
        let size=CGSize(width:1024,height:180)
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let image=UIGraphicsImageRenderer(size:size,format:format).image{ctx in
            rgb(0.09,0.26,0.36).setFill();ctx.fill(CGRect(origin:.zero,size:size))
            UIColor.white.setStroke();let edge=UIBezierPath(roundedRect:CGRect(x:10,y:10,width:1004,height:160),cornerRadius:4);edge.lineWidth=5;edge.stroke()
            let a=NSAttributedString(string:text,attributes:[.font:UIFont.boldSystemFont(ofSize:65),.foregroundColor:UIColor.white])
            let s=a.size();a.draw(at:CGPoint(x:(1024-s.width)/2,y:(180-s.height)/2))
        }
        let plane=SCNPlane(width:CGFloat(w),height:CGFloat(w)*0.22)
        let m=SCNMaterial();m.diffuse.contents=image;m.lightingModel = .constant;m.isDoubleSided=true
        plane.materials=[m];place(SCNNode(geometry:plane),world,x,2.15,z)
    }
    func market(x:Float,z:Float) {
        let batch=architectureStart()
        ground(17,10,x,z,0.06,"plaster",tile:2)
        for i in 0..<4 {
            let xx=x+Float(i-2)*3.8
            let color=i%2==0 ? rgb(0.48,0.16,0.13):rgb(0.16,0.34,0.42)
            place(block(3.35,0.09,2.6,color),world,xx,2.65,z)
            for dx:Float in [-1.4,1.4] { for dz:Float in [-1.05,1.05] {
                wall(0.12,2.6,0.12,xx+dx,1.3,z+dz,"wood",collide:false)
            }}
            wall(2.7,0.87,1.14,xx,0.435,z,"wood")
        }
        finishArchitecture(batch,at:P(x:x,z:z))
    }
}
