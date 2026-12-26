# EchoMind

EchoMind 帮助英语学习者记住一个表达在特定语境中的意思。用户确认词义时，应用一并保留原句、选中位置和文章版本。日后修改正文，仍能从生词本或复习结果回到当时的句子。

[设计、数据和网络边界](Docs/Architecture.md) · [阶段 2 验收步骤](Docs/LearningFlow.md) · [原生工程配置](project.yml)

## 体验学习流程

1. 在「阅读」点「新建」。输入或粘贴下面两句，确认并保存。
2. 点 bank，选择“河岸”并收藏。再点「选短语」，依次点 take 和 off，选择“起飞”。
3. 点「编辑」，把正文换成 The flight was delayed. 并保存。进入「生词本」，在 take off 下点「回看原文」，核对 V1 中的原句和选区。
4. 在「复习」中完成两道题，核对答题结果和下次日期。换用未收录的词时可填入个人释义，复习时先回忆再自评。

> We see the river bank. Planes take off now.

顶部的「出发去机场」是固定样文，可用于比较 bank 和 take off 的不同用法。自由选词和收藏从「新建」开始。词表共 27 个表达、41 个自编义项。应用的学习流程可以离线使用。图片识别、公开词典请求与音频播放目前仅在独立测试中运行。没有在线推理或付费接口。

## 运行和复验

- iOS 17 或更高版本。在 Mac 上用 XcodeGen 2.49.1 执行 `xcodegen generate`，打开 `EchoMind.xcodeproj`，选择 EchoMind 和 iPhone 模拟器。签名和真机验证需单独处理。
- Windows 需 Docker Desktop、Python 3.11 及已准备好的 `swift:6.1.2-noble` 镜像。双击 `Tools/TryEchoMind.cmd`，或执行 `python Tools/trial.py` 打开本机试用。试用页与 iOS 共用 Swift 核心，但采用临时数据文件与桌面交互。关闭进程或闲置 20 分钟后，临时容器及记录会一并移除。
- 执行 `python Tools/local.py` 断网运行 Swift 测试、语法检查和样文校验，执行 `python Tools/trial.py --test` 检查完整学习过程。macOS 或 Linux 也可运行 `swift test`。本机检查不能代替 iOS 编译和手势验证。
- Windows 可选执行 `Tools/desktop_probes.ps1`，需要已安装的英文系统语音、FFmpeg 和 ffprobe。脚本合成自编的英文片段，在指定时间点解码并校验音量，仅向公开词典请求固定词 apple。
- macOS 集成测试用 `bash Tools/ios.sh`。标准托管运行器分别检查常规屏浅色、小屏深色，并保存提交、机型、日志、原始截图、工程和模拟器发布包。

### 核对模拟器证据

在源码版本与构建对应的仓库中执行下面的命令，把 RUN_ID 换成成功构建的编号。下载目录中将生成 `index.html` 截图索引和可单独打开的 `replay.html` 双机回放。应用中使用的词表与归档包内词表会逐字节比对。能力试验是否跳过需要单独检查日志。

```sh
gh run download RUN_ID --dir build/run-RUN_ID
python Tools/evidence.py build/run-RUN_ID
```

### 独立词库试验

可选执行 `python Tools/dictionary_probe.py <原始CSV路径>`，接受 [ECDICT](https://github.com/skywind3000/ECDICT) 格式的文件。建立临时 SQLite 索引、检查查询并清除临时索引，仅保留 `build/dictionary.json`。大词库没有打包或上传。
