import UIKit
import SceneKit
import simd

extension Battle {
    func ground(_ w:CGFloat,_ l:CGFloat,_ x:Float,_ z:Float,_ y:Float,_ c:UIColor) {
        place(block(w,0.04,l,c),world,x,y,z)
    }
    func makeMap() {
        ground(180,180,0,0,-0.04,rgb(0.38,0.49,0.23))
        // A village crossroad, concrete side lanes, river and bridge.
        ground(155,6,0,7,0.005,rgb(0.48,0.47,0.42)); ground(5.5,155,-3,0,0.008,rgb(0.51,0.49,0.43))
        ground(4.0,40,28,-17,0.009,rgb(0.48,0.46,0.39)); ground(45,3.7,20,-22,0.01,rgb(0.49,0.47,0.39))
        ground(35,3.4,-27,38,0.01,rgb(0.56,0.49,0.37)); ground(3.5,45,-37,15,0.01,rgb(0.55,0.48,0.35))
        for x in stride(from:-72,through:72,by:7) { if abs(x+3)>5 { ground(2.7,0.085,Float(x),7,0.035,rgb(0.77,0.70,0.51)) } }
        for z in stride(from:-70,through:70,by:7) { if abs(z-7)>6 { ground(0.085,2.7,-3,Float(z),0.038,rgb(0.77,0.70,0.51)) } }
        ground(13,160,64,0,0.018,rgb(0.22,0.43,0.42)); ground(1.5,160,56.8,0,0.025,rgb(0.59,0.53,0.34)); ground(1.5,160,71.2,0,0.025,rgb(0.59,0.53,0.34))
        for _ in 0..<60 { let n=block(CGFloat(random(0.5,2.0)),0.012,0.05,rgb(0.34,0.58,0.52)); place(n,world,random(58,70),0.05,random(-75,75)) }
        // Non-crossable river segments; leave the bridge accessible.
        obstacle(P(x:64,z:-35.5),13,77,0.2); obstacle(P(x:64,z:44.5),13,69,0.2)
        ground(18,6,64,7,0.085,rgb(0.55,0.53,0.45))
        for z:Float in [4,10] { place(block(17,0.28,0.17,rgb(0.71,0.69,0.60)),world,64,0.70,z); obstacle(P(x:64,z:z),17,0.19,0.7); for x:Float in [57,61,65,69,72] { place(block(0.2,0.75,0.2,rgb(0.71,0.69,0.60)),world,x,0.38,z) } }
        // Rice paddies in the west and the southern outskirts.
        for (x,z) in [(-58,-51),(-40,-51),(-58,-30),(-40,-30),(-58,57),(-40,57),(19,57),(39,57)] { paddy(x:Float(x),z:Float(z)) }
        let houseSpots:[(Float,Float,Bool)]=[(-22,-35,true),(-22,-19,false),(12,-39,false),(41,-39,true),(10,-13,true),(42,-14,false),(-20,-4,false),(-19,22,true),(12,21,false),(30,22,true),(46,22,false),(-48,15,false),(-48,-3,true),(22,40,false),(43,39,true),(-20,51,false),(10,-59,true),(32,-60,false),(49,-56,false)]
        for (i,s) in houseSpots.enumerated() { house(x:s.0,z:s.1,large:s.2,variant:i) }
        communalHouse(x:-42,z:26)
        sign(text:"LÀNG VIỆT",x:-3,z:12,w:4.4)
        sign(text:"CHỢ QUÊ",x:19,z:-22,w:3.0)
        sign(text:"ĐÌNH LÀNG",x:-42,z:31,w:4)
        sign(text:"CẦU SÔNG",x:53,z:10,w:3.3)
        market(x:24,z:-29)
        // Brick walls, roadside concrete barriers and hay stacks provide cover.
        for (x,z,w,l) in [(-29,-23,7,0.4),(-12,-35,0.4,10),(20,-40,0.4,9),(45,-25,9,0.4),(-14,27,6,0.4),(21,27,7,0.4),(43,30,0.4,7),(-56,23,7,0.4),(-45,34,8,0.4),(34,47,8,0.4),(-29,49,0.4,7)] { let xx=Float(x),zz=Float(z),ww=Float(w),ll=Float(l); place(block(CGFloat(ww),1.16,CGFloat(ll),rgb(0.66,0.39,0.28)),world,xx,0.58,zz); place(block(CGFloat(ww)+0.09,0.12,CGFloat(ll)+0.09,rgb(0.73,0.65,0.51)),world,xx,1.20,zz); obstacle(P(x:xx,z:zz),ww,ll,1.26) }
        for (x,z) in [(5,5),(7,11),(-10,5),(-24,10),(34,5),(35,10),(2,-29),(1,47),(-25,38),(48,11)] { let xx=Float(x),zz=Float(z); place(block(1.75,1.08,0.90,rgb(0.58,0.58,0.52),chamfer:0.1),world,xx,0.54,zz); obstacle(P(x:xx,z:zz),1.75,0.90,1.08) }
        for (x,z) in [(-48,-39),(-49,48),(24,51),(33,51),(-31,-60)] { let xx=Float(x),zz=Float(z); place(block(1.7,1.5,1.5,rgb(0.70,0.57,0.23),chamfer:0.2),world,xx,0.75,zz); obstacle(P(x:xx,z:zz),1.7,1.5,1.5) }
        for _ in 0..<62 {
            let p=P(x:random(-74,53),z:random(-73,73)); if abs(p.x+3)<5 || abs(p.z-7)<5 || blocked(p,1.5) || (p-player.p).length<7 { continue }
            if p.x < -30 && (p.z < -20 || p.z > 45) { continue }; if p.z>49 && p.x>10 { continue }
            tree(x:p.x,z:p.z,bamboo:Int.random(in:0...4)==0)
        }
        // Distant mountains beyond the playable arena.
        for i in 0..<15 { let a=Float(i)*2*Float.pi/15; let cone=SCNCone(topRadius:0,bottomRadius:CGFloat(random(18,32)),height:CGFloat(random(13,29))); cone.radialSegmentCount=5; cone.materials=[solid(rgb(0.29,0.42,0.36))]; place(SCNNode(geometry:cone),world,sin(a)*107,5,cos(a)*107) }
        // Flatten only static scenery to reduce draw calls; obstacles remain data.
        let staticWorld=world.flattenedClone(); world.childNodes.forEach{$0.removeFromParentNode()}; world.addChildNode(staticWorld)
    }
    func roof(w:Float,l:Float,h:Float,color:UIColor)->SCNNode {
        // Gabled roof: two slopes with overhang and closed triangular gables.
        let rise:Float=h; let half=w/2+0.33; let depth=l/2+0.32
        let vertices:[SCNVector3]=[SCNVector3(-half,0,-depth),SCNVector3(0,rise,-depth),SCNVector3(half,0,-depth),SCNVector3(-half,0,depth),SCNVector3(0,rise,depth),SCNVector3(half,0,depth)]
        let ids:[Int32]=[0,3,4,0,4,1,1,4,5,1,5,2,0,1,2,3,5,4,0,2,5,0,5,3]
        var points=[SCNVector3](); var normals=[SCNVector3]()
        for i in stride(from:0,to:ids.count,by:3) {
            let a=vertices[Int(ids[i])],b=vertices[Int(ids[i+1])],c=vertices[Int(ids[i+2])]
            let u=SIMD3<Float>(b.x-a.x,b.y-a.y,b.z-a.z),v=SIMD3<Float>(c.x-a.x,c.y-a.y,c.z-a.z)
            let n=simd_normalize(simd_cross(u,v)); let normal=SCNVector3(n.x,n.y,n.z)
            points.append(contentsOf:[a,b,c]); normals.append(contentsOf:[normal,normal,normal])
        }
        let source=SCNGeometrySource(vertices:points); let normalSource=SCNGeometrySource(normals:normals)
        let el=SCNGeometryElement(indices:points.indices.map{Int32($0)},primitiveType:.triangles)
        let geo=SCNGeometry(sources:[source,normalSource],elements:[el]); let mat=SCNMaterial(); mat.diffuse.contents=color; mat.lightingModel = .lambert; mat.isDoubleSided=true; geo.materials=[mat]; return SCNNode(geometry:geo)
    }
    func house(x:Float,z:Float,large:Bool,variant:Int) {
        let w:Float=large ? 8.2 : 6.3; let l:Float=large ? 6.6 : 5.2; let h:Float=large ? 3.7 : 2.8
        let colors=[rgb(0.79,0.69,0.43),rgb(0.76,0.72,0.57),rgb(0.65,0.71,0.61),rgb(0.77,0.58,0.38)]
        let parent=SCNNode(); place(parent,world,x,0,z)
        place(block(CGFloat(w+0.4),0.25,CGFloat(l+0.4),rgb(0.51,0.48,0.40)),parent,0,0.125,0)
        place(block(CGFloat(w),CGFloat(h),CGFloat(l),colors[variant%4]),parent,0,h/2+0.22,0)
        place(roof(w:w,l:l,h:1.35,color:rgb(0.59,0.23,0.15)),parent,0,h+0.18,0)
        place(block(0.18,0.18,CGFloat(l+0.7),rgb(0.48,0.19,0.14)),parent,0,h+1.55,0)
        let wood=rgb(0.22,0.23,0.17)
        place(block(1.05,2.04,0.10,wood),parent,0,1.2,l/2+0.055)
        for wx in [-w*0.30,w*0.30] {
            place(block(1.05,0.92,0.11,rgb(0.25,0.36,0.37)),parent,wx,1.78,l/2+0.06)
            place(block(0.075,0.92,0.15,wood),parent,wx,1.78,l/2+0.08)
            place(block(1.14,0.075,0.17,wood),parent,wx,1.78,l/2+0.08)
        }
        if large { for wx in [-w*0.27,w*0.27] { place(block(0.80,0.53,0.10,rgb(0.27,0.37,0.38)),parent,wx,3.05,l/2+0.06) } }
        for side:Float in [-1,1] { place(block(0.10,0.9,1.1,rgb(0.24,0.33,0.31)),parent,side*(w/2+0.04),1.75,0) }
        place(block(CGFloat(w*0.65),0.15,1.5,rgb(0.55,0.36,0.27)),parent,0,0.18,l/2+0.55)
        place(block(CGFloat(w*0.7),0.13,1.6,rgb(0.36,0.41,0.34)),parent,0,2.6,l/2+0.6)
        for px in [-w*0.31,w*0.31] { place(block(0.14,2.48,0.14,rgb(0.44,0.37,0.28)),parent,px,1.25,l/2+1.25) }
        obstacle(P(x:x,z:z),w+0.15,l+0.2,h+1.3)
    }
    func communalHouse(x:Float,z:Float) {
        let n=SCNNode(); place(n,world,x,0,z)
        place(block(11,0.42,8,rgb(0.58,0.56,0.48)),n,0,0.21,0)
        place(block(9,3.1,5.4,rgb(0.72,0.58,0.36)),n,0,1.9,-0.45)
        place(roof(w:11,l:8,h:1.6,color:rgb(0.55,0.19,0.12)),n,0,3.65,0)
        place(block(6,0.2,0.32,rgb(0.63,0.27,0.15)),n,0,5.35,0)
        for px:Float in [-4,-1.35,1.35,4] { place(block(0.3,3.15,0.3,rgb(0.40,0.19,0.12)),n,px,1.95,3.4) }
        for px:Float in [-2.8,0,2.8] { place(block(1.65,2.2,0.13,rgb(0.26,0.19,0.13)),n,px,1.5,2.31) }
        obstacle(P(x:x,z:z-0.45),9,5.4,4.5)
    }
    func paddy(x:Float,z:Float) {
        ground(16,17,x,z,0.009,rgb(0.38,0.49,0.32)); ground(15,16,x,z,0.014,rgb(0.36,0.49,0.36))
        for i in 0..<8 { let xx=x-6.5+Float(i)*1.8; ground(0.65,15.5,xx,z,0.045,i%2==0 ? rgb(0.53,0.64,0.24) : rgb(0.47,0.61,0.18)); for j in 0..<6 { let tuft=SCNCone(topRadius:0,bottomRadius:0.27,height:0.38); tuft.radialSegmentCount=4; tuft.materials=[solid(rgb(0.54,0.67,0.24))]; place(SCNNode(geometry:tuft),world,xx,0.20,z-6.8+Float(j)*2.6) } }
        for dz:Float in [-8.3,8.3] { ground(16,0.7,x,z+dz,0.07,rgb(0.56,0.48,0.30)) }; for dx:Float in [-7.7,7.7] { ground(0.7,17,x+dx,z,0.07,rgb(0.56,0.48,0.30)) }
    }
    func tree(x:Float,z:Float,bamboo:Bool) {
        let p=P(x:x,z:z)
        if bamboo { for i in 0..<5 { let dx=Float(i%3)*0.32-0.32,dz=Float(i/3)*0.36-0.18; let h=random(4,6); let stem=SCNCylinder(radius:0.075,height:CGFloat(h)); stem.radialSegmentCount=6; stem.materials=[solid(rgb(0.36,0.45,0.19))]; place(SCNNode(geometry:stem),world,x+dx,h/2,z+dz); let leaf=SCNSphere(radius:0.77); leaf.segmentCount=7; leaf.materials=[solid(rgb(0.25,0.43,0.20))]; let n=SCNNode(geometry:leaf); n.scale=SCNVector3(0.7,1.5,0.8); place(n,world,x+dx,h-0.2,z+dz) }; obstacle(p,0.75,0.75,5)
        } else { let h=random(3,5); let trunk=SCNCylinder(radius:0.28,height:CGFloat(h)); trunk.radialSegmentCount=7; trunk.materials=[solid(rgb(0.37,0.29,0.19))]; place(SCNNode(geometry:trunk),world,x,h/2,z); for i in 0..<4 { let a=Float(i)*1.57; let leaf=SCNSphere(radius:CGFloat(random(1.35,1.9))); leaf.segmentCount=8; leaf.materials=[solid(i%2==0 ? rgb(0.25,0.41,0.19) : rgb(0.32,0.48,0.19))]; let n=SCNNode(geometry:leaf); n.scale=SCNVector3(1,0.8,1); place(n,world,x+sin(a)*0.9,h+0.3+random(-0.3,0.5),z+cos(a)*0.9) }; obstacle(p,0.65,0.65,h) }
    }
    func sign(text:String,x:Float,z:Float,w:Float) {
        let blue=rgb(0.09,0.29,0.42); let post=rgb(0.47,0.47,0.43)
        for dx in [-w*0.35,w*0.35] { place(block(0.10,2,0.10,post),world,x+dx,1,z) }
        let size=CGSize(width:640,height:140); let image=UIGraphicsImageRenderer(size:size).image{ctx in
            blue.setFill(); ctx.fill(CGRect(origin:.zero,size:size)); UIColor.white.setStroke(); let path=UIBezierPath(roundedRect:CGRect(x:10,y:10,width:620,height:120),cornerRadius:6); path.lineWidth=5; path.stroke()
            let attr:[NSAttributedString.Key:Any]=[.font:UIFont.boldSystemFont(ofSize:52),.foregroundColor:UIColor.white]; let a=NSAttributedString(string:text,attributes:attr); let s=a.size(); a.draw(at:CGPoint(x:(640-s.width)/2,y:(140-s.height)/2))
        }
        let plane=SCNPlane(width:CGFloat(w),height:0.87); let m=SCNMaterial(); m.diffuse.contents=image; m.lightingModel = .constant; m.isDoubleSided=true; plane.materials=[m]; place(SCNNode(geometry:plane),world,x,2.15,z)
    }
    func market(x:Float,z:Float) {
        for i in 0..<3 { let xx=x+Float(i-1)*3.5; let cloth=i%2==0 ? rgb(0.73,0.23,0.18) : rgb(0.23,0.44,0.55)
            place(block(2.7,0.13,2.2,cloth),world,xx,2.55,z)
            for dx:Float in [-1.12,1.12] { for dz:Float in [-0.92,0.92] { place(block(0.10,2.45,0.10,rgb(0.39,0.30,0.20)),world,xx+dx,1.25,z+dz) } }
            place(block(2.4,0.9,1.05,rgb(0.51,0.35,0.20)),world,xx,0.45,z); obstacle(P(x:xx,z:z),2.4,1.05,0.9)
            for j in 0..<4 { let fruit=SCNSphere(radius:0.13); fruit.segmentCount=7; fruit.materials=[solid(j%2==0 ? rgb(0.33,0.55,0.17) : rgb(0.80,0.48,0.15))]; place(SCNNode(geometry:fruit),world,xx+Float(j)*0.30-0.5,1.03,z) }
        }
    }
}
