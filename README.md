# EchoMind

通过短文理解英语单词和短语的不同意思。当前版本用于检验原生阅读界面、带有独立编号的词义以及原文选区定位。

[工程约定与网络边界](Docs/Architecture.md) · [原生工程配置](project.yml) · [阅读样例](Resources/Starter.json)

## 初次体验

打开「出发去机场」，点选前两句，比较 bank 在河边散步与换钱两个语境的含义。再点后两句，查看 take off 的两种用法。四条例句、中文释义与解释均为本项目自编的本地样文。这个版本没有联网或调用生成模型。

## 运行

- iOS 17 或更高版本。使用含 iOS SDK 的 Xcode，在仓库根目录用 XcodeGen 2.49.1 执行 `xcodegen generate`，打开 `EchoMind.xcodeproj` 并选择 EchoMind 和 iPhone 模拟器。
- macOS 或 Linux 可用 `swift test` 运行跨平台核心测试。
- Windows 安装 Docker Desktop、Python 3.11 并准备 `swift:6.1.2-noble` 镜像，运行 `python Tools/local.py`。测试容器断网，工程源目录只读。Apple 界面在本机仅做语法检查。打开生成的 `build/reader.html`，可点选同一 Swift 核心输出的四条例句。
- macOS 持续集成使用 `project.yml` 生成项目，运行单元和界面测试，保存对应提交、设备、测试日志、截图和模拟器产物。模拟器构建仅供相同架构的模拟器使用。

### 核对模拟器截图

在仓库根目录运行以下命令，把 RUN_ID 替换为同一次成功构建的编号。先确认本地源码与构建版本相符，脚本将核对两个设备的测试日志、Release 归档和截图清单，在下载目录内生成可离线打开的 `index.html`。

```sh
gh run download RUN_ID --dir build/run-RUN_ID
python Tools/evidence.py build/run-RUN_ID
```

### 独立词库试验

可选运行 `python Tools/dictionary_probe.py <本机的原始CSV路径>`，接受 [ECDICT](https://github.com/skywind3000/ECDICT) 格式的文件。它会建立临时 SQLite 索引、检查查询结果，再清除临时索引，仅保留 `build/dictionary.json`。数据来源和使用许可需单独核对。此脚本不将外部词库打包到应用中。
