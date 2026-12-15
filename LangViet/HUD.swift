import UIKit

final class BattleHUD: UIView {
    var movement=P.zero; var firing=false; var sprinting=false; var aiming=false
    var onLook:((CGFloat,CGFloat)->Void)?; var onReload:(()->Void)?; var onWeapon:(()->Void)?; var onHeal:(()->Void)?; var onRestart:(()->Void)?;var onPickup:(()->Void)?
    private var touchesByID=[ObjectIdentifier:String](); private var lastLook=[ObjectIdentifier:CGPoint]()
    private var joyCenter=CGPoint.zero; private var joyPosition=CGPoint.zero
    private var fireRect=CGRect.zero,aimRect=CGRect.zero,sprintRect=CGRect.zero,reloadRect=CGRect.zero,weaponRect=CGRect.zero,healRect=CGRect.zero,restartRect=CGRect.zero
    private var lootRect=CGRect.zero;private var inventoryRect=CGRect.zero
    private var statusRect=CGRect.zero; private var healthRect=CGRect.zero; private var radarRect=CGRect.zero; private var messageRect=CGRect.zero
    private var game:Battle?; private var outcome:String?; private var frameCounter=0
    private let red=UIColor(red:0.97,green:0.24,blue:0.30,alpha:1); private let gold=UIColor(red:1,green:0.81,blue:0.36,alpha:1); private let blue=UIColor(red:0.29,green:0.78,blue:1,alpha:1)
    override init(frame:CGRect) { super.init(frame:frame); isOpaque=false; backgroundColor = .clear; isMultipleTouchEnabled=true; contentMode = .redraw }
    required init?(coder:NSCoder) { fatalError() }
    func clearInputs() { touchesByID.removeAll(); lastLook.removeAll(); movement = .zero; joyPosition=joyCenter; firing=false; sprinting=false; aiming=false }
    func hideResult() { outcome=nil }
    func releaseGame() { game=nil; outcome=nil; clearInputs(); setNeedsDisplay() }
    func refresh(_ g:Battle) { game=g; outcome=g.result; frameCounter+=1; setNeedsDisplay() }
    override func layoutSubviews() {
        super.layoutSubviews(); let safe=safeAreaInsets; let w=bounds.width,h=bounds.height; let left=max(12,safe.left+8),right=max(12,safe.right+8),top=max(8,safe.top+4),bottom=max(12,safe.bottom+5)
        let scale:CGFloat=clampCG(h/390,0.78,1.18)
        joyCenter=CGPoint(x:left+72*scale,y:h-bottom-71*scale); if movement.length==0 { joyPosition=joyCenter }
        let r:CGFloat=31*scale
        fireRect=CGRect(x:w-right-2*r-5,y:h-bottom-2*r-45*scale,width:2*r,height:2*r)
        aimRect=CGRect(x:fireRect.minX-11*scale-48*scale,y:fireRect.minY-22*scale,width:48*scale,height:48*scale)
        sprintRect=CGRect(x:joyCenter.x+58*scale,y:joyCenter.y-56*scale,width:49*scale,height:49*scale)
        reloadRect=CGRect(x:w-right-106*scale,y:h-bottom-37*scale,width:48*scale,height:34*scale)
        healRect=CGRect(x:reloadRect.minX-56*scale,y:reloadRect.minY,width:48*scale,height:34*scale)
        weaponRect=CGRect(x:w/2-81*scale,y:h-bottom-39*scale,width:162*scale,height:37*scale)
        healthRect=CGRect(x:w/2-80*scale,y:weaponRect.minY-16*scale,width:160*scale,height:8*scale)
        lootRect=CGRect(x:w/2-115*scale,y:healthRect.minY-48*scale,width:230*scale,height:36*scale)
        inventoryRect=CGRect(x:w/2-135*scale,y:weaponRect.maxY+2,width:270*scale,height:14*scale)
        statusRect=CGRect(x:left,y:top,width:175*scale,height:48*scale)
        radarRect=CGRect(x:w-right-100*scale,y:top,width:100*scale,height:100*scale)
        messageRect=CGRect(x:w/2-135,y:top+35,width:270,height:30)
        restartRect=CGRect(x:w/2-95,y:h/2+49,width:190,height:45)
    }
    func clampCG(_ v:CGFloat,_ lo:CGFloat,_ hi:CGFloat)->CGFloat { min(hi,max(lo,v)) }
    func text(_ s:String,_ rect:CGRect,size:CGFloat,color:UIColor = .white,weight:UIFont.Weight = .semibold,align:NSTextAlignment = .center) {
        let p=NSMutableParagraphStyle(); p.alignment=align; let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,.paragraphStyle:p]; let a=NSAttributedString(string:s,attributes:attrs); a.draw(in:CGRect(x:rect.minX,y:rect.midY-a.size().height/2,width:rect.width,height:a.size().height+2))
    }
    func panel(_ r:CGRect,_ color:UIColor = UIColor.black.withAlphaComponent(0.55),_ edge:UIColor = UIColor.white.withAlphaComponent(0.18),radius:CGFloat=8) {
        let p=UIBezierPath(roundedRect:r,cornerRadius:radius); color.setFill(); p.fill(); edge.setStroke(); p.lineWidth=1; p.stroke()
    }
    func line(_ a:CGPoint,_ b:CGPoint,_ c:UIColor,_ width:CGFloat=1.5) { let p=UIBezierPath(); p.move(to:a); p.addLine(to:b); c.setStroke(); p.lineWidth=width; p.lineCapStyle = .round; p.stroke() }
    func dot(_ p:CGPoint,_ r:CGFloat,_ c:UIColor) { c.setFill(); UIBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)).fill() }
    func control(_ rect:CGRect,_ label:String,_ active:Bool=false,_ color:UIColor = .white) { panel(rect,active ? color.withAlphaComponent(0.4) : UIColor.black.withAlphaComponent(0.46),color.withAlphaComponent(active ? 0.95 : 0.48),radius:min(rect.width,rect.height)/2); text(label,rect,size:rect.width>55 ? 13 : 10,color:color,weight:.heavy) }
    override func draw(_ rect:CGRect) {
        guard let g=game,let ctx=UIGraphicsGetCurrentContext() else{return}; let w=bounds.width,h=bounds.height,c=CGPoint(x:w/2,y:h/2)
        if g.hurtFlash>0 { red.withAlphaComponent(CGFloat(g.hurtFlash)*0.75).setStroke(); let p=UIBezierPath(rect:bounds.insetBy(dx:3,dy:3)); p.lineWidth=14; p.stroke() }
        panel(statusRect); text("SỐNG \(g.aliveCount)  •  HẠ \(g.kills)",statusRect.insetBy(dx:7,dy:5).offsetBy(dx:0,dy:-9),size:12,color:.white,weight:.heavy)
        text("Bo \(g.zoneStage+1)  |  \(g.zoneCountdown)s",statusRect.offsetBy(dx:0,dy:10),size:10,color:g.outside ? red : blue,weight:.bold)
        let bearing=Int((g.yaw*180/Float.pi).truncatingRemainder(dividingBy:360)+360)%360
        text("\(bearing)\u{00b0}  \(bearing<45 || bearing>=315 ? "B" : bearing<135 ? "\u{0110}" : bearing<225 ? "N" : "T")",CGRect(x:w/2-60,y:statusRect.minY,width:120,height:22),size:12,color:.white,weight:.heavy)
        if g.outside { text("NGOÀI VÒNG BO!",messageRect,size:14,color:red,weight:.heavy) } else if g.noticeTimer>0 { panel(messageRect,UIColor.black.withAlphaComponent(0.45),.clear); text(g.notice,messageRect,size:12,color:gold,weight:.bold) }
        // Minimap contains only terrain, player heading and the safe zone.
        panel(radarRect,UIColor(red:0.09,green:0.15,blue:0.10,alpha:0.88),UIColor.white.withAlphaComponent(0.45),radius:9)
        ctx.saveGState(); UIBezierPath(roundedRect:radarRect.insetBy(dx:3,dy:3),cornerRadius:6).addClip()
        let scale=radarRect.width/768; func map(_ p:P)->CGPoint { CGPoint(x:radarRect.midX+CGFloat(p.x)*scale,y:radarRect.midY+CGFloat(p.z)*scale) }
        if let image=RealArt.mapPreview {image.draw(in:radarRect,blendMode:.normal,alpha:1)}
        else {
            UIColor(white:0.7,alpha:0.35).setFill(); let road1=map(P(x:-384,z:4)); UIRectFill(CGRect(x:road1.x,y:road1.y,width:radarRect.width,height:6*scale))
        }
        UIColor(red:0.26,green:0.53,blue:0.56,alpha:0.8).setFill(); let rv=map(P(x:58,z:-384)); UIRectFill(CGRect(x:rv.x,y:rv.y,width:13*scale,height:radarRect.height))
        for o in g.rooms where o.half.x>1 && o.half.z>1 && o.height>1 { let p=map(o.center); UIColor(white:0.75,alpha:0.55).setFill(); UIRectFill(CGRect(x:p.x-CGFloat(o.half.x)*scale,y:p.y-CGFloat(o.half.z)*scale,width:CGFloat(o.half.x*2)*scale,height:CGFloat(o.half.z*2)*scale)) }
        let z=map(g.zoneCenter),zr=CGFloat(g.zoneRadius)*scale; let circle=UIBezierPath(ovalIn:CGRect(x:z.x-zr,y:z.y-zr,width:2*zr,height:2*zr)); blue.setStroke(); circle.lineWidth=1.6; circle.stroke()
        let p=map(g.player.p); let a=CGFloat(g.yaw); let triangle=UIBezierPath(); triangle.move(to:CGPoint(x:p.x+sin(a)*7,y:p.y-cos(a)*7)); triangle.addLine(to:CGPoint(x:p.x+sin(a+2.45)*5,y:p.y-cos(a+2.45)*5)); triangle.addLine(to:CGPoint(x:p.x+sin(a-2.45)*5,y:p.y-cos(a-2.45)*5)); triangle.close(); gold.setFill(); triangle.fill(); ctx.restoreGState()
        let joyR:CGFloat=min(52,bounds.height*0.138); let joy=CGRect(x:joyCenter.x-joyR,y:joyCenter.y-joyR,width:joyR*2,height:joyR*2); panel(joy,UIColor.black.withAlphaComponent(0.28),UIColor.white.withAlphaComponent(0.33),radius:joyR); dot(joyPosition,joyR*0.36,UIColor.white.withAlphaComponent(0.42))
        control(fireRect,"BẮN",firing,red); control(aimRect,"NGẮM",aiming); control(sprintRect,"CHẠY",sprinting); control(reloadRect,"NẠP",g.reloadTimer>0); control(healRect,"+ \(g.meds)",false,UIColor(red:0.45,green:0.95,blue:0.59,alpha:1))
        panel(weaponRect)
        text(g.weapon==nil ? "TAY KHÔNG" : "\(g.gun.name)   \(g.ammoInMag) / \(g.ammoReserve)",weaponRect.offsetBy(dx:0,dy:-5),size:13,color:gold,weight:.heavy)
        text(g.weapon==nil ? "TÌM SÚNG & ĐẠN" : "CHẠM ĐỂ ĐỔI VŨ KHÍ",weaponRect.offsetBy(dx:0,dy:11),size:8,color:UIColor.white.withAlphaComponent(0.8))
        text(g.inventoryText,inventoryRect,size:8,color:.white,weight:.medium)
        if !g.pickupText.isEmpty {
            panel(lootRect,UIColor(red:0.09,green:0.14,blue:0.10,alpha:0.94),gold,radius:5)
            text(g.pickupText,lootRect.insetBy(dx:4,dy:0),size:10,color:gold,weight:.heavy)
        }
        panel(healthRect,UIColor.black.withAlphaComponent(0.7),.clear,radius:4); let hp=CGRect(x:healthRect.minX,y:healthRect.minY,width:healthRect.width*CGFloat(g.player.hp/100),height:healthRect.height); UIBezierPath(roundedRect:hp,cornerRadius:3).fill(with:g.player.hp>35 ? UIColor(red:0.36,green:0.87,blue:0.48,alpha:1):red)
        UIColor.white.withAlphaComponent(0.15).setFill(); UIRectFill(healthRect.offsetBy(dx:0,dy:-5).insetBy(dx:0,dy:3)); let stamina=CGRect(x:healthRect.minX,y:healthRect.minY-3,width:healthRect.width*CGFloat(g.stamina/100),height:2); gold.setFill(); UIRectFill(stamina)
        let cc=g.hitFlash>0 ? red : UIColor.white.withAlphaComponent(0.86); let gap:CGFloat=g.aimingCrosshair(aiming)+CGFloat(g.recoil*24); line(CGPoint(x:c.x-gap-8,y:c.y),CGPoint(x:c.x-gap,y:c.y),cc); line(CGPoint(x:c.x+gap,y:c.y),CGPoint(x:c.x+gap+8,y:c.y),cc); line(CGPoint(x:c.x,y:c.y-gap-8),CGPoint(x:c.x,y:c.y-gap),cc); line(CGPoint(x:c.x,y:c.y+gap),CGPoint(x:c.x,y:c.y+gap+8),cc); dot(c,1.4,cc)
        if g.reloadTimer>0 { text("ĐANG NẠP ĐẠN",CGRect(x:w/2-70,y:c.y+27,width:140,height:20),size:11,color:gold) }
        if let outcome=outcome { UIColor.black.withAlphaComponent(0.70).setFill(); UIRectFill(bounds); panel(CGRect(x:w/2-160,y:h/2-85,width:320,height:190),UIColor(white:0.08,alpha:0.97),gold,radius:15); text(outcome,CGRect(x:w/2-155,y:h/2-70,width:310,height:45),size:25,color:outcome=="CHIẾN THẮNG!" ? gold : red,weight:.black); text("Hạ gục: \(g.kills)    |    Thời gian: \(Int(g.elapsed))s",CGRect(x:w/2-140,y:h/2-12,width:280,height:30),size:13); panel(restartRect,red,.clear); text("CHƠI LẠI",restartRect,size:15,weight:.heavy) }
    }
    private func updateJoy(_ p:CGPoint) { let r:CGFloat=min(52,bounds.height*0.138); let dx=p.x-joyCenter.x,dy=p.y-joyCenter.y; let d=max(r,hypot(dx,dy)); joyPosition=CGPoint(x:joyCenter.x+dx*r/d,y:joyCenter.y+dy*r/d); movement=P(x:Float(dx/d),z:Float(-dy/d)) }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        for t in touches { let id=ObjectIdentifier(t),p=t.location(in:self)
            if outcome != nil { if restartRect.contains(p) { onRestart?() }; continue }
            if game?.nearLoot != nil && lootRect.contains(p) {onPickup?()}
            else if fireRect.insetBy(dx:-5,dy:-5).contains(p) { touchesByID[id]="fire"; lastLook[id]=p; firing=true }
            else if aimRect.contains(p) { aiming.toggle() }
            else if sprintRect.contains(p) { sprinting.toggle() }
            else if reloadRect.contains(p) { onReload?() }
            else if healRect.contains(p) { onHeal?() }
            else if weaponRect.contains(p) { onWeapon?() }
            else if p.x<bounds.width*0.39 && p.y>bounds.height*0.40 && !touchesByID.values.contains("joy") { touchesByID[id]="joy"; updateJoy(p) }
            else { touchesByID[id]="look"; lastLook[id]=p }
        }; setNeedsDisplay()
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) { for t in touches { let id=ObjectIdentifier(t),p=t.location(in:self); if touchesByID[id]=="joy" { updateJoy(p) } else if (touchesByID[id]=="look" || touchesByID[id]=="fire"),let old=lastLook[id] { onLook?(p.x-old.x,p.y-old.y); lastLook[id]=p } }; setNeedsDisplay() }
    private func release(_ touches:Set<UITouch>) { for t in touches { let id=ObjectIdentifier(t); switch touchesByID.removeValue(forKey:id) { case "joy":movement = .zero;joyPosition=joyCenter;case "fire":firing=false;case "aim":aiming=false;case "sprint":sprinting=false;default:break }; lastLook.removeValue(forKey:id) }; setNeedsDisplay() }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) { release(touches) }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) { release(touches) }
}
private extension UIBezierPath { func fill(with c:UIColor) { c.setFill(); fill() } }
private extension Battle { func aimingCrosshair(_ aimed:Bool)->CGFloat { aimed ? 3 : 6 } }
