# 构建与发布

## 本机构建

使用 macOS 15+ 和含 macOS 15 SDK 的 Apple Command Line Tools 或 Xcode 16+，测试还需 Python 3。使用 Swift 5 语言模式，直接链接 SDK，没有第三方依赖或常驻服务。

```sh
bash scripts/test.sh
bash scripts/build.sh
bash scripts/smoke.sh
```

测试只向临时回环服务发固定例句。完成编译后可在交互式 Mac 上运行 `.build/regression --native` 验证 Vision、临时钥匙串读写清理及语言包状态，再运行 `.build/regression --panel` 验证输入焦点、系统翻译或缺包提示、固定与收起。后者仅渲染固定例句的测试浮窗到 `.build/input-test.png`。构建产物在 dist/Yique.app，使用临时签名。冒烟测试会启动应用、显示菜单栏与输入窗、检查首次打开和重开设置后退出，不注册快捷键。调试时在访达中双击应用，首次试译后根据需要开启系统权限。移动或重签应用后可能需要重新授权。

## 交互式 Mac 验收

先运行 `bash scripts/test.sh` 编译回归程序并检查回环服务和跨进程快捷键。以下两组另需可见的图形会话和已安装的 Apple 中英语言包。

```sh
python3 Tests/mock.py --desktop
python3 Tests/mock.py --editor
```

桌面测试覆盖五个设置页、Apple 互译、四角定位、截图与对比。录屏权限按启动进程独立判断。无权限时明确跳过截图用例，有权限时 ScreenCaptureKit 仅包含测试窗口，使用私有剪贴板。编辑器测试通过辅助功能接口操作同一测试进程的两个 NSTextView 和密码框，运行时请保持测试窗口在前台。模型响应来自临时回环服务。测试程序只允许访问自己的编辑控件，跨应用仍需使用正式应用单独确认。

桌面组的截图对比会等待一次实际的 40 秒请求超时。请保留图形会话和回环服务直到检查完成。

### 跨应用安全替换

以下步骤使用独立进程和固定例句，不需要真实聊天窗口。测试编辑器没有发送功能，也不需要辅助功能权限。

1. 运行 `bash scripts/build-fixture.sh`，在访达中打开 `dist/Yique.app` 和 `.build/ReplacementFixture.app`。后者可通过 ⇧⌘G 输入完整路径打开。关闭后点击程序坞中的「译雀隔离编辑器」可重新显示，窗口不会定时退出。
2. 在译雀设置的「系统权限」页确认辅助功能已授权。若系统开关已开启而「重新检测」仍显示未授权，先从菜单栏退出译雀，再打开同一路径的应用。若临时签名变化后仍失效，才从系统辅助功能列表移除旧版再添加当前应用。选择 Apple 本地翻译，关闭直接替换。
3. 点击「选中第1框」，用实体键盘按 ⌥R。预览前后应保持原文。点击「确认替换」，核对第一框只改变中文句子，称呼、表情、签名、链接和第二框原文保持不变。
4. 重置例句并再次按 ⌥R。分别尝试切到第二框、切换测试会话，再确认不会写入任一框。两次测试之间重置例句并重新触发。另点空密码框按 ⌥D，检查仅出现保护提示。请勿输入密码。

### 跨进程截图与浏览器取词

打开本项目的独立编辑器，重置例句并把窗口完整放在一块显示器内。测试进程需要屏幕录制权限，译雀应用的授权与它相互独立。

```sh
bash scripts/compile-tests.sh
.build/regression --fixture-capture
```

测试按应用路径、进程和窗口标题定位编辑器，只允许 ScreenCaptureKit 捕获第二框所在的测试窗口。先验证静默提取到私有剪贴板，再通过 Apple 本地翻译验证中英混合识别和翻译方向。找不到窗口时退出。此项不覆盖人工拖动和全局热键。

