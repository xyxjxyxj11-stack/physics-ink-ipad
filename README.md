# 书圣模拟器

**用 Apple Pencil 写一行中英文，停笔后，各自换成你选的字体，留在落笔的位置。** 写到公式时，分数线、角标和积分上下限也各有位置。原笔迹随时可看。

An offline iPad notebook that typesets handwritten Chinese, English and physics notation in place. Choose fonts independently, keep the original ink and write directly on PDFs.

[试写一页](物理板书.swiftpm/Assets/Practice.pdf) · [操作说明](使用说明.md) · [构建与测试](项目指南.md) · [验证记录](验证记录.md) · [资源与许可](SOURCES.md) · [反馈](https://github.com/xyxjxyxj11-stack/physics-ink-ipad/issues)

## 一行笔记，两种字体

初速度与动能，旁边写下 *Initial velocity and kinetic energy*。中文可以用行书，英文可以用古典斜体。把英文换成 Lora，中文仍在原位。再换中文，英文保持不动。

![同一行文字只识别一次。第一行志莽行与 Libre Baskerville Italic，第二行只换英文，第三行只换中文](docs/bilingual-parity.png)

内置 [7 款中文字体](docs/chinese-fonts.png) 和 [12 款英文字体](docs/english-fonts.png)，离线可用。点画布下方的「中文字体」或「英文字体」就能换。横写和竖写都可以，格线能隐藏。点一个字可以校对，局部擦除时已排好的字保持原位。

## 一道题，两种写法

写杨氏模量时，在复合分式的四行依次写 F、A、ΔL、L₀，左边手写 E 和等号。写齐后，等号对准主分数线，分子、分母分别居中。也可以从公式库直接插入，再移动、缩放或复制 LaTeX。

![杨氏模量、向心力与向心加速度，左栏原笔迹，中栏自动排版，右栏直接插入](docs/equation-parity.png)

上图使用模拟 PencilKit 笔迹和应用实际排版结果。公式库含 194 条参考式和 6 条插入变式。[查看分式写法](docs/compound.png) · [查看积分格](docs/pdf-local.png) · [查看化学与数学符号](docs/notation.png)

## 拿一张试卷试试

1. **批量导入 PDF**。在「文件」中一次选多份试卷，预览、调顺序后导入。用缩略图、章节和段落跳转。扫描页没有文字层时，仍可用缩略图。
2. **按需开启识别**。点九宫格展开「中文、英文、公式、∫」。只写英文和定积分，就只开这两项。先写积分号，停笔后再在右上补上限、右下补下限。
3. **保留讲题过程**。用记号笔标重点，用套索移动笔迹，切换「原笔迹」核对，再导出选页 PDF。需要以后继续改，可以保存可编辑备份。

[批量导入预览](docs/exams.png) · [搜索与跳转](docs/search.png) · [试写结果](docs/practice.png) · [圆周运动例页](docs/circle.png)

## 在自己的 iPad 上运行

这是独立的 **iPad 应用源码**，当前发布的是开发版。仓库包含识别模型、字体和排版资源。用 Xcode 打开 [PhysicsInk.xcodeproj](PhysicsInk.xcodeproj)，选择 PhysicsInk、自己的签名团队、可用的 Bundle ID 和目标 iPad。部署目标为 iPadOS 18，推荐使用含 iPadOS 27 SDK 的 Xcode。[完整构建与升级说明](项目指南.md)

安装后，书写、识别、排版和阅读本地 PDF 都在 iPad 上完成，日常使用无需 Mac、网络或 API 密钥。首次打开可以点「更多 → 添加一页试写」，分三次写 v、右下的 0 和右上的 2，看看每次停笔后发生了什么。

**识别边界**　按格识别时一格写一个字，公式按对应位置写。斜排、越格或模糊的笔画可能保留为原笔迹。字母大小写、0 和 O、小数点和乘点仍可能混淆，请核对关键公式。示例图来自测试样本，不能代表每个人的手写准确率。

## 反馈与许可

欢迎用 [GitHub Issues](https://github.com/xyxjxyxj11-stack/physics-ink-ipad/issues/new) 描述写了什么、识别成什么、预期是什么。**Issue 内容公开可见**，请用自拟例子，避免提交学生姓名、私人笔记、试卷原件或设备与签名信息。

本仓库公开供查看，项目原创代码和文档暂未另授开源许可。字体、模型、KaTeX 等第三方资源保留各自的版权和许可，详见 [SOURCES.md](SOURCES.md)。项目与 Pearson、Goodnotes 和 Notability 无隶属关系。
