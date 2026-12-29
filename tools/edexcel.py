"""Independent bilingual formula index. It stores relations, never the paper or its artwork.
WPH15 Oct 2025 p30–36 and IAL Physics 2018 Issue 3 appendices 7/8/10.
See SOURCES.md for source links, scope, notation and QA.
"""
from pathlib import Path
import json, collections
assets=Path(__file__).resolve().parents[1]/'物理板书.swiftpm/Assets'
entries=[]
counts=collections.Counter()
def add(unit,topic,records):
    for record in records.strip().splitlines():
        zh,en,tex,*alias=[s.strip() for s in record.split('|')]
        counts[unit]+=1
        assert all([zh,en,tex])
        assert len(set([tex]+alias))==1+len(alias),(zh,alias)
        entries.append(dict(id='%s-%02d'%(unit,counts[unit]),unit=unit,topic=topic,zh=zh,en=en,tex=tex,aliases=alias))

# Unit 1, pages 30 and 31
add('U1','匀加速运动',r'''
平均速度求位移|SUVAT displacement from mean velocity|s=\frac{(u+v)t}{2}|s=\frac{u+v}{2}t|s=\frac{1}{2}(u+v)t
速度与时间|SUVAT final velocity|v=u+at|v=v_{0}+at
位移与时间|SUVAT displacement and time|s=ut+\frac{1}{2}at^{2}|s=v_{0}t+\frac{1}{2}at^{2}|x=x_{0}+v_{0}t+\frac{1}{2}at^{2}
速度与位移|SUVAT velocity and displacement|v^{2}=u^{2}+2as|v^{2}=v_{0}^{2}+2as|v^{2}=v_{0}^{2}+2ax
''')
add('U1','力与动量',r'''
牛顿第二定律|Newton's second law resultant force|\sum F=ma|F=ma|\Sigma F=ma|F_{\mathrm{net}}=ma
重力场强的定义|Gravitational field strength|g=\frac{F}{m}
重力|Weight|W=mg
动量|Momentum|p=mv
力矩与垂直力臂|Moment of a force|M=Fx|\tau=Fx|\tau=Fd|M=Fd
''')
add('U1','功、能量与功率',r'''
沿力方向做功|Work and displacement|\Delta W=F\Delta s|W=Fs|W=Fd
动能|Kinetic energy|E_{k}=\frac{1}{2}mv^{2}|E_{\mathrm{k}}=\frac{1}{2}mv^{2}|\mathrm{KE}=\frac{1}{2}mv^{2}|K=\frac{1}{2}mv^{2}
重力势能变化|Gravitational potential energy|\Delta E_{\mathrm{grav}}=mg\Delta h|E_{p}=mgh|E_{g}=mgh|\mathrm{GPE}=mgh|\Delta E_{p}=mg\Delta h|E_{\mathrm{grav}}=mgh
能量与平均功率|Mean power from energy|P=\frac{E}{t}|P=\frac{\Delta E}{\Delta t}
功与平均功率|Mean power from work|P=\frac{W}{t}|P=\frac{\Delta W}{\Delta t}
能量效率（分子为有用输出）|Efficiency by energy|\eta=\frac{E_{\mathrm{useful}}}{E_{\mathrm{in}}}|\eta=\frac{E_{\mathrm{out}}}{E_{\mathrm{in}}}
功率效率（分子为有用输出）|Efficiency by power|\eta=\frac{P_{\mathrm{useful}}}{P_{\mathrm{in}}}|\eta=\frac{P_{\mathrm{out}}}{P_{\mathrm{in}}}
''')
add('U1','材料与弹性',r'''
密度|Density|\rho=\frac{m}{V}
斯托克斯阻力|Stokes drag|F=6\pi\eta rv|F_{d}=6\pi\eta rv|F=6\pi r\eta v
胡克定律|Hooke's law|\Delta F=k\Delta x|F=kx|F=k\Delta x
弹性势能变化|Elastic strain energy|\Delta E_{\mathrm{el}}=\frac{1}{2}F\Delta x|E_{\mathrm{el}}=\frac{1}{2}Fx
杨氏模量|Young modulus|E=\frac{\sigma}{\varepsilon}|E=\frac{\sigma}{\epsilon}
拉应力|Tensile stress|\sigma=\frac{F}{A}
拉应变|Tensile strain|\varepsilon=\frac{\Delta x}{x}|\epsilon=\frac{\Delta x}{x}|\varepsilon=\frac{\Delta l}{l}
''')
# Unit 2, page 32
add('U2','波与光学',r'''
波速|Wave speed|v=f\lambda|c=f\lambda|v=\lambda f
弦上横波速度|Transverse wave on a string|v=\sqrt{\frac{T}{\mu}}
辐射强度|Intensity per area|I=\frac{P}{A}
折射定律|Snell's law|n_{1}\sin\theta_{1}=n_{2}\sin\theta_{2}|n_{1}\sin i=n_{2}\sin r
折射率与波速|Refractive index|n=\frac{c}{v}
临界角|Critical angle to air|\sin C=\frac{1}{n}|\sin c=\frac{1}{n}|\sin\theta_{c}=\frac{1}{n}
衍射光栅|Diffraction grating|n\lambda=d\sin\theta|d\sin\theta=n\lambda
''')
add('U2','电路',r'''
电势差|Potential difference|V=\frac{W}{Q}|V=\frac{E}{Q}
电阻定义|Resistance|R=\frac{V}{I}|V=IR
电功率与电压电流|Electrical power|P=VI|P=IV
电阻发热功率|Joule power|P=I^{2}R
电压与功率|Electrical power from voltage|P=\frac{V^{2}}{R}
电功|Electrical work|W=VIt|E=VIt|E=IVt
电阻率|Resistivity|R=\frac{\rho l}{A}|R=\frac{\rho L}{A}|R=\frac{\rho\ell}{A}
电流定义|Rate of charge flow|I=\frac{\Delta Q}{\Delta t}|I=\frac{Q}{t}
载流子漂移|Drift current|I=nqvA|I=nAvq|I=nAqv|I=neAv
串联电阻|Series resistors|R=R_{1}+R_{2}+R_{3}|R=R_{1}+R_{2}
并联电阻|Parallel resistors|\frac{1}{R}=\frac{1}{R_{1}}+\frac{1}{R_{2}}+\frac{1}{R_{3}}|\frac{1}{R}=\frac{1}{R_{1}}+\frac{1}{R_{2}}
''')
add('U2','光的粒子性',r'''
光子能量|Photon energy|E=hf
光电效应|Photoelectric equation|hf=\phi+\frac{1}{2}mv_{\max}^{2}|hf=\phi+\frac{1}{2}mv^{2}_{\max}|hf=\phi+E_{k,\max}|hf=\phi+K_{\max}
德布罗意波长|de Broglie wavelength|\lambda=\frac{h}{p}|\lambda=\frac{h}{mv}
''')
# Unit 4, pages 33–34
add('U4','冲量与圆周运动',r'''
冲量|Impulse|F\Delta t=\Delta p|J=\Delta p
动量与动能|Nonrelativistic kinetic energy|E_{k}=\frac{p^{2}}{2m}|E_{\mathrm{k}}=\frac{p^{2}}{2m}
线速度|Tangential velocity|v=\omega r|v=r\omega
周期与角速度|Angular velocity and period|T=\frac{2\pi}{\omega}|\omega=\frac{2\pi}{T}
向心加速度与线速度|Centripetal acceleration|a=\frac{v^{2}}{r}|a_{c}=\frac{v^{2}}{r}
向心加速度与角速度|Radial acceleration|a=r\omega^{2}|a=\omega^{2}r
向心力与线速度|Centripetal force|F=ma=\frac{mv^{2}}{r}|F=\frac{mv^{2}}{r}|F_{c}=\frac{mv^{2}}{r}
向心力与角速度|Radial force|F=mr\omega^{2}|F=m\omega^{2}r
''')
add('U4','静电场',r'''
电场强度定义|Electric field strength|E=\frac{F}{Q}|E=\frac{F}{q}
库仑定律|Coulomb force|F=\frac{Q_{1}Q_{2}}{4\pi\varepsilon_{0}r^{2}}|F=\frac{kQ_{1}Q_{2}}{r^{2}}|F=\frac{kq_{1}q_{2}}{r^{2}}
点电荷场强|Radial electric field|E=\frac{Q}{4\pi\varepsilon_{0}r^{2}}|E=\frac{kQ}{r^{2}}
匀强电场|Uniform electric field|E=\frac{V}{d}
点电荷电势|Electric potential|V=\frac{Q}{4\pi\varepsilon_{0}r}|V=\frac{kQ}{r}
''')
add('U4','电容与放电',r'''
电容定义|Capacitance|C=\frac{Q}{V}|Q=CV
电容储能与电荷电势差|Capacitor energy from charge and voltage|W=\frac{1}{2}QV|E=\frac{1}{2}QV
电容储能与电压|Capacitor energy from voltage|W=\frac{1}{2}CV^{2}|E=\frac{1}{2}CV^{2}
电容储能与电荷|Capacitor energy from charge|W=\frac{Q^{2}}{2C}|W=\frac{1}{2}\frac{Q^{2}}{C}|E=\frac{Q^{2}}{2C}
放电时的电荷|Charge decay|Q=Q_{0}e^{-t/RC}|Q=Q_{0}e^{-\frac{t}{RC}}
放电时的电流|Discharge current|I=I_{0}e^{-t/RC}|I=I_{0}e^{-\frac{t}{RC}}
放电时的电压|Discharge voltage|V=V_{0}e^{-t/RC}|V=V_{0}e^{-\frac{t}{RC}}
电荷放电对数式|Log charge discharge|\ln Q=\ln Q_{0}-\frac{t}{RC}
电流放电对数式|Log current discharge|\ln I=\ln I_{0}-\frac{t}{RC}
电压放电对数式|Log voltage discharge|\ln V=\ln V_{0}-\frac{t}{RC}
''')
add('U4','电磁学与粒子',r'''
运动电荷磁力|Magnetic force on charge|F=Bqv\sin\theta|F=qvB\sin\theta
载流导线磁力|Force on conductor|F=BIl\sin\theta|F=BIL\sin\theta|F=BI\ell\sin\theta
法拉第与楞次定律|Faraday and Lenz laws|\mathcal{E}=-\frac{\mathrm{d}(N\phi)}{\mathrm{d}t}|\mathcal{E}=-N\frac{d\Phi}{dt}|\varepsilon=-\frac{d(N\Phi)}{dt}
带电粒子轨道半径|Particle orbit in magnetic field|r=\frac{p}{BQ}|r=\frac{p}{Bq}|r=\frac{mv}{Bq}
质能关系|Mass energy|\Delta E=c^{2}\Delta m|\Delta E=\Delta mc^{2}|E=mc^{2}
''')
# Unit 5, pages 35–36
add('U5','热力学',r'''
比热容|Specific heat capacity|\Delta E=mc\Delta\theta|\Delta E=mc\Delta T|Q=mc\Delta T
比潜热|Specific latent heat|\Delta E=L\Delta m|Q=mL|E=mL
理想气体|Ideal gas law|pV=NkT
气体分子平均平动动能|Mean translational kinetic energy|\frac{1}{2}m\langle c^{2}\rangle=\frac{3}{2}kT|\frac{1}{2}mc_{\mathrm{rms}}^{2}=\frac{3}{2}kT
''')
add('U5','核物理与放射性',r'''
质量亏损与结合能|Binding energy|\Delta E=c^{2}\Delta m|\Delta E=\Delta mc^{2}
活度|Activity|A=\lambda N
衰变微分方程|Radioactive decay rate|\frac{dN}{dt}=-\lambda N
半衰期|Half-life|\lambda=\frac{\ln 2}{t_{1/2}}|t_{1/2}=\frac{\ln 2}{\lambda}|T_{1/2}=\frac{\ln 2}{\lambda}
未衰变核数|Undecayed nuclei|N=N_{0}e^{-\lambda t}
活度衰减|Activity decay|A=A_{0}e^{-\lambda t}
''')
add('U5','简谐运动',r'''
回复力|Restoring force|F=-kx
简谐加速度定义|SHM defining acceleration|a=-\omega^{2}x
简谐位移|SHM displacement|x=A\cos\omega t|x=A\cos(\omega t)
简谐速度|SHM velocity|v=-A\omega\sin\omega t|v=-A\omega\sin(\omega t)
简谐加速度与时间|SHM acceleration over time|a=-A\omega^{2}\cos\omega t|a=-A\omega^{2}\cos(\omega t)
周期、频率与角频率|Period and angular frequency|T=\frac{1}{f}=\frac{2\pi}{\omega}|T=\frac{1}{f}|f=\frac{1}{T}
角频率|Angular frequency|\omega=2\pi f
弹簧振子周期|Spring mass oscillator|T=2\pi\sqrt{\frac{m}{k}}
单摆周期|Simple pendulum small angle|T=2\pi\sqrt{\frac{l}{g}}|T=2\pi\sqrt{\frac{L}{g}}|T=2\pi\sqrt{\frac{\ell}{g}}
''')
add('U5','引力、天体与宇宙',r'''
引力场强定义|Gravity field definition|g=\frac{F}{m}
万有引力|Universal gravitation|F=\frac{Gm_{1}m_{2}}{r^{2}}|F=G\frac{m_{1}m_{2}}{r^{2}}|F=\frac{GMm}{r^{2}}
引力场强大小|Radial gravitational field|g=\frac{Gm}{r^{2}}|g=\frac{GM}{r^{2}}
引力势|Gravitational potential|V_{\mathrm{grav}}=-\frac{Gm}{r}|V=-\frac{GM}{r}|V_{g}=-\frac{GM}{r}
斯特藩–玻尔兹曼定律|Stefan Boltzmann law|L=\sigma AT^{4}|L=\sigma T^{4}A
维恩位移定律|Wien displacement|\lambda_{\max}T=2.898\times10^{-3}\,\mathrm{m\,K}|\lambda_{\max}T=b
恒星辐射强度|Stellar intensity|I=\frac{L}{4\pi d^{2}}|I=\frac{L}{4\pi r^{2}}
低速红移（频率降幅为正）|Redshift frequency drop|z=\frac{\Delta\lambda}{\lambda}\approx\frac{\Delta f}{f}\approx\frac{v}{c}|z=\frac{\Delta\lambda}{\lambda}|z=\frac{\Delta\lambda}{\lambda_{0}}|z\approx\frac{v}{c}
哈勃定律|Hubble expansion|v=H_{0}d
''')
assert [counts[k] for k in ('U1','U2','U4','U5')]==[23,21,28,28],counts
# Appendix 10 plus common practical methods. Teaching notation, not a WPH13/16 formula sheet.
add('LAB','U3 / U6 · 测量',r'''
平均值|Arithmetic mean|\bar{x}=\frac{1}{n}\sum_{i=1}^{n}x_{i}
半极差估计不确定度|Half range|\delta x=\frac{x_{\max}-x_{\min}}{2}
相对不确定度|Fractional uncertainty|u_{x}=\frac{\delta x}{\lvert x\rvert}
百分不确定度|Percentage uncertainty|u_{\%}=\frac{\delta x}{\lvert x\rvert}\times100\%
与参考值的百分偏差|Percentage deviation|D=\frac{\lvert x-x_{\mathrm{ref}}\rvert}{\lvert x_{\mathrm{ref}}\rvert}\times100\%
和或差的最大绝对不确定度|Sum or difference worst case|\delta(x\pm y)=\delta x+\delta y
积或商的相对不确定度上界近似|Product or ratio first order bound|u_{xy}\approx u_{x}+u_{y}|u_{x/y}\approx u_{x}+u_{y}
幂的相对不确定度近似|Power rule first order|u_{x^{n}}\approx\lvert n\rvert u_{x}
''')
add('LAB','U3 / U6 · 图像分析',r'''
直线方程|Linear graph|y=mx+c|y=kx+b
斜率|Gradient|m=\frac{y_{2}-y_{1}}{x_{2}-x_{1}}|m=\frac{\Delta y}{\Delta x}
最大最小斜率半差|Half range of gradients|\delta m=\frac{m_{\max}-m_{\min}}{2}
幂律线性化|Power law log graph|\ln y=n\ln x+\ln k|\log y=n\log x+\log k
指数衰减线性化|Exponential graph|\ln y=\ln y_{0}-kt
重复测量周期|Time for repeated cycles|T=\frac{t}{N}
''')
# Related definitions, alternate notation and forms used in worked solutions. Not official data rows.
add('EXT','运动与力',r'''
平均速率|Average speed|\bar{v}=\frac{d}{t}|v=\frac{s}{t}|v=\frac{d}{t}
位移求平均速度|Mean velocity|\bar{v}=\frac{\Delta s}{\Delta t}
速度变化求加速度|Acceleration|a=\frac{v-u}{t}|a=\frac{v-v_{0}}{t}|a=\frac{\Delta v}{\Delta t}
末速度求位移|SUVAT from final speed|s=vt-\frac{1}{2}at^{2}
水平分速度|Horizontal component|v_{x}=v\cos\theta|u_{x}=u\cos\theta
竖直分速度|Vertical component|v_{y}=v\sin\theta|u_{y}=u\sin\theta
合速度大小|Resultant speed|v=\sqrt{v_{x}^{2}+v_{y}^{2}}
斜抛水平位移|Projectile horizontal displacement|x=ut\cos\theta|x=u_{x}t
斜抛竖直位移（向上为正）|Projectile vertical displacement|y=ut\sin\theta-\frac{1}{2}gt^{2}|y=u_{y}t-\frac{1}{2}gt^{2}
同高抛射的射程|Projectile range level ground|R=\frac{u^{2}\sin 2\theta}{g}
由静止自由落体的速度大小|Free fall from rest|v=\sqrt{2gh}
动量变化率|Rate of change of momentum|F=\frac{\Delta p}{\Delta t}|F=\frac{mv-mu}{t}
两物体动量守恒|Conservation of momentum|m_{1}u_{1}+m_{2}u_{2}=m_{1}v_{1}+m_{2}v_{2}
恒力做功|Work at angle|W=Fs\cos\theta
恒力沿速度方向的功率|Mechanical power|P=Fv
浮力|Upthrust displaced fluid|F_{b}=\rho Vg|U=\rho Vg
弹簧储能|Spring energy|E_{\mathrm{el}}=\frac{1}{2}kx^{2}|E_{p}=\frac{1}{2}kx^{2}|E=\frac{1}{2}kx^{2}
杨氏模量的实验式|Young modulus from extension|E=\frac{Fl}{A\Delta l}|E=\frac{Fx}{A\Delta x}
''')
add('EXT','波和电路',r'''
相位差与程差|Phase and path difference|\Delta\phi=\frac{2\pi\Delta x}{\lambda}
双缝干涉小角度条纹间距|Young double slit fringe spacing|w=\frac{\lambda D}{s}|\Delta x=\frac{\lambda D}{d}
两端固定的弦|Standing wave harmonics|f_{n}=\frac{nv}{2L}
光子能量与波长|Photon and wavelength|E=\frac{hc}{\lambda}
截止频率|Threshold frequency|\phi=hf_{0}
遏止电势（e 为电荷量大小）|Stopping potential|eV_{s}=E_{k,\max}
电荷量|Charge flow|Q=It
电能与电荷|Electrical energy|E=QV|W=QV
含内阻的闭合回路|EMF and internal resistance|\mathcal E=I(R+r)|\mathcal E=V+Ir|V=\mathcal E-Ir
分压器|Potential divider|V_{\mathrm{out}}=V_{\mathrm{in}}\frac{R_{2}}{R_{1}+R_{2}}
两个电阻并联|Pair of parallel resistors|R=\frac{R_{1}R_{2}}{R_{1}+R_{2}}
''')
add('EXT','场、粒子与振动',r'''
电容放电时间常量|RC time constant|\tau=RC
线圈磁通量（夹角对法线）|Magnetic flux|\Phi=BA\cos\theta|\phi=BA\cos\theta
磁通链|Flux linkage|N\Phi=NBA\cos\theta
非相对论粒子从静止加速（电荷和电压取大小）|Particle energy|qV=\frac{1}{2}mv^{2}|eV=\frac{1}{2}mv^{2}
动能与动量|Nonrelativistic momentum|p=\sqrt{2mE_{k}}
圆轨道速度|Circular orbital speed|v=\sqrt{\frac{GM}{r}}
圆轨道周期|Kepler's third law|T^{2}=\frac{4\pi^{2}r^{3}}{GM}
简谐运动最大速度|Maximum SHM speed|v_{\max}=A\omega|v_{\max}=\omega A
简谐运动最大加速度大小|Maximum SHM acceleration|a_{\max}=A\omega^{2}
简谐振子机械能|Oscillator energy|E=\frac{1}{2}m\omega^{2}A^{2}
气体方程的物质的量形式|Molar ideal gas|pV=nRT
核数衰减对数式|Nuclear decay in logs|\ln N=\ln N_{0}-\lambda t
活度衰减对数式|Activity in logs|\ln A=\ln A_{0}-\lambda t
半衰期与残留核数|Half life power form|N=N_{0}\left(\frac{1}{2}\right)^{t/t_{1/2}}
哈勃时间|Hubble time|t_{H}=\frac{1}{H_{0}}
''')
add('EXT','课堂补充',r'''
原子跃迁（光子能量取能级差的大小）|Atomic transition photon energy|\lvert E_{2}-E_{1}\rvert=hf|\Delta E=hf
径向电场与电势梯度|Radial electric field and potential gradient|E_{r}=-\frac{\mathrm{d}V}{\mathrm{d}r}
视差测距（d 用秒差距，p 用角秒）|Parallax distance in parsecs|d=\frac{1}{p}
''')
# Additional IGCSE relations, duplicates live in U1/U2/EXT. Primary and secondary refer to ideal transformer.
add('IG','International GCSE 补充',r'''
百分效率|Efficiency percentage|\eta=\frac{E_{\mathrm{useful}}}{E_{\mathrm{total\,out}}}\times100\%|\eta=\frac{E_{\mathrm{useful}}}{E_{\mathrm{in}}}\times100\%
介质相对空气折射率|Refraction from air|n=\frac{\sin i}{\sin r}
压强|Pressure|p=\frac{F}{A}
液体静压差|Hydrostatic pressure difference|\Delta p=\rho gh|p=h\rho g
定容气体的压强与热力学温度|Pressure law|\frac{p_{1}}{T_{1}}=\frac{p_{2}}{T_{2}}
定温气体|Boyle's law|p_{1}V_{1}=p_{2}V_{2}
圆轨道速率|Orbital speed|v=\frac{2\pi r}{T}
吸收的热量|Heat transfer|\Delta Q=mc\Delta T
理想变压器电压比|Transformer turns|\frac{V_{p}}{V_{s}}=\frac{N_{p}}{N_{s}}
理想变压器功率|Ideal transformer power|V_{p}I_{p}=V_{s}I_{s}
低速星系红移|Galaxy redshift|\frac{\lambda-\lambda_{0}}{\lambda_{0}}=\frac{\Delta\lambda}{\lambda_{0}}\approx\frac{v}{c}|\frac{\lambda-\lambda_{0}}{\lambda_{0}}=\frac{\Delta\lambda}{\lambda_{0}}=\frac{v}{c}
''')
add('UK','A Level 9PH0 补充',r'''
透镜光焦度|Lens power|P=\frac{1}{f}
紧贴的薄透镜组|Combined lens powers|P=P_{1}+P_{2}+P_{3}+\cdots
薄透镜公式|Thin lens equation|\frac{1}{u}+\frac{1}{v}=\frac{1}{f}
放大率大小|Magnification|m=\frac{h_{i}}{h_{o}}=\frac{v}{u}
正弦交变电压有效值|RMS voltage|V_{\mathrm{rms}}=\frac{V_{0}}{\sqrt{2}}
正弦交变电流有效值|RMS current|I_{\mathrm{rms}}=\frac{I_{0}}{\sqrt{2}}
气体压强的微观表达式|Kinetic theory gas pressure|pV=\frac{1}{3}Nm\langle c^{2}\rangle
球形黑体光度|Spherical black body|L=4\pi r^{2}\sigma T^{4}
''')
add('DATA','IAL 考试用近似值',r'''
地表自由落体加速度|Acceleration of free fall|g=9.81\,\mathrm{m}\,\mathrm{s}^{-2}
玻尔兹曼常量|Boltzmann constant|k=1.38\times10^{-23}\,\mathrm{J\,K^{-1}}
库仑常量|Coulomb constant|k=\frac{1}{4\pi\varepsilon_{0}}=8.99\times10^{9}\,\mathrm{N\,m^{2}\,C^{-2}}
电子电荷（含负号）|Electron charge|q_{e}=-1.60\times10^{-19}\,\mathrm{C}|e=-1.60\times10^{-19}\,\mathrm{C}
电子质量|Electron mass|m_{e}=9.11\times10^{-31}\,\mathrm{kg}
电子伏转换为焦耳|Electronvolt|1\,\mathrm{eV}=1.60\times10^{-19}\,\mathrm{J}
引力常量|Gravitational constant|G=6.67\times10^{-11}\,\mathrm{N\,m^{2}\,kg^{-2}}
地表重力场强|Surface field strength|g=9.81\,\mathrm{N\,kg^{-1}}
真空介电常数|Vacuum permittivity|\varepsilon_{0}=8.85\times10^{-12}\,\mathrm{F\,m^{-1}}
普朗克常量|Planck constant|h=6.63\times10^{-34}\,\mathrm{J\,s}
质子质量|Proton mass|m_{p}=1.67\times10^{-27}\,\mathrm{kg}
真空光速|Speed of light|c=3.00\times10^{8}\,\mathrm{m\,s^{-1}}
斯特藩–玻尔兹曼常量|Stefan Boltzmann constant|\sigma=5.67\times10^{-8}\,\mathrm{W\,m^{-2}\,K^{-4}}
原子质量单位|Atomic mass unit|1\,\mathrm{u}=1.66\times10^{-27}\,\mathrm{kg}
''')
assert counts['DATA']==14 and len(set(v['id'] for v in entries))==len(entries)
(assets/'Edexcel.json').write_text(json.dumps(entries,ensure_ascii=False,indent=1)+'\n')
print(counts, 'total',len(entries),'variants',sum(len(v['aliases']) for v in entries))
