"""Deterministic 2-D pen traces for the physics engine; no scanned notes or math fonts.
Run python3 tests/handmath.py from project root. Requires reportlab and pdftoppm.
A suite of fixed handwriting styles is a regression aid, not a user accuracy estimate.
"""
from pathlib import Path
import ast, json, random, subprocess, sys
from reportlab.pdfgen import canvas
root=Path(__file__).resolve().parents[1]
dst=root/'tmp'/'handmath'
custom = '--custom' in sys.argv
if custom: dst=dst/'custom'
elif '--ial' in sys.argv: dst=dst/'ial'
dst.mkdir(exist_ok=True,parents=True)
fixture=ast.parse((root/'tests'/'pen_tests.py').read_text())
paths=next(ast.literal_eval(a.value) for a in fixture.body if isinstance(a,ast.Assign) and getattr(a.targets[0],'id',None)=='paths')
paths.update({
 '4':[[[15,0],[0,21],[23,20]],[[17,10],[17,31]]],
 '5':[[[18,0],[3,2],[1,16],[26,3,23,37,0,29]]],
 '6':[[[15,-1],[-3,15,-2,31,8,31],[20,32,25,3,2,17]]],
 'u':[[[3,0],[-4,30,3,41,20,4],[24,-8,16,27,24,29]]],
 't':[[[12,-3],[9,12,0,40,18,25]],[[0,8],[22,7]]],
 'x':[[[0,4],[19,29]],[[20,2],[0,30]]],
 'y':[[[1,3],[0,38,13,24,21,1],[19,12,11,57,0,37]]],
 'c':[[[17,4],[-2,-5,-7,37,16,27]]],
 'p':[[[2,1],[0,41]],[[2,7],[29,-16,27,32,1,24]]],
 'o':[[[9,2],[-2,1,-3,30,7,30],[21,32,26,1,9,2]]],
 'n':[[[3,3],[0,27],[4,8,24,-18,19,15],[16,28,16,30,23,26]]],
 'i':[[[3,9],[1,27]],[[5,0],[5,1]]],
 'h':[[[5,-4],[1,28],[8,-1,20,1,15,23],[15,26,14,30,20,28]]],
 'r':[[[2,3],[0,28],[8,2,12,1,18,3]]],
 'R':[[[3,0],[0,32]],[[3,1],[27,-6,28,14,5,15],[21,30]]],
 'I':[[[0,1],[20,0]],[[10,1],[8,32]],[[1,31],[17,31]]],
 'V':[[[0,1],[10,32],[27,0]]],
 'P':[[[3,1],[1,33]],[[4,2],[31,-6,23,18,3,17]]],
 'T':[[[0,0],[25,1]],[[13,2],[12,31]]],
 'Δ':[[[3,30],[16,0],[26,29],[2,31]]],
 'θ':[[[14,0],[2,-2,-3,24,4,29],[14,38,29,0,14,0]],[[3,14],[18,15]]],
 'π':[[[0,7],[10,1,24,9,29,4]],[[10,6],[5,29]],[[21,6],[18,25,17,31,26,29]]],
 '×':[[[0,4],[22,26]],[[22,4],[1,26]]],
 '(': [[[10,-4],[-2,7,-1,26,9,34]]],
 ')': [[[0,-3],[12,6,11,25,1,34]]],
 '±':[[[0,10],[22,9]],[[11,0],[10,22]],[[0,29],[22,28]]],
})
widths={'i':7,'1':12,'4':23,'π':30,'Δ':27,'F':20,'m':31,'V':27,'v':24,'I':21,'t':22,'=':25,'+':24,'-':22,'×':24,'(':12,')':12,'.':3,' ':10}
def text(s,x=0,y=0,k=1):
    out=[]
    for a in s:
        if a!=' ': out.append((a,x,y,k))
        x+=k*(widths.get(a,20)+6.5)
    return out
