import UIKit

final class BattleHUD: UIView {
    var movement=P.zero
    var firing=false
    var sprinting=false
    var aiming=false
    var onLook:((CGFloat,CGFloat)->Void)?
    var onReload:(()->Void)?
    var onWeapon:(()->Void)?
    var onEquip:((Int)->Void)?
    var onHeal:(()->Void)?
    var onRestart:(()->Void)?
    var onPickup:(()->Void)?
    var onCrouch:(()->Void)?
    var onProne:(()->Void)?
    var onJump:(()->Void)?
    var onShoulder:(()->Void)?
    var onInteract:(()->Void)?

    private enum Overlay { case none,inventory,map }
    private enum Control:String,CaseIterable {
        case fire,leftFire,aim,sprint,reload,heal,crouch,prone,jump,shoulder,bag
    }
    private struct ControlStyle {
        let symbol:String
        let title:String
        let accessibility:String
    }
    private let styles:[Control:ControlStyle]=[
        .fire:.init(symbol:"scope",title:"BẮN",accessibility:"Bắn vũ khí"),
        .leftFire:.init(symbol:"scope",title:"BẮN",accessibility:"Bắn vũ khí bên trái"),
        .aim:.init(symbol:"viewfinder",title:"NGẮM",accessibility:"Bật hoặc tắt ngắm"),
        .sprint:.init(symbol:"figure.run",title:"CHẠY",accessibility:"Bật hoặc tắt chạy nhanh"),
        .reload:.init(symbol:"arrow.clockwise",title:"NẠP",accessibility:"Nạp đạn"),
        .heal:.init(symbol:"cross.case",title:"THUỐC",accessibility:"Dùng hoặc hủy cứu thương"),
        .crouch:.init(symbol:"figure.seated.seatbelt",title:"NGỒI",accessibility:"Ngồi hoặc đứng"),
        .prone:.init(symbol:"figure.fall",title:"NẰM",accessibility:"Nằm hoặc đứng"),
        .jump:.init(symbol:"arrow.up",title:"NHẢY",accessibility:"Nhảy"),
        .shoulder:.init(symbol:"arrow.left.arrow.right",title:"VAI",accessibility:"Đổi vai ngắm"),
        .bag:.init(symbol:"backpack",title:"BA LÔ",accessibility:"Mở ba lô")
    ]
    private var icons=[Control:UIImage]()
    private var controls=[Control:CGRect]()
    private var touchesByID=[ObjectIdentifier:String]()
    private var lastLook=[ObjectIdentifier:CGPoint]()
    private var joyCenter=CGPoint.zero,joyPosition=CGPoint.zero
    private var joyRadius:CGFloat=52
    private var layoutSize=CGSize.zero
    private var statusRect=CGRect.zero,radarRect=CGRect.zero,compassRect=CGRect.zero
    private var healthRect=CGRect.zero,weaponRect=CGRect.zero,lootRect=CGRect.zero,interactRect=CGRect.zero
    private var messageRect=CGRect.zero,inventoryRect=CGRect.zero,closeRect=CGRect.zero,restartRect=CGRect.zero
    private var inventoryWeapons=[(CGRect,Int)]()
    private var medUseRect=CGRect.zero
    private var game:Battle?
    private var outcome:String?
    private var overlay=Overlay.none
    private let gold=UIColor(red:0.94,green:0.77,blue:0.38,alpha:1)
    private let red=UIColor(red:0.98,green:0.34,blue:0.30,alpha:1)
    private let blue=UIColor(red:0.42,green:0.76,blue:0.94,alpha:1)
    private let ink=UIColor(red:0.06,green:0.08,blue:0.10,alpha:1)
    private let muted=UIColor(red:0.72,green:0.77,blue:0.78,alpha:1)
    private let green=UIColor(red:0.57,green:0.84,blue:0.63,alpha:1)

