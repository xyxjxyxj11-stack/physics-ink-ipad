# 书圣模拟器

在 iPad 上用 Apple Pencil 混写中英文。先给中文和英文各选一款内置字体，停笔后，文字会在原来的位置自动排好。识别和排版都在本机进行，随时能看原笔迹。

[使用说明](使用说明.md) · [测试范围](验证记录.md) · [离线资源](SOURCES.md)

**1.0（14）** 直接打开 iPad 上的「书圣模拟器」（原「物理板书」）。点九宫格展开「中文、英文、公式、∫」四个开关，再点一次收起。窄分屏时，九宫格在左下角。日常书写、阅读和反馈都不需要打开 Xcode。

**第一次试写**　点右上角「更多 → 添加一页试写」。新页带五组小格和一处自由书写区，可以分三次写 v、右下角的 0 和右上角的 2。原笔记会保留。

[一页试写的空白页](docs/practice-blank.png) · [排版效果](docs/practice.png) · [局部积分格](docs/pdf-local.png) · [搜索讲义](docs/search.png)

## 一行中英文，两种字体

**画布底部点「中文字体」或「英文字体」**，点样字就能替换。即使分屏很窄，底部也有这两个独立按钮。右上角「⋯」也有这两个入口。

![画布底部的中文字体和英文字体](docs/font-bar.png)

[看中文选字页](docs/font-picker.png) · [调整笔画和排版字重](docs/stroke-size.png) · [调整橡皮大小](docs/eraser-size.png)

初始搭配是志莽行与 Libre Baskerville Italic。换英文时中文保持原样，换中文时英文保持原样，数学符号独立排版。应用内置 7 款中文、12 款英文，均可免费离线使用。

方格里写「加速度Initial velocity」，中英文之间可以紧挨着，两个英文单词之间留一格。整词写完再稍停。英文旁边的汉字能帮助划分单词边界。连续写下的中文物理术语会用本机字形候选核对，已锁定的字保留原样。

![同一行中文和英文先后换字体的排版对照](docs/bilingual-parity.png)

上图用同一行测试字样识别一次、排版三次。第一行使用默认设置，第二行只把英文换成 Lora，第三行只把中文换成马善政楷书。[查看测试条件](验证记录.md)

## 在试卷上写公式

- **批量导卷**　点「更多 → 导入 PDF 试卷（可多选）」。在「文件」中选好试卷，再检查封面、调顺序。点底部页码按卷名切换。重复文件默认跳过，可以主动勾选再做一次。[看导入预览](docs/exams.png)
- **直接插入**　点「更多 → 插入物理公式」，选公式，再点纸面空白处。200 项可按名称、单元、符号查找。手指点公式可以移动、缩放、换色、更换、复制 LaTeX 或删除。开启手指书写后用「更多 → 本页公式」。[看常用分式](docs/insert.png)
- **自己写**　点「x² 模板 → 分数」，带角标的分式用「两行」。杨氏模量用「复合」，四行依次写 F、A、ΔL、L₀。每个字母占一格，0 写进末行 L 的右下小格。分子和分母写齐后自动居中，角标跟随字母。手指点排好的符号可以只改一个字。补写时在原格落笔，已经排好的部分留在原位。需要对照输入格时，点「原笔迹」。[看格位](docs/compound.png) · [看实际导出对照](docs/ratios.png)

- **整条手写**　放分式时在左边留两格。对着主分数线，左格写 E，旁边写 =。写齐后，等号中心对准主分数线，字母、等号、分式和角标一起排版。没有写等号或变量时，应用会保留已经写过的内容。

![手写变量和等号的三组原笔迹、自动排版与插入公式](docs/equation-parity.png)

三个例子来自 52 点格距下的模拟 PencilKit 笔迹。中栏为本机识别后排出的整条公式，右栏为公式库中的蓝色插入结果。紧凑格或空间不足时，整式会等比缩小。[只写右侧分式时的对照](docs/fraction-parity.png) · [完整步骤](使用说明.md)

公式库里有 194 条参考式和 6 条方便插入的常用变式。变式只用于选择，不会替手写补全缺少的项。页面保持离线可写，文件须先保存在本机。

[杨氏模量试写实测](docs/young.png) · [匀速圆周运动试写实测](docs/circle.png)