def frac(x,num,den,k=.84,y=0,w=None):
    def size(s):return sum(widths.get(ch,20)+6.5 for ch in s)-6.5
    width=w or max(size(num),size(den))*k+16
    return [('_',x,y+14,width)]+text(num,x+(width-size(num)*k)/2,y+7-32*k,k)+text(den,x+(width-size(den)*k)/2,y+22,k)
def rootline(x,w,y=-9):return [('#',x,y,w)]
cases=[
 ('accel',r'a=\frac{v-u}{t}',text('a =')+frac(88,'v-u','t')),
 ('accelwide',r'a=\frac{v-u}{t}',text('a =')+frac(94,'v-u','t',.94,0,125)),
 ('accelchain',r'a=\frac{v-u}{t}=\frac{18-6}{3}=4',text('a =')+frac(87,'v-u','t')+text('=',195)+frac(235,'18-6','3')+text('= 4',355)),
 ('deltav',r'a=\frac{\Delta v}{\Delta t}',text('a =')+frac(91,'Δv','Δt')),
 ('mover',r'F=\frac{mv^{2}}{r}',text('F =')+frac(92,'mv','r',.91,0,90)+text('2',162,-32,.6)),
 ('simplefrac',r'\frac{1}{2}',frac(48,'1','2',.9,0,48)),
 ('slope',r'\frac{y_{2}-y_{1}}{x_{2}-x_{1}}',[('_',23,15,135)]+text('y',29,-24,.81)+text('2',49,-9,.55)+text('-',72,-24,.8)+text('y',100,-24,.81)+text('1',123,-10,.55)+text('x',29,28,.81)+text('2',49,43,.55)+text('-',72,28,.8)+text('x',100,28,.81)+text('1',123,42,.55)),
 ('suvat',r's=ut+\frac{1}{2}at^{2}',text('s = ut +')+frac(205,'1','2',.84,0,43)+text('at',259)+text('2',314,-15,.58)),
 ('ek',r'E_{k}=\frac{1}{2}mv^{2}',text('E')+text('k',25,19,.61)+text('=',63)+frac(111,'1','2',.75,0,41)+text('mv',172)+text('2',233,-14,.61)),
 ('energychain',r'E_{k}=\frac{1}{2}mv^{2}=\frac{1}{2}\times2\times3^{2}=9',text('E')+text('k',25,19,.61)+text('=',63)+frac(105,'1','2',.8,0,41)+text('mv',160)+text('2',220,-14,.62)+text('=',250)+frac(288,'1','2',.8,0,41)+text('×2×3',345)+text('2',452,-14,.6)+text('= 9',476)),
 ('ep',r'E_{p}=mgh',text('E')+text('p',24,16,.6)+text('= mgh',60)),
 ('mass',r'E=mc^{2}',text('E = mc')+text('2',151,-14,.65)),
 ('speed',r'v=\sqrt{2gh}',text('v =')+rootline(84,119)+text('2gh',116)),
 ('mod',r'r=\sqrt{x^{2}+y^{2}}',text('r =')+rootline(88,183,-22)+text('x',120)+text('2',142,-13,.63)+text('+',171)+text('y',214)+text('2',238,-12,.64)),
 ('power',r'P=I^{2}R',text('P = I')+text('2',122,-15,.6)+text('R',149)),
 ('current',r'I_{1}+I_{2}=I_{3}',text('I')+text('1',21,18,.59)+text('+',50)+text('I',87)+text('2',110,18,.59)+text('=',141)+text('I',182)+text('3',204,18,.59)),
 ('sin',r'F=mg\sin\theta',text('F = mg sin θ')),
 ('cos',r'v_{x}=v\cos\theta',text('v')+text('x',25,19,.58)+text('= v cos θ',60)),
 ('pyth',r'\sin^{2}\theta+\cos^{2}\theta=1',text('sin')+text('2',67,-12,.58)+text('θ + cos',92)+text('2',266,-12,.58)+text('θ = 1',288)),
 ('slopeangle',r'\sin\theta=\frac{h}{r}',text('sin θ =')+frac(181,'h','r',.9,0,55)),
 ('quad',r'x^{2}+2x+1=0',text('x')+text('2',23,-14,.61)+text('+ 2x + 1 = 0',52)),
 ('delta',r'\Delta E=mc\Delta T',text('ΔE = mcΔT')),
 ('pi',r'T=2\pi\sqrt{\frac{r}{g}}',text('T = 2π')+rootline(165,100,-35)+frac(204,'r','g',.84,0,49)),
 ('units',r'g=9.81ms^{-2}',text('g = 9.81 m s')+text('-2',293,-14,.58))
]
if '--ial' in sys.argv or custom:
    # Additional independently drawn textbook examples, with both upper and
    # lower-case quantities. The corpus does not rely on a formula library.
    paths.update({
        'W':[[[0,1],[7,30],[17,8],[24,30],[35,0]]],
        'Q':[[[14,1],[-4,0,-4,31,9,32],[21,35,27,0,13,1]],[[12,22],[25,36]]],
        'A':[[[1,30],[13,0],[24,31]],[[6,20],[19,20]]],
        'C':[[[21,5],[8,-8,-4,13,3,27],[8,37,18,29,22,26]]],
        'B':[[[3,0],[1,33]],[[3,2],[24,-6,27,13,4,16],[29,13,26,33,2,32]]],
        'N':[[[2,31],[4,0],[22,31],[23,0]]],
        'L':[[[4,0],[2,31],[21,30]]],
        'λ':[[[3,1],[13,-4,10,22,24,31]],[[13,12],[0,30]]],
        'ω':[[[6,4],[-5,32,8,38,13,11],[9,44,33,26,25,3]]],
        'f':[[[19,1],[0,-7,11,29,0,38]],[[0,10],[17,10]]],
        'd':[[[19,8],[6,0,-4,26,3,28],[15,35,19,9,20,-3],[17,13,14,24,21,29]]],
        'l':[[[6,0],[4,12,2,28,6,30],[11,31,13,29,16,26]]],
        'b':[[[5,0],[1,30]],[[4,18],[20,-7,29,31,2,30]]],
    })
    widths.update({'W':36,'Q':27,'λ':26,'ω':29,'A':25,'N':24,'B':24})
    cases.extend([
        ('wave',r'v=f\lambda',text('v = fλ')),
        ('work',r'W=Fs\cos\theta',text('W = Fs cos θ')),
        ('hooke',r'F=kx',text('F = kx')),
        ('elastic',r'E=\frac{1}{2}kx^{2}',text('E =')+frac(90,'1','2',.79,0,42)+text('kx',145)+text('2',198,-14,.58)),
        ('momentum',r'p=mv',text('p = mv')),
        ('impulse',r'F\Delta t=\Delta p',text('FΔt = Δp')),
        ('powerfv',r'P=Fv',text('P = Fv')),
        ('iv',r'P=IV',text('P = IV')),
        ('ohm',r'V=IR',text('V = IR')),
        ('charge',r'Q=It',text('Q = It')),
        ('capacitor',r'C=\frac{Q}{V}',text('C =')+frac(91,'Q','V',.85,0,54)),
        ('magnetic',r'F=BIl\sin\theta',text('F = BIl sin θ')),
        ('gas',r'pV=NkT',text('pV = NkT')),
        ('harmonic',r'a=-\omega^{2}x',text('a = -ω')+text('2',159,-11,.55)+text('x',187)),
        ('angular',r'\omega=2\pi f',text('ω = 2π f')),
        ('pendulum',r'T=2\pi\sqrt{\frac{l}{g}}',text('T = 2π')+rootline(165,100,-35)+frac(204,'l','g',.84,0,49)),
        ('photon',r'E=hf',text('E = hf')),
        ('debroglie',r'\lambda=\frac{h}{p}',text('λ =')+frac(100,'h','p',.86,0,52)),
        ('pressure',r'p=\frac{F}{A}',text('p =')+frac(85,'F','A',.86,0,53)),
        ('restmass',r'm=\frac{E}{c^{2}}',text('m =')+frac(107,'E','c',.84,0,55)+text('2',149,10,.52)),
    ])
