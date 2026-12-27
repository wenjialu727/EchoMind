# EchoMind

EchoMind 帮助英语学习者记住一个表达在特定语境中的意思。用户确认词义时，应用一并保留原句、选中位置和文章版本。日后修改正文，仍能从生词本或复习结果回到当时的句子。

[连续操作与回归](Docs/Validation.md) · [听力与讲义](Docs/Listening.md) · [考试学习计划](Docs/StudyPlan.md) · [设计、数据和网络边界](Docs/Architecture.md) · [语境与翻译](Docs/Context.md) · [原生工程配置](project.yml)

## 用四句样文开始

1. 在「阅读」里打开「出发去机场」。比较沿河散步和兑换货币两句，分别收藏 bank 的「河岸」和「银行」。
2. 点「查看生词本」就能看到两个义项。打开「今日学习」，按句意辨义。未选考试词书也可以复习收藏。
3. 答错时先点「回看原文」，再回到题目点「再练一次」。订正单独记录，保留首答和复习日期。第二个含义会用另一句考查。
4. 样文在首次收藏时写入本地。即使编辑了这份材料，再从样文收藏时仍引用最初的版本，不覆盖个人改义。Windows 试用可从新建材料旁的「用样文开始学习」进入。

## 从听力片段开始

1. 点「阅读 → 新建 → 文件」，导入 1 秒至 3 分钟的英语音频。试听、调速，点「转写英文」并校对。可用设备也能从麦克风录音。
2. 保存后，在阅读页点循环图标，移动进度条分别设定起点、终点，再点「记住片段」。一份材料共享一个区间，随时可切回全文。
3. 点击原句中的 bank，确认“河岸”并收藏。复习时可以重听这段原声，答完还能回到当时的版本。转写只生成初稿，英文音频留在本机。

## 试试今天的学习计划

1. 新建材料输入 `My address changed.`，点 address，选择“地址”并收藏。
2. 进入「复习 → 计划」，选择混合学习、四六级综合和每日 5 项。第一张词卡同时来自生词本和考试词书，展示自己读过的句子。
3. 揭晓后选择「不认识」，再用原句练一次。首答和订正分别保存，今天还有 4 个新学名额。
4. 继续学习 hypothesis。翻卡后退出应用，重新打开能从这张卡接着学。改选六级增补后，今天的额度和这个词的进度都保留。
5. 在「词书」按中英文搜索，查看或暂停单个义项。在 Windows 临时试用里还可以点击「模拟次日」，验证到期项目先于新学出现。

本次词书按 ECDICT 标签筛选，四级精选 3,775 词，六级增补 1,912 词，综合共 5,687 个不同词头。词表不代表官方考试大纲。每日计划与排程可离线使用。

## 体验阅读与收藏

1. 在「阅读」点「新建」。输入或粘贴下面两句，确认并保存。
2. 点 bank，选择“河岸”并收藏。再点「选短语」，依次点 take 和 off，选择“起飞”。
3. 点「编辑」，把正文换成 The flight was delayed. 并保存。进入「生词本」，在 take off 下点「回看原文」，核对 V1 中的原句和选区。
4. 在「复习」中完成两道题，核对答题结果和下次日期。换用未收录的词时可填入个人释义，复习时先回忆再自评。

> We see the river bank. Planes take off now.

顶部的「出发去机场」是固定样文，可用于比较 bank 和 take off 的不同用法。自由选词和收藏从「新建」开始。优先使用 44 个精编表达、59 个原创义项，用本地 ECDICT 索引补充其他单词、短语和变形。导入、查词、收藏与复习均可离线完成。

## 从文件开始

- 文字 PDF 支持按页码连续选取最多 12 页。遇到扫描页可改用图片。
- 选择一张英文图片，或从文件中打开 TXT。图片可转向、四边裁切并在本机进行英文识别。提交校对稿后，通过顶部版本菜单找回初稿。打开对应版本的「对照原图」查看原始图片。
- 读到单词或短语时，点「AI 语境」查看释义建议、理由和句译。可以采纳、改选、手写，最后自行确认收藏。只想理解句子时点「译句」。AI 需要独立服务，默认不会启动收费模型。
- 首页齿轮中可查看词典来源、调整服务地址。iOS 17.4 起还可用系统翻译入口，实际可用性取决于设备及语言包。

## 运行和复验

### 已含工程和资源的解压目录

在 Mac 上解压完整目录，保留 `EchoMind.xcodeproj`、`Resources` 和 `Vendor` 的相对位置。**直接运行**时用 Xcode 打开 `EchoMind.xcodeproj`，选择 EchoMind 方案和已安装的 iOS 17 或更高版本 iPhone 模拟器，按 ⌘R。无需 Git、XcodeGen 或测试音频。真机需要另行签名。

**复验完整 iOS 测试**时，在解压目录根部用终端执行下列命令。需要已选定的完整 Xcode、Python 3、macOS 的 `say`、`afconvert` 和本机英文语音。脚本会选择可用的 iPhone 模拟器，设置外观、状态栏及测试剪贴板，建议使用专用测试模拟器。

