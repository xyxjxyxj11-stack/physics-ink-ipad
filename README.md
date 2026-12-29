# 物理板书

在 iPad 上用 Apple Pencil 写中文、英文和物理符号。停笔后，应用离线识别手写内容，让字留在落笔的位置。可随时查看原始笔迹。

[使用说明](使用说明.md) · [测试范围](验证记录.md) · [离线资源](SOURCES.md)

已安装的用户直接打开 iPad 上的「物理板书」。首次试写可新建空白页，在格内分三次写 v、右下角的 0 和右上角的 2。使用和反馈都不需要打开 Xcode。

## 写一页笔记

- 在浅色方格里横写或竖写，一格放一个汉字或主符号。主字母略靠左，指数写在同格右上，下标写在右下。例子是 \(v_0^2\)。
- 方格菜单可以调识别偏好。写希腊字母时，尤其是 ν 和 v、ρ 和 p 容易混淆时，选择「希腊」。隐藏格线仍按格识别。双指可以整体缩放。
- 局部擦除保留已经排好的字。擦掉该字对应的全部原笔迹时才移除。用手指点字可以校对，记号笔不送入识别模型。
- 新空白页可以在首笔前选无格模式，适合多层分式或连续推导。导入的 PDF 默认是无格纸，题面不参与识别。
- 点「更多」打开爱德思物理公式库，或导出当前页 PDF 到 Goodnotes。此工程是独立 iPad 应用，无法直接改写 Goodnotes 内的原始笔迹。

## 仅供开发者构建和验证

推荐使用装有 iPadOS 27 SDK 的 Xcode。工程部署目标为 iPadOS 18，部分接口按系统版本启用。源码、模型、字体和本地排版资源均随仓库提供。

1. 打开 `PhysicsInk.xcodeproj`，选 PhysicsInk scheme。在 Signing & Capabilities 中选择自己的团队和目标 iPad。为其他 Apple ID 构建时，需要选用自己可注册的 Bundle ID。
2. 无签名编译可执行 `./tools/build.zsh --unsigned`。iPad 类型检查用 `zsh tools/check-device.sh`。`物理板书.swiftpm` 是独立的 Swift 包，使用另一个应用标识。
3. `tests/` 只使用人工构造的样本。`zsh tools/board-probe.zsh` 在临时 Mac Catalyst 容器测试笔迹和 PDF，`python3 tests/book-audit.py` 核对公式库。部分扩展测试需要 Python ReportLab、Poppler 或本机字体。
4. 编译、真机安装和自动更新工具只供本项目开发设备使用。设备名称存于受忽略的 `LocalDevice.txt`。签名设置、凭证、个人笔记和构建产物不入库。
5. 如需复现离线对照，依次执行 `zsh tools/board-grid-probe.zsh --regular --proof`、`python3 tests/ui-layout.py` 和 `python3 tools/grid_preview.py`。打开 `output/物理板书原位排版预览.html` 切换六对模拟笔迹的 PDF 实测图和四张 Mac Catalyst 主界面截图。预览页不具备手写输入功能。
6. 运行 `zsh tests/ial-print.zsh --extra`，可在本机把 100 行 IAL 参考式及 30 条自定义变式转为四种字号的图像，分别开关公式辅助，复核排版输出。测试使用已有的 Node、Playwright 和 Chrome 或 Chromium，浏览器在离线模式下运行。可以通过 `CHROME_BIN` 指定浏览器路径。

上课前请试写并核对易混符号，自动识别可能出错。请保留重要页面备份。卸载会删除应用本地数据。

## 发布与反馈

个人开发版的「更多 → 更新与反馈」将设置写入本地文件共享区。Mac 上的前台工具只接受当前私有仓库主分支历史上的 ipad-bN 标签，N 必须与工程版本一致并高于已安装版本。普通提交不会触发更新。应用在前台、授权状态不明、设备拒绝访问或构建期间状态改变时，工具不会安装。屏幕熄灭本身不代表可以更新，需有应用在保存笔记后写出的空闲状态。若 iPadOS 要求解锁，请按设备提示操作。

使用 Git、已登录私有仓库的 gh、Xcode、Python 3、pkg-config 和 libimobiledevice。脚本使用本机已有的构建与安装工具，不执行下载版本中的脚本。非此账户的开发者须使用自己的分发机制。个人签名和 Mac 的前台更新工具并非 App Store 分发方案。

GitHub 的 Issues 页面需要私有仓库权限。用户在应用中自选复制草稿或分享，反馈不包含屏幕图像、设备标识或笔记原件。

## 资源

见 [数据来源和授权](SOURCES.md)。本项目与 Pearson、Goodnotes 和 Notability 无隶属关系。