if custom:
    # Equal-width bars, swapped variables and changed signs exercise the
    # student's spelling. Do not pick a label from the equation catalogue.
    ratios = ['x=p/R','y=m/n','s=P/t','t=V/a','x=I/R','v=p/Q',
              'Q=F/A','p=V/I','F=p/A','x=W/t','b=d/T','u=V/P',
              'R=x/y','g=s/t','a=x/y','m=p/V','A=F/p','N=p/t',
              'E=Q/I','P=Q/V','Q=v/t','Q=V/t','k=F/d','C=P/V',
              's=x-y/t','t=x+y/p','a=v+u/t','E=mg/h','x=2a/t',
              'Q=V-I/R','P=F-v/t','P=F+V/t','I=V/p+R','m=E/x+y',
              'T=a/2π','y=d/x-y','F=Δp/t','p=ΔE/Δt','a=Δx/Δt','x=λ/p']
    cases=[]
    for ratio in ratios:
        lhs, rhs = ratio.split('=')
        num, den = rhs.split('/')
        marks = text(lhs+' =') + frac(95,num,den,.85,w=58 if len(num)==len(den)==1 else None)
        expected = (lhs+'=\\frac{'+num+'}{'+den+'}').replace('Δ','\\Delta ').replace('λ','\\lambda ').replace('π','\\pi ')
        cases.append(('custom'+str(len(cases)+1),expected,marks))
