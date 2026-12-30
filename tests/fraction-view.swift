// Included only in a temporary Paper.swift by tools/science-board-probe.zsh.
extension Paper {
    func probeFractionEdit(at point:CGPoint,neighbour:CGPoint)->Bool {
        func visible(_ view:UIView,_ p:CGPoint)->Bool {
            guard !view.isHidden else {return false}
            guard let mask=view.layer.mask as? CAShapeLayer,let path=mask.path else {return true}
            return path.contains(p)
        }
        guard !visible(scroll.guides,point),!visible(scroll.guides,neighbour),
              visible(scroll.typeset,point),visible(scroll.typeset,neighbour) else {return false}
        previewPoint(point)
        previewPoint(CGPoint(x:point.x+4,y:point.y+1))
        let stable = !visible(scroll.guides,point) && !visible(scroll.guides,neighbour)
            && visible(scroll.typeset,point) && visible(scroll.typeset,neighbour)
        endPreview()
        return stable && !visible(scroll.guides,point) && visible(scroll.typeset,point)
    }
    // The page contains only recognized test operands below the PDF title.
    // A low-opacity remnant can escape an OCR crop even if all dark pixels fit.
    func probeUnmaskedFractionInk(_ source:Gray,right:CGFloat=366)->Int {
        guard let penPath else {return -1}
        let scale=CGFloat(source.width)/size.width
        var bits=0
        for y in Int(50*scale)..<Int(263*scale) {
            for x in Int(50*scale)..<Int(right*scale) where source.pixels[y*source.width+x]<250 {
                let p=CGPoint(x:(CGFloat(x)+0.5)/scale,y:(CGFloat(y)+0.5)/scale)
                if penPath.contains(p) {bits+=1}
            }
        }
        return bits
    }
    var probeOriginalFractions:Bool {
        raw && scroll.typeset.isHidden && scroll.guides.layer.mask==nil && canvas.layer.mask==nil
    }
}

extension Paper {
    func probePenOverlay(at p:CGPoint)->Bool {
        previewPoint(p)
        previewPoint(CGPoint(x:p.x+1,y:p.y+2))
        let ok=preview?.path != nil && preview?.mask != nil && !scroll.typeset.isHidden &&
               scroll.typeset.layer.mask==nil && canvas.layer.mask != nil
        endPreview()
        return ok && preview==nil && trace==nil
    }
    var probeOverlayStrokes:Int {overlayInk.strokes.count}
}
