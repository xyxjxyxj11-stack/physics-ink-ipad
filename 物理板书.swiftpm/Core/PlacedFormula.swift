#if os(iOS)
import Foundation
import UIKit
import CoreGraphics

/// The selectable set includes a few useful transformations that must never
/// become OCR substitutions. Artwork belongs to the application. A notebook
/// stores only the identifier, exact expression, ink colour and paper frame.
enum InsertLibrary {
    struct Plate: Codable, Sendable {
        let id:String
        let tex:String
        let crop:CGRect
    }
    struct Index: Codable, Sendable {
        let tones:[String]
        let plates:[Plate]
    }
    static let entries:[EquationEntry] = {
        let url=Assets.root.appendingPathComponent("FormulaExtras.json")
        let extra=(try? JSONDecoder().decode([EquationEntry].self,from:Data(contentsOf:url))) ?? []
        return extra + EquationBook.shared.entries
    }()
    static let lookup = Dictionary(entries.map{($0.id,$0)},uniquingKeysWith:{first,_ in first})
    private static let index:Index = {
        let url=Assets.root.appendingPathComponent("FormulaPlates.json")
        return (try? JSONDecoder().decode(Index.self,from:Data(contentsOf:url))) ?? Index(tones:[],plates:[])
    }()
    private static let positions=Dictionary(index.plates.enumerated().map{($1.id,$0)},uniquingKeysWith:{first,_ in first})
    static var tones:[String] {index.tones}
    static var pageCount:Int {index.plates.count*tones.count}
    static func source(_ key:String,tone:String)->(page:Int,crop:CGRect)? {
        guard let position=positions[key],let color=tones.firstIndex(of:tone),
              let entry=lookup[key] else {return nil}
        let plate=index.plates[position]
        guard plate.tex==entry.tex,plate.crop.width>0,plate.crop.height>0,
              CGRect(x:0,y:0,width:936,height:288).contains(plate.crop) else {return nil}
        return (position*tones.count+color+1,plate.crop)
    }
}

struct PlacedFormula:Identifiable,Equatable,Codable,Sendable {
    let id:UUID
    let key:String
    let tex:String
    var tone:String
    var frame:CGRect
    var title:String {InsertLibrary.lookup[key]?.zh ?? "公式"}

    init(_ row:EquationEntry,tone:String,step:CGFloat,limit:CGSize,replacing:Self?=nil) throws {
        guard let source=InsertLibrary.source(row.id,tone:tone),
              row.tex==InsertLibrary.lookup[row.id]?.tex else {throw Self.unavailable}
        id=replacing?.id ?? UUID()
        key=row.id;tex=row.tex;self.tone=tone
        let natural=source.crop.size
        let preferred=max(0.65,min(1.6,step*0.72/36))
        let factor=min(preferred,(limit.width-10)/natural.width,(limit.height-10)/natural.height)
        guard factor.isFinite,factor>0 else {throw Self.unavailable}
        frame=CGRect(x:0,y:0,width:natural.width*factor,height:natural.height*factor)
        if let old=replacing {
            frame=centered(at:CGPoint(x:old.frame.midX,y:old.frame.midY),in:limit)
        }
    }
    static var unavailable: InkError {.problem("这条公式的离线排版未就绪，已保留原页面。")}
    func centered(at p:CGPoint,in size:CGSize)->CGRect {
        CGRect(x:max(2,min(p.x-frame.width/2,size.width-2-frame.width)),
               y:max(2,min(p.y-frame.height/2,size.height-2-frame.height)),
               width:frame.width,height:frame.height)
    }
    func scaled(_ factor:CGFloat,in size:CGSize) throws -> Self {
        var copy=self
        copy.frame.size.width*=factor;copy.frame.size.height*=factor
        guard let crop=InsertLibrary.source(key,tone:tone)?.crop,
              (0.39...3.6).contains(copy.frame.width/crop.width),copy.frame.width<=size.width-4,
              copy.frame.height<=size.height-4 else {throw InkError.problem("已到这条公式的缩放边界。")}
        copy.frame=copy.centered(at:CGPoint(x:frame.midX,y:frame.midY),in:size)
        return copy
    }
    static func valid(_ marks:[Self],in size:CGSize)->Bool {
        if marks.isEmpty {return true}
        guard marks.count<=128,Set(marks.map(\.id)).count==marks.count else {return false}
        let paper=CGRect(origin:.zero,size:size).insetBy(dx:-0.001,dy:-0.001)
        for (i,mark) in marks.enumerated() {
            let f=mark.frame
            guard let source=InsertLibrary.source(mark.key,tone:mark.tone),
                  InsertLibrary.lookup[mark.key]?.tex==mark.tex,
                  f.size.width>0,f.size.height>0,!f.isInfinite,paper.contains(f),
                  (0.15...3.61).contains(f.width/source.crop.width),
                  abs(f.width/source.crop.width-f.height/source.crop.height)<0.0001,
                  !marks[..<i].contains(where:{$0.frame.intersects(f)}) else {return false}
        }
        return true
    }
}

/// Drawing an existing formula needs neither a recognizer nor a web process.
/// Use the same transparent vector page for the picker, paper and PDF export.
@MainActor enum FormulaArt {
    private static let document=CGPDFDocument(Assets.root.appendingPathComponent("FormulaPlates.pdf") as CFURL)
    static func available(_ key:String,tone:String)->Bool {
        guard let document,document.numberOfPages==InsertLibrary.pageCount,
              let content=InsertLibrary.source(key,tone:tone) else {return false}
        return document.page(at:content.page) != nil
    }
    @discardableResult static func draw(_ key:String,tone:String,in frame:CGRect,on ctx:CGContext)->Bool {
        guard let document,document.numberOfPages==InsertLibrary.pageCount,
              let content=InsertLibrary.source(key,tone:tone),let page=document.page(at:content.page),
              !frame.isEmpty else {return false}
        let crop=content.crop
        let scale=min(frame.width/crop.width,frame.height/crop.height)
        ctx.saveGState()
        ctx.clip(to:frame)
        ctx.translateBy(x:frame.midX,y:frame.midY)
        ctx.scaleBy(x:scale,y:-scale)
        ctx.translateBy(x:-crop.midX,y:-crop.midY)
        ctx.drawPDFPage(page)
        ctx.restoreGState()
        return true
    }
}

@MainActor final class FormulaImage:UIView {
    private var key="", tone=""
    override init(frame:CGRect) {
        super.init(frame:frame)
        isOpaque=false;isUserInteractionEnabled=false;contentMode = .redraw
        backgroundColor = .clear
    }
    required init?(coder:NSCoder) {nil}
    func configure(_ key:String,_ tone:String) {
        guard self.key != key || self.tone != tone else {return}
        self.key=key;self.tone=tone
        setNeedsDisplay()
    }
    override func draw(_ rect:CGRect) {
        if let context=UIGraphicsGetCurrentContext() {
            FormulaArt.draw(key,tone:tone,in:bounds,on:context)
        }
    }
}
#endif
