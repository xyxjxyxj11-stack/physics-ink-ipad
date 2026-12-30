# <img src="物理板书.swiftpm/Assets/Title/GammaMark.png" width="44" alt="γ"> 书圣模拟器

**打开一张白纸，直接写。** 中文用行书，英文用古典斜体，数字和常用公式也能一起写。停笔后，书圣模拟器按原笔迹的位置和大小排版。横写、竖写都可以，不用对格子、选字号或圈选文字。

An offline iPad notebook for Chinese, English and physics. Write freely on blank paper or a PDF. The app typesets your handwriting in place, fits the original ink size and keeps the strokes editable.

[试写一页](物理板书.swiftpm/Assets/Practice.pdf) · [操作说明](使用说明.md) · [构建与测试](项目指南.md) · [验证记录](验证记录.md) · [资源与许可](SOURCES.md) · [反馈](https://github.com/xyxjxyxj11-stack/physics-ink-ipad/issues)

## 写多大，排多大

同一页上，先写小字，再写大字。右边竖写「物理学」，下方写一个物理公式。每段按自己的墨迹范围排版，换字体也保留原位置。点「原笔迹」随时对照。

| 原笔迹 | 自动排版 |
| :---: | :---: |
| ![无格书写示例](docs/free-original.png) | ![保留两种字号、竖排方向和公式原位](docs/free-typeset-sample.png) |

这组对照使用模拟 Apple Pencil 的 52 笔测试输入，来自同一张纸。未手动校对。还可以查看实际应用里的[首次打开](docs/free-onboarding.png)、[直接手写](docs/free-handwriting.png)和[停笔后排版](docs/free-typeset.png)。[测试方法和局限](验证记录.md)

## 一行笔记，两种字体

初速度与动能，旁边写下 *Initial velocity and kinetic energy*。中文可以用行书，英文可以用古典斜体。把英文换成 Lora，中文仍在原位。再换中文，英文保持不动。

![同一行文字只识别一次。第一行志莽行与 Libre Baskerville Italic，第二行只换英文，第三行只换中文](docs/bilingual-parity.png)

内置 [7 款中文字体](docs/chinese-fonts.png) 和 [12 款英文字体](docs/english-fonts.png)，离线可用。点画布下方的「中文字体」或「英文字体」就能换。手指点一下就能校对。局部擦除时已排好的字保持原位，原笔迹完全擦净才会移除。

## 一道题，两种写法

常用算式可以直接手写。复杂分式可以只在需要的地方加提示。比如从「x² 模板」选复合分式，写杨氏模量时，四行依次写 F、A、ΔL、L₀，左边手写 E 和等号。写齐后，等号对准主分数线，分子、分母分别居中。也可以从公式库直接插入，再移动、缩放或复制 LaTeX。

![杨氏模量、向心力与向心加速度，左栏原笔迹，中栏自动排版，右栏直接插入](docs/equation-parity.png)

上图使用模拟 PencilKit 笔迹和应用实际排版结果。公式库含 194 条参考式和 6 条插入变式。[查看分式写法](docs/compound.png) · [查看积分格](docs/pdf-local.png) · [查看化学与数学符号](docs/notation.png)

## 拿一张试卷试试

1. **批量导入 PDF**。在「文件」中一次选多份试卷，预览、调顺序后导入。用缩略图、章节和段落跳转。扫描页没有文字层时，仍可用缩略图。
2. **在试卷上直接答题**。应用只识别新写的笔迹。需要分几次补写定积分时，点「自由写」，勾选「∫」再点答题区。先写积分号，停笔后再在右上补上限、右下补下限。
3. **保留讲题过程**。用记号笔标重点，用套索移动笔迹，切换「原笔迹」核对，再导出选页 PDF。需要以后继续改，可以保存可编辑备份。

[批量导入预览](docs/exams.png) · [搜索与跳转](docs/search.png) · [试写结果](docs/practice.png) · [圆周运动例页](docs/circle.png)

## 在自己的 iPad 上运行

这是独立的 **iPad 应用源码**，当前发布的是开发版。仓库包含识别模型、字体和排版资源。用 Xcode 打开 [PhysicsInk.xcodeproj](PhysicsInk.xcodeproj)，选择 PhysicsInk、自己的签名团队、可用的 Bundle ID 和目标 iPad。部署目标为 iPadOS 18，推荐使用含 iPadOS 27 SDK 的 Xcode。[完整构建与升级说明](项目指南.md)

安装后，书写、识别、排版和阅读本地 PDF 都在 iPad 上完成，日常使用无需 Mac、网络或 API 密钥。新纸默认自由书写。要体验可选的公式模板，可点「更多 → 添加一页试写」。

**识别边界**　排版尽量贴合原笔迹。连写的英文或公式可能整段固定，部分字体的可见字面略有伸缩。斜排、模糊或过密的笔迹可能保留原稿。大小写、0 和 O、小数点和乘点仍可能混淆，重要公式请核对原笔迹。合成测试不能代表每个人的手写准确率。

图标为手绘小写 γ。应用内「书圣模拟器」五字用取意二王和赵孟頫的俊逸行楷生成。[题字来源及许可](物理板书.swiftpm/Assets/Title/NOTICE.md)

## 反馈与许可

欢迎用 [GitHub Issues](https://github.com/xyxjxyxj11-stack/physics-ink-ipad/issues/new) 描述写了什么、识别成什么、预期是什么。**Issue 内容公开可见**，请用自拟例子，避免提交学生姓名、私人笔记、试卷原件或设备与签名信息。

本仓库公开供查看，项目原创代码和文档暂未另授开源许可。字体、模型、KaTeX 等第三方资源保留各自的版权和许可，详见 [SOURCES.md](SOURCES.md)。项目与 Pearson、Goodnotes 和 Notability 无隶属关系。
