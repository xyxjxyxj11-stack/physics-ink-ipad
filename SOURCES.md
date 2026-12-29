# 数据来源和授权

## 爱德思公式库

主表依据 [Pearson IAL Physics 课程说明](https://qualifications.pearson.com/content/dam/pdf/International%20Advanced%20Level/Physics/2018/Specification%20and%20Sample%20Assessment/9781446957783_IAL_Physics_Iss3.pdf#page=71) 附录 7、8、10 及 [WPH15/01 2025 年 10 月卷](https://qualifications.pearson.com/content/dam/pdf/International-Advanced-Level/Physics/2018/Exam-materials/wph15-01-que-20251029.pdf#page=30) 第 30–36 页整理。按原表所在单元计数，U1 有 23 项、U2 有 21 项、U4 和 U5 各 28 项。不同单元重复出现的关系式保留所属单元。另列 14 项数据与常量。

实验、推导及拓展单独标注。[International GCSE 4PH1](https://qualifications.pearson.com/content/dam/pdf/International%20GCSE/Physics/2017/exam-materials/4ph1-1p-june-2025-equations-list.pdf#page=2) 与 [英国 A Level 9PH0](https://qualifications.pearson.com/content/dam/pdf/A%20Level/Physics/2015/Specification%20and%20sample%20assessments/a-level-physics-data-formulae-relationships.pdf) 的部分关系式另有补充。库内使用独立编写的双语检索词及 LaTeX，未收录试卷原图、试题或答案。符号按常用课堂写法归一化，别名只用作可能的识别候选。库内关系式不能取代对量纲、方向、定义及适用条件的判断。

## 离线资源

- [PP-FormulaNet_plus-S Core ML](https://huggingface.co/bitsbyteslab/PP-FormulaNet_plus-S-CoreML) 和 [PP-OCRv6 small Core ML](https://huggingface.co/QuincySx/pp-ocrv6-small-coreml) 的原项目为 [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR)。随附 Apache 2.0 许可及文本模型声明，见 [Text](物理板书.swiftpm/Assets/Text)。版本和校验规则见 [模型准备脚本](tools/model_assets.py)。
- [KaTeX](https://github.com/KaTeX/KaTeX) 用于本地排版，版本 0.19.4。中文默认回退字体为 [志莽行](https://github.com/google/fonts/tree/main/ofl/zhimangxing)。许可见 [Licenses](物理板书.swiftpm/Assets/Licenses)。
- 英文排版使用设备提供的 Baskerville Italic。应用可读取用户有权使用的王羲之行书字体文件。仓库不包含该商业字体，也不附带 Apple 系统字体文件。
