import Foundation

extension FreeEquations {
    /// Re-read just the body of an integral. The limits are kept verbatim.
    /// The two variables have independent case and shape evidence.
    static func integralBody(_ g:Gray,_ columns:[Box],prefix:String,old:String,hint:String,
                             words:LineReader)throws->String? {
        guard (3...5).contains(columns.count) else {return nil}
        var parts=columns
        func read(_ b:Box)throws->Reading {try words.read(g.crop(b,margin:max(2,b.height/10)))}
        if parts.count==5 || prefix.hasRx(#"[a-zA-Z]\}$"#) {
            // A narrow clear strip can separate both limits from the integral.
            // Never treat a baseline multiplication sign as the limits.
            let sign=parts.count==5 ? parts[0].joined(parts[1]):parts[0]
            guard prefix.contains("_{"),let bounds=limits(g,sign) else {return nil}
            let lo=try read(bounds.lower),hi=try read(bounds.upper)
            guard lo.score>=0.92,hi.score>=0.92,lo.value.count==1,hi.value.count==1,
                  prefix.hasSuffix("_{"+lo.value+"}^{"+hi.value+"}") else {return nil}
            if parts.count==5 {parts.replaceSubrange(0...1,with:[sign])}
        }
        let sign=parts[0],f=parts[1],d=parts[2],dv=d.joined(parts.last!),h=d.height
        let fused=parts.count==3
        guard h>=16,sign.height*2>=h*3,sign.height<=3*h,
              f.height*4>=h*3,f.height*4<=h*5,abs(f.cy-d.cy)*3<h,
              d.l-f.r>=h/4,d.l-f.r<2*h,dv.width>h,dv.width*2<=5*h else {return nil}
        let tail=try read(f.joined(dv)),diff=try read(dv)
        let text=tail.value.tight,variable=diff.value.tight
        guard tail.score>=0.77,diff.score>=0.92,
              text.hasRx(#"^[a-zA-Z0-9]d[a-zA-Z]$"#),variable.hasRx(#"^d[a-zA-Z]$"#),
              text.hasSuffix(variable),let leading=text.first,let last=variable.last,
              let line=hint.suffix(3).first else {return nil}
        let full=String(hint.suffix(3)).replacingOccurrences(of:"×",with:"x")
        guard full.lowercased()==text.lowercased() else {return nil}
        if tail.score<0.79 || (fused && tail.score<0.85) {
            let ink=f.joined(dv)
            let wide=try words.read(g.crop(ink,margin:max(2,ink.height/5)))
            guard wide.value.tight==text,wide.score>=0.85 else {return nil}
        }
        let body=try read(f)
        guard body.score>=0.89,body.value.lowercased()==leading.lowercased() else {return nil}
        var first=leading
        if leading.isUppercase && f.height*100<h*93 && line.isLowercase &&
            "acemnorsuvwxz".contains(line) {first=line}
        let answer=String(first)+variable
        guard answer != old else {return nil}
        if first.isNumber {
            guard body.score>=0.97,tail.score>=0.83 else {return nil}
        } else if first.isUppercase {
            guard first==leading,body.value==String(first),body.score>=0.94,
                  f.height*100>=h*96 else {return nil}
        } else {
            guard "acemnorsuvwxz".contains(first),f.height*100<=h*93 else {return nil}
        }
        // Reject a square or short cross on the mathematical centre line.
        if first.lowercased()=="x" {
            guard f.height*100>=f.width*108,f.height*100>=h*78 else {return nil}
        }
        if fused {
            // Touching d and variable. Demand full agreement in context.
            guard diff.score>=0.97,full==answer else {return nil}
        } else {
            let v=parts[3]
            guard abs(v.cy-d.cy)*3<h,d.l-f.r>v.l-d.r,
                  v.height*4>=h*3,v.height*4<=h*5 else {return nil}
            let middle=try read(d),end=try read(v)
            guard middle.value=="d",middle.score>=0.96,end.score>=0.90,
                  end.value.lowercased()==last.lowercased() else {return nil}
            if last.isUppercase {
                guard end.value==String(last),v.height*100>=h*96 else {return nil}
            } else if "acemnorsuvwxz".contains(last) {
                guard v.height*100<=h*93 else {return nil}
            } else if end.value != String(last) {return nil}
        }
        return answer
    }
}