运行下列命令，在 Safari 和 Chrome 打开 [本机验收页](http://127.0.0.1:48723/)。该目录仅有固定例句网页，使用后按 Ctrl+C 停止服务。

```sh
python3 -m http.server 48723 --bind 127.0.0.1 --directory Tests/Fixture/browser
```

逐一选择正文和输入框，确认页面显示有焦点、完整选中，再触发划词。展开译雀原文比对，记录正文和输入框各自的结果。无选区时检查能否转到截图翻译。仅在两个测试框里验证替换，检查结果和未选中部分，不在真实聊天中试发送。

### Homebrew 演练

在 main 推送和手动构建时，独立 macOS runner 运行 `scripts/brew-rehearsal.sh`，使用同一份源码构造 0.0.0 测试前版和当前版本，从临时 tap 安装、升级并卸载。Formula 的测试检查签名、图标、版本及可执行文件。图形冒烟在 Homebrew 测试沙盒外单独执行。脚本只用于一次性 CI 环境，不能在个人机器上清理现有安装。

## 发布顺序

1. 修改 VERSION 和 docs/KNOWN_ISSUES.md，经 main 检查通过后，由维护者为该提交推送同版本 vX.Y.Z 标签。工作流会检查标签、main 祖先关系、测试和启动情况。手动 Mac 工作流可以指定提交，只上传内部包。
2. 默认生成源码归档、BUILD.txt、SHA256SUMS 和 GitHub Release 草稿。核对提交、架构、最低系统、校验和与实机验收记录后，维护者在 GitHub 发布草稿。保留已发布资产，禁止覆盖。
3. 发布事件启动 Homebrew 工作流，核验已发布源码与清单，渲染 Formula/yique.rb.in 为 Formula/yique.rb。在干净的 macOS runner 上测试源码安装、启动和卸载。存在旧 Formula 时额外测试升级。通过后创建分支和 PR，需在仓库 Actions 设置允许 GitHub Actions 创建 PR。若此选项关闭，检查已推送分支，手动发起审查。重跑可在 main 手动指定已发布标签。
4. 合并前检查权限、配置保留和访达启动。合并后在 main 手动运行 Homebrew 工作流，指定已发布标签并勾选 `verify_only`，核对公开 tap 与发布摘要，直接从 tap 安装、启动、测试和卸载。该模式不会创建分支或 PR。首页只在独立机器验证后列出安装命令。回滚通过新 PR 恢复上一个版本的 Formula 和校验和。

首个 Release 前没有固定下载和摘要。以下命令用于 Formula 合并后的渠道验收。

```sh
brew tap jasondu/yique https://github.com/jasondu/yique
brew install --build-from-source jasondu/yique/yique
brew test jasondu/yique/yique
brew upgrade --build-from-source jasondu/yique/yique
brew uninstall jasondu/yique/yique
```

在访达按 ⇧⌘G 输入 Homebrew 前缀下的 opt/yique/Yique.app，Apple Silicon 默认在 /opt/homebrew/opt/yique/Yique.app。可以将其拖至程序坞。升级或卸载前先在菜单中退出。卸载保留用户设置和凭据，如需移除密钥请先在应用内删除模型。

## 可选正式 DMG

在仓库设置保护 main、v* 标签和发布权限，限制可推送发布标签的维护者。使用变量 ENABLE_DMG=true 显式启用，以下值只放入 GitHub Actions Secrets。

| Secret | 内容 |
| --- | --- |
| CERTIFICATE_BASE64 | Developer ID Application 证书和私钥的 p12 Base64 |
| CERTIFICATE_PASSWORD | p12 密码 |
| SIGN_IDENTITY | 完整 Developer ID Application 证书名称 |
| APPLE_ID | 公证账号 |
| APPLE_PASSWORD | 专用密码 |
| TEAM_ID | Apple 开发团队标识 |

发布任务使用临时钥匙串，分别签名、公证和装订应用与 DMG，验证失败则停止。内部构建不能替代公证包。普通检查只有读取仓库的权限，PR 和手动试构建没有签名凭据。发布后需要在另一台 Mac 下载、打开并验证授权，不能关闭系统安全检查。

参考 [GitHub 事件](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)、[托管 runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)、[Homebrew Formula](https://docs.brew.sh/Formula-Cookbook)。
