import Foundation
import CoreML
import Accelerate

struct Reading: Sendable {
    var value: String
    var score: Float
    var lowest: Float
    var secondHan:String? = nil
    static var empty: Self { Reading(value:"",score:0,lowest:0) }
}

private func openModel(_ file: URL) throws -> MLModel {
    // Text uses the Neural Engine. The small autoregressive decoder is faster on CPU.
    let config=MLModelConfiguration()
    config.computeUnits = file.lastPathComponent.contains("dec.") ? .cpuOnly : .cpuAndNeuralEngine
    return try MLModel(contentsOf:file,configuration:config)
}
private func array(_ shape:[Int], _ type:MLMultiArrayDataType = .float16) throws -> MLMultiArray {
    try MLMultiArray(shape:shape.map{NSNumber(value:$0)},dataType:type)
}
private func feature(_ v:MLFeatureProvider, _ name:String) throws -> MLMultiArray {
    guard let a=v.featureValue(for:name)?.multiArrayValue else {throw InkError.problem("识别模型的输出不匹配。")}
    return a
}
private func run(_ model:MLModel,_ input:[String:MLMultiArray]) throws -> MLFeatureProvider {
    try model.prediction(from: MLDictionaryFeatureProvider(dictionary:input))
}

/// Cache only exact, small recognition inputs. Language, layout, formulas and
/// manual corrections are still resolved for the current cell on every read.
/// The reader is owned by PageEngine and released on a memory warning.
private final class GlyphReadings {
    private struct Key:Hashable { let width:Int, margin:Int, pixels:Data }
    private struct Entry {let reading:Reading;var access:UInt64}
    private var memo=[Key:Entry]()
    private var counter:UInt64=0
    private var bytes=0
    func lookup(_ ink:Gray,margin:Int=0,compute:() throws -> Reading)throws->Reading {
        try Task.checkCancellation()
        guard ink.width<=192,ink.height<=192 else {return try compute()}
        let key=Key(width:ink.width,margin:margin,pixels:Data(ink.pixels))
        counter &+= 1
        if var hit=memo[key] {
            hit.access=counter
            memo[key]=hit
            return hit.reading
        }
        let value=try compute()
        if memo.count>=384 || bytes+key.pixels.count>2_000_000 {
            // Trim a group of cold glyphs instead of dropping hot symbols
            // when a large worksheet fills the cache.
            for (k,_) in memo.sorted(by:{$0.value.access<$1.value.access}) {
                memo.removeValue(forKey:k)
                bytes-=k.pixels.count
                if memo.count<=288 && bytes<=1_500_000 {break}
            }
        }
        bytes+=key.pixels.count
        memo[key]=Entry(reading:value,access:counter)
        return value
    }
    func reset() {memo.removeAll();bytes=0}
}
final class FormulaReader {
    private let cache=GlyphReadings()
    func reset(){cache.reset()}
    private let enc:MLModel, dec:MLModel, weights:Data, pieces:[String]
    private struct Vocab:Decodable {let pieces:[String]}
    init(_ assets:URL) throws {
        let root=assets.appendingPathComponent("Math")
        enc=try openModel(root.appendingPathComponent("pp_formulanet_plus_s_enc.mlmodelc"))
        dec=try openModel(root.appendingPathComponent("pp_formulanet_plus_s_dec.mlmodelc"))
        weights=try Data(contentsOf:root.appendingPathComponent("embedding_q8.bin"),options:.mappedIfSafe)
        pieces=try JSONDecoder().decode(Vocab.self,from:Data(contentsOf:root.appendingPathComponent("vocab_pieces.json"))).pieces
        guard weights.count==20_090_292, weights.prefix(4)==Data("FMEM".utf8), pieces.count==50_000 else {
            throw InkError.problem("公式模型不完整，请重新打开完整的应用包。")
        }
    }
    // Inverse byte-level BPE, including UTF-8 operators and symbols.
    private static let bytes:[UInt32:UInt8] = {
        var m=[UInt32:UInt8](),n:UInt32=256
        for v:UInt32 in 0...255 {
            if (33...126).contains(v) || (161...172).contains(v) || v>=174 {m[v]=UInt8(v)}
            else {m[n]=UInt8(v);n+=1}
        }
        return m
    }()
    static func unpack(_ raw:String)->String {
        let codes=raw.unicodeScalars.compactMap{ bytes[$0.value] }
        return String(decoding:codes,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func read(_ ink:Gray, margin:Int=0) throws -> Reading {
        try cache.lookup(ink,margin:margin) {try predict(ink,margin:margin)}
    }
    private func predict(_ ink:Gray,margin:Int) throws -> Reading {
        let src=ink.normalized(cleanPaper:false)
        guard let inkBox=src.inkBox(below:200),inkBox.area>=15 else {return .empty}
        let clip=src.crop(inkBox,margin:margin)
        let k=384.0/Double(max(clip.width,clip.height))
        let w=max(1,Int((Double(clip.width)*k).rounded())), h=max(1,Int((Double(clip.height)*k).rounded()))
        let small=try clip.resized(w,h)
        let input=try array([1,1,384,384])
        let dst=input.dataPointer.assumingMemoryBound(to:Float16.self)
        dst.initialize(repeating:Float16(-0.7931/0.1738),count:384*384)
        for y in 0..<h {
            let start=(y+(384-h)/2)*384+(384-w)/2
            for x in 0..<w {dst[start+x]=Float16((Float(small.pixels[y*w+x])/255-0.7931)/0.1738)}
        }
        let encOut=try run(enc,["image":input])
        var ins=[String:MLMultiArray]()
        for name in ["cross_k_0","cross_v_0","cross_k_1","cross_v_1"] { ins[name]=try feature(encOut,name) }
        let kv=try array([4,16,513,24]), mask=try array([1,1,1,516]), emb=try array([1,3,384])
        let cache=kv.dataPointer.assumingMemoryBound(to:Float16.self)
        cache.initialize(repeating:0,count:kv.count)
        let ma=mask.dataPointer.assumingMemoryBound(to:Float16.self)
        let em=emb.dataPointer.assumingMemoryBound(to:Float16.self)
        ins["inputs_embeds"]=emb; ins["past_kv"]=kv; ins["causal_mask"]=mask
        var toks=[0,0,0], out="", scores=[Float](), finished=false
        // Cap lengths and repetitions so a drawing misidentified as a formula cannot stall the UI.
        for pos in stride(from:0,to:156,by:3) {
            try Task.checkCancellation()
            for i in 0..<516 { ma[i]=(i<pos || i>=513) ? 0 : -10000 }
            weights.withUnsafeBytes { (p:UnsafeRawBufferPointer) in
                let head=p.baseAddress!
                let scales=head.advanced(by:20).assumingMemoryBound(to:Float16.self)
                let tokenW=head.advanced(by:100020).assumingMemoryBound(to:Int8.self)
                let posW=head.advanced(by:19300020).assumingMemoryBound(to:Float16.self)
                for j in 0..<3 {
                    let t=toks[j],s=Float(scales[t])
                    let ti=t*384,pi=(pos+j+2)*384
                    for n in 0..<384 {
                        em[j*384+n]=Float16(Float(tokenW[ti+n])*s+Float(posW[pi+n]))
                    }
                }
            }
            let pred=try autoreleasepool {try run(dec,ins)}
            let next=try feature(pred,"next_tokens"), prob=try feature(pred,"token_probs")
            for j in 0..<3 {
                let id=next[j].intValue
                if id == 2 {finished=true;break}
                guard id>=0,id<pieces.count else {return .empty}
                toks[j]=id
                if id>2 {out += pieces[id];scores.append(prob[j].floatValue)}
            }
            if finished {break}
            let nkv=try feature(pred,"new_kv")
            defer { withExtendedLifetime(nkv) {} }
            let p=nkv.dataPointer.assumingMemoryBound(to:Float16.self)
            let strides=nkv.strides.map{$0.intValue}
            guard strides.count == 4,strides[3]==1 else {throw InkError.problem("公式模型缓存格式错误。")}
            for a in 0..<4 {
                for b in 0..<16 {
                    let offset=a*strides[0]+b*strides[1]
                    let ci=((a*16+b)*513+pos)*24
                    for j in 0..<3 {cache.advanced(by:ci+j*24).update(from:p.advanced(by:offset+j*strides[2]),count:24)}
                }
            }
        }
        guard finished,!scores.isEmpty else {return .empty}
        return Reading(value:Self.unpack(out),score:scores.reduce(0,+)/Float(scores.count),lowest:scores.min() ?? 0)
    }
}

final class LineReader {
    private let cache=GlyphReadings()
    func reset(){cache.reset()}
    private let model:MLModel, alphabet:[String]
    init(_ assets:URL) throws {
        let root=assets.appendingPathComponent("Text")
        model=try openModel(root.appendingPathComponent("PPOCRv6Rec.mlmodelc"))
        alphabet=[""] + (try JSONDecoder().decode([String].self,from:Data(contentsOf:root.appendingPathComponent("characters.json")))) + [" "]
        guard alphabet.count==18710 else {throw InkError.problem("中英文字典不完整。")}
    }
    func read(_ ink:Gray) throws -> Reading {
        try cache.lookup(ink) {try predict(ink)}
    }
    private func predict(_ ink:Gray) throws -> Reading {
        let w=max(1,min(1536,Int(ceil(Double(ink.width)*48/Double(ink.height)))))
        let W=[160,320,640,960,1536].first{$0>=w} ?? 1536
        let resized=try ink.resized(w,48)
        let x=try array([1,3,48,W],.float32)
        let dst=x.dataPointer.assumingMemoryBound(to:Float.self)
        dst.initialize(repeating:0,count:x.count)
        for y in 0..<48 {
            for i in 0..<w {
                let offset=y*W+i, v=Float(resized.pixels[y*w+i])/127.5-1
                dst[offset]=v;dst[48*W+offset]=v;dst[96*W+offset]=v
            }
        }
        let res=try run(model,["x":x])
        let prob=try feature(res,"logits"), dim=prob.shape.map{$0.intValue}, s=prob.strides.map{$0.intValue}
        guard dim.count==3, dim[2]==alphabet.count, prob.dataType == .float32 else {
            throw InkError.problem("文字模型输出格式错误。")
        }
        defer { withExtendedLifetime(prob) {} }
        let buf=prob.dataPointer.assumingMemoryBound(to:Float.self)
        var prior = -1, out="", score=[Float](),firstStep=0,firstID=0
        for i in 0..<dim[1] {
            var best:Float=0, idx:vDSP_Length=0
            vDSP_maxvi(buf.advanced(by:s[1]*i),s[2],&best,&idx,vDSP_Length(dim[2]))
            guard best.isFinite,best > 0.005 else {return .empty}
            let id=Int(idx)
            if id != prior && id>0 && id<alphabet.count {
                if score.isEmpty {firstStep=i;firstID=id}
                out+=alphabet[id];score.append(best)
            }
            prior=id
        }
        var reading=Reading(value:out.trimmingCharacters(in:.whitespacesAndNewlines),
                            score:score.reduce(0,+)/Float(max(1,score.count)),lowest:score.min() ?? 0)
        // Keep just one alternate from the original prediction for an
        // uncertain, isolated Chinese character. No additional model pass.
        func singleHan(_ value:String)->Bool {
            guard value.unicodeScalars.count==1,let c=value.unicodeScalars.first else {return false}
            return (0x3400...0x9FFF).contains(c.value) || (0xF900...0xFAFF).contains(c.value)
        }
        if score.count==1,reading.score>=0.70,reading.score<=0.97,
           singleHan(out),ink.width<=ink.height*2 {
            var second:Float=0,other=0
            for range in [1..<firstID,(firstID+1)..<dim[2]] where !range.isEmpty {
                var value:Float=0,idx:vDSP_Length=0
                vDSP_maxvi(buf.advanced(by:s[1]*firstStep+s[2]*range.lowerBound),s[2],&value,&idx,vDSP_Length(range.count))
                if value>second {second=value;other=range.lowerBound+Int(idx)}
            }
            if second>=0.03,other>0,other<alphabet.count,singleHan(alphabet[other]) {
                reading.secondHan=alphabet[other]
            }
        }
        return reading
    }
}
