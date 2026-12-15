import UIKit
import SceneKit
import simd

extension Battle {
    func ground(_ w:CGFloat,_ l:CGFloat,_ x:Float,_ z:Float,_ y:Float,_ material:String,tile:CGFloat=3) {
        let plane=SCNPlane(width:w,height:l)
        plane.materials=[RealArt.surface(material,u:w/tile,v:l/tile)]
        let node=SCNNode(geometry:plane); node.eulerAngles.x = -.pi/2
        place(node,world,x,y,z)
    }
    func wall(_ w:Float,_ h:Float,_ d:Float,_ x:Float,_ y:Float,_ z:Float,_ material:String,collide:Bool=true) {
        place(RealArt.box(CGFloat(w),CGFloat(h),CGFloat(d),material),world,x,y,z)
        if collide { obstacle(P(x:x,z:z),w,d,h) }
    }
    func makeMap() {
        ground(340,340,0,0,-0.035,"grass",tile:2.4)
        ground(320,7,0,7,0.012,"road",tile:4)
        ground(7,320,-3,0,0.018,"road",tile:4)
        for z:Float in [-104,-48,65,119] { ground(235,4,-26,z,0.024,"earth",tile:3) }
        for x:Float in [-104,-55,38,109] { ground(4,300,x,0,0.022,"earth",tile:3) }
        ground(320,1.2,0,11.1,0.027,"earth")
        ground(320,1.2,0,2.9,0.027,"earth")
        for x in stride(from:-150,through:150,by:9) where abs(x+3)>7 {
            place(block(3,0.006,0.09,rgb(0.74,0.72,0.60)),world,Float(x),0.035,7)
        }
        // Red River-style channel, banks and two crossings.
        let water=SCNPlane(width:13,height:320)
        let wm=SCNMaterial(); wm.lightingModel = .lambert
        wm.diffuse.contents=rgb(0.16,0.32,0.29)
        water.materials=[wm]; let river=SCNNode(geometry:water); river.eulerAngles.x = -.pi/2
        place(river,world,64,0.045,0)
        ground(2.4,320,56.4,0,0.052,"earth")
        ground(2.4,320,71.6,0,0.052,"earth")
        let riverSegments:[(Float,Float)]=[(-106,108),(-24,32),(49,70),(126,68)]
        for (z,l) in riverSegments {
            obstacle(P(x:64,z:z),13,l,0.2)
        }
        for z:Float in [-48,7,88] {
            ground(18,7,64,z,0.12,"plaster",tile:2)
            for edge:Float in [-3.3,3.3] {
                wall(18,0.72,0.17,64,0.48,z+edge,"plaster")
                for x:Float in [55.5,60,64,68,72.5] { wall(0.22,1.08,0.22,x,0.54,z+edge,"plaster",collide:false) }
            }
        }
        // Houses follow roads, each with its own accessible ground floor.
        let rows:[Float]=[-137,-119,-83,-62,-34,-15,29,49,87,105,139]
        for (i,z) in rows.enumerated() {
            for (j,x) in ([-39,-20,17,35,93,126] as [Float]).enumerated() {
                if (i+j)%4==0 || (abs(z-7)<25 && abs(x)<40) {continue}
                if x==35 && z == -34 { continue }
                house(x:Float(x),z:z,large:(i+j)%3==0,variant:i*7+j)
            }
        }
        house(x:-16,z:23,large:true,variant:4)
        house(x:14,z:22,large:false,variant:5)
        house(x:28,z:-15,large:true,variant:9)
        communalHouse(x:-81,z:30)
        market(x:25,z:-28)
        sign(text:"LÀNG VIỆT • ĐỒNG BẰNG",x:-3,z:13,w:5.2)
        sign(text:"CHỢ QUÊ",x:25,z:-23,w:3.5)
        sign(text:"ĐÌNH LÀNG",x:-81,z:39,w:4.4)
        sign(text:"CẦU SÔNG HỒNG",x:53,z:12,w:4.5)
        for x:Float in [-145,-124,-81,-64,82,145] {
            for z:Float in [-137,-87,-35,52,102,140] {
                if !blocked(P(x:x,z:z),9) && abs(x-64)>12 {
                    paddy(x:x,z:z)
                }
            }
        }
        for _ in 0..<55 {
            let p=P(x:random(-151,151),z:random(-151,151))
            if abs(p.x+3)<6 || abs(p.z-7)<6 || abs(p.x-64)<10 || blocked(p,2) || (p-player.p).length<9 {continue}
            tree(x:p.x,z:p.z,bamboo:Int.random(in:0...4)==0)
        }
        for _ in 0..<75 {
            let p=P(x:random(-151,151),z:random(-151,151))
            if blocked(p,1.1) || abs(p.x+3)<5 || abs(p.z-7)<5 || abs(p.x-64)<8 {continue}
            let width=random(0.6,2)
            if Bool.random() {
                wall(width,1.05,0.38,p.x,0.52,p.z,"brick")
                wall(width+0.08,0.10,0.46,p.x,1.10,p.z,"plaster",collide:false)
            } else {
                wall(width,0.78,0.68,p.x,0.39,p.z,"wood")
            }
        }
        decorateVillage()
        grassPatch()
        // Soft distant ridgelines with varied silhouettes.
        for i in 0..<20 {
            let a=Float(i)*2*Float.pi/20
            let mountain=SCNSphere(radius:CGFloat(random(23,49))); mountain.segmentCount=16
            mountain.materials=[solid(rgb(0.24,0.34,0.28))]
            let n=SCNNode(geometry:mountain); n.scale=SCNVector3(1.4,random(0.55,1.15),0.8)
            place(n,world,sin(a)*199,0,cos(a)*199)
        }
        // Keep each material's UV scale; avoid one giant flattened mesh.
        // Static ground and architecture are culled by SceneKit.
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
        let w:Float=large ? 8.6 : 6.5,l:Float=large ? 7.2 : 5.8,h:Float=large ? 3.7 : 3.1
        let material=variant%4==0 ? "brick" : "plaster"
        let front=z+l/2,back=z-l/2,t:Float=0.23,door:Float=1.45
        ground(CGFloat(w),CGFloat(l),x,z,0.075,"plaster",tile:2)
        wall(t,h,l,x-w/2,h/2, z,material)
        wall(t,h,l,x+w/2,h/2, z,material)
        wall(w,h,t,x,h/2,back,material)
        // Open central doorway; front wings have real window apertures.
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
        // Small over-door beam is above head height: no ground collision.
        wall(door,h-2.20,t,x,2.20+(h-2.20)/2,front,material,collide:false)
        place(roof(w:w,l:l,h:1.42),world,x,h,z)
        wall(0.15,0.15,l+0.85,x,h+1.43,z,"roof",collide:false)
        ground(CGFloat(w+0.6),1.6,x,front+0.78,0.065,"plaster",tile:2)
        for side:Float in [-1,1] {
            wall(0.16,2.45,0.16,x+side*(w/2-0.25),1.23,front+1.22,"wood",collide:false)
        }
        wall(w+0.6,0.14,1.55,x,2.48,front+0.70,"roof",collide:false)
        // Interior partition with a doorway and a few useful cover objects.
        if large {
            wall(0.17,2.7,l*0.56,x+0.7,1.35,back+l*0.28,"plaster")
        }
        wall(1.0,0.75,0.72,x-w*0.30,0.375,back+0.7,"wood")
        wall(0.66,1.58,0.48,x+w*0.30,0.79,back+0.4,"wood")
        rooms.append(Obstacle(center:P(x:x,z:z),half:P(x:w/2,z:l/2),height:h))
        if let jar=RealArt.prop("jar") {place(jar,world,x-w*0.40,0,front+1.0)}
        if variant%3==0,let fence=RealArt.prop("fence") {place(fence,world,x+w*0.55,0,front+2.5);obstacle(P(x:x+w*0.55,z:front+2.5),3.8,0.30,1.3)}
        lootHouse(P(x:x-0.65,z:z+0.4),variant:variant)
    }
    func communalHouse(x:Float,z:Float) {
        ground(13,10,x,z,0.10,"plaster")
        wall(11,3.4,0.30,x,1.7,z-4,"brick")
        for side:Float in [-1,1] { wall(0.3,3.4,8,x+side*5.5,1.7,z,"brick") }
        for dx:Float in [-5,-2.5,2.5,5] { wall(0.30,3.4,0.30,x+dx,1.7,z+3.8,"wood") }
        place(roof(w:13,l:10,h:2.1),world,x,3.55,z)
        for dx:Float in [-4,4] { wall(2.0,1,0.75,x+dx,0.5,z-2,"wood") }
        rooms.append(Obstacle(center:P(x:x,z:z),half:P(x:5.5,z:4),height:3.5))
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
        var verts=[SCNVector3](),idx=[Int32]()
        for _ in 0..<8000 {
            let p=P(x:random(-151,151),z:random(-151,151))
            if blocked(p,0.2)||abs(p.x+3)<5||abs(p.z-7)<5||abs(p.x-64)<8 {continue}
            let h=random(0.12,0.45),a=random(0,6.28),w:Float=0.035
            let b=Int32(verts.count)
            verts += [vec(P(x:p.x-w*cos(a),z:p.z-w*sin(a))),vec(P(x:p.x+w*cos(a),z:p.z+w*sin(a))),vec(P(x:p.x+sin(a)*0.07,z:p.z+cos(a)*0.07),h)]
            idx += [b,b+1,b+2]
        }
        let m=SCNMaterial();m.lightingModel = .lambert;m.diffuse.contents=rgb(0.23,0.36,0.13);m.isDoubleSided=true
        let g=SCNGeometry(sources:[SCNGeometrySource(vertices:verts)],elements:[SCNGeometryElement(indices:idx,primitiveType:.triangles)])
        g.materials=[m];world.addChildNode(SCNNode(geometry:g))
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
    }
}