这两页为原创的可选练习，放在应用包外。两张图都是在 Mac Catalyst 临时窗口中，用实际导入和恢复流程加载同一份可编辑练习后，以模拟 PencilKit 笔迹填写。左侧的字母和等号预印在题纸上。分式由笔迹排出，右侧的蓝色公式可以选中并编辑。

## 一页内混写

- 保留「英文」并勾选「∫」，点纸上的一个空格。在左侧写积分号，右上写上限、右下写下限。可以先等积分号排好，两处上下限按任意顺序补写。其他格子仍按普通英文写。关闭 ∫ 后，写过的位置继续保留，完全擦空才还原。
- 在格纸上开「公式」给全页加上下标小框。需要局部结构就打开「x² 模板」，点选起点。支持主符号与角标、带上下限和微分的积分、微分、偏微分、化学式、反应式、核素及核衰变。只排实际落笔的位置。无计算器。
- 模板新增分数、根号、向量、上横线、一阶导、二阶导、单点、双点、极限、求和与反应条件。[看 11 种结构的排版](docs/notation.png)。单位、化学式与科学计数法会按上下文调整正斜体与间距。
- 一格一个字，横写、竖写保留原位。方格设置可优先识别希腊字母、隐藏格线、缩放纸面。空白页可改格距或关掉按格识别。手指点字可校对。局部擦除保留已排好的符号。
- 关掉四个识别开关就能画图，重新开启后旧图继续保留。只打开 ∫ 也可以，只有指定的积分格参与识别。记号笔始终用于标注。
- 停笔等待默认跟着笔画间隔在约 0.2 到 0.4 秒内调整，可手动设置。手指点字可换易混的符号、移动角标、保留原稿或打开完整校对。
- 只开中文时显示浅色田字格，只开英文时显示高度辅助线。选「自然词距」可让英文单词连起来。相邻的两个词空一格，分栏至少空两格。选择「一格一字」恢复原有格位。
- 默认开启「从我的改字中学习」。同类易混字有至少三次独立、一致的校对后，本机才为后续相似字形提供参考。在「书写与字体」可关闭或清除这些统计。
- 选笔或记号笔后点「粗细」。选橡皮后点「大小」，点五个圆中的一个，从左到右逐渐增大。再点当前工具也能调整。书写笔和字体面板都能调中英文排版字重。粗细影响之后的新笔画，字重更新已排好的文字。数学符号沿用数学字体。
- 用套索圈选原笔迹并拖动，格纸上会吸附到整格。
- 无格页与 PDF 可以先写再放模板，只有框内按格识别。点「x² 模板」选起点和长度。套索移动框外的文字按实际距离，移动整个模板按格对齐。
- 导入 PDF 后点左下角「PDF 浏览」，用缩略图、章节、段落、关键词导航。原题不参与笔迹识别。返回页面时恢复上次阅读位置。没有文字层的扫描页可主动在本机识别。
- 分享 PDF 时任选当前页、指定页或整份，按原页码顺序输出。重要笔记请用「更多 → 备份与恢复」另存副本。按页备份会附上涉及的整份原 PDF。若只分享其中几道题，请用「导出 PDF」。应用会在本机保留最近可读的笔迹、目录和校对记录。
- 「更多」包含爱德思物理公式库、笔记备份、更新与反馈。可把导出的 PDF 送到 Goodnotes。本工程是独立 iPad 应用，无法直接改写 Goodnotes 内的笔迹。

## 中英文选字

在画布底部点 **中文字体**，试用志莽行、龙藏体、马善政楷书、流江毛笔草体、灵飞清楷、宣和瘦金、东坡行书。[看七款中文字样](docs/chinese-fonts.png)。

点底部的 **英文字体**，在三组选项中点选一款。默认 A 是 Libre Baskerville Italic。7 款中文与 12 款英文均可免费、离线使用。英文偏好保存在本机，换字体不改变原笔迹、公式和已确认的字。个人中英文字体可在面板底部多选导入，需逐款具备授权。仅启用排在第一位的已选字体，另一种语言保持原选择。

[查看整词和方格对照](docs/english-fonts.png) · [比较大写 I、小写 l、数字 1 以及 O 和 0](docs/letterforms.png)

