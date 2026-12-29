import Foundation
import CoreGraphics

/// An iPad only exposes full-display or own-app capture. Never ask the recognizer
/// to look at our own view. Reject floating, full-screen and very short windows.
struct SplitArea:Equatable,Sendable {
    let unit:CGRect // relative coordinates, top left origin
    let aspect:CGFloat
    let isLeft:Bool
    static func beside(window:CGRect,screen:CGRect,top:CGFloat=0.17,foot:CGFloat=0.035,side:CGFloat=0.038) -> SplitArea? {
        guard screen.width>200,screen.height>200,window.height>screen.height*0.70,
              window.width>=190,window.width<screen.width*0.825,top>=0,top<0.56,
              foot>=0,foot<0.40,side>=0,side<0.30 else {return nil}
        let l=(window.minX-screen.minX)/screen.width
        let r=(screen.maxX-window.maxX)/screen.width
        guard min(l,r)<0.077,max(l,r)>0.18,max(l,r)<0.92 else {return nil}
        let left=l>r
        let free=max(l,r)
        let x=(left ? 0 : 1-r) + free*side + (left ? 0 : 0.009)
        let y=max(top,(window.minY-screen.minY)/screen.height+0.014)
        let w=free*(1-2*side)-0.009
        let h=min(1-foot,(window.maxY-screen.minY)/screen.height-0.014)-y
        guard w>0.12,h>0.20 else {return nil}
        let unit=CGRect(x:x,y:y,width:w,height:h)
        guard unit.minX>=0,unit.maxX<=1,unit.minY>=0,unit.maxY<=1 else {return nil}
        return SplitArea(unit:unit,aspect:screen.width/screen.height,isLeft:left)
    }
    func pixelRect(in size:CGSize) -> CGRect? {
        guard size.height>0,size.width>0,abs(size.width/size.height-aspect)<0.055*aspect else {return nil}
        // CIImage uses a bottom-left origin.
        let r=CGRect(x:unit.minX*size.width,y:(1-unit.maxY)*size.height,width:unit.width*size.width,height:unit.height*size.height)
        return r.integral.intersection(CGRect(origin:.zero,size:size))
    }
}
struct InkSignature:Equatable,Sendable {
    var grays:[UInt8]
    init(_ sheet:Gray) throws {
        let p=try sheet.resized(200,216)
        grays=p.pixels
    }
    func changed(from old:Self?) -> Bool {
        guard let old,old.grays.count==grays.count else {return true}
        var energy=0
        for i in grays.indices {
            let d=abs(Int(grays[i])-Int(old.grays[i]))
            if d>6 {energy+=d}
            if energy>55 {return true}
        }
        return false
    }
}
