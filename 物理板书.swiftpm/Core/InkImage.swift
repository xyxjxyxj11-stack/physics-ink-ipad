import Foundation
import CoreGraphics
import ImageIO

enum InkError: LocalizedError {
    case problem(String)
    var errorDescription: String? { switch self { case .problem(let s): return s } }
}

/// Integer bounds are half-open. Origin at the top left, in image pixels.
struct Box: Equatable, Hashable, Sendable {
    var l: Int, t: Int, r: Int, b: Int
    init(_ l: Int, _ t: Int, _ r: Int, _ b: Int) { self.l=l; self.t=t; self.r=r; self.b=b }
    var width: Int { r-l }
    var height: Int { b-t }
    var area: Int { max(0,width)*max(0,height) }
    var cx: Int { (l+r)/2 }
    var cy: Int { (t+b)/2 }
    var rect: CGRect { CGRect(x:l,y:t,width:width,height:height) }
    func joined(_ q: Box) -> Box { Box(min(l,q.l),min(t,q.t),max(r,q.r),max(b,q.b)) }
    func shared(_ q: Box) -> Box { Box(max(l,q.l),max(t,q.t),min(r,q.r),min(b,q.b)) }
    func expanded(_ x: Int, _ y: Int) -> Box { Box(l-x,t-y,r+x,b+y) }
}

