"""Deterministic local glyphs for the image-only Han regression probe."""
import json
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont,ImageOps

folder=Path("tmp/grid-han")
folder.mkdir(parents=True,exist_ok=True)
def optional(name):
    return next(Path('/System/Library/AssetsV2').glob('com_apple_MobileAsset_Font*/*.asset/AssetData/'+name),None)
fonts=[('Hei',Path('/System/Library/Fonts/STHeiti Light.ttc'),1),
       ('Kai',optional('Kaiti.ttc'),0),('Xing',optional('Xingkai.ttc'),2),
       ('Zhi',Path('物理板书.swiftpm/Assets/Web/ZhiMangXing-Regular.ttf'),0)]
tests={
    "ordinary":"我爱中文 今天开始学习 你好世界 大家好 中国人 人工智能 明天上午 认真写字 读书笔记 学校生活 阳光明媚 时间安排 今天星期六".split(),
    "physics":"物理 加速度 动量守恒 电场强度 电流电压 电磁感应 牛顿运动定律 入射角 重力势能 速度时间图 水平分量 热力学 自由落体 圆周运动 机械能守恒 波的干涉 力和运动".split(),
    "context":"第一 第二 第十 第十一 第二十 第二章 第一次 第二次 第十次 一个人 二人 十分钟 一米 二米 十米 一天 二天 十天 一二三 二十 十二 二十一 三十二 牛顿第一定律 牛顿第二定律".split(),
    "math":"1+2 2-1 1=1 x+y x-y x=y F=ma V=IR 1+2=3 速度=距离 物理F=ma 物理1+2 物理x-y 物理x=y".split(),
    "mixed":"第4章 我爱4文 4国人 中文4字 一个人4 物理4米 中1文 物理2天 第8次 第0次 第S章 物理3米".split(),
    "isolated":"一 二 十 + - =".split()
}
letters=set(''.join(''.join(group) for group in tests.values()))
roman=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',96)
cases=[]
for name,path,idx in fonts:
    if not path or not path.exists():continue
    font=ImageFont.truetype(str(path),96,index=idx)
    def raster(ch):
        im=Image.new('L',(180,180),255)
        ImageDraw.Draw(im).text((90,90),ch,font=roman if ch.isascii() else font,anchor="mm",fill=16)
        return im.crop(ImageOps.invert(im).getbbox())
    ink={ch:raster(ch) for ch in letters}
    for step in [64,100]:
        files={}
        for ch,im in sorted(ink.items()):
            scale=step*0.68/max(im.width,im.height,ink['F'].height if ch.isascii() else 0)
            out=im.resize((max(1,round(im.width*scale)),max(1,round(im.height*scale))),Image.Resampling.LANCZOS)
            file=f'{name}-{step}-{ord(ch):x}.png'
            out.save(folder/file)
            files[ch]=file
        cases.append(dict(face=name,step=step,files=files))
if not any(case['face']=='Hei' for case in cases):
    raise RuntimeError('STHeiti Light is needed for the safety checks')
(folder/'cases.json').write_text(json.dumps(dict(cases=cases,tests=tests),ensure_ascii=False))
