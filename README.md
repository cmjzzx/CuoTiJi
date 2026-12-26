# 电子错题集（iOS 17+，SwiftUI + SwiftData）

拍照录入错题 → AI 独立解题、对比作答、归因 → 存入对应错误类型 → 组卷打印（变式题 / 原题）。

## 1. 项目结构

```
CuoTiJi/
├── project.yml                      XcodeGen 配置（生成 .xcodeproj）
├── CuoTiJi/
│   ├── App/CuoTiJiApp.swift         入口，挂载 SwiftData 容器
│   ├── Models/
│   │   ├── ErrorTaxonomy.swift      错误类型/细分小类/置信度/知识点 枚举 + 宽松解析
│   │   └── Mistake.swift            SwiftData 模型：Mistake（错题）、CategoryEdit（分类修改记录）
│   ├── AI/
│   │   ├── Prompts.swift            ★ 全部提示词，调优只改这里
│   │   ├── AIResponses.swift        模型 JSON 输出结构 + JSON 提取
│   │   ├── LLMClient.swift          OpenAI 兼容 Chat Completions 客户端（图片走 base64 data URL）
│   │   ├── MistakeAnalyzer.swift    分析流水线 ①转写 ②独立解题 ③对齐归因
│   │   ├── AnswerVerifier.swift     有理数四则运算求值器 + 答案比对（程序验算）
│   │   └── VariantGenerator.swift   变式题生成 + 双重验算 + 失败回退原题
│   ├── Services/
│   │   ├── KeychainStore.swift      API Key 存 Keychain；接口地址/模型名存 UserDefaults
│   │   ├── ImageStore.swift         图片存沙盒 Application Support/Images；方向校正、按坐标裁剪
│   │   └── PaperPDFRenderer.swift   A4 试卷 + 家长版答案页 PDF 排版
│   └── Views/
│       ├── Components/Theme.swift   配色、卡片、类型标签、主按钮、分类选择器、知识点选择
│       ├── Home/HomeView.swift      ① 首页：错误类型汇总、进度条、细分计数
│       ├── Capture/                 ② 拍照录入：取景框、提示文案、相机/相册
│       ├── Review/                  ③ 分析结果确认
│       ├── Paper/                   ④ 组卷打印 + PDF 预览 + AirPrint
│       ├── Library/                 错题列表、错题详情、已掌握列表
│       └── Settings/                设置（API Key、模型、导出修改记录）
└── CuoTiJiTests/LogicTests.swift    验算器、JSON 解析、分类解析的单元测试
```

## 2. 数据模型

**Mistake（错题）**

| 分组 | 字段 | 说明 |
|---|---|---|
| 题目 | questionText, questionKind, hasFigure | 题型决定试卷留白高度 |
| 孩子作答 | childWork, childAnswer | 模型逐字转写 |
| 正确解法 | solutionSteps, correctAnswer, answerExpression, answerVerified | 独立解题结果；answerExpression 是程序验算用的算式 |
| 归因 | divergence, categoryRaw, subtypeRaw, reason, knowledgePointsRaw, confidenceRaw | 当前分类（家长可改） |
| AI 原判 | aiCategoryRaw, aiSubtypeRaw | 家长改过也保留，用于对比 |
| 图片 | pageImageFile, questionImageFile, figureImageFile | 整页原图 / 题目+作答裁剪 / 只含题干的裁剪（印试卷用） |
| 状态 | isMastered, masteredAt | 已掌握的题不出现在首页统计和组卷里 |
| 关系 | edits → [CategoryEdit] | 级联删除 |

枚举都用中文 rawValue 字符串存储，与提示词里的分类名一致，也避开 iOS 17 上 SwiftData 枚举谓词的兼容问题。

**CategoryEdit（分类修改记录）**：from/to 主分类与细分、AI 置信度、题目与错因快照、时间。在确认页改了分类会在保存时记一条，在详情页每改一次记一条。设置页可以把记录导出成 JSON。

## 3. AI 分析流程

照片直接发给视觉模型，不做单独 OCR。三步顺序通过**拆成多次调用**来保证：

