# 数据来源和授权

## 爱德思公式库

主表依据 [Pearson IAL Physics 课程说明](https://qualifications.pearson.com/content/dam/pdf/International%20Advanced%20Level/Physics/2018/Specification%20and%20Sample%20Assessment/9781446957783_IAL_Physics_Iss3.pdf#page=71) 附录 7、8、10 及 [WPH15/01 2025 年 10 月卷](https://qualifications.pearson.com/content/dam/pdf/International-Advanced-Level/Physics/2018/Exam-materials/wph15-01-que-20251029.pdf#page=30) 第 30–36 页整理。按原表所在单元计数，U1 有 23 项、U2 有 21 项、U4 和 U5 各 28 项。不同单元重复出现的关系式保留所属单元。另列 14 项数据与常量。

实验、推导及拓展单独标注。[International GCSE 4PH1](https://qualifications.pearson.com/content/dam/pdf/International%20GCSE/Physics/2017/exam-materials/4ph1-1p-june-2025-equations-list.pdf#page=2) 与 [英国 A Level 9PH0](https://qualifications.pearson.com/content/dam/pdf/A%20Level/Physics/2015/Specification%20and%20sample%20assessments/a-level-physics-data-formulae-relationships.pdf) 的部分关系式另有补充。库内使用独立编写的双语检索词及 LaTeX，未收录试卷原图、试题或答案。符号按常用课堂写法归一化，别名只用作可能的识别候选。库内关系式不能取代对量纲、方向、定义及适用条件的判断。

[六个插入变式](物理板书.swiftpm/Assets/FormulaExtras.json)单独列出，供讲题时选择。它们不参与识别器补全，也不计入原有的 194 项。用 [本地生成器](tools/formula-plates.cjs) 调用包内 KaTeX，生成每式六色的透明矢量页，再用 [边界测量脚本](tools/plate-bounds.swift) 记录各式在纸面的范围。公式和颜色的 1,200 种组合存放在同一个 PDF 内，应用按需绘制。安装包内没有浏览器自动化工具。

## 离线资源

- [PP-FormulaNet_plus-S Core ML](https://huggingface.co/bitsbyteslab/PP-FormulaNet_plus-S-CoreML) 和 [PP-OCRv6 small Core ML](https://huggingface.co/QuincySx/pp-ocrv6-small-coreml) 的原项目为 [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR)。随附 Apache 2.0 许可及文本模型声明，见 [Text](物理板书.swiftpm/Assets/Text)。版本和校验规则见 [模型准备脚本](tools/model_assets.py)。
- [KaTeX](https://github.com/KaTeX/KaTeX) 0.19.4 用于本地排版。[程序的 MIT 许可](物理板书.swiftpm/Assets/Licenses/KaTeX-LICENSE.txt)与[数学字体的 SIL OFL 1.1 声明](物理板书.swiftpm/Assets/Licenses/KaTeX-Fonts-OFL.txt)分别保留。20 个原始 WOFF2 来自同一版本的 npm 发布包。按 12 个字体家族保留文件内部的原始版权、保留名称及许可声明。

## 一页试写

[空白题纸](物理板书.swiftpm/Assets/Practice.pdf)由本项目的 [生成脚本](tools/practice.py) 绘制，示例是独立编写的常见记号练习。PDF 只嵌入志莽行、马善政楷书、IBM Plex Mono、Atkinson Hyperlegible、Libre Baskerville 正体和斜体的字形子集。五组手写框由应用绘制，题纸不包含用户手稿。

## 应用图标与题字

[小写 γ 图标](物理板书.swiftpm/Assets/Title/GammaMark.png)由本项目的 [Core Graphics 脚本](tools/AppIcon.swift)绘制，采用原创贝塞尔曲线。桌面、书写栏和反馈页复用同一图形。

[书圣模拟器题字](物理板书.swiftpm/Assets/Title/Title-junyi.png)用 [hanzi 的俊逸行楷](https://github.com/mingzhangyang/hanzi/blob/72186d35462d2c5ee29105945b4643b293f11870/public/lib/style.js)离线生成。此书风取意于王羲之、王献之和赵孟頫。应用仅使用固定的五字图形。详见[字形来源和许可](物理板书.swiftpm/Assets/Title/NOTICE.md)。

## 字体与输出

下面表格中的四款中文和十二款英文采用 [SIL Open Font License 1.1](https://openfontlicense.org/open-font-license-official-text/)。允许随软件分发，需保留字体版权及许可，字体本身不可作为单独商品出售。文档内使用和软件捆绑的具体范围参见 [OFL 官方问答](https://openfontlicense.org/ofl-faq/)。这项许可适用于字体文件，应用代码和识别模型另按各自许可处理。

| 用途 | 来源 |
| --- | --- |
| 默认中文 | [志莽行](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/zhimangxing) |
| 其他中文 | [龙藏体](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/longcang) · [马善政楷书](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/mashanzheng) · [流江毛笔草体](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/liujianmaocao) |
| 默认英文 | [Libre Baskerville Italic](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/librebaskerville) |
| 古典斜体 | EB Garamond、Cormorant Garamond、Playfair Display |
| 正体与等宽 | Libre Baskerville、Lora、Atkinson Hyperlegible、IBM Plex Mono |
| 手写与花体 | Kalam、Caveat、Dancing Script、Allura |

- 这 16 份字体来自固定版本的 [Google Fonts 仓库](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl)。文件名使用字体内部的 PostScript 名称。[来源与校验值](tools/font_inventory.json)记录版本及原始链接，[许可目录](物理板书.swiftpm/Assets/Licenses)保留上游声明。
- 为节省离线空间，龙藏体、马善政楷书和流江毛笔草体使用 [可逆 WOFF 封装](tools/font_wrap.py)。按 [W3C WOFF 1.0](https://www.w3.org/TR/WOFF/) 保留每个字体表，未加入元数据、未裁字、未改名。核查时解包后逐字节匹配原始 TTF 的 SHA-256。另见 [OFL 的 Web 字体问答](https://openfontlicense.org/ofl-faq/#2-2-1)。

### 三款新增中文字体

| 字体与固定来源 | 安装包中的上游许可 |
| --- | --- |
| [灵飞清楷](https://github.com/gradetwo/lingfei/tree/13cf70776f943e89b60128e9e84eb0d28422a80d) | [LingfeiQingkai](物理板书.swiftpm/Assets/Licenses/LingfeiQingkai-LICENSE.txt) |
| [宣和瘦金正文](https://github.com/gradetwo/shoujin/tree/e45e7db697791dfa6bec240eea33d0193905580a) | [XuanheShoujin](物理板书.swiftpm/Assets/Licenses/XuanheShoujin-LICENSE.txt) |
| [东坡行书](https://github.com/gradetwo/sushi/tree/795a6e66f9317797747d463e086a69d83f02cdb4) | [DongpoXingshu](物理板书.swiftpm/Assets/Licenses/DongpoXingshu-LICENSE.txt) |

三款均使用上游发布的完整 WOFF2，含汉字和西文字形。保留上述各自的许可证、[文鼎公共授权书](物理板书.swiftpm/Assets/Licenses/ARPHICPL.TXT)和 [DejaVu 声明](物理板书.swiftpm/Assets/Licenses/DejaVu-LICENSE.txt)。应用内可查看许可和来源。三份字体的 [OS/2 fsType](https://learn.microsoft.com/en-us/typography/opentype/spec/os2#fstype) 标为预览与打印。应用以图像绘制使用这三款字体的排版层，不将这些字体嵌入分享的 PDF。七款中文选择器的固定字样由 [Core Text 样张脚本](tools/han-previews.swift) 从各自完整字库绘制。

### 暂缓的字库与发布前复核

[九成宫欧楷来源说明](https://github.com/gradetwo/jiuchenggong/blob/7887ecff71dc90df43a9eba725d0ac23c805a849/NOTICE.md) 同时列出 Make Me a Hanzi 的字形和 Noto Serif CJK。[文鼎公共授权书](https://github.com/skishore/makemeahanzi/blob/master/APL/english/ARPHICPL.TXT) 第 2(b)、6 节及 [SIL OFL 1.1](https://openfontlicense.org/open-font-license-official-text/) 第 5 条分别对派生字体的整体分发有要求。尚未核实这套混合字库的兼容依据或单独许可，因此四个字重均未随包分发。这一决定不涉及古代书法原作本身。

本记录说明核验依据与当前工程的处理方式。公开上架前应按届时使用的版本、商店条款与最终用户协议复核字体分发条件，确保保留字体接受方的各项权利。

### 本机导入和校验

- 仓库没有附送 Apple 系统字库或名为王羲之的商业字库。界面可使用系统提供的文字样式。识别器在本机比较笔形时也可使用操作系统已提供的字形。这些系统文件不打入包中。
- 应用内 **更多 → 更新与反馈 → 离线资源与许可** 可以离线查看声明。脚本构建时，`tools/check_fonts.py` 在编译前和生成实际安装包后各核查一次。Mac 更新工具沿用本机审核过的清单。新增字体时应先独立核实许可，再更新本机清单。直接通过 Xcode 或 Swift 包编译时，需另跑核查脚本。
- `node tests/font-audit.cjs` 还核对内部名称、许可记录、OS/2 嵌入标记和选择器。文件校验和技术标记只用于核查源文件一致性与限制，不能替代授权。不得随意改写保留字体名、删减声明或改动字库后沿用原名。
- 本机导入的中文字体须确认有相应许可，应用拒绝嵌入设置受限、缺失或无法识别的文件。个人字体文件不进入可编辑备份。涉及个人字体、未知回退字形或无法核对的嵌套资源时，分享 PDF 会把应用新增的排版层绘制成图像。这不会扩大任何授权范围。导入题纸内原有的字体和内容不会被清理，备份、分享或公开教学使用仍需具备相应权利。
