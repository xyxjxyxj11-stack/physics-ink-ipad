import Foundation

/// A small punctuation tile normally vetoes word OCR. Only open a second
/// path for a complete English word with a low mark, or a compact hyphen
/// between two independently read parts. Every tile keeps its own address.
struct GridEnglish {
    private var dash:Int?
    private var end:String?
    private var marks=Set<CellAddress>()

    func contains(_ at:CellAddress)->Bool {marks.contains(at)}

    // Downsampling can add one pixel to each edge of a pen stroke.
    // Allow a slightly thicker hyphen only if every column in its core
    // contains one continuous run, never the two bars of an equals sign.
    private static func bar(_ page:Gray,_ b:Box)->Bool {
        guard b.width>=8,b.width*2>=b.height*5 else {return false}
        if let op=GridReader.operatorSign(page,b) {return op=="-"}
        for x in (b.l+b.width/8)..<(b.r-b.width/8) {
            var runs=0,inside=false
            for y in b.t..<b.b {
                let ink=page.pixels[y*page.width+x]<185
                if ink && !inside {runs+=1}
                inside=ink
            }
            if runs != 1 {return false}
        }
        return true
    }

    init?(_ page:Gray,run:[CellGrid.Tile]) {
        guard run.count>=5,let last=run.last else {return nil}
        // A filled, baseline dot after a word is distinct from a high
        // multiplication dot, the lower loop of a letter or a detached index.
        let b=last.ink,q=last.box
        if b.width*6<=q.width,b.height*4<q.height,
           (b.t-q.t)*5>=q.height*3,(b.b-q.t)*10<=q.height*9,
           abs(b.cx-q.cx)*6<=q.width {
            if b.height*4<=b.width*5,b.width*4<=b.height*5 {
                var dark=0
                for y in b.t..<b.b {
                    for x in b.l..<b.r where page.pixels[y*page.width+x]<185 {dark+=1}
                }
                if dark*10>=b.area*6 {end="."}
            } else if b.height*2>=3*b.width,
                      let top=page.inkBox(Box(b.l,b.t,b.r,b.cy),below:185),
                      let bottom=page.inkBox(Box(b.l,b.cy,b.r,b.b),below:185),
                      bottom.cx<top.cx,bottom.width<=top.width {
                end=","
            }
            if end != nil {marks.insert(last.at)}
        }
        // The last four cells of the right-hand part must be letters.
        // Reject full-width minus signs, bars and off-centre strokes.
        let length=run.count-(end==nil ? 0:1)
        if length>=6 {
            for i in 1..<(length-4) {
                let tile=run[i],b=tile.ink,q=tile.box
                guard b.width*5>=q.width,b.width*5<=q.width*2,b.height*7<=q.height,
                      abs(b.cy-q.cy)*8<=q.height,abs(b.cx-q.cx)*6<=q.width,
                      Self.bar(page,b) else {continue}
                guard dash==nil,i != 2 else {return nil}
                dash=i
                marks.insert(tile.at)
            }
        }
        if marks.isEmpty {return nil}
    }

    func read(_ page:Gray,run:[CellGrid.Tile],reader:LineReader,
              word:([CellGrid.Tile],Bool)throws->[String]?)throws->[String]? {
        let body=run.dropLast(end==nil ? 0:1)
        let suffix=end.map{[$0]} ?? []
        guard let dash else {
            guard let letters=try word(Array(body),false) else {return nil}
            return letters+suffix
        }
        let right=Array(body.dropFirst(dash+1))
        guard let rhs=try word(right,true),
              rhs.allSatisfy({$0.first?.isLowercase==true}),
              rhs.contains(where:{"aeiouy".contains($0)}) else {return nil}
        // A wide letter can be scaled down to fit a square. Only
        // ascenders and descenders support a second height in the word.
        // Otherwise require multiple vowel positions for a possible minus.
        let heights=right.map{$0.ink.height}.sorted()
        let extended=zip(rhs,right).contains { letter,tile in
            "bdfghjklpqty".contains(letter) && tile.ink.height*5>=heights[0]*6
        }
        guard extended || rhs.filter({"aeiouy".contains($0)}).count>=2 else {return nil}
        var lhs=[String]()
        if dash==1 {
            // A single prefix must be a full-size capital. Do not turn
            // lowercase variables and short products such as v-u into prose.
            let b=run[0].ink,q=run[0].box
            guard b.height*2>=q.height,b.width*4>=q.width else {return nil}
            let a=try reader.read(page.crop(b,margin:max(3,b.height/9)))
            guard a.score>=0.94,a.value.count==1,let c=a.value.first,c.isASCII,c.isUppercase else {return nil}
            // Lowercase forms of these letters share their capital's
            // outline. Require visible height above the lowercase body.
            if "COSUVWXZ".contains(c),b.height*10<heights[heights.count/3]*11 {return nil}
            lhs=[a.value]
        } else {
            guard let letters=try word(Array(body.prefix(dash)),false),
                  letters.dropFirst().allSatisfy({$0.first?.isLowercase==true}),
                  letters.contains(where:{"aeiouy".contains($0.lowercased())}) else {return nil}
            lhs=letters
        }
        return lhs+["-"]+rhs+suffix
    }
}
