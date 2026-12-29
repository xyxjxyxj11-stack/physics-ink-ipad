// Read the original SFNT name records from shipped fonts, without installing
// them or converting their outlines. No npm dependencies or network access.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');

function tables(data) {
    const result = new Map();
    const woff = data.toString('ascii',0,4) === 'wOF2';
    const count = data.readUInt16BE(woff ? 12:4);
    assert(count>0 && count<256);
    if (!woff) {
        for (let at=12;at<12+count*16;at+=16) {
            const tag = data.toString('ascii',at,at+4);
            const start = data.readUInt32BE(at+8);
            const length = data.readUInt32BE(at+12);
            assert(start+length<=data.length);
            result.set(tag,data.subarray(start,start+length));
        }
        return result;
    }
    // WOFF2 sections 4.1–4.2. name and OS/2 use untransformed bytes.
    assert.equal(data.readUInt32BE(8),data.length);
    assert.notEqual(data.toString('ascii',4,8),'ttcf');
    let cursor=48, offset=0;
    function base128() {
        let value=0;
        for (let i=0;i<5;i++) {
            const byte=data.readUInt8(cursor++);
            value=value*128+(byte & 127);
            if (byte<128) return value;
        }
        throw Error('Invalid WOFF2 length');
    }
    const records=[];
    for (let i=0;i<count;i++) {
        const flag=data.readUInt8(cursor++), key=flag & 63;
        const tag=key===63 ? data.toString('ascii',cursor,cursor+=4) :
            ['cmap','head','hhea','hmtx','maxp','name','OS/2','post','cvt ','fpgm','glyf','loca'][key];
        const raw=base128();
        const transform=flag >> 6;
        const converted=(tag==='glyf' || tag==='loca') ? transform!==3 : transform!==0;
        const size=converted ? base128() : raw;
        if (tag==='name' || tag==='OS/2') {
            assert(!converted);
            records.push({tag,offset,size});
        }
        offset+=size;
    }
    const bytes=zlib.brotliDecompressSync(data.subarray(cursor,cursor+data.readUInt32BE(20)),
                                          {maxOutputLength:32*1024*1024});
    assert.equal(bytes.length,offset);
    for (const row of records) result.set(row.tag,bytes.subarray(row.offset,row.offset+row.size));
    return result;
}
function metadata(data) {
    const font=tables(data);
    const name=font.get('name');
    assert(name,'Missing SFNT names');
    const start=name.readUInt16BE(4);
    const names={};
    for (let i=0;i<name.readUInt16BE(2);i++) {
        const at=6+12*i, platform=name.readUInt16BE(at), key=name.readUInt16BE(at+6);
        if (![0,3].includes(platform) || ![0,1,5,6,13,14].includes(key)) continue;
        const off=start+name.readUInt16BE(at+10), length=name.readUInt16BE(at+8);
        assert(off+length<=name.length && length%2===0);
        const text=Buffer.from(name.subarray(off,off+length)).swap16().toString('utf16le');
        if(!names[key])names[key]=[];
        if(!names[key].includes(text))names[key].push(text);
    }
    return {names,fsType:font.get('OS/2')?.readUInt16BE(8),sha256:crypto.createHash('sha256').update(data).digest('hex')};
}