    override init(frame:CGRect) {
        super.init(frame:frame)
        isOpaque=false;backgroundColor = .clear;isMultipleTouchEnabled=true;contentMode = .redraw
        let config=UIImage.SymbolConfiguration(pointSize:22,weight:.medium)
        for (key,value) in styles {icons[key]=UIImage(systemName:value.symbol,withConfiguration:config)?.withTintColor(.white,renderingMode:.alwaysOriginal)}
    }
    required init?(coder:NSCoder) {fatalError()}
    func clearInputs() {
        touchesByID.removeAll();lastLook.removeAll();movement = .zero;joyPosition=joyCenter
        firing=false;sprinting=false;aiming=false
    }
    func hideResult() {outcome=nil;overlay = .none}
    func releaseGame() {game=nil;outcome=nil;overlay = .none;inventoryWeapons.removeAll();clearInputs();setNeedsDisplay()}
    func refresh(_ g:Battle) {game=g;outcome=g.result;if overlay == .inventory {layoutInventory(g)};setNeedsDisplay()}
    private func showOverlay(_ next:Overlay) {
        clearInputs();overlay=next
        if next == .inventory,let g=game {layoutInventory(g)}
        setNeedsDisplay()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        layoutControls(size:bounds.size,safe:safeAreaInsets)
    }
    private func layoutControls(size:CGSize,safe:UIEdgeInsets) {
        layoutSize=size
        let w=size.width,h=size.height
        let left=max(12,safe.left+10),right=max(12,safe.right+10),top=max(10,safe.top+5),bottom=max(10,safe.bottom+5)
        let s=max(0.90,min(1.15,h/390)),d=max(44,48*s)
        joyRadius=51*s;joyCenter=CGPoint(x:left+78*s,y:h-bottom-76*s)
        if movement.length==0 {joyPosition=joyCenter}
        controls[.fire]=CGRect(x:w-right-81*s,y:h-bottom-179*s,width:76*s,height:76*s)
        controls[.leftFire]=CGRect(x:left+7*s,y:top+66*s,width:d,height:d)
        controls[.aim]=CGRect(x:w-right-148*s,y:h-bottom-207*s,width:d,height:d)
        controls[.reload]=CGRect(x:w-right-151*s,y:h-bottom-144*s,width:d,height:d)
        controls[.shoulder]=CGRect(x:w-right-211*s,y:h-bottom-144*s,width:d,height:d)
        controls[.jump]=CGRect(x:w-right-62*s,y:h-bottom-77*s,width:d,height:d)
        controls[.crouch]=CGRect(x:w-right-122*s,y:h-bottom-77*s,width:d,height:d)
        controls[.prone]=CGRect(x:w-right-182*s,y:h-bottom-77*s,width:d,height:d)
        controls[.sprint]=CGRect(x:left+138*s,y:h-bottom-178*s,width:d,height:d)
        controls[.bag]=CGRect(x:left+68*s,y:top+66*s,width:d,height:d)
        controls[.heal]=CGRect(x:left+129*s,y:top+66*s,width:d,height:d)
        statusRect=CGRect(x:left,y:top,width:171*s,height:49*s)
        radarRect=CGRect(x:w-right-108*s,y:top,width:108*s,height:108*s)
        compassRect=CGRect(x:w/2-125*s,y:top,width:250*s,height:33*s)
        weaponRect=CGRect(x:w/2-123*s,y:h-bottom-41*s,width:246*s,height:39*s)
        healthRect=CGRect(x:w/2-116*s,y:weaponRect.minY-16*s,width:232*s,height:8*s)
        // Keep contextual actions clear of aim/reload on notched landscape phones.
        let promptX=w/2+17*s,promptRight=(controls[.aim]?.minX ?? (w-right))-10*s
        let promptWidth=min(218*s,max(44,promptRight-promptX))
        lootRect=CGRect(x:promptX,y:h*0.44,width:promptWidth,height:max(44,46*s))
        interactRect=CGRect(x:lootRect.minX,y:lootRect.minY-55*s,width:promptWidth,height:max(44,46*s))
        messageRect=CGRect(x:w/2-155*s,y:top+41*s,width:310*s,height:30*s)
        inventoryRect=CGRect(x:w-right-min(415*s,w*0.59),y:top,width:min(415*s,w*0.59),height:h-top-bottom)
        closeRect=CGRect(x:inventoryRect.maxX-53,y:inventoryRect.minY+6,width:44,height:44)
        restartRect=CGRect(x:w/2-100,y:h/2+47,width:200,height:48)
        if let g=game {layoutInventory(g)}
    }
    private func inventoryWeaponRows()->[CGRect] {
        let left=inventoryRect.minX+18,width=inventoryRect.width-36,top=inventoryRect.minY+12
        let compact=inventoryRect.height<335
        return (0..<2).map {slot in
            CGRect(x:left,y:top+(compact ? 54:65)+CGFloat(slot)*(compact ? 48:55),width:width,height:44)
        }
    }
    private func layoutInventory(_ g:Battle) {
        inventoryWeapons=inventoryWeaponRows().enumerated().compactMap {slot,row in
            guard g.ownedWeapons.indices.contains(slot) else{return nil}
            return (row,g.ownedWeapons[slot])
        }
        medUseRect=CGRect(x:inventoryRect.minX+18,y:inventoryRect.maxY-54,width:inventoryRect.width-36,height:44)
    }
    private func weaponSlot(at p:CGPoint)->Int? {
        guard weaponRect.contains(p),let g=game else{return nil}
        let slot=p.x<weaponRect.midX ? 0:1
        return g.ownedWeapons.indices.contains(slot) ? g.ownedWeapons[slot]:nil
    }
    private func text(_ value:String,_ rect:CGRect,size:CGFloat=12,color:UIColor = .white,weight:UIFont.Weight = .semibold,align:NSTextAlignment = .left) {
        let style=NSMutableParagraphStyle();style.alignment=align;style.lineBreakMode = .byTruncatingTail
        let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color,.paragraphStyle:style]
        let value=NSAttributedString(string:value,attributes:attrs),height=value.size().height
        value.draw(in:CGRect(x:rect.minX,y:rect.midY-height/2,width:rect.width,height:height+2))
    }
    private func panel(_ rect:CGRect,fill:UIColor?=nil,edge:UIColor?=nil,radius:CGFloat=7) {
        let path=UIBezierPath(roundedRect:rect,cornerRadius:radius)
        (fill ?? ink.withAlphaComponent(0.73)).setFill();path.fill()
        (edge ?? UIColor.white.withAlphaComponent(0.18)).setStroke();path.lineWidth=1;path.stroke()
    }
    private func line(_ a:CGPoint,_ b:CGPoint,color:UIColor,width:CGFloat=1) {
        let p=UIBezierPath();p.move(to:a);p.addLine(to:b);p.lineWidth=width;p.lineCapStyle = .round;color.setStroke();p.stroke()
    }
    private func dot(_ p:CGPoint,radius:CGFloat,color:UIColor) {
        color.setFill();UIBezierPath(ovalIn:CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)).fill()
    }
    private func drawControl(_ key:Control,active:Bool=false,badge:String?=nil) {
        guard let r=controls[key],let style=styles[key] else{return}
        let tint:UIColor=(key == .fire || key == .leftFire) ? gold : .white
        panel(r,fill:active ? tint.withAlphaComponent(0.25):ink.withAlphaComponent(0.27),edge:tint.withAlphaComponent(active ? 0.95:0.42),radius:r.width/2)
        let size:CGFloat=key == .fire ? 29:21
        let iconRect=CGRect(x:r.midX-size/2,y:r.midY-size/2-5,width:size,height:size)
        if let image=icons[key] {image.draw(in:iconRect,blendMode:.normal,alpha:active ? 1:0.88)}
        else {text(style.title,r.insetBy(dx:2,dy:2),size:10,color:tint,weight:.bold,align:.center)}
        text(badge ?? style.title,CGRect(x:r.minX-4,y:r.midY+9,width:r.width+8,height:16),size:8,color:tint,weight:.bold,align:.center)
    }
    private func compass(_ g:Battle) {
        panel(compassRect,fill:ink.withAlphaComponent(0.35),edge:.clear,radius:4)
        let raw=CGFloat(g.yaw*180/Float.pi)
        let bearing=(raw.truncatingRemainder(dividingBy:360)+360).truncatingRemainder(dividingBy:360)
        let base=floor(bearing/15)*15,center=compassRect.midX
        for offset in stride(from:-90,through:90,by:15) {
            let degree=(Int(base)+offset+360)%360
            let delta=CGFloat(offset)-(bearing-base)
            let x=center+delta*1.9
            guard x>compassRect.minX+5,x<compassRect.maxX-5 else{continue}
            let major=degree%45==0
            line(CGPoint(x:x,y:compassRect.minY+3),CGPoint(x:x,y:compassRect.minY+(major ? 10:7)),color:.white.withAlphaComponent(major ? 0.8:0.4))
            if major {let label=degree==0 ? "B":degree==90 ? "Đ":degree==180 ? "N":degree==270 ? "T":String(degree);text(label,CGRect(x:x-16,y:compassRect.minY+12,width:32,height:17),size:10,align:.center)}
        }
        dot(CGPoint(x:center,y:compassRect.minY+3),radius:2,color:gold)
    }
    private func minimap(_ g:Battle,in rect:CGRect,large:Bool=false) {
        guard let context=UIGraphicsGetCurrentContext() else{return}
        panel(rect,fill:UIColor(red:0.10,green:0.16,blue:0.12,alpha:0.95),edge:.white.withAlphaComponent(0.40),radius:7)
        context.saveGState();UIBezierPath(roundedRect:rect.insetBy(dx:3,dy:3),cornerRadius:5).addClip()
        let scale=rect.width/768
        func map(_ p:P)->CGPoint {CGPoint(x:rect.midX+CGFloat(p.x)*scale,y:rect.midY+CGFloat(p.z)*scale)}
        if let image=RealArt.mapPreview {image.draw(in:rect)}
        else {let road=map(P(x:-384,z:4));UIColor(white:0.68,alpha:0.5).setFill();UIRectFill(CGRect(x:road.x,y:road.y,width:rect.width,height:6*scale))}
        for o in g.rooms where o.half.x>1 && o.half.z>1 && o.height>1 {
            let p=map(o.center);UIColor(white:0.75,alpha:0.45).setFill()
            UIRectFill(CGRect(x:p.x-CGFloat(o.half.x)*scale,y:p.y-CGFloat(o.half.z)*scale,width:CGFloat(o.half.x*2)*scale,height:CGFloat(o.half.z*2)*scale))
        }
        let center=map(g.zoneCenter),radius=CGFloat(g.zoneRadius)*scale
        let zone=UIBezierPath(ovalIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))
        zone.lineWidth=large ? 2.2:1.5;blue.setStroke();zone.stroke()
        let p=map(g.player.p),angle=CGFloat(g.yaw),tip:CGFloat=large ? 10:7
        let triangle=UIBezierPath();triangle.move(to:CGPoint(x:p.x+sin(angle)*tip,y:p.y-cos(angle)*tip))
        triangle.addLine(to:CGPoint(x:p.x+sin(angle+2.45)*tip*0.72,y:p.y-cos(angle+2.45)*tip*0.72))
        triangle.addLine(to:CGPoint(x:p.x+sin(angle-2.45)*tip*0.72,y:p.y-cos(angle-2.45)*tip*0.72));triangle.close();gold.setFill();triangle.fill()
        context.restoreGState()
        text("B",CGRect(x:rect.midX-10,y:rect.minY+5,width:20,height:14),size:9,color:.white,weight:.heavy,align:.center)
        if !large {text("BẢN ĐỒ",CGRect(x:rect.minX,y:rect.maxY-17,width:rect.width,height:14),size:8,color:.white,weight:.bold,align:.center)}
    }
    private func drawInventory(_ g:Battle) {
        ink.withAlphaComponent(0.40).setFill();UIRectFill(bounds)
        panel(inventoryRect,fill:ink.withAlphaComponent(0.97),edge:gold.withAlphaComponent(0.5),radius:12)
        let left=inventoryRect.minX+18,width=inventoryRect.width-36,top=inventoryRect.minY+12
        text("BA LÔ",CGRect(x:left,y:top,width:width-50,height:29),size:23,color:gold,weight:.black)
        text("×",closeRect,size:29,color:muted,weight:.medium,align:.center)
        text(g.backpack ? "BA LÔ ĐÃ TRANG BỊ":"TÚI ĐỒ CƠ BẢN",CGRect(x:left,y:top+33,width:width,height:22),size:10,color:muted)
        let weaponRows=inventoryWeaponRows()
        for slot in 0..<2 {
            let row=weaponRows[slot]
            let index=g.ownedWeapons.indices.contains(slot) ? g.ownedWeapons[slot]:nil
            panel(row,fill:UIColor.white.withAlphaComponent(index==g.weapon ? 0.10:0.035),edge:index==g.weapon ? gold.withAlphaComponent(0.8):UIColor.white.withAlphaComponent(0.12))
            if let index=index {
                text("\(slot+1)  "+g.guns[index].name,CGRect(x:row.minX+12,y:row.minY+5,width:row.width-24,height:22),size:15,color:index==g.weapon ? gold:.white,weight:.heavy)
                text("\(g.guns[index].category)  •  \(g.magazines[index]) / \(g.reserves[g.guns[index].ammo])",CGRect(x:row.minX+12,y:row.minY+28,width:row.width-24,height:14),size:10,color:muted)
            } else {text("\(slot+1)  Ô VŨ KHÍ TRỐNG",row.insetBy(dx:12,dy:0),size:12,color:muted)}
        }
        let rowY=top+(inventoryRect.height<335 ? 153:181)
        text("ĐẠN DỰ TRỮ",CGRect(x:left,y:rowY,width:width,height:21),size:10,color:muted,weight:.heavy)
        let names=["TRƯỜNG","NHẸ","TỈA","SHOTGUN"]
        for i in 0..<4 {
            let r=CGRect(x:left+CGFloat(i)*width/4,y:rowY+23,width:width/4,height:35)
            text(String(g.reserves[i]),r.offsetBy(dx:0,dy:-7),size:17,color:gold,weight:.bold,align:.center)
            text(names[i],r.offsetBy(dx:0,dy:12),size:8,color:muted,align:.center)
        }
        let armorY=rowY+(inventoryRect.height<335 ? 51:66)
        text("GIÁP  \(Int(g.player.armor))    MŨ  \(Int(g.player.helmet))",CGRect(x:left,y:armorY,width:width,height:24),size:12,color:.white,weight:.heavy)
        panel(medUseRect,fill:green.withAlphaComponent(0.10),edge:green.withAlphaComponent(0.5))
        text(g.isHealing ? "HỦY CỨU THƯƠNG":"CỨU THƯƠNG  ×\(g.meds)",medUseRect,size:12,color:green,weight:.heavy,align:.center)
    }
    override func draw(_ rect:CGRect) {
        guard let g=game else{return}
        let w=bounds.width,h=bounds.height,center=CGPoint(x:w/2,y:h/2)
        if g.hurtFlash>0 {
            red.withAlphaComponent(CGFloat(g.hurtFlash)*0.75).setStroke()
            let edge=UIBezierPath(roundedRect:bounds.insetBy(dx:5,dy:5),cornerRadius:18);edge.lineWidth=12;edge.stroke()
        }
        panel(statusRect,fill:ink.withAlphaComponent(0.63),edge:.clear,radius:5)
        text("SỐNG  \(g.aliveCount)",CGRect(x:statusRect.minX+10,y:statusRect.minY+4,width:90,height:23),size:13,weight:.heavy)
        text("HẠ  \(g.kills)",CGRect(x:statusRect.maxX-66,y:statusRect.minY+4,width:58,height:23),size:13,color:gold,weight:.heavy,align:.right)
        text("BO \(g.zoneStage+1)  ·  \(g.zoneCountdown)s",CGRect(x:statusRect.minX+10,y:statusRect.minY+28,width:statusRect.width-20,height:16),size:10,color:g.outside ? red:blue,weight:.bold)
        compass(g);minimap(g,in:radarRect)
        if g.outside {text("ĐANG Ở NGOÀI VÙNG AN TOÀN",messageRect,size:12,color:red,weight:.heavy,align:.center)}
        else if g.noticeTimer>0 {panel(messageRect,fill:ink.withAlphaComponent(0.58),edge:.clear,radius:4);text(g.notice,messageRect.insetBy(dx:6,dy:0),size:11,color:gold,align:.center)}
        panel(CGRect(x:joyCenter.x-joyRadius,y:joyCenter.y-joyRadius,width:joyRadius*2,height:joyRadius*2),fill:ink.withAlphaComponent(0.19),edge:.white.withAlphaComponent(0.30),radius:joyRadius)
        dot(joyPosition,radius:joyRadius*0.33,color:.white.withAlphaComponent(0.38))
        drawControl(.fire,active:firing);drawControl(.leftFire,active:firing)
        drawControl(.aim,active:aiming);drawControl(.sprint,active:sprinting)
        drawControl(.reload,active:g.reloadTimer>0);drawControl(.heal,active:g.isHealing,badge:"×\(g.meds)")
        drawControl(.crouch,active:g.stanceLabel=="NGỒI");drawControl(.prone,active:g.stanceLabel=="NẰM")
        drawControl(.jump,active:g.isAirborne);drawControl(.shoulder,badge:g.shoulderRight ? "VAI P":"VAI T");drawControl(.bag)
        let slotWidth=weaponRect.width/2
        for slot in 0..<2 {
            let r=CGRect(x:weaponRect.minX+CGFloat(slot)*slotWidth,y:weaponRect.minY,width:slotWidth-3,height:weaponRect.height)
            let index=g.ownedWeapons.indices.contains(slot) ? g.ownedWeapons[slot]:nil
            panel(r,fill:ink.withAlphaComponent(0.72),edge:index != nil && index==g.weapon ? gold.withAlphaComponent(0.8):.white.withAlphaComponent(0.17),radius:4)
            text(index.map{g.guns[$0].name} ?? "TAY KHÔNG",r.offsetBy(dx:0,dy:-7),size:11,color:index==g.weapon ? gold:muted,weight:.heavy,align:.center)
            let ammo=index.map{"\(g.magazines[$0]) / \(g.reserves[g.guns[$0].ammo])"} ?? "TÌM VŨ KHÍ"
            text(ammo,r.offsetBy(dx:0,dy:10),size:9,color:.white,align:.center)
        }
        panel(healthRect,fill:.black.withAlphaComponent(0.7),edge:.clear,radius:3)
        let hp=CGRect(x:healthRect.minX,y:healthRect.minY,width:healthRect.width*CGFloat(max(0,min(100,g.player.hp)))/100,height:healthRect.height)
        (g.player.hp>35 ? UIColor.white:red).setFill();UIBezierPath(roundedRect:hp,cornerRadius:3).fill()
        let stamina=CGRect(x:healthRect.minX,y:healthRect.minY-5,width:healthRect.width*CGFloat(g.stamina)/100,height:2)
        gold.setFill();UIRectFill(stamina)
        text(g.stanceLabel,CGRect(x:healthRect.minX,y:healthRect.minY-24,width:75,height:15),size:8,color:muted)
        text(g.fireModeLabel,CGRect(x:healthRect.midX-48,y:healthRect.minY-24,width:96,height:15),size:8,color:muted,align:.center)
        text("\(Int(g.player.hp))",CGRect(x:healthRect.maxX-40,y:healthRect.minY-24,width:40,height:15),size:9,color:.white,align:.right)
        if !g.pickupText.isEmpty {panel(lootRect,fill:ink.withAlphaComponent(0.82),edge:gold.withAlphaComponent(0.7));text(g.pickupText,lootRect.insetBy(dx:9,dy:0),size:11,color:gold,weight:.heavy)}
        if !g.interactionText.isEmpty {panel(interactRect,fill:ink.withAlphaComponent(0.82),edge:.white.withAlphaComponent(0.5));text("◻  "+g.interactionText,interactRect.insetBy(dx:9,dy:0),size:12,weight:.heavy)}
        let crossColor=g.hitFlash>0 ? (g.lastHitHeadshot ? red:gold):UIColor.white.withAlphaComponent(0.92),gap:CGFloat=(aiming ? 3:7)+CGFloat(g.recoil*30)
        for d in [CGFloat(-1),CGFloat(1)] {
            line(CGPoint(x:center.x+d*gap,y:center.y),CGPoint(x:center.x+d*(gap+7),y:center.y),color:crossColor,width:1.2)
            line(CGPoint(x:center.x,y:center.y+d*gap),CGPoint(x:center.x,y:center.y+d*(gap+7)),color:crossColor,width:1.2)
        }
        dot(center,radius:1.1,color:crossColor)
        if g.isHealing {
            let r=CGRect(x:center.x-85,y:center.y+38,width:170,height:5)
            panel(r,fill:ink.withAlphaComponent(0.7),edge:.clear,radius:2)
            green.setFill();UIRectFill(CGRect(x:r.minX,y:r.minY,width:r.width*CGFloat(g.healingProgress),height:r.height))
            text("ĐANG CỨU THƯƠNG",r.offsetBy(dx:0,dy:15),size:10,color:green,weight:.bold,align:.center)
        } else if g.reloadTimer>0 {text("ĐANG NẠP ĐẠN",CGRect(x:center.x-80,y:center.y+32,width:160,height:20),size:10,color:gold,align:.center)}
        if overlay == .inventory {drawInventory(g)}
        if overlay == .map {
            ink.withAlphaComponent(0.94).setFill();UIRectFill(bounds)
            let side=min(h-62,w-200),r=CGRect(x:w/2-side/2,y:31,width:side,height:side)
            minimap(g,in:r,large:true)
            text("SÔNG HỒNG  ·  VÙNG AN TOÀN",CGRect(x:20,y:8,width:w-40,height:20),size:12,color:gold,weight:.heavy,align:.center)
            text("CHẠM ĐỂ ĐÓNG",CGRect(x:20,y:h-26,width:w-40,height:20),size:10,color:muted,align:.center)
        }
        if let result=outcome {
            ink.withAlphaComponent(0.85).setFill();UIRectFill(bounds)
            let r=CGRect(x:w/2-178,y:h/2-92,width:356,height:205)
            panel(r,fill:ink,edge:gold.withAlphaComponent(0.6),radius:12)
            text(result,CGRect(x:r.minX+10,y:r.minY+20,width:r.width-20,height:39),size:25,color:result=="CHIẾN THẮNG!" ? gold:.white,weight:.black,align:.center)
            text("Hạ gục \(g.kills)  ·  Sinh tồn \(Int(g.elapsed))s",CGRect(x:r.minX+10,y:r.minY+78,width:r.width-20,height:27),size:12,color:muted,align:.center)
            panel(restartRect,fill:gold,edge:gold,radius:5);text("VỀ SẢNH",restartRect,size:13,color:ink,weight:.heavy,align:.center)
        }
    }
    private func updateJoy(_ p:CGPoint) {
        let dx=p.x-joyCenter.x,dy=p.y-joyCenter.y,d=max(joyRadius,hypot(dx,dy))
        joyPosition=CGPoint(x:joyCenter.x+dx*joyRadius/d,y:joyCenter.y+dy*joyRadius/d)
        movement=P(x:Float(dx/d),z:Float(-dy/d))
    }
    private func activate(_ key:Control,_ id:ObjectIdentifier,_ p:CGPoint) {
        switch key {
        case .fire,.leftFire:touchesByID[id]="fire";lastLook[id]=p;firing=true
        case .aim:aiming.toggle();if aiming {sprinting=false}
        case .sprint:sprinting.toggle();if sprinting {aiming=false}
        case .reload:onReload?()
        case .heal:onHeal?()
        case .crouch:sprinting=false;onCrouch?()
        case .prone:sprinting=false;onProne?()
        case .jump:onJump?()
        case .shoulder:onShoulder?()
        case .bag:showOverlay(.inventory)
        }
    }
    private func beginInput(_ id:ObjectIdentifier,at p:CGPoint) {
        if outcome != nil {if restartRect.contains(p) {onRestart?()};return}
        if overlay == .map {showOverlay(.none);return}
        if overlay == .inventory {
            if closeRect.contains(p) || !inventoryRect.contains(p) {showOverlay(.none)}
            else if let choice=inventoryWeapons.first(where:{$0.0.contains(p)}) {onEquip?(choice.1);showOverlay(.none)}
            else if medUseRect.contains(p) {onHeal?();showOverlay(.none)}
            return
        }
        if radarRect.contains(p) {showOverlay(.map);return}
        if game?.interactionText.isEmpty==false && interactRect.contains(p) {onInteract?();return}
        if game?.nearLoot != nil && lootRect.contains(p) {onPickup?();return}
        if let key=Control.allCases.first(where:{controls[$0]?.contains(p)==true}) {activate(key,id,p);return}
        if weaponRect.contains(p) {if let index=weaponSlot(at:p) {onEquip?(index)};return}
        if p.x<layoutSize.width*0.38 && p.y>layoutSize.height*0.43 && !touchesByID.values.contains("joy") {touchesByID[id]="joy";updateJoy(p)}
        else {touchesByID[id]="look";lastLook[id]=p}
    }
    private func moveInput(_ id:ObjectIdentifier,to p:CGPoint) {
        guard overlay == .none,outcome==nil else{return}
        if touchesByID[id]=="joy" {updateJoy(p)}
        else if (touchesByID[id]=="look" || touchesByID[id]=="fire"),let old=lastLook[id] {onLook?(p.x-old.x,p.y-old.y);lastLook[id]=p}
    }
    private func endInputs(_ ids:[ObjectIdentifier]) {
        for id in ids {
            if touchesByID.removeValue(forKey:id)=="joy" {movement = .zero;joyPosition=joyCenter}
            lastLook.removeValue(forKey:id)
        }
        firing=touchesByID.values.contains("fire")
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        for touch in touches {
            beginInput(ObjectIdentifier(touch),at:touch.location(in:self))
        }
        setNeedsDisplay()
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
        for touch in touches {
            moveInput(ObjectIdentifier(touch),to:touch.location(in:self))
        }
        setNeedsDisplay()
    }
    private func release(_ touches:Set<UITouch>) {
        endInputs(touches.map{ObjectIdentifier($0)})
        setNeedsDisplay()
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {release(touches)}
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {release(touches)}

    // CI uses the same routing functions as real touches, without fabricating UITouch.
    // This verifies controls and overlay safety; it is not a physical multitouch test.
    func testHUDFlow(_ g:Battle)->Bool {
        let oldGame=game,oldOutcome=outcome,oldOverlay=overlay,oldSize=layoutSize
        let oldMovement=movement,oldFiring=firing,oldSprint=sprinting,oldAim=aiming,oldJoy=joyPosition
        let oldTouches=touchesByID,oldLookPoints=lastLook
        let oldOnLook=onLook,oldOnReload=onReload,oldOnJump=onJump,oldOnEquip=onEquip,oldOnHeal=onHeal
        defer {
            game=oldGame;outcome=oldOutcome;overlay=oldOverlay
            onLook=oldOnLook;onReload=oldOnReload;onJump=oldOnJump;onEquip=oldOnEquip;onHeal=oldOnHeal
            layoutControls(size:oldSize == .zero ? bounds.size:oldSize,safe:safeAreaInsets)
            movement=oldMovement;firing=oldFiring;sprinting=oldSprint;aiming=oldAim;joyPosition=oldJoy
            touchesByID=oldTouches;lastLook=oldLookPoints
            setNeedsDisplay()
        }
        game=g;outcome=nil;overlay = .none;clearInputs()
        let phone=CGSize(width:852,height:393),tablet=CGSize(width:1366,height:1024)
        for (size,insets) in [(phone,UIEdgeInsets(top:0,left:59,bottom:21,right:59)),(tablet,.zero)] {
            layoutControls(size:size,safe:insets)
            let available=CGRect(origin:.zero,size:size).inset(by:insets)
            for key in Control.allCases {
                guard let r=controls[key],r.width>=44,r.height>=44,available.contains(r) else{return false}
                guard !lootRect.intersects(r),!interactRect.intersects(r) else{return false}
            }
            let all=Control.allCases
            for (i,key) in all.enumerated() {
                guard let r=controls[key] else{return false}
                for other in all.dropFirst(i+1) {if let b=controls[other],r.intersects(b) {return false}}
            }
        }
        layoutControls(size:phone,safe:UIEdgeInsets(top:0,left:59,bottom:21,right:59))
        let first=NSObject(),second=NSObject(),third=NSObject()
        let a=ObjectIdentifier(first),b=ObjectIdentifier(second),c=ObjectIdentifier(third)
        func center(_ key:Control)->CGPoint {let r=controls[key]!;return CGPoint(x:r.midX,y:r.midY)}
        var lookEvents=0,reloads=0,jumps=0,equips=0,heals=0
        onLook={_,_ in lookEvents+=1};onReload={reloads+=1};onJump={jumps+=1};onEquip={_ in equips+=1};onHeal={heals+=1}
        beginInput(a,at:center(.fire));beginInput(b,at:center(.leftFire))
        guard firing else{return false}
        endInputs([a]);guard firing else{return false}
        endInputs([b]);guard !firing else{return false}
        beginInput(a,at:center(.aim));guard aiming,!sprinting else{return false}
        beginInput(a,at:center(.sprint));guard sprinting,!aiming else{return false}
        beginInput(a,at:center(.reload));beginInput(a,at:center(.jump))
        guard reloads==1,jumps==1 else{return false}
        beginInput(a,at:CGPoint(x:joyCenter.x+joyRadius/2,y:joyCenter.y))
        beginInput(b,at:center(.fire));aiming=true;sprinting=true
        guard movement.length>0,firing else{return false}
        beginInput(c,at:center(.bag))
        guard overlay == .inventory,movement.length==0,!firing,!aiming,!sprinting,touchesByID.isEmpty else{return false}
        beginInput(b,at:center(.fire))
        guard !firing,lookEvents==0,equips==0,heals==0 else{return false}
        beginInput(c,at:joyCenter)
        guard overlay == .none,movement.length==0,!firing else{return false}
        moveInput(a,to:CGPoint(x:joyCenter.x+joyRadius,y:joyCenter.y))
        guard movement.length==0,lookEvents==0 else{return false}
        beginInput(c,at:CGPoint(x:radarRect.midX,y:radarRect.midY))
        guard overlay == .map,!firing else{return false}
        beginInput(b,at:center(.fire));moveInput(b,to:center(.reload))
        guard overlay == .none,!firing,lookEvents==0 else{return false}
        clearInputs();guard movement.length==0,!firing,!aiming,!sprinting else{return false}
        return true
    }
}
