# 译雀 · Yique

[产品官网](https://yique.wxa.net.cn/) · [功能演示](https://yique.wxa.net.cn/#demo) · [常见问题](https://yique.wxa.net.cn/#faq)

在 Mac 上读到外语，选中就能翻译。遇到选不中的图片，框一下也能读。写消息时，可以在发送前把中文换成英文。

**[译雀 v0.1.0](https://github.com/jasondu/yique/releases/tag/v0.1.0)** · macOS 15+ · Apple Silicon 优先。支持 Homebrew 和手动源码构建，暂不提供公证 DMG。

## 三个最常用的动作

| 我正在做什么 | 怎么用 | 会发生什么 |
| --- | --- | --- |
| 在浏览器读英文文档 | 选中文字，按 `⌥ D` | 选区附近出现译文，点回文档就收起 |
| 在聊天软件看截图 | 按 `⌥ S`，框选图片 | 在本机识别文字，显示原文和译文 |
| 给海外同事回消息 | 按 `⌥ A`，输入中文并回车 | 预览英文，复制后自行发送 |

只想提取文字时按 `⌥ C`，识别成功后直接复制。想在原输入框中替换选区时按 `⌥ R`，首次使用先看预览。以上快捷键为默认值，可在设置中修改。

## 安装

两种方式均在本机编译，需要包含 macOS 15 SDK 的 Apple 命令行工具或 Xcode 16 及以上版本。应用使用本机临时签名，更新后可能需要重新授权。

### Homebrew

已安装 Homebrew 的用户可在终端运行以下命令。

```bash
brew tap jasondu/yique https://github.com/jasondu/yique &&
brew install --build-from-source jasondu/yique/yique &&
open "$(brew --prefix)/opt/yique/Yique.app"
```

以后可从 `$(brew --prefix)/opt/yique/Yique.app` 打开应用。升级或卸载前先从译雀菜单退出。更新时运行 `brew update` 和 `brew upgrade --build-from-source jasondu/yique/yique`。

### 手动构建

下载 [v0.1.0 源码](https://github.com/jasondu/yique/releases/download/v0.1.0/yique-0.1.0.tar.gz) 和 [SHA256SUMS](https://github.com/jasondu/yique/releases/download/v0.1.0/SHA256SUMS)，在下载目录中执行以下命令。

```bash
grep '  yique-0.1.0.tar.gz$' SHA256SUMS | shasum -a 256 -c - &&
tar -xzf yique-0.1.0.tar.gz &&
cd yique-0.1.0 &&
bash scripts/build.sh &&
open dist/Yique.app
```

## 第一次打开

译雀常驻菜单栏。默认使用 Apple 本地翻译，按需下载语言包，无需注册译雀账号或准备 API Key。先试一次输入翻译，再按需要开启划词和截图权限。

## 按场景选模型

读技术文档时，指定一个本机模型，用自定义提示词要求保留命令和错误码。写商务邮件时，切换到两个模型并排对比，再复制自己选中的版本。

提供 [DeepSeek 预设](https://api-docs.deepseek.com/quick_start/pricing/)，支持自行添加 OpenAI 兼容的 Chat Completions 服务。Apple 本地翻译可直接使用，定制提示词需要支持指令的大模型。

在线模型会收到本次待处理的文本、语言信息和适用的提示词。多模型对比可能产生多次费用，首次使用该组合前会列出接收方供确认。截图留在本机，默认关闭历史记录。

## 开发与测试

使用 SwiftUI、AppKit、Translation、ScreenCaptureKit 和 Vision。安装含 macOS 15 SDK 的 Apple Command Line Tools 或 Xcode 和 Python 3 后，在仓库根目录运行以下命令。

```sh
bash scripts/test.sh
bash scripts/build.sh
bash scripts/smoke.sh
```

双击 `dist/Yique.app` 启动。该包为本机临时签名。菜单栏鸟形图标提供设置、场景切换和退出。首次确认替换成功后可开启单模型直接替换。无法核实输入控件时仅提供复制。

## 官网维护

在仓库根目录运行 `python3 -m http.server 8000 --bind 127.0.0.1 --directory website`，打开 [本地预览](http://127.0.0.1:8000/)。
将 `website/` 或 [Pages 工作流](.github/workflows/pages.yml) 的修改推送到 `main` 后，GitHub Actions 自动部署官网。网站仅发布 `website/` 中的静态文件，更新官网无需应用版本标签。

## 项目文档

- [构建与发布操作](docs/RELEASE.md) · 本机测试、Actions、Homebrew 与可选签名公证
- [验收记录](docs/ACCEPTANCE.md) · 已测范围和待完成的实机验证

- [产品需求与验收场景](docs/PRD.md)  ·  谁会用、怎样使用、首版边界和待确认事项
- [技术与发布方案](docs/DELIVERY.md)  ·  Mac 集成、测试、Homebrew 安装和 GitHub Actions 发布

项目仓库为 [jasondu/yique](https://github.com/jasondu/yique)。安装渠道与校验和见 [GitHub Releases](https://github.com/jasondu/yique/releases)。
