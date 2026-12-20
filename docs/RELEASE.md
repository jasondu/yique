# 构建与发布

## 本机构建

使用 macOS 15+ 和含 macOS 15 SDK 的 Apple Command Line Tools 或 Xcode 16+，测试还需 Python 3。使用 Swift 5 语言模式，直接链接 SDK，没有第三方依赖或常驻服务。

```sh
bash scripts/test.sh
bash scripts/build.sh
bash scripts/smoke.sh
```

测试只向临时回环服务发固定例句。完成编译后可在交互式 Mac 上运行 `.build/regression --native` 验证 Vision、临时钥匙串读写清理及语言包状态，再运行 `.build/regression --panel` 验证输入焦点、系统翻译或缺包提示、固定与收起。后者仅渲染固定例句的测试浮窗到 `.build/input-test.png`。构建产物在 dist/Yique.app，使用临时签名。冒烟测试会启动应用、显示菜单栏与输入窗并退出，不注册快捷键。调试时在访达中双击应用，首次试译后根据需要开启系统权限。移动或重签应用后可能需要重新授权。

## 发布顺序

1. 修改 VERSION 和 docs/KNOWN_ISSUES.md，经 main 检查通过后，由维护者为该提交推送同版本 vX.Y.Z 标签。工作流会检查标签、main 祖先关系、测试和启动情况。手动 Mac 工作流可以指定提交，只上传内部包。
2. 默认生成源码归档、BUILD.txt、SHA256SUMS 和 GitHub Release 草稿。核对提交、架构、最低系统、校验和与实机验收记录后，维护者在 GitHub 发布草稿。保留已发布资产，禁止覆盖。
3. 发布事件启动 Homebrew 工作流，核验已发布源码与清单，渲染 Formula/yique.rb.in 为 Formula/yique.rb。在干净的 macOS runner 上测试源码安装、启动和卸载。存在旧 Formula 时额外测试升级。通过后创建分支和 PR，需在仓库 Actions 设置允许 GitHub Actions 创建 PR。若此选项关闭，检查已推送分支，手动发起审查。重跑可在 main 手动指定已发布标签。
4. 合并前检查权限、配置保留和访达启动。回滚通过新 PR 恢复上一个版本的 Formula 和校验和。首页只在独立机器验证后列出安装命令。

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