| 调用 | 输入 | 输出 | 作用 |
|---|---|---|---|
| ① 转写 | 整页照片 | 每题题干、孩子作答逐字转写、是否有过程、题目区域和题干区域坐标 | 切题 + 读图，不判断对错 |
| ② 独立解题 | **只有题干文字** + 去掉作答区域的题干图 | 步骤、答案、answer_value、answer_expression | 模型看不到孩子的作答，不会被带偏 |
| ③ 对齐归因 | 题干 + 标准步骤 + 孩子作答 + 题目裁剪图 | is_wrong、分叉点、错误类型、错因、知识点、置信度 | 逐步对齐找第一个分叉点 |

程序侧的兜底规则（`MistakeAnalyzer.swift` 里的 `DraftMistake.init`）：
- 没有作答过程的题强制「待确认」（单位错误、表达错误除外，这两类只看答案就能判断）。
- 细分小类不属于主分类时丢弃细分。
- ② 的算式验算不通过时，置信度降为「低」，确认页显示红字提醒。

**变式题验算**（`VariantGenerator.swift`）：① 用程序求值 answer_expression，结果必须等于 answer_value；② 把变式题单独交给解题提示词重新解一遍，答案必须一致。两关都过才采用，最多重出 3 轮，仍不过就改用原题，并在家长版答案页注明。

## 4. 在 Xcode 里运行

1. Mac 上安装 Xcode 15 或更高版本，再装 XcodeGen：`brew install xcodegen`
2. 在 `CuoTiJi/` 目录执行 `xcodegen generate`，打开生成的 `CuoTiJi.xcodeproj`
3. 选中 CuoTiJi target → Signing & Capabilities → Team 选你的 Apple ID（免费个人账号即可，装到自己手机上 7 天后需要重新安装）
4. 手机连上 Mac，在手机的「设置 → 隐私与安全性」里打开开发者模式，选中真机后 ⌘R 运行

不想装 XcodeGen 的话：Xcode 新建 iOS App 项目（Interface 选 SwiftUI，Storage 选 None），删掉自动生成的 ContentView.swift 和 App 文件，把 `CuoTiJi/CuoTiJi` 下所有文件夹拖进项目，在 target 的 Info 里加 `Privacy - Camera Usage Description`。

## 5. 逐模块验证

| 模块 | 怎么验证 |
|---|---|
| 数据模型 + 验算器 | ⌘U 跑单元测试，`LogicTests.swift` 里的测试应全部通过（验算器、JSON 解析、分类解析） |
| 设置 | 首页右上角齿轮 → 填 API Key → 「测试连接」显示 ✅。删掉 App 重装后 Key 仍在（Keychain 特性），说明没存进 UserDefaults |
| 首页 | 首次启动显示空状态；录入几题后每类显示数量、进度条、细分小类计数，按数量从多到少排序 |
| 拍照录入 | 真机：看到四角取景框和顶部提示「把题目和孩子的作答过程一起拍进来」，按快门进入分析页。模拟器没有相机，用左下「相册」选图（可以先把作业照片拖进模拟器的相册） |
| 分析确认 | 依次显示「正在识别题目 / 正在独立解题 / 正在对比孩子的作答」；结果逐题展示类型标签、题目、错因、知识点、置信度；展开「查看解题对比」能看到分叉点。改一道题的分类后保存，进详情页底部能看到「分类修改记录」 |
| 错题库 | 点首页某类进入列表，顶部按细分小类筛选；左滑「已掌握」后该题从首页计数里消失，出现在左上「已掌握」列表；在已掌握列表左滑可放回题库 |
| 错题详情 | 显示裁剪图（点开看整页、可缩放）、题目、错因、孩子作答、正确解法和验算状态 |
| 组卷打印 | 选范围和题量 → 生成 → 预览 PDF：第一页卷头有姓名/日期/用时栏，题目重新排版、没有孩子的笔迹；最后是「家长版答案」页。右上角打印图标调起 AirPrint（模拟器里可以选「Simulated Printer」） |

推荐的验收样例：拍一道孩子把 178 抄成 187 的倍数应用题，预期结果是「审题错误 · 看错数字」或「抄错数字」，置信度高或中；再拍一道只写了结果的填空题，预期是「待确认」。

## 6. 调优建议

- 只改 `AI/Prompts.swift`。JSON 键名改动要同步改 `AIResponses.swift`，分类名改动要同步改 `ErrorTaxonomy.swift`。
- 设置页导出的修改记录里，`from → to` 出现最多的组合就是提示词判定要点最需要补充的地方（`Prompts.taxonomy` 的「判定要点」）。
- 想换模型，在设置里改接口地址和模型名即可，要求 OpenAI 兼容并支持 `image_url` 图片输入。