| 风格 | 选项 |
| --- | --- |
| 古典斜体 | A Libre Baskerville Italic · B EB Garamond Italic · C Cormorant Garamond Italic · D Playfair Display Italic |
| 正体与等宽 | E Libre Baskerville · F Lora · G Atkinson Hyperlegible · H IBM Plex Mono |
| 手写与花体 | I Kalam · J Caveat · K Dancing Script · L Allura |

## 从旧版升级

第 11 至 13 版可直接升级到第 14 版。桌面显示名为「书圣模拟器」，沿用原来的笔记目录、应用标识，并支持恢复旧版备份。重要笔记先用「更多 → 备份与恢复」另存一份。请保留旧应用，使用原团队和应用标识覆盖安装。

| 版本 | 试用建议 |
| --- | --- |
| 1.0（7） | 写一列字，等排好后局部擦除、补角标。点一个字快速纠错。关掉四个识别开关画图，再开回文字。 |
| 1.0（8） | 选自然词距，试一行英文。打开分数、导数或反应条件模板。可以在本机启用或关闭个人字形学习。 |
| 1.0（9） | 打开内置试写页，在同一张题纸写式子和正文。试试搜讲义、跳到命中处、只分享作答的几页。 |
| 1.0（10） | 一次导入几份试卷，手写一个复合分式，或从公式库插入整条公式。 |
| 1.0（11） | 打开旧页的两行或复合手写分式，查看自动居中的分子、分母和角标。切到「原笔迹」对照，试试单独校对一个角标。 |
| 1.0（12） | 在分式左边写变量和等号，停笔看整式对齐。确认周围中英文仍分别使用自己的字体。 |
| 1.0（13） | 在底部切换中文字体。再点一次书写笔，试试「稍粗」。等 ∫ 排好再补上下限，单独擦掉上限后撤销。 |
| 1.0（14） | 在窄分屏直接换中英文字体，点橡皮旁的「大小」选圆圈。等号两横分开写，积分上限先写 1 再补 2。选一份大试卷试用「按页备份」。 |

## 仅供开发者构建和验证

推荐使用装有 iPadOS 27 SDK 的 Xcode。工程部署目标为 iPadOS 18，部分接口按系统版本启用。源码、模型、字体和本地排版资源均随仓库提供。