struct Gray: Sendable {
    let width: Int, height: Int
    var pixels: [UInt8]
    var bounds: Box { Box(0,0,width,height) }
    init(_ w: Int, _ h: Int, fill: UInt8 = 255) {
        width = w; height = h; pixels = Array(repeating:fill,count:w*h)
    }
    init(image: CGImage, maxSide: Int = 2304) throws {
        let scale = min(1, Double(maxSide)/Double(max(image.width,image.height)))
        let w=max(1, Int((Double(image.width)*scale).rounded()))
        let h=max(1, Int((Double(image.height)*scale).rounded()))
        self.init(w,h)
        try pixels.withUnsafeMutableBytes { p in
            guard let g=CGContext(data:p.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
            else { throw InkError.problem("无法读取图像像素。") }
            g.interpolationQuality = .high
            g.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        }
    }
    /// For PencilKit's black-only, transparent snapshot the coverage channel
    /// already contains the grayscale information. Other sources (PDFs,
    /// screenshots, opaque images or wide color) keep the full conversion.
    init(blackInk image:CGImage) throws {
        let first = image.alphaInfo == .premultipliedFirst || image.alphaInfo == .first
        let order = image.bitmapInfo.intersection(.byteOrderMask)
        guard image.bitsPerComponent==8,image.bitsPerPixel==32,
              max(image.width,image.height)<=2304,image.bytesPerRow>=4*image.width,
              first || image.alphaInfo == .premultipliedLast || image.alphaInfo == .last,
              order == .byteOrder32Little || order == .byteOrder32Big || order.isEmpty,
              let data=image.dataProvider?.data,CFDataGetLength(data)>=image.bytesPerRow*image.height,
              let raw=CFDataGetBytePtr(data) else {
            try self.init(image:image)
            return
        }
        let w=image.width,h=image.height,stride=image.bytesPerRow
        let alpha = first == (order == .byteOrder32Little) ? 3:0
        self.init(w,h)
        withExtendedLifetime(data) {
            pixels.withUnsafeMutableBufferPointer { output in
                guard let pixels=output.baseAddress else {return}
                for y in 0..<h {
                    let src=raw.advanced(by:y*stride+alpha)
                    let dst=pixels.advanced(by:y*w)
                    for x in 0..<w {dst[x] = 255 &- src[4*x]}
                }
            }
        }
    }
    static func decode(_ data: Data) throws -> Gray {
        guard let s=CGImageSourceCreateWithData(data as CFData,nil),
              let i=CGImageSourceCreateThumbnailAtIndex(s,0,[
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2304
              ] as CFDictionary) else { throw InkError.problem("请选择图片或一张清晰的笔记截图。") }
        return try Gray(image:i)
    }
    func image() -> CGImage? {
        guard width>0,height>0,let src=CGDataProvider(data:Data(pixels) as CFData) else {return nil}
        return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:width,
                       space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:src,decode:nil,
                       shouldInterpolate:true,intent:.defaultIntent)
    }
    func png() -> Data? {
        let data=NSMutableData()
        guard let img=image(),let dest=CGImageDestinationCreateWithData(data, "public.png" as CFString, 1,nil) else { return nil }
        CGImageDestinationAddImage(dest,img,nil)
        guard CGImageDestinationFinalize(dest) else {return nil}
        return data as Data
    }
    func crop(_ box: Box, margin: Int = 0) -> Gray {
        let z=bounds.shared(box)
        guard z.area>0 else {return Gray(1,1)}
        var out=Gray(z.width+2*margin,z.height+2*margin)
        let stride=out.width
        pixels.withUnsafeBufferPointer { src in
            out.pixels.withUnsafeMutableBufferPointer { dst in
                for y in 0..<z.height {
                    dst.baseAddress!.advanced(by:(y+margin)*stride+margin).update(from:src.baseAddress!.advanced(by:(z.t+y)*width+z.l),count:z.width)
                }
            }
        }
        return out
    }
    /// Copy just the affected part of a PencilKit strip into an existing page.
    /// The untouched pixels remain byte-for-byte identical for locked glyphs.
    mutating func replace(_ box:Box,from strip:Gray,x:Int,y:Int) {
        precondition(box.area>0 && bounds.shared(box)==box && x>=0 && y>=0 &&
                     x+box.width<=strip.width && y+box.height<=strip.height)
        let stride=width
        strip.pixels.withUnsafeBufferPointer { source in
            pixels.withUnsafeMutableBufferPointer { target in
                for line in 0..<box.height {
                    target.baseAddress!.advanced(by:(box.t+line)*stride+box.l)
                        .update(from:source.baseAddress!.advanced(by:(y+line)*strip.width+x),count:box.width)
                }
            }
        }
    }
    func resized(_ w:Int,_ h:Int) throws -> Gray {
        guard let cg=image(),w>0,h>0 else { throw InkError.problem("图像尺寸无效。") }
        var out=Gray(w,h)
        try out.pixels.withUnsafeMutableBytes { p in
            guard let g=CGContext(data:p.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
            else {throw InkError.problem("无法调整图片尺寸。")}
            g.interpolationQuality = .high; g.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
        }
        return out
    }
    func inkBox(_ region: Box? = nil, below: UInt8 = 198) -> Box? {
        let z=(region ?? bounds).shared(bounds)
        guard z.area>0 else {return nil}
        return pixels.withUnsafeBytes { raw -> Box? in
            var lx=z.r, rx=z.l, ty=z.b, by=z.t
            let stride=width
            for y in z.t..<z.b {
                let i=y*stride
                var x=z.l
                // Empty space is by far the common case on a writing page.
                // Never read across a row or over the end of a subregion.
                while x+16<=z.r {
                    let block=raw.loadUnaligned(fromByteOffset:i+x,as:SIMD16<UInt8>.self)
                    if block.min()<below {
                        for j in 0..<16 where block[j]<below {
                            lx=min(lx,x+j);rx=max(rx,x+j+1);ty=min(ty,y);by=y+1
                        }
                    }
                    x+=16
                }
                while x<z.r {
                    if raw[i+x]<below {lx=min(lx,x);rx=max(rx,x+1);ty=min(ty,y);by=y+1}
                    x+=1
                }
            }
            return rx>lx ? Box(lx,ty,rx,by) : nil
        }
    }
    /// Invert dark paper, whiten faint rulings, keep sharp edges of small indices.
    func normalized(cleanPaper: Bool = true) -> Gray {
        var count=[Int](repeating:0,count:256)
        for v in pixels { count[Int(v)]+=1 }
        let inverted = count[0...108].reduce(0,+) > pixels.count/2
        if inverted {count.reverse()}
        let lo=count.firstIndex(where:{$0>0}) ?? 0
        let hi=count.lastIndex(where:{$0>0}) ?? 255
        guard hi-lo>20 else {return Gray(width,height)}
        var table=[UInt8](repeating:0,count:256)
        for i in 0...255 {
            let sample=((inverted ? 255-i : i)-lo)*255/(hi-lo)
            table[i]=UInt8(clamping:cleanPaper && sample>=215 ? 255 : sample)
        }
        var o=self
        for i in pixels.indices {o.pixels[i]=table[Int(pixels[i])]}
        return o
    }
}
