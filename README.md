# EchoMind

通过短文理解英语单词和短语的不同意思。当前版本用于检验原生阅读界面、带有独立编号的词义以及原文选区定位。

## 初次体验

打开「出发去机场」，点选前两句，比较 bank 在河边散步与换钱两个语境的含义。再点后两句，查看 take off 的两种用法。四条例句、中文释义与解释均为本项目自编的本地样文。这个版本没有联网或调用生成模型。

## 运行

- iOS 17 或更高版本。使用含 iOS SDK 的 Xcode，在仓库根目录用 XcodeGen 2.49.1 执行 `xcodegen generate`，打开 `EchoMind.xcodeproj` 并选择 EchoMind 和 iPhone 模拟器。
- macOS 或 Linux 可用 `swift test` 运行跨平台核心测试。
- Windows 安装 Docker Desktop、Python 3 并准备 `swift:6.1.2-noble` 镜像，运行 `python Tools/local.py`。测试容器断网，工程源目录只读。Apple 界面在本机仅做语法检查。
- macOS 持续集成使用 `project.yml` 生成项目，运行单元和界面测试，保存对应提交、设备、测试日志、截图和模拟器产物。模拟器构建仅供相同架构的模拟器使用。