1. 打开 `PhysicsInk.xcodeproj`，选 PhysicsInk scheme。在 Signing & Capabilities 中选择自己的团队和目标 iPad。为其他 Apple ID 构建时，需要选用自己可注册的 Bundle ID。
2. 无签名编译可执行 `./tools/build.zsh --unsigned`。iPad 类型检查用 `zsh tools/check-device.sh`。`物理板书.swiftpm` 是独立的 Swift 包，使用另一个应用标识。
3. `tests/` 只使用人工构造的样本。`zsh tools/board-probe.zsh` 在临时 Mac Catalyst 容器测试笔迹和 PDF，`python3 tests/book-audit.py` 核对公式库。部分扩展测试需要 Python ReportLab、Poppler 或本机字体。
4. 编译、真机安装和自动更新工具只供本项目开发设备使用。设备名称存于受忽略的 `LocalDevice.txt`。签名设置、凭证、个人笔记和构建产物不入库。
5. 复现离线对照时依次运行 `zsh tools/board-grid-probe.zsh --regular --proof`、`zsh tools/science-board-probe.zsh --proof`、`zsh tools/science-board-probe.zsh --lasso --proof`、`zsh tools/science-board-probe.zsh --local --proof`、`zsh tools/science-board-probe.zsh --fractions --proof`、`python3 tests/ui-layout.py`、`python3 tools/practice.py`、`python3 tests/ui-layout.py --practice`、`python3 tests/ui-layout.py --additions` 和 `python3 tools/grid_preview.py`。打开 `output/物理板书原位排版预览.html` 可切换 13 对 PDF 实测图和 44 张 Mac Catalyst 界面截图。预览页不接收手写输入。`node tests/preview.cjs` 可离线验证预览页。
6. 运行 `zsh tests/ial-print.zsh --extra`，可在本机把 100 行 IAL 参考式及 30 条自定义变式转为四种字号的图像，分别开关公式辅助，复核排版输出。测试使用已有的 Node、Playwright 和 Chrome 或 Chromium，浏览器在离线模式下运行。可以通过 `CHROME_BIN` 指定浏览器路径。
7. `python3 tools/check_fonts.py` 和 `node tests/font-audit.cjs` 核对字体和声明。运行 `zsh tools/science-board-probe.zsh --fonts`，再使用带有 ReportLab 的 Python 运行 `tools/specimen.py`，可从原生 PDF 导出两页字样。需要 Poppler。
8. 用带有 ReportLab 的 Python 运行 `tools/practice.py`，再执行 `zsh tools/science-board-probe.zsh --practice`。核对内置 [Practice.pdf](物理板书.swiftpm/Assets/Practice.pdf)、五组格位和追加后的旧页。另生成 `tmp/practice/practice.physicsink` 供手动导入，无用户笔记。把文件保存到 iPad，在「更多 → 备份与恢复 → 从备份添加副本」里选它。用 `python3 tests/ui-layout.py --practice` 核对练习页放格与填写效果。
9. 在带有旧版本标签的 Git 工作树运行 `python3 tests/upgrade.py --baseline ipad-b6`、`python3 tests/upgrade.py --baseline ipad-b9`、`python3 tests/upgrade.py --baseline ipad-b10`、`python3 tests/upgrade.py --baseline ipad-b11` 和 `python3 tests/upgrade.py --baseline ipad-b12`，用原构建生成样本笔记，验证原位升级、跨版本备份和二次冷启动。
10. 用 `zsh tests/backup-probe.zsh --batch --scans` 复测批量导入。用 `zsh tests/structured-notation.zsh --proof`、`zsh tools/science-board-probe.zsh --fractions --pdf --proof` 和 `zsh tests/document-export.zsh --proof` 复测分式及插入。运行 `node tests/render-reuse.cjs` 比较连续编辑与从头排版的结果。用 `zsh tools/science-board-probe.zsh --equations --proof` 测完整手写，再加 `--pdf` 复测试卷。
11. 运行 `python3 tests/type-samples.py` 比较七款中文样张的准备开销。`zsh tools/response-bench.zsh --baseline ipad-b10 --rounds 60` 比较两版相同的模拟笔迹。计时排除人为停笔等待，不等于 iPad 的屏幕响应时间。使用 Xcode 工程为 iPad 构建 Release 时，调试符号随独立 dSYM 留在 Mac 上，便于按版本排查问题。
12. 在带有 ReportLab 的环境中运行 `python3 tools/exam_pair.py`，随后运行 `zsh tests/document-export.zsh --pair`。会在 `tmp/exam-pair` 生成两份试卷和 `exercises.physicsink`。另运行 `python3 tests/ui-layout.py --pair`，用模拟笔迹复测两卷。运行 `zsh tests/moving-index.zsh --lengths`，在 286 个位置检查原长的下标及 11 种轨迹条件。
13. 用 `python3 tests/release-footprint.py` 按类别核算 iPad Release 包的文件大小，和项目里的离线资源逐字节比较，核查是否误带调试文件。加 `--max-mib 113` 可用这次的构建作对照，不影响安装或自动更新。

14. 执行 `zsh tools/science-board-probe.zsh --bounds --trace`，验证五档笔宽、记号笔、橡皮、停笔后补写上下限、连续书写、重叠、擦除和重新打开。

上课前请试写并核对易混符号，自动识别可能出错。请保留重要页面备份。卸载会删除应用本地数据。

## 发布与反馈

个人开发版的「更多 → 更新与反馈」将设置写入本地文件共享区。Mac 上的[书圣模拟器更新器](书圣模拟器更新器.command)只接受当前私有仓库主分支历史上的 ipad-bN 标签，N 必须与工程版本一致并高于已安装版本。普通提交不会触发更新。应用在前台、授权状态不明、设备拒绝访问或构建期间状态改变时，工具不会安装。屏幕熄灭本身不代表可以更新，需有应用在保存笔记后写出的空闲状态。若 iPadOS 要求解锁，请按设备提示操作。

使用 Git、已登录私有仓库的 gh、Xcode、Python 3、pkg-config 和 libimobiledevice。脚本使用本机已有的构建与安装工具，不执行下载版本中的脚本。非此账户的开发者须使用自己的分发机制。个人签名和 Mac 的前台更新工具并非 App Store 分发方案。

GitHub 的 Issues 页面需要私有仓库权限。用户在应用中自选复制草稿或分享，反馈不包含屏幕图像、设备标识或笔记原件。

## 资源

见 [数据来源和授权](SOURCES.md)。本项目与 Pearson、Goodnotes 和 Notability 无隶属关系。