const root=path.resolve(__dirname,'..');
const read=file=>fs.readFileSync(path.join(root,file),'utf8');
const inventory=JSON.parse(read('tools/font_inventory.json'));
const pkg='物理板书.swiftpm/';
const assets=pkg+'Assets/';
const css=read(assets+'Web/notes.css');
const hanCSS=read(assets+'Web/ink.css');
const chosenChinese=new Set();
const picker=read(pkg+'Core/NoteFaces.swift');
const sheet=read(pkg+'Core/InkRenderer.swift');
const codes=new Set(), titles=new Set(), families=new Set();
let woff=0, wrapped=0;
for (const [file,meta] of Object.entries(inventory.fonts)) {
    const data=fs.readFileSync(path.join(root,assets,file));
    const lossless = file.endsWith('.woff');
    let original = data;
    if (lossless) {
        wrapped++;
        assert.equal(crypto.createHash('sha256').update(data).digest('hex'),meta.sha256,file);
        original = require('node:child_process').execFileSync('python3', [
            '-c','from tools.font_wrap import unpack;import sys;sys.stdout.buffer.write(unpack(sys.stdin.buffer.read()))'
        ], {cwd:root,input:data,maxBuffer:36_000_000});
        assert(meta.source.endsWith('/'+path.parse(file).name+'.ttf'));
        assert(hanCSS.includes("url('"+path.basename(file)+"') format('woff')"));
    }
    const {names,fsType,sha256}=metadata(original);
    const id=path.parse(file).name;
    assert.deepEqual(names[6],[id],file);
    assert.equal(sha256,lossless ? meta.sourceSHA256 : meta.sha256,file);
    if (meta.han) {
        assert.equal(fsType,4,file);
        assert.equal(meta.export,'raster');
        assert.deepEqual(meta.also,['ARPHICPL.TXT','DejaVu-LICENSE.txt']);
        assert.deepEqual(names[6],[id]);
        assert.match(names[13].join(' '),/Arphic Public License \(1999\).*Bitstream Vera/);
        assert(!names[13].join(' ').match(/SIL Open Font/i));
        assert.match(meta.source,/^https:\/\/raw\.githubusercontent\.com\/gradetwo\/(lingfei|shoujin|sushi)\/[0-9a-f]{40}\/fonts\/woff2\//);
        assert(meta.source.endsWith('/'+id+'.woff2'));
        assert.match(read(assets+'Licenses/'+meta.license),/Arphic Public License/i);
        assert.match(read(assets+'Licenses/ARPHICPL.TXT'),/Automatic Receipt/);
        assert.match(read(assets+'Licenses/DejaVu-LICENSE.txt'),/Bitstream Vera Fonts Copyright/);
        assert(picker.includes('code:"'+meta.han+'",id:"'+id+'",title:"'+meta.title+'",hint:"'+meta.hint+'",previewOnly:true'));
        assert(hanCSS.includes('font-family:InkChinese'+meta.han+";src:url('"+id+".woff2')"));
        assert(!sheet.includes('"'+id+'"'));
        chosenChinese.add(id);
        continue;
    }
    assert.equal(fsType,0,file);
    const notice=read(assets+'Licenses/'+meta.license).replaceAll('\r','');
    assert.match(notice,/SIL OPEN FONT LICENSE Version 1\.1/i,file);
    assert.match(notice,/TERMINATION/);
    assert.match(notice,/DISCLAIMER/);
    assert(names[13].some(t=>t.includes('SIL Open Font License')),file);
    if (file.endsWith('.woff2')) {
        woff++;
        assert(meta.source.endsWith('#package/dist/fonts/'+path.basename(file)));
        families.add(names[1][0]);
        for (const t of names[13]) assert(notice.includes(t.trim()),file);
        assert(sheet.includes('"'+id+'"'),file);
    } else {
        assert(meta.source.startsWith('https://raw.githubusercontent.com/google/fonts/'+inventory.googleFontsRevision+'/ofl/'));
        if (meta.code) {
            codes.add(meta.code);
            titles.add(meta.title);
            assert(css.includes('font-family:Note'+meta.code+";src:url('"+id+".ttf')"),file);
            assert(picker.includes('code:"'+meta.code+'",id:"'+id+'",title:"'+meta.title+'",hint:"'+meta.hint+'"'),file);
        } else {
            assert(['ZhiMangXing-Regular','LongCang-Regular','LiuJianMaoCao-Regular','MaShanZheng-Regular'].includes(id));
            assert(picker.includes('id:"'+id+'"'));
            assert(hanCSS.includes("url('"+path.basename(file)+"')"));
            chosenChinese.add(id);
            assert(sheet.includes('"'+id+'"'));
        }
    }
}
assert.equal(chosenChinese.size,7);
const samples=new Set();
for(const code of 'ZLMCQSD') {
    const data=fs.readFileSync(path.join(root,assets,'TypeSamples','Han-'+code+'.png'));
    assert.equal(data.toString('ascii',1,4),'PNG');
    assert.equal(data.readUInt32BE(16),804);
    assert.equal(data.readUInt32BE(20),126);
    assert(data.length<30000 && data.length>2000);
    samples.add(crypto.createHash('sha256').update(data).digest('hex'));
}
assert.equal(samples.size,7);
assert(!/(https?:|local\s*\(|@import|data:)/i.test(hanCSS));
assert.equal(woff,20);
assert.equal(families.size,12);
assert.equal([...codes].sort().join(''),'ABCDEFGHIJKL');
assert.equal(titles.size,12);
assert.equal(css.match(/@font-face/g)?.length,12);
assert(!/(https?:|local\s*\(|@import|data:)/i.test(css));
assert.equal(wrapped,3);
const browser=read(pkg+'App/FormulaBrowser.swift');
assert(!browser.includes('WKWebView') && browser.includes('FormulaImage'));
const {plates,tones}=JSON.parse(read(assets+'FormulaPlates.json'));
const formulas=['FormulaExtras','Edexcel'].flatMap(name=>JSON.parse(read(assets+name+'.json')));
assert.equal(tones.length,6);
assert.equal(plates.length,200);
assert.deepEqual(plates.map(({id,tex})=>[id,tex]), formulas.map(({id,tex})=>[id,tex]));
assert.equal(new Set(plates.map(p=>p.id)).size,plates.length);
assert(!/(Baskerville-Italic\.ttc|local\s*\()/i.test(read(assets+'Web/ink.css')));
assert(!sheet.includes('王羲之') && !sheet.includes('"Chinese.font"'));
assert(sheet.includes('UserAuthorizedChinese-v1.font'));
console.log('Verified 39 original SFNT names, embedding flags, OFL / Arphic / Bitstream notices, 7 Chinese and 12 English picker styles and 12 KaTeX families.');