```sh
bash Tools/ios.sh offline
LAYOUT=compact bash Tools/ios.sh offline
```

第一条优先选常规屏浅色，第二条优先选小屏深色。每次运行独立输出到终端显示的 `build/offline-*` 目录。查看 `revision.txt` 核对实际机型，查看 `tests.log` 和 `Tests.xcresult` 核对测试与能力探针。

脚本直接使用随包工程和本地资源，不下载依赖或启动模型服务。它先构建 Debug 测试产物，再合成听力样本和朗读样本，分别放入 Debug 应用和单元测试包，随后执行测试。直接按 ⌘U 不会准备这两份录音。若默认语音不适合英语，先用 `say -v '?'` 查看已安装语音，再用 `ECHO_TEST_VOICE=Samantha bash Tools/ios.sh offline` 指定其中的英文语音。样本不会加入 Release。

联网时，既有的公开词典能力测试会尝试查询固定词 apple。断网时该探针可能报告跳过，语境测试会检查服务不可用时的交互。听力测试仍须完成本机转写、校对、选段、重启和回听。

### 从源码仓库准备

首次准备先在仓库根目录执行 `python3 Tools/build_lexicon.py`。脚本校验固定版本的公开 CSV，生成 `Resources/English.elex` 和 `Resources/Exam.json`。也可用 `--source 文件路径` 提供哈希一致的本地 CSV。iOS 工程生成前还需执行 `python3 Tools/prepare_speech.py`，校验离线英文模型与 whisper.cpp 的设备及模拟器框架。Windows 用 `python`。

- 在 Mac 上用 XcodeGen 2.49.1 执行 `xcodegen generate`。工程和资源齐备后，同样可以按上面的步骤断网运行或复验。
- Windows 试用需 Docker Desktop、Python 3.11 及已准备好的 `swift:6.1.2-noble` 镜像。双击 `Tools/TryEchoMind.cmd`，或执行 `python Tools/trial.py` 打开本机试用。试用页与 iOS 共用 Swift 核心，但采用临时数据文件与桌面交互。音频需要 FFmpeg 和 `python Tools/prepare_speech.py --windows` 准备的本地识别器，文字 PDF 需要 pypdf，图片需要 RapidOCR，语境功能需要已安装的 Ollama 和 qwen2.5:3b。不会自动安装模型或调用付费服务。关闭进程或闲置 20 分钟后，临时容器及记录会一并移除。
- 执行 `python Tools/local.py` 断网运行 Swift 测试、语法检查和样文校验，执行 `python Tools/trial.py --test` 检查完整学习过程。macOS 或 Linux 也可运行 `swift test`。本机检查不能代替 iOS 编译和手势验证。
- Windows 可选执行 `Tools/desktop_probes.ps1`，需要已安装的英文系统语音、FFmpeg 和 ffprobe。脚本合成自编的英文片段，在指定时间点解码并校验音量，仅向公开词典请求固定词 apple。再执行 `python Tools/media_check.py`，可生成本地听力与讲义样本，在试用首页点「导入示例音频」。
- 在包含 `.git` 的源码仓库中，`bash Tools/ios.sh` 按 CI 流程准备依赖、生成工程、运行测试及构建常规屏模拟器发布包。无 `.git` 的完整解压目录默认走上面的 `offline` 测试流程。

### 核对模拟器证据

在源码版本与构建对应的仓库中执行下面的命令，把 RUN_ID 换成成功构建的编号。下载目录中将生成 `index.html` 截图索引和可单独打开的 `replay.html` 双机回放。应用中使用的词表与归档包内词表会逐字节比对。能力试验是否跳过需要单独检查日志。

```sh
gh run download RUN_ID --dir build/run-RUN_ID
python Tools/evidence.py build/run-RUN_ID
```

### 独立词库试验

可选执行 `python Tools/dictionary_probe.py <原始CSV路径>`，接受 [ECDICT](https://github.com/skywind3000/ECDICT) 格式的文件。建立临时 SQLite 索引、检查查询并清除临时索引，仅保留 `build/dictionary.json`。这是早期 SQLite 容量实验。正式应用使用只读二分索引，原始 CSV 与生成索引均不写入 Git。

## 0.8.2 局部复验

在已解压、带资源的工程目录运行 `bash Tools/ios.sh offline` 会合成测试用音频，并排除依赖外部公共服务的词典探针。直接在 Xcode 中运行不需要测试音频。直接选择 Test 若缺少音频会明确跳过依赖该素材的测试。只查本次改动，可运行 `ECHO_TEST_SCOPE=polish bash Tools/ios.sh offline`。

复验单个案例时，先收藏样文的河岸一义，进入正式题退出，在拼写加练看到河岸后退出并重开，再做同一原句辨义。答对会显示「揭晓后答对」。参考 `ExposureTests`、`TeachingTests`、`SpellingGuideTests`、`ContextFailureTests` 和 `PlanJourney.testPracticeExposure`。