styles={
 'normal':(0,.02,.68,1.1,2.1,108),
 'sloped':(3.4,.095,1.12,1.9,2.2,103),
 'small':(-2.5,.14,1.3,1.75,2.7,75),
}
def paint(c,items,style,seed):
    angle,slant,jitter,drift,weight,*_=styles[style]
    rnd=random.Random(seed)
    c.saveState();c.translate(17,113);c.rotate(angle);c.scale(1,-1)
    c.setStrokeColorRGB(.05,.12,.24);c.setLineCap(1);c.setLineJoin(1)
    for ch,x,y,k in items:
        c.saveState();c.translate(x+rnd.uniform(-.6,.6),y+rnd.uniform(-drift,drift))
        shape=paths.get(ch)
        if ch=='_':shape=[[[0,0],[k,-.9]]];k=1
        if ch=='#':
            depth=(32-y)
            shape=[[[0,depth*.66],[7,depth*.58],[15,depth],[25,1],[k,-1]]];k=1
        c.scale(k,k);c.setLineWidth(weight*rnd.uniform(.93,1.05)/k**.45)
        for seq in shape:
            p=c.beginPath()
            for i,pair in enumerate(seq):
                points=[]
                for j in range(0,len(pair),2):
                    a,b=pair[j:j+2]
                    points.extend([a-b*slant+rnd.uniform(-jitter,jitter),b+rnd.uniform(-jitter,jitter)])
                (p.moveTo if i==0 else p.lineTo if len(pair)==2 else p.curveTo)(*points)
            c.drawPath(p)
        c.restoreState()
    c.restoreState()
meta=[]
for style,values in styles.items():
    pdf=dst/(style+'.pdf')
    book=canvas.Canvas(str(pdf),pagesize=(636,224),invariant=True)
    for i,(label,truth,marks) in enumerate(cases):
        paint(book,marks,style,i+100*list(styles).index(style)+7)
        book.showPage()
        meta.append(dict(id=label+'-'+style,file=f'{style}-{i+1:02d}.png',expected=truth,style=style))
    book.save()
    subprocess.run(['pdftoppm','-r',str(values[-1]),'-png',str(pdf),str(dst/style)],check=True)
(dst/'cases.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2))
print('Generated',len(meta),'formula samples')
