# 从零搭建 iOS 自动化打包平台：GitHub、Jenkins、Fastlane 与 Ruby

以 [PeitiCamera](https://github.com/shengyang-xie/PeitiCamera) 为例，在一台 Mac 上先手动打出 Ad Hoc IPA，再让 Jenkins 自动构建 `main`，最后增加网页手动选择分支。教程适合会用 Xcode 运行应用、还没有接触过 CI 的开发者。

**完成范围（2026-12-20）**：本项目已实测本地 Fastlane 打包、Jenkins 轮询 `main`、自动签名构建、IPA 归档和局域网下载。这里的“自动”指脚本自动传入指定的手动签名参数，不是把 Xcode 的签名方式改成 Automatic。仓库当前 [Jenkinsfile](Jenkinsfile) 仍只构建 `main`。第 12 章是可复制的分支选择扩展，尚未在这台 Jenkins 上验收。不要把教学示例当作已经部署的功能。

## 阅读路线

- **已有本仓库，换 Mac 复现**：先看第 2、3 章；跳过手动创建配置，按第 5、6、8 章安装和验证；再做第 9～11 章。已有的 `Gemfile.lock` 不要重建。
- **从自己的 Xcode 工程开始**：按顺序操作。第 4 章是可选的 Shell 练习，第 7 章提供可独立使用的 Fastfile 示例。所有工程名、签名值和路径都要换成自己的。
- **已有 Jenkins 自动打包，只想加分支选择**：直接看第 12 章。先复制正式任务做试验，避免破坏能用的流水线。
- **遇到错误**：记下第一个失败的 Stage 和第一条具体错误，查第 13 章。最后的 `Finished: FAILURE` 只是结果。

## 目录

1. [认识工具和产物](#s1)
2. [准备 Mac、Xcode 和代码仓库](#s2)
3. [让日常开发签名与打包签名独立](#s3)
4. [可选练习：用 Bash 完成归档和导出](#s4)
5. [建立独立的 Ruby 环境](#s5)
6. [用 Bundler 安装 Fastlane](#s6)
7. [从第一个 Lane 到完整 Fastfile](#s7)
8. [本地验收和提交前检查](#s8)
9. [安装 Jenkins，验证后台运行环境](#s9)
10. [让 main 更新自动触发 Fastlane](#s10)
11. [归档、下载和固定局域网地址](#s11)
12. [扩展：手动选分支，自动只打 main](#s12)
13. [现场问题复盘与排错](#s13)
14. [维护、回退与最终验收](#s14)

<a id="s1"></a>
## 1. 认识工具和产物

想象测试同事提出一个请求：“请把今天合并进 main 的相机修复打成测试包，告诉我去哪里下载。” 手工操作要拉代码、选配置和签名、Archive、导出、重命名、传文件。自动化就是把这些决定写成可重复执行的代码，并记录每次执行的结果。

### 1.1 谁负责哪一步

1. **Git / GitHub** 保存代码的历史版本。分支是一个能移动的名字，Commit 是一次确定的提交；复现一次构建要记 Commit，不能只记分支。
2. **Jenkins** 决定什么时候执行、在哪台机器执行、使用什么参数，保存日志和构建产物。Controller 负责调度，Agent 是执行任务的节点，Executor 是节点能同时接多少任务的执行位置。本例用同一台学习用 Mac 的内置节点。
3. **Jenkinsfile** 是用基于 Groovy 的 Pipeline 语法写的流水线。Job 是任务，Build 是一次运行，Stage 是阶段，Step 是其中的动作。Jenkins 的 `sh` 步骤让节点在系统 Shell 中执行命令。
4. **Ruby** 是编程语言。**rbenv** 决定使用哪个 Ruby，**RubyGems** 管理名为 Gem 的软件包，**Bundler** 决定本项目使用哪些 Gem 及具体版本。
5. **Fastlane** 是移动端自动化工具。`Fastfile` 用 Ruby 编写，`lane :adhoc_gym` 是我们定义的流程，`build_app` 是 Fastlane 官方内置 Action，`gym` 是同一构建能力的另一名称。Fastlane 的 `sh` 和 Jenkins 的 `sh` 属于不同框架。
6. **Xcode / xcodebuild** 是 Apple 提供的构建工具。即使 Fastfile 没写 `xcodebuild`，`build_app` 最后仍调用它。Jenkins 不会替你安装 iOS SDK 或生成有效签名。

CI（持续集成）强调代码集成后尽早编译、测试和反馈；持续交付强调持续产出可发布版本；持续部署还会自动执行正式发布。本例实现自动构建和内部分发准备，未包含单元测试、UI 测试、TestFlight、App Store 提审或发布。构建绿色不代表业务测试通过。

### 1.2 四种容易混淆的文件

- `.app`：编译后的应用包，包含二进制和资源。
- `.xcarchive`：Xcode 归档，通常包含 `.app`、调试符号 `.dSYM` 和元数据。**Archive Succeeded 不等于 IPA 已导出**。
- `.ipa`：从归档按指定分发方式导出的安装包。`.dSYM` 用于把崩溃地址还原到函数和代码行，重要版本应保留匹配的符号文件。
- Jenkins 的 `archiveArtifacts`：把 Workspace 内的文件保存到某一次 Jenkins 构建记录。它既不编译也不签名，不等于 Xcode Archive。

还要分清两个 Workspace：Xcode 的 `.xcworkspace` 是工程容器；Jenkins 的 `$WORKSPACE` 是节点上本次任务使用的磁盘目录。

<a id="s2"></a>
## 2. 准备 Mac、Xcode 和代码仓库

### 2.1 先准备什么

- 一台能安装对应 Xcode 的 Mac，能下载依赖，有足够空间保存多个归档。运行期间不能关机或休眠。
- 安装完整 Xcode，不只是 Command Line Tools。首次打开，接受许可，按提示安装 iOS 平台组件。先在 Xcode 中成功运行项目。
- GitHub 仓库读取权限；提交配置需要写权限或走团队合并流程。不要将密码、Token、私钥、`.p12`、`.p8` 或描述文件上传 Git。
- Ad Hoc 构建需要有效的开发者团队分发资源；个人免费 Team 能做本机开发调试，不等于有 Ad Hoc 分发能力。没有分发资源可以先完成 Ruby、Hello Lane 和 Jenkins 环境检查。

本例记录的环境为 Apple Silicon、Zsh、Homebrew、Xcode 27.3、Ruby 3.4.13、Bundler 2.6.9、Fastlane 2.232.2、Xcodeproj 1.28.1。它们是本项目实践组合，不是对所有项目的最低版本要求。复现时以 [.ruby-version](.ruby-version) 和 [Gemfile.lock](Gemfile.lock) 为准。

### 2.2 检查基础工具

打开“终端”。下文命令框中不含提示符，按顺序执行；看到错误先解决，不要继续粘贴下一章。`~` 表示当前用户主目录，`pwd` 显示当前目录，`cd` 切换目录。

```bash
uname -m
echo "$SHELL"
xcode-select -p
xcodebuild -version
git --version
brew --version
brew --prefix
```

若没有 Homebrew，按 [Homebrew 官方安装说明](https://brew.sh/) 安装并执行安装器给出的 Next steps，再打开新终端。Apple Silicon 默认前缀一般为 `/opt/homebrew`，Intel 通常为 `/usr/local`。后文 Jenkins PATH 也要用实际前缀。

`xcode-select -p` 应指向完整 Xcode 的 `Contents/Developer`。如果指向 `/Library/Developer/CommandLineTools`，可在 Xcode → Settings → Locations → Command Line Tools 选择正确版本。多版本机器可仅对当前终端设置 `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，避免影响别人的项目。

### 2.3 取得代码并核对工程名

没有本地副本时才执行：

```bash
cd ~/Desktop
git clone https://github.com/shengyang-xie/PeitiCamera.git
cd PeitiCamera
```

已有副本不要重复 clone，直接 `cd ~/Desktop/PeitiCamera`。后续除特别说明，均从仓库根目录执行。

```bash
pwd
git status -sb
git rev-parse --show-toplevel
xcodebuild -list -project PetiteCamera/PetiteCamera.xcodeproj
xcodebuild -list -workspace PetiteCamera/PetiteCamera.xcodeproj/project.xcworkspace
```

**注意拼写**：仓库目录是 `PeitiCamera`，App、Scheme 和内部工程目录是 `PetiteCamera`。项目里见到的是：

```text
PeitiCamera/
├── .ruby-version
├── Gemfile
├── Gemfile.lock
├── Jenkinsfile
├── fastlane/Fastfile
├── ci/ExportOptions.plist
└── PetiteCamera/PetiteCamera.xcodeproj/
    ├── project.xcproj
    └── project.xcworkspace/contents.xcworkspacedata
```

- Project 是工程；Target 决定构建哪个产品；Scheme 决定 Run、Test、Archive 等操作使用的目标和设置；Configuration 是一组构建参数，如 Debug、Release。Release 不等于 App Store，也不决定后端是测试还是生产。
- 本例内部 Workspace 能列出 `PetiteCamera` 并成功归档。其他项目先以 `xcodebuild -list` 为准。普通工程可直接用 `project:`，有 CocoaPods 的工程通常在 `pod install` 后使用外层 `.xcworkspace`，不要照搬本例内部路径。自定义 Scheme 在 Xcode → Product → Scheme → Manage Schemes 中设为 Shared，并提交共享配置。
- 如果使用 CocoaPods，应在 `Gemfile` 声明 `cocoapods`，提交 `Podfile` 和 `Podfile.lock`，在构建前运行 `bundle exec pod install`。本例不需要。Swift Package Manager 的项目应保留应纳入版本控制的 `Package.resolved`，并保证 Jenkins 能读取相关依赖。

<a id="s3"></a>
## 3. 让日常开发签名与打包签名独立

### 3.1 签名资源如何配合

日常调试可以在 Target → Signing & Capabilities 中选个人 Team、开启 Automatically manage signing，使用个人可注册的 Bundle ID。正式测试打包使用另一套已获授权的分发资源，不需要每次在 Xcode 界面来回切换。

第一次准备 Ad Hoc 资源时，请让有权限的团队管理员在 [Apple Developer](https://developer.apple.com/account/) 的 Certificates, Identifiers & Profiles 中完成以下工作：

1. 确认 Team ID，在 Identifiers 中注册或选定 App ID，Bundle ID 和应用使用的能力必须匹配。推送、App Groups、Keychain Groups 等需逐项核对。
2. 在 Devices 中注册需要安装的测试设备 UDID。Ad Hoc 不是面向所有 iPhone 的通用安装包。
3. 准备有效的 Apple Distribution 证书和对应私钥。若从授权构建机迁移，使用团队认可的安全方式导入带私钥的签名身份到构建用户钥匙串；只有 `.cer` 通常不够。
4. 新建或更新 Ad Hoc Provisioning Profile，选择 App ID、证书和设备，记下 Profile 的显示名称。下载后通过 Xcode 安装或在账户设置中同步。添加设备后通常要重新生成并安装 Profile，再导出新包。
5. 用实际执行 Jenkins 的 macOS 用户检查签名身份。仅在本机查看，不要公开完整钥匙串输出。

```bash
security find-identity -v -p codesigning
```

本例是单 App Target。示例中的 `8G45UN9BQV`、`com.adhoc.dev`、`desc-adhoc`、`iPhone Distribution` 来自原项目，**不是通用值**。迁移时在 plist、Fastfile、可选 Bash 练习中同步替换。签名身份名称要以本机有效身份为准。多个 App Extension 通常各有 Bundle ID 和 Profile，不能给所有 Target 强制同一个 Bundle ID，需分别配置。

### 3.2 配置导出文件

已有本仓库直接复用 [ci/ExportOptions.plist](ci/ExportOptions.plist)。自行搭建先 `mkdir -p ci`，创建 `ci/ExportOptions.plist`，保存以下结构并替换值：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>release-testing</string>
    <key>signingStyle</key>
    <string>manual</string>
    <key>teamID</key>
    <string>8G45UN9BQV</string>
    <key>provisioningProfiles</key>
    <dict>
        <key>com.adhoc.dev</key>
        <string>desc-adhoc</string>
    </dict>
</dict>
</plist>
```

执行 `plutil -lint ci/ExportOptions.plist`，应返回 `OK`。这只验证格式，不验证证书。`method` 决定分发用途，`signingStyle` 决定导出时签名方式，`teamID` 指定团队，`provisioningProfiles` 把每个 Bundle ID 映射到描述文件。

**为什么 Archive 和 Export 都有签名参数？** 前者构建并签名归档里的应用，后者为具体分发方式打包，可能重新签名。命令行传入的 Build Settings 只影响该次调用，不会替你更改 Xcode 登录账号或写回工程文件。

<a id="s4"></a>
## 4. 可选练习：用 Bash 完成归档和导出

这一节还原最初的教学路线。当前仓库已不包含 `ci/build-ipa.sh`，正式流程也不依赖它。想先理解底层原理，可以自己创建这个文件；只想搭建最终工具可跳到第 5 章。

```bash
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output=${IPA_OUTPUT_DIR:-"$HOME/IPA/PetiteCamera"}
mkdir -p "$output"
work=$(mktemp -d "${TMPDIR:-/tmp}/PetiteCamera.XXXXXX")
trap 'rm -rf "$work"' EXIT
archive="$work/PetiteCamera.xcarchive"

xcodebuild archive \
  -project PetiteCamera/PetiteCamera.xcodeproj \
  -scheme PetiteCamera -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=8G45UN9BQV \
  PRODUCT_BUNDLE_IDENTIFIER=com.adhoc.dev \
  CODE_SIGN_IDENTITY='iPhone Distribution' \
  PROVISIONING_PROFILE_SPECIFIER=desc-adhoc

xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist ci/ExportOptions.plist -exportPath "$work/export"

set -- "$work/export/"*.ipa
if [[ $# != 1 || ! -s "$1" ]]; then
  echo '预期只有一个非空 IPA' >&2
  exit 1
fi
commit=$(git rev-parse --short HEAD)
file="$output/PetiteCamera-${BUILD_NUMBER:-local}-${commit}-$(date +%Y%m%d-%H%M%S).ipa"
mv "$1" "$file"
mkdir -p dist
cp "$file" dist/PetiteCamera.ipa
printf 'IPA: %s\n' "$file"
if [[ -z "${JENKINS_URL:-}" && -z "${JENKINS_HOME:-}" ]]; then
  open -R "$file" || printf '请手动打开：%s\n' "$file" >&2
fi
```

### 4.1 第一次运行

```bash
bash -n ci/build-ipa.sh
bash ci/build-ipa.sh
```

第一行只检查语法，第二行才执行。也可以临时指定目录：`IPA_OUTPUT_DIR="$HOME/Desktop/IPA" bash ci/build-ipa.sh`。显式用 `bash` 不要求脚本有可执行权限；用 `./ci/build-ipa.sh` 则需要先 `chmod +x ci/build-ipa.sh`。本地脚本打包当前工作树，包括未提交的改动，不会自动拉取 GitHub。

### 4.2 看懂这段脚本

- `#!/bin/bash` 是直接运行时的解释器声明。`set -euo pipefail` 让未处理的普通命令失败、使用未定义变量、管道中某个命令失败时更容易中止。`if`、`||` 等有例外。`$?` 表示上一条命令的退出码，0 通常代表成功。
- `$0` 是脚本调用路径，`dirname` 取所在目录，`..` 返回上一级，`$(...)` 获取命令输出。先 `cd` 确保从不同位置启动也能找到工程。
- Bash 赋值的 `=` 两侧不加空格。双引号让带空格的路径保持一个参数；单引号推迟 `$work` 的展开。`${变量:-默认值}` 在变量不存在或为空时取默认值。`mkdir -p` 可以重复执行。
- `mktemp -d` 为每次构建创建独立临时目录，`trap ... EXIT` 在普通退出或错误退出时清理它。不要把 `rm -rf` 换成指向自己的项目目录。这个练习会清掉归档和 dSYM，重要版本另行保存。
- 第一条 `xcodebuild` 相当于 Product → Archive；反斜杠是续行符，后面不要加空格。`generic/platform=iOS` 表示通用真机目标，不必插入手机。第二条相当于 Organizer → Distribute App → Export。
- `set --` 把匹配到的文件设为位置参数，`$#` 是数量，`$1` 是第一项，`-s` 检查非空。Bash 默认无匹配时可能保留 `*.ipa` 字面量，`-s` 可挡住这种情况。`>&2` 输出到标准错误；`exit 1` 让 Jenkins 看见失败。
- `mv` 移动并命名，`cp` 复制，`open -R` 在 Finder 中定位文件。Finder 失败不应把已经成功的打包改判为失败。`bash -x` 会真实执行并打印展开参数，涉及凭据时不要启用或公开日志。

通过标准：先看到归档成功，再看到导出成功，最后存在一个带时间戳的 IPA 和一个固定的 `dist/PetiteCamera.ipa`。如果第一步就失败，先在 Xcode 排除工程、SDK 或签名问题，不要同时引入 Jenkins。

<a id="s5"></a>
## 5. 建立独立的 Ruby 环境

### 5.1 先检查，不要覆盖系统 Ruby

```bash
which -a ruby
ruby -v
which gem
gem env home
which bundle
bundle -v
which fastlane
```

本机最初为 `/usr/bin/ruby` 2.6.10、Bundler 1.17.2，另有 `/opt/homebrew/bin/fastlane`。这不矛盾：Homebrew 的 Fastlane 可以使用自己的 Ruby，而命令行的 `ruby` 还是系统版本。不要为了修复该差异删除系统 Ruby 或使用 `sudo gem install fastlane`。

### 5.2 安装版本管理器

```bash
brew install rbenv ruby-build
rbenv init
```

按 `rbenv init` 输出完成 Zsh 配置，不要重复写初始化代码。关闭并重开终端，或单独执行 `exec zsh -l`。`.zshrc` 通常供交互式 Zsh 加载，`.zprofile` 供登录式 Zsh 加载；后台 Jenkins 不一定读取它们。

```bash
cd ~/Desktop/PeitiCamera
rbenv --version
ruby-build --version
rbenv install -l
rbenv versions
```

只有 `system` 表示还没安装独立 Ruby。`-l` 只列推荐版本，查旧补丁可用 `rbenv install -L`。rbenv 负责选择，ruby-build 负责下载编译。已有本仓库时执行：

```bash
rbenv install -s "$(cat .ruby-version)"
rbenv rehash
rbenv version
which ruby
rbenv which ruby
ruby -v
gem env home
bundle -v
```

新项目没有 `.ruby-version` 时，先 `rbenv install -s 3.4.13`，然后在根目录 `rbenv local 3.4.13` 生成文件。如果安装器还没有这个版本定义，先核对版本和更新 `ruby-build`；不要为绕过错误默默改掉已有项目的锁定版本。编译失败时用 `rbenv install -v 3.4.13` 看第一个实际错误。

`which ruby` 应优先指向 `~/.rbenv/shims/ruby`，`rbenv which ruby` 应指向 `~/.rbenv/versions/3.4.13/bin/ruby`。前者是代理，后者是真正的解释器。Gem Home 中出现 `3.4.0` 是 API 目录名，不意味着装错补丁版本。版本优先级通常为 `RBENV_VERSION`（含 `rbenv shell`）高于最近的 `.ruby-version`，再高于 `rbenv global`。不要用全局版本强行覆盖所有项目。

<a id="s6"></a>
## 6. 用 Bundler 安装 Fastlane

### 6.1 创建或复用依赖文件

已有 [Gemfile](Gemfile) 和 [Gemfile.lock](Gemfile.lock) 的项目直接跳到安装步骤。新项目只执行一次 `bundle init`，然后编辑根目录的 `Gemfile`：

```ruby
source "https://rubygems.org"
ruby file: ".ruby-version"
gem "fastlane", "~> 2.232.2"
```

`Gemfile` 类似 CocoaPods 的 `Podfile`，声明需要什么；`Gemfile.lock` 类似 `Podfile.lock`，记录实际解析的直接和间接依赖。`~> 2.232.2` 表示至少 2.232.2、低于 2.233.0，不会自动升到 2.243.0。想升级要有意识地改约束、更新和验证，不要靠删除锁文件碰运气。

保存后确认 `cat Gemfile` 真能看到 `gem "fastlane"`。编辑器标签页上的内容不一定已经写入磁盘。可在编辑器设置中打开 Files: Auto Save，选 `afterDelay`，延迟 500 毫秒。`bundle init` 生成的默认模板只有源和注释，空模板也会使 `bundle check` 返回成功。

### 6.2 安装、验证

```bash
bundle install
bundle check
bundle info fastlane --path
bundle exec fastlane --version
bundle info xcodeproj
```

本项目期望 Fastlane 2.232.2、Xcodeproj 1.28.1。`bundle info` 看项目实际 Gem，`which fastlane` 只看 PATH 入口。即使系统另有同名工具，后续统一用 `bundle exec fastlane ...`。若当前 Ruby 缺少锁文件末尾 `BUNDLED WITH` 对应的 Bundler，本例可在确认 `ruby -v` 正确后运行 `gem install bundler -v 2.6.9` 和 `rbenv rehash`。

- `bundle install`：按锁文件安装，首次没有锁文件时会创建；`bundle check`：只检查声明的依赖是否满足。
- `bundle exec`：在依赖环境内启动命令；`bundle update` 是主动升级，不是每日构建步骤。
- `Resolving dependencies...` 是计算版本组合，首次可能较慢。长时间没进展时用 Control+C 停掉当前任务，再运行 `bundle install --verbose`。网络超时可尝试 `BUNDLE_TIMEOUT=30 BUNDLE_RETRY=3 bundle install --verbose`。不要关闭 TLS 校验，不要将带有凭据的日志公开。

<a id="s7"></a>
## 7. 从第一个 Lane 到完整 Fastfile

### 7.1 先做不打包的实验

已有仓库直接查看 [fastlane/Fastfile](fastlane/Fastfile) 并运行下面三条命令。新项目先 `mkdir -p fastlane`，创建 `fastlane/Fastfile`（没有扩展名），填入下一节示例后再运行。无需 `fastlane init`，手动签名且资源齐备时本次不需要在初始化向导登录 Apple。

```bash
bundle exec fastlane lanes
bundle exec fastlane ios hello
bundle exec fastlane ios project_info
```

预期能列出 Lane、打印成功消息、Git 短提交号和时间。`git branch --show-current` 在 Jenkins 的 detached HEAD 下可能为空，Commit 仍有效。命令中的 `ios` 选择平台，`adhoc_gym` 是自定义任务名。运行 `bundle exec fastlane action build_app` 查看当前版本参数。

### 7.2 完整参考实现

下面是复现用的精简版，含 `TARGET_BRANCH` 日志和显式 CI 判断；已有项目使用原文件即可，不要重复定义同名 Lane。它不依赖早期的 Shell 文件。

```ruby
require "fileutils"

default_platform(:ios)

platform :ios do
  desc "验证 Fastlane 能否执行"
  lane :hello do
    UI.message("Hello Fastlane")
    UI.success("Fastlane 运行成功")
  end

  desc "查看当前源代码版本"
  lane :project_info do
    branch = ENV["TARGET_BRANCH"].to_s
    branch = sh("git branch --show-current").strip if branch.empty?
    commit = sh("git rev-parse --short HEAD").strip
    UI.message("分支：#{branch.empty? ? 'detached' : branch}")
    UI.message("提交：#{commit}")
    UI.message("时间：#{Time.now.strftime('%Y%m%d-%H%M%S')}")
  end

  desc "使用 build_app 构建 Ad Hoc IPA"
  lane :adhoc_gym do
    root = sh("git rev-parse --show-toplevel").strip
    workspace = File.join(root, "PetiteCamera/PetiteCamera.xcodeproj/project.xcworkspace")
    plist = File.join(root, "ci/ExportOptions.plist")
    output = ENV["IPA_OUTPUT_DIR"].to_s
    output = "~/IPA/PetiteCamera" if output.empty?
    output = File.expand_path(output, root)
    FileUtils.mkdir_p(output)

    commit = sh("git rev-parse --short HEAD").strip
    number = ENV["BUILD_NUMBER"].to_s
    number = "local" if number.empty?
    timestamp = Time.now.strftime("%Y%m%d-%H%M%S")
    name = "PetiteCamera-#{number}-#{commit}-#{timestamp}.ipa"
    UI.header("构建 #{name}")

    ipa = build_app(
      workspace: workspace,
      scheme: "PetiteCamera",
      configuration: "Release",
      destination: "generic/platform=iOS",
      output_directory: output,
      output_name: name,
      export_method: "ad-hoc",
      export_options: plist,
      export_team_id: "8G45UN9BQV",
      skip_profile_detection: true,
      xcargs: [
        "CODE_SIGN_STYLE=Manual",
        "DEVELOPMENT_TEAM=8G45UN9BQV",
        "PRODUCT_BUNDLE_IDENTIFIER=com.adhoc.dev",
        "CODE_SIGN_IDENTITY='iPhone Distribution'",
        "PROVISIONING_PROFILE_SPECIFIER=desc-adhoc"
      ].join(" ")
    )

    unless ipa && File.file?(ipa) && File.size?(ipa)
      UI.user_error!("没有生成非空 IPA")
    end
    dist = File.join(root, "dist")
    FileUtils.mkdir_p(dist)
    FileUtils.cp(ipa, File.join(dist, "PetiteCamera.ipa"))
    UI.success("IPA：#{ipa}，大小：#{(File.size(ipa) / 1024.0 / 1024.0).round(2)} MiB")
    jenkins = %w[JENKINS_URL JENKINS_HOME BUILD_URL].any? { |key| !ENV[key].to_s.empty? }
    unless jenkins || system("open", "-R", ipa)
      UI.important("IPA 已保存，请手动打开输出目录")
    end
    ipa
  end
end
```

### 7.3 读懂 Ruby 和 Fastlane

- `require "fileutils"` 加载文件工具。`platform :ios do ... end` 后面是 Ruby Block，类似 Swift 闭包。`:ios` 是 Symbol（符号），常作为名字；`"ios"` 是 String（字符串），两者类型不同。`desc` 描述任务，`lane` 注册任务，定义不等于立即执行。
- `build_app(scheme: "PetiteCamera", ...)` 中 `scheme:` 是命名参数写法。Ruby Hash 示例 `config = { scheme: "PetiteCamera" }`，通过 `config[:scheme]` 读取。`[...]` 是数组，`.join(" ")` 用空格拼成构建参数字符串。签名身份内有空格，拼字符串时保留其单引号。
- `ENV["BUILD_NUMBER"]` 读取环境变量，缺失时返回 `nil`；`.to_s` 转为空字符串，`.empty?` 检查空；`number = "local" if number.empty?` 是后置条件。Ruby 的 `||=` 只在旧值为 `nil` 或 `false` 时赋值，**空字符串也是真值**。
- `sh(...).strip` 执行外部命令并清理返回值首尾空白。`Time.now.strftime` 格式化时间。双引号里的 `#{commit}` 是字符串插值。不要把本地未提交的更改误认为已包含在 Commit 中。
- `File.join` 拼路径，`File.expand_path` 展开 `~` 和相对路径。Fastfile 和 Action 处理相对路径的起点可能不同，用仓库绝对路径可避免歧义。`FileUtils.mkdir_p` 创建目录，`cp` 复制，`mv` 移动。
- `UI.message` 输出普通日志，`UI.success` 输出成功，`UI.important` 提醒，`UI.error` 只记错误，`UI.user_error!` 抛出异常使任务失败。`unless` 表示条件不成立时执行。`system` 返回是否运行成功，适合 Finder 这类非关键操作。
- `build_app` 在正常导出时返回 IPA 路径。`File.size?` 检查非空，不是验签。除以 `1024.0` 两次避免整数截断，单位为 MiB。Lane 末尾的 `ipa` 可供其他 Lane 调用时取返回值。
- `BUILD_NUMBER` 是 Jenkins 任务的序号，不是 App 的 `CFBundleVersion`。这里不改应用版本，若未来上传 TestFlight 需要另行管理构建号。

### 7.4 为什么用了 Workspace 和两个导出名称

这是本项目最重要的两次兼容性排查。

**第一次：`project.pbxproj doesn't exist`。** `PetiteCamera.xcodeproj` 是目录包，里面实际为 `project.xcproj`。直接用 `project:` 时，Gym 的 `detect_configuration` 调用了 Xcodeproj 1.28.1 的 `Project.open`，它查找传统的 `project.pbxproj`，在真正 Archive 之前就失败了。`skip_profile_detection` 只跳过自动推断签名映射，不会关闭所有工程解析。不要改名、复制或创建空的 `project.pbxproj`。

本机 Fastlane 2.232.2 在 Workspace 配置检测路径中允许忽略部分无法读取的工程配置。先确认 `xcodebuild -list -workspace ...` 能列出 Scheme，再传 `workspace:`，不同时传 `project:`。本项目用工程自带 `project.xcworkspace` 实测 Archive 成功。这不是所有工程的通用修复；若目标工程不支持该入口，用 Xcode 创建独立 Workspace，引用现有工程并共享 Scheme，再验证。

**第二次：`Archive Succeeded` 后报 `Unsupported export_method 'release-testing'`。** 原生 Xcode 能读 plist 中的 `release-testing`。但这个 Gym 版本会把它读回 `export_method` 并按旧列表校验。仅省略 `export_method` 仍会失败。显式传入 `export_method: "ad-hoc"` 后，Gym 使用该值生成实际导出配置，原始 plist 不变。本机 Xcode 接受该旧名称并成功导出。不同 Xcode 版本需重新验证，不应把 `release-testing` 直接填进这个版本的 `export_method`。

### 7.5 三种打包方法的取舍

最初的 Bash 脚本用 `trap` 清理临时文件；中间版本在 Ruby 的 `Dir.mktmpdir` Block 内用 `sh("xcodebuild", "archive", ...)` 和 `sh("xcodebuild", "-exportArchive", ...)` 直接执行官方工具，`Dir.glob` 找 IPA，`FileUtils.mv` 改名；最终由 `build_app` 管理两次构建命令。**Fastlane 的 `sh` 不是文件 `build-ipa.sh`**。最终 Lane 只用 `sh` 取 Git 信息，归档导出交给官方 Action。切换为 `gym` 别名不会绕过同一套解析逻辑。

<a id="s8"></a>
## 8. 本地验收和提交前检查

### 8.1 正常构建和模拟 Jenkins

```bash
ruby -c fastlane/Fastfile
bundle exec fastlane lanes
bundle exec fastlane ios adhoc_gym
ls -lh dist/PetiteCamera.ipa
open ~/IPA/PetiteCamera
```

`Syntax OK` 只说明 Ruby 语法正确。真正成功要看到 `fastlane.tools finished successfully`，并核对本次新文件。历史文件名类似 `PetiteCamera-local-fa88cdd-20261219-153000.ipa`，本地应在 Finder 选中它。`dist/PetiteCamera.ipa` 是固定名称副本，下一次构建会覆盖。

```bash
BUILD_NUMBER=100 JENKINS_URL=http://localhost:8080 bundle exec fastlane ios adhoc_gym
```

模拟运行应有 `-100-`，不打开 Finder，且更新 `dist`。这只是给本次命令设置环境变量，不能证明后台服务有私钥权限。切换输出目录可在命令前设置 `IPA_OUTPUT_DIR="$HOME/Desktop/IPA"`。排错加 `--verbose`，注意日志脱敏。

### 8.2 确认 Jenkins 真能拿到所有文件

Jenkins 使用 GitHub 的提交，不读取桌面上的开发副本。检查 `.gitignore`，通常忽略 `*.ipa`、`*.dSYM*`、`DerivedData/`、`xcuserdata/`、`fastlane/report.xml`、`.bundle/` 和 `vendor/bundle/`；不要忽略实际配置。`fastlane/README.md` 可能由 Fastlane 自动生成，不是程序入口。

```bash
git status -sb
git ls-files .ruby-version Gemfile Gemfile.lock fastlane/Fastfile ci/ExportOptions.plist Jenkinsfile
git ls-files PetiteCamera/PetiteCamera.xcodeproj/project.xcproj PetiteCamera/PetiteCamera.xcodeproj/project.xcworkspace/contents.xcworkspacedata
git check-ignore -v Gemfile Gemfile.lock fastlane/Fastfile
```

`git check-ignore` 无匹配时可能没有输出并返回 1，不一定是错误。本例首次失败时 `git status` 显示干净，实际 `~/.gitignore_global` 忽略了 `Gemfile`、`Gemfile.lock`、`Fastfile`。只有确定文件无敏感信息且被错误忽略，才执行：

```bash
git add -f Gemfile Gemfile.lock fastlane/Fastfile
```

不要用 `git add -f .`。已跟踪文件通常后续无需 `-f`。对于新搭建的仓库，完成第 10 章 Jenkinsfile 后，按第 10 章统一提交。

<a id="s9"></a>
## 9. 安装 Jenkins，验证后台运行环境

### 9.1 启动和解锁

本例在开发 Mac 上通过 Homebrew 以普通用户启动服务。若已有可用的 Jenkins，先查看状态，不要重复初始化，也不要混用 `sudo brew services`。

```bash
brew install jenkins-lts
brew services start jenkins-lts
brew services list
```

Homebrew 通常会处理 Java 依赖。若服务启动失败，先用 `brew info jenkins-lts` 和 `brew services info jenkins-lts` 检查运行要求、日志路径、端口冲突；按已安装的 Jenkins LTS 选择兼容 Java，不需要学习 Java 才能写 Pipeline。

打开 [http://localhost:8080](http://localhost:8080)。首次出现 Unlock Jenkins 时，读取页面提示的初始密码文件。用户级安装的常见位置为 `~/.jenkins/secrets/initialAdminPassword`。仅在本机填写，不要截图分享或放进代码。选择安装推荐插件，创建自己的管理员用户。进入 Manage Jenkins → Plugins，确认 Git、Pipeline、Pipeline: Declarative、Credentials 已可用。Git Parameter 插件到第 12 章才需要。

学习阶段沿用 `built-in`，即 Controller 自己执行构建。团队环境建议使用隔离的 macOS Agent，给其设置 `mac` 标签，正式任务只运行在该受信任的节点上，避免在 Controller 上执行任意仓库代码。`built-in || mac` 代表任意满足条件的节点，不保证总是同一台 Mac。

### 9.2 用独立 Job 找出本地终端和后台服务的区别

Jenkins 首页 → New Item → 名称 `PeitiCamera-Environment-Test` → **Pipeline** → OK。Definition 选择 **Pipeline script**，把下面代码放入 Script，保存后点击 Build Now。点左侧构建编号 → Console Output。

```groovy
pipeline {
    agent { label 'built-in || mac' }
    stages {
        stage('Inspect') {
            steps {
                sh '''
                    whoami
                    pwd
                    uname -m
                    echo "HOME=$HOME"
                    echo "PATH=$PATH"
                    echo "JOB_NAME=$JOB_NAME BUILD_NUMBER=$BUILD_NUMBER"
                    echo "WORKSPACE=$WORKSPACE NODE_NAME=$NODE_NAME"
                    echo "JENKINS_URL=$JENKINS_URL BUILD_URL=$BUILD_URL"
                    command -v rbenv || true
                    command -v ruby || true
                    ruby -v || true
                    bundle -v || true
                    command -v fastlane || true
                    xcode-select -p
                    xcodebuild -version
                    git --version
                '''
            }
        }
    }
}
```

首次日志中网页登录人是 `admin`，系统执行人是 `shengyang`，节点是 `built-in`，工作目录是 `~/.jenkins/workspace/PeitiCamera-Environment-Test`。三者职责不同。PATH 只有 `/usr/bin:/bin:/usr/sbin:/sbin`，于是找不到 rbenv，Ruby 是 2.6.10、Bundler 是 1.17.2。`|| true` 只为了收齐诊断信息，所以即使 `Finished: SUCCESS` 也要读每条输出。不要用 `env` 粗暴打印全部变量，其中可能有敏感信息。

### 9.3 第二次环境验证

在同一测试 Job 的 Configure 中替换整段 Pipeline。这里没有检出仓库，所以临时指定 `RBENV_VERSION`；把下面版本与实际项目对齐。若使用 Intel Mac，替换 Homebrew 前缀。

```groovy
pipeline {
    agent { label 'built-in || mac' }
    environment {
        RBENV_ROOT = "${env.HOME}/.rbenv"
        RBENV_VERSION = '3.4.13'
        PATH = "${env.HOME}/.rbenv/shims:/opt/homebrew/bin:/opt/homebrew/sbin:${env.PATH}"
        LANG = 'en_US.UTF-8'
        LC_ALL = 'en_US.UTF-8'
    }
    stages {
        stage('Verify tools') {
            steps {
                sh '''
                    set -eu
                    whoami
                    rbenv --version
                    rbenv version
                    rbenv which ruby
                    ruby -v
                    ruby -e 'abort "Ruby version mismatch" unless RUBY_VERSION == ENV.fetch("RBENV_VERSION")'
                    gem env home
                    bundle -v
                    xcodebuild -version
                    git --version
                '''
            }
        }
    }
}
```

预期 Ruby 来自构建用户的 `.rbenv/versions/3.4.13`，Bundler 为 2.6.9。若同用户已安装 Fastlane，可在测试脚本末尾加 `rbenv exec fastlane --version`。测试 Job 根目录没有 Gemfile，不能用这里的 `bundle exec` 验证项目依赖。独立 Agent 必须为执行用户另外安装指定 Ruby，并按团队流程准备签名资源。

**为什么不只在一个 `sh` 里 export？** 不同 `sh` 通常是不同进程。上一个步骤修改的 PATH 不会自动传给下一个。流水线顶层 `environment` 对所有 Stage 生效；Groovy 的 `${env.HOME}` 在 Groovy 层取值，三单引号里的 `$HOME` 留给 Shell 展开。`LANG` 和 `LC_ALL` 确保中文日志和 Ruby 使用 UTF-8。

<a id="s10"></a>
## 10. 让 main 更新自动触发 Fastlane

### 10.1 正式 Jenkinsfile

已有项目优先直接使用 [根目录 Jenkinsfile](Jenkinsfile)。下面是功能等价的教学版，增加了明确的文件检查和 `main` 日志。**第 12 章是在此基础上增加参数、替换第一阶段，不是创建第二份 Jenkinsfile。**

```groovy
pipeline {
    agent { label 'built-in || mac' }
    options {
        disableConcurrentBuilds()
        skipDefaultCheckout()
        buildDiscarder(logRotator(numToKeepStr: '30'))
        timeout(time: 60, unit: 'MINUTES')
    }
    environment {
        RBENV_ROOT = "${env.HOME}/.rbenv"
        PATH = "${env.HOME}/.rbenv/shims:/opt/homebrew/bin:/opt/homebrew/sbin:${env.PATH}"
        LANG = 'en_US.UTF-8'
        LC_ALL = 'en_US.UTF-8'
        BUNDLE_FROZEN = 'true'
        FASTLANE_SKIP_UPDATE_CHECK = '1'
        IPA_OUTPUT_DIR = "${env.HOME}/IPA/PetiteCamera"
    }
    triggers { pollSCM('* * * * *') }
    stages {
        stage('Checkout main') {
            steps {
                checkout scm
                sh '''
                    set -eu
                    main_commit=$(git rev-parse --verify 'origin/main^{commit}')
                    test "$(git rev-parse HEAD)" = "$main_commit"
                    git log -1 --oneline
                '''
            }
        }
        stage('Check Environment') {
            steps {
                sh '''
                    set -eu
                    whoami
                    pwd
                    for f in .ruby-version Gemfile Gemfile.lock fastlane/Fastfile ci/ExportOptions.plist PetiteCamera/PetiteCamera.xcodeproj/project.xcworkspace/contents.xcworkspacedata; do
                        test -s "$f" || { echo "缺少文件：$f" >&2; exit 1; }
                    done
                    rbenv version
                    ruby -v
                    rbenv which ruby
                    ruby -e 'abort "Ruby version mismatch" unless RUBY_VERSION == File.read(".ruby-version").strip'
                    bundle -v
                    xcode-select -p
                    xcodebuild -version
                '''
            }
        }
        stage('Install Dependencies') {
            steps {
                sh '''
                    set -eu
                    bundle check || bundle install --retry 3
                    bundle exec fastlane --version
                '''
            }
        }
        stage('Build IPA') {
            steps {
                sh '''
                    set -eu
                    rm -f dist/PetiteCamera.ipa
                    bundle exec fastlane ios adhoc_gym
                    test -s dist/PetiteCamera.ipa
                '''
            }
        }
        stage('Archive IPA') {
            steps {
                archiveArtifacts artifacts: 'dist/PetiteCamera.ipa', fingerprint: true
                echo "IPA 下载地址：${env.BUILD_URL}artifact/dist/PetiteCamera.ipa"
            }
        }
    }
    post {
        success { echo "构建成功：${env.JOB_NAME} #${env.BUILD_NUMBER}" }
        failure { echo "构建失败：${env.BUILD_URL}console" }
        aborted { echo '取消或超时' }
        always { echo '本次构建结束' }
    }
}
```

### 10.2 分段理解流水线

1. `agent` 分配节点；`disableConcurrentBuilds()` 阻止**同一个 Job** 并发操作相同产物，并不阻止其他 Job 同时使用这台 Mac。`skipDefaultCheckout()` 关闭隐式检出，否则会与显式 `checkout scm` 重复。
2. `buildDiscarder` 限制 Jenkins 历史记录，`timeout` 限制运行时间。它们不会清理 `$HOME/IPA` 和 Xcode Archives。`post` 根据成功、失败、取消等状态执行收尾；`always` 无论结果都会执行。
3. 正式 Job 不再固定 `RBENV_VERSION`。检出完成后让 rbenv 从仓库 `.ruby-version` 选版本。`BUNDLE_FROZEN=true` 禁止 CI 擅自更新锁文件，本地变更依赖后要同时提交 Gemfile 和锁文件。`FASTLANE_SKIP_UPDATE_CHECK` 关闭每次更新提示。
4. `pollSCM('* * * * *')` 每分钟检查 SCM 是否有变化，不是每分钟都打包。几次连续提交可能合并为一次构建。`cron` 是按时直接执行，Webhook 是由 GitHub 主动通知。家用 Mac 仅在局域网内时，轮询不要求公网访问 Jenkins；不要为了 Webhook 直接把管理端口暴露到互联网。
5. `checkout scm` 使用网页配置的仓库、分支和凭据。`git rev-parse HEAD` 输出本次检出的提交；与 `origin/main` 对比是保护性检查，不是用来配置轮询分支的。
6. `bundle check || bundle install --retry 3` 缺依赖才安装；前后都失败则 Stage 失败。`sh` 默认把非零退出码交给 Jenkins；不要在真正打包后加 `|| true`。先删固定副本再要求非空，是为了避免下载到上次遗留的 IPA。
7. `archiveArtifacts` 的路径相对于 `$WORKSPACE`，所以 Fastfile 将历史文件再复制到 `dist`。`fingerprint` 用于追溯，不是苹果验签。`${env.BUILD_URL}` 含本次构建的编号，不要手写固定构建号。

### 10.3 保存并提交

先保证已有 Git 仓库、远程 `origin` 和正确的 `main`。若是自己的新项目，先通过团队允许的方式把完整 Xcode 项目纳入版本控制并推送；以下命令仅添加自动化配置，不会帮你补交缺失的 Swift、资源和工程文件。

```bash
git status -sb
git add .ruby-version Gemfile Gemfile.lock fastlane/Fastfile ci/ExportOptions.plist Jenkinsfile
git add PetiteCamera/PetiteCamera.xcodeproj/project.xcworkspace/contents.xcworkspacedata
git diff --cached --stat
git diff --cached --check
```

检查暂存区，不得包含证书私钥、个人凭据、打包结果或无关改动。若有忽略问题见第 8 章；没有变更不用创建空提交。确认在 `main` 且允许直接提交时：

```bash
git commit -m "ci: build Ad Hoc IPA with Fastlane on Jenkins"
git push origin main
git ls-tree -r --name-only HEAD -- .ruby-version Gemfile Gemfile.lock fastlane/Fastfile ci/ExportOptions.plist Jenkinsfile
```

受保护分支走团队评审合并，不要强推。`git ls-tree ... HEAD` 只查本地提交，还要到远程仓库确认；Jenkins 日志中的 `Checking out Revision` 才说明本次实际获取的提交。

### 10.4 在 Jenkins 创建正式任务

1. 首页 → New Item → `PetiteCamera-AutoBuild-Build-App` → **Pipeline** → OK。旧任务可直接 Configure，避免两个任务监听同一分支。
2. Definition 选择 **Pipeline script from SCM**，SCM 选择 **Git**。与测试 Job 的网页内联脚本不同，此处 Jenkinsfile 由 Git 管理。
3. Repository URL 使用 `https://github.com/shengyang-xie/PeitiCamera.git` 或自己的仓库。公开仓库可不选凭据；私有仓库在 Jenkins Credentials 中配置只读仓库权限并在 SCM 选择它。HTTPS 使用兼容 Git 插件的用户和 Token 凭据，SSH 使用对应私钥凭据及可信主机校验。不要将 Token 写入 URL、Jenkinsfile 或日志。
4. Branch Specifier 填 `*/main`，Script Path 填 `Jenkinsfile`，大小写必须一致。若后续要选分支，在 Git 高级配置确认远程名称为 `origin`，Refspec 可取所有分支 `+refs/heads/*:refs/remotes/origin/*`。**获取分支范围和自动触发关注的分支是两回事。**
5. 保存，点一次 **Build Now** 让 Jenkins 加载并注册 Jenkinsfile 的轮询规则。无需再启用网页的 Build periodically。若长时间排队，先看节点是否在线、标签是否匹配、Executor 是否可用。
6. 进入构建编号 → Console Output。依次确认 Commit、Ruby 的 `set by .../.ruby-version`、Bundler、`Driving the lane 'ios adhoc_gym'`、`Archive Succeeded`、IPA 路径、`Archiving artifacts` 和 `Finished: SUCCESS`。首次遇到钥匙串错误，检查真正运行服务的系统用户、登录钥匙串状态和签名私钥权限；不要把密码硬编码进脚本。
7. 向 `main` 合并一次已审核的小修改，**这次不要点 Build Now**。检查新构建是否显示 `Started by an SCM change`，Commit 是否对应最新提交。如无触发，查看任务的 Polling Log、分支匹配、凭据和调度配置，确认 Mac 未睡眠。

早期我们曾让 Jenkins 执行 `sh 'bash ci/build-ipa.sh'`。最终版本改用 `bundle exec fastlane ios adhoc_gym`。没有该 Bash 文件的当前仓库不要再切回旧命令。

<a id="s11"></a>
## 11. 归档、下载和固定局域网地址

先登录 Jenkins，点一次成功的构建，在 Artifacts 中找 `dist/PetiteCamera.ipa`。先点击页面链接，再检查日志打印的绝对 URL。可用的路径结构为：

```text
http://<构建机地址>:8080/job/<任务名称>/<编号>/artifact/dist/PetiteCamera.ipa
```

如果任务放在文件夹中，URL 会包含更多 `/job/` 层级，以当前 `BUILD_URL` 为准。请勿给匿名用户开放整个 Jenkins。

### 11.1 下载失败先区分哪一层

- 在 Jenkins 所在 Mac 上打开 [localhost 首页](http://localhost:8080/)；能够登录并从对应构建下载，说明文件归档和本地服务基本正常。另一台设备上的 `localhost` 指向它自己。
- `ERR_CONNECTION_REFUSED` 是浏览器尚未建立连接，先确认目标 IP、端口和服务状态；不是 Fastlane 导出错误。`401/403` 先检查登录和读取权限；`404` 检查任务、构建编号、路径、文件名大小写和历史保留策略。
- 本例第 3 次构建的绝对链接用了旧 IP `192.168.0.100`，实际 Mac 已变成 `192.168.0.102`。替换地址后局域网下载成功，不需要重新打包。

在构建 Mac 上查看本机信息：

```bash
brew services list
lsof -nP -iTCP:8080 -sTCP:LISTEN
networksetup -listallhardwareports
ipconfig getifaddr en0
ipconfig getoption en0 router
```

`en0` 只是本机示例，实际接口先看 Wi-Fi / Ethernet 对应的 Device。若只监听 `127.0.0.1`，修改网页 Jenkins URL 并不会开放外部访问；检查 Homebrew 服务的启动参数，按组织网络策略使用受控入口。显示 IPv6 `*:8080` 也要通过实际 IPv4 访问确认。只在可信局域网验证，团队部署建议 HTTPS、权限控制和独立构建节点，不要直接暴露公网 8080。

### 11.2 稳定访问地址

1. 在 macOS 系统设置 → Wi-Fi → 当前网络详情中查看当前 Wi-Fi 地址。私有 Wi-Fi 地址可选择“固定”而非“轮换”。以路由器识别的实际 MAC 为准，换以太网适配器会不同。
2. 登录自己有管理权限的路由器，在 LAN / DHCP 服务器里找“地址保留 / 静态租约”。选择这台 Mac，给它分配路由器允许的未冲突地址，例如 `192.168.0.102`。没有权限则交给网络管理员，不要随意抢占动态地址。
3. Mac 的 IPv4 继续使用 DHCP，续租或重新连接后确认地址。从另一台同网设备验证访问。访客 Wi-Fi 的客户端隔离和防火墙也可能阻止访问。
4. Manage Jenkins → System → Jenkins Location → Jenkins URL 填 `http://192.168.0.102:8080/` 或团队正式域名，保留末尾 `/`。新构建的 URL 会更新，旧日志文字不会自动改写。
5. 保留只对该局域网有效。换到公司或热点时不能强求相同地址；需要跨网访问应使用团队批准的 VPN 和稳定名称。Mac 关机、休眠或用户级服务未启动时仍无法构建。重启机器后验证服务是否随登录恢复。

**能下载不等于手机能直接安装。** Ad Hoc 设备必须在 Profile 内，还需按 Apple 支持的方式安装，如受管分发、Apple Configurator 或合规的 HTTPS OTA 流程。普通 Jenkins 产物链接不是 iOS OTA 安装入口。上传 TestFlight 要改用 App Store Connect 分发构建，不能直接把这个 Ad Hoc 包当作 TestFlight 包。

<a id="s12"></a>
## 12. 扩展：手动选分支，自动只打 main

**状态：以下为教学改造，当前仓库尚未启用。** 先在独立的测试 Job 或测试仓库验证。复制 Job 后不要让两份流水线长期同时轮询；测试结束停用多余任务。保留已验证的 `main` 版本以便回退。

### 12.1 区分两个分支

网页 SCM 的 `*/main` 决定从哪里读 Jenkinsfile、轮询哪条分支。网页参数 `GIT_BRANCH_NAME` 决定这次打包哪条分支的应用。只增加下拉框而不改变检出逻辑，仍然会打 `main`。反过来，直接把 SCM 中 `*/main` 改成 `**`，会改变自动轮询范围，也可能让流水线定义来自不希望的分支。

使用单任务方案时，先 `checkout scm` 固定以 `main` 为基准，再在同一个 Workspace 切换到已检出远程引用的具体 Commit。在 Jenkins Git 插件中记录的 SCM 变更集可能仍归属 `main`，所以要单独记录实际打包分支和完整 SHA。手动选分支只改变打包源码，不会把该分支的 Jenkinsfile 重新加载成当前流水线。

**重要：签名构建只能允许可信分支。** 被选中的 Fastfile、Gemfile、Xcode Run Script 和依赖都能在构建节点执行。只从 `main` 加载 Jenkinsfile 不等于其他分支的代码可信。以下示例仅允许有写入保护、经过团队认可的 `main` 和 `develop`；若没有可信的 `develop`，先不要在有签名私钥的机器上构建它。只授予可信人员构建和配置权限，不在此任务构建外部贡献者提供的任意分支。

### 12.2 安装插件，准备测试分支

Manage Jenkins → Plugins → Available plugins，搜索并安装 [Git Parameter](https://plugins.jenkins.io/git-parameter/)。使用与当前 Jenkins 兼容且已修复已知问题的版本，不关闭插件的参数校验。按提示在没有任务运行时重启。若出现 `Invalid parameter type gitParameter`，先检查插件是否启用，使用 Pipeline Syntax / Declarative Directive Generator 核对当前版本生成的写法。

第一次实验可从已成功构建的最新 `main` 创建 `develop`。已有同名分支不要重复创建，先确认自动化文件齐全。没有该分支且工作区干净时：

```bash
git switch main
git pull --ff-only origin main
git switch -c develop
git push -u origin develop
```

此时两个分支可能指向同一提交。请在 `develop` 做一处可识别、可审核的小改动，例如修改测试页上的版本标识，提交并推送到 `develop`，记录 `git rev-parse HEAD`。再 `git switch main`。**若两个 SHA 相同，仅看构建成功不能证明选对了代码。**

在正式任务的 Git 配置确认 Branch Specifier 仍为 `*/main`，远程 `origin`，Refspec 为 `+refs/heads/*:refs/remotes/origin/*`。启用 Git 的 Prune stale remote-tracking branches，避免读取远程已删除的旧引用；如果采用每次清空 Workspace 的方案则不依赖历史引用。私有仓库继续复用配置好的 SCM 凭据。

### 12.3 第一处修改：增加参数

在 `pipeline` 内 `agent` 后、`options` 前插入下面一段。**整个文件只保留一个 `parameters` 块。**

```groovy
parameters {
    gitParameter(
        name: 'GIT_BRANCH_NAME',
        type: 'PT_BRANCH',
        branchFilter: 'origin/(main|develop)',
        defaultValue: 'main',
        selectedValue: 'DEFAULT',
        sortMode: 'ASCENDING_SMART',
        quickFilterEnabled: true,
        description: '手动选择可信的打包分支；自动构建使用 main'
    )
}
```

- `name` 对应 `params.GIT_BRANCH_NAME`；`PT_BRANCH` 列远程分支，`PT_TAG` 用于 Tag，`PT_BRANCH_TAG` 可列两者。本例只处理分支，不要仅改参数类型就拿 Tag 当分支检出。
- `branchFilter` 是正则，`origin/` 后的捕获组返回短名称。`origin/(.*)` 可以展示所有远程分支，但不应直接用于持有分发证书的共享任务。新增可信分支时，下拉框过滤和下一节执行时的允许列表必须一起调整。
- `defaultValue` 和 `selectedValue` 设置默认项，`quickFilterEnabled` 让长列表可搜索。动态列表依赖任务已配置 Git SCM 和有效凭据。若只显示 `main`，先查插件取分支失败信息及远程是否已有 `develop`。

不需要插件时，可用下面**替代**上面整个块，以后每次新增可选分支要手动改列表：

```groovy
parameters {
    choice(name: 'GIT_BRANCH_NAME', choices: ['main', 'develop'], description: '选择打包分支')
}
```

### 12.4 第二处修改：完整替换原来的 Checkout main 阶段

只替换 `stage('Checkout main') { ... }`，不是追加第二个 checkout。下面的 `deleteDir()` 会清空**当前任务的 Jenkins Workspace**，使上一次其他分支的未跟踪文件、旧 IPA 和旧分支引用不污染本次构建。仅在 Jenkins 独立工作目录中使用，先确认没有把自定义 Workspace 指向桌面开发目录、共享磁盘根目录或历史 IPA 目录。代价是每次重新克隆；大仓库可配置受控清理和 prune。

```groovy
stage('Checkout Branch') {
    steps {
        deleteDir()
        checkout scm
        script {
            def manual = !currentBuild.getBuildCauses('hudson.model.Cause$UserIdCause').isEmpty()
            def polled = !currentBuild.getBuildCauses('hudson.triggers.SCMTrigger$SCMTriggerCause').isEmpty()
            def selected = (manual && !polled) ? (params.GIT_BRANCH_NAME ?: 'main') : 'main'
            if (!['main', 'develop'].contains(selected)) {
                error("不允许构建分支：${selected}")
            }
            env.TARGET_BRANCH = selected
        }
        sh '''
            set -eu
            git check-ref-format "refs/heads/$TARGET_BRANCH"
            target_ref="refs/remotes/origin/$TARGET_BRANCH"
            git show-ref --verify --quiet "$target_ref" || {
                echo "找不到 $target_ref，请检查远程分支和 Git Refspec" >&2
                exit 1
            }
            target_commit=$(git rev-parse --verify "${target_ref}^{commit}")
            git switch --detach "$target_commit"
            test "$(git rev-parse HEAD)" = "$target_commit"
            echo "实际构建分支：$TARGET_BRANCH"
            echo "实际构建提交：$target_commit"
            git log -1 --oneline
        '''
        script {
            env.TARGET_COMMIT = sh(script: 'git rev-parse HEAD', returnStdout: true).trim()
            currentBuild.displayName = "#${env.BUILD_NUMBER} ${env.TARGET_BRANCH} ${env.TARGET_COMMIT.take(8)}"
        }
    }
}
```

**逐步读这段逻辑**：

1. `checkout scm` 先使用任务自带凭据拉取，保持 Jenkins 对 `main` 的轮询基准。不要再跑一个没有提供凭据的独立网络 `git fetch`。
2. `script` 允许写普通 Groovy 判断。`currentBuild.getBuildCauses` 用触发原因判断有没有用户操作和 SCM 轮询。这里仅允许明确的用户触发使用参数；轮询、未识别触发或首次缺参默认回 `main`。`?:` 是 Groovy 的默认值写法。触发器插件不同要核实实际 Cause；必要时临时输出 `echo "${currentBuild.getBuildCauses()}"`，注意脱敏。
3. 下拉框是用户界面，执行前仍检查允许列表。`env.TARGET_BRANCH` 会传给接下来的 Shell 和 Fastlane。`sh '''...'''` 不在 Groovy 字符串中直接拼接用户输入，Shell 对变量加双引号。
4. `git show-ref` 检查远程引用；`git switch --detach` 按本次获取的 SHA 检出，不覆盖本地开发分支。找不到目标必须失败，不能偷偷退回 `main` 并把包标成 `develop`。
5. `HEAD` 此时是实际打包提交；Git 插件设置的 `GIT_COMMIT` 可能仍指主分支。`TARGET_COMMIT` 和 Jenkins 显示名称记录真正打包的版本。后面的环境检查、`bundle install`、Fastlane 都在切换完成后执行。旧分支若缺少这些配置，需要先合入对应自动化改动。

### 12.5 可选：让文件名也显示分支

现有 Fastfile 不改也会打包已切换的源码。要区分各分支，在 `adhoc_gym` 中用下面内容替换生成 `ipa_name` 的那一行，保留已有 `git_commit`、`build_number`、`current_time`。如果使用第 7 章精简版，请把这三个变量名对应换成 `commit`、`number`、`timestamp`，并赋值给 `name`。

```ruby
branch = ENV["TARGET_BRANCH"].to_s
branch = sh("git branch --show-current").strip if branch.empty?
branch = "detached" if branch.empty?
safe_branch = branch.gsub(/[^A-Za-z0-9._-]/, "-")
ipa_name = "PetiteCamera-#{safe_branch}-#{build_number}-#{git_commit}-#{current_time}.ipa"
```

`feature/camera` 会变成 `feature-camera`，避免 `/` 被解释为目录。继续保留 Git SHA，因为不同分支名清理后可能同名。固定的 `dist/PetiteCamera.ipa` 不改，否则 Jenkins 归档路径也要改。若需要所有分支采用新命名，记得同步各分支的 Fastfile。

### 12.6 发布和验收：不要只看 SUCCESS

1. 先在 `main` 的变更中审核 `Jenkinsfile`。检查 `git diff -- Jenkinsfile`，按团队流程提交、合并。不要把下拉框仅写到 `develop`，因为任务读取的是 `main` 的流水线。
2. 等轮询或手动跑一次，让新参数注册。刷新任务页，应看到 **Build with Parameters / 参数化构建**。首次可能还显示 Build Now，参数缺失时应构建 `main`。
3. 手动选 `develop`，检查 Console Output 的实际分支、完整 SHA 和 Jenkins 显示名称；与 `git ls-remote origin refs/heads/develop` 的输出对照。用本次 Build 的下载链接，验证 App 中可识别的差异。
4. 只更新 `develop`，等至少两个轮询周期并查看 Polling Log，预期没有自动任务。若触发，检查 SCM Branch Specifier、额外触发器和其他被记录的 SCM。需要严格隔离时用两个任务：只轮询 `main` 的自动任务，以及不配置任何自动触发器的参数化任务，分别使用不同脚本入口。
5. 更新 `main`，不要点按钮。确认出现 SCM 触发、实际分支 `main`，且 SHA 对应这次更新，而不是上一次手选的 `develop`。再手选 `main` 一次检查默认项。
6. 确认每次构建的 `dist/PetiteCamera.ipa` 是新文件、历史构建链接仍对应各自版本。若选择分支失败，先保留第 10 章的主线任务，按第 13 章排查。

<a id="s13"></a>
## 13. 现场问题复盘与排错

从 Console Output **由上到下找第一条真实错误**。后面的 `skipped due to earlier failure(s)` 是连锁结果。Fastlane 的 `Called from Fastfile at line ...` 是调用入口，不一定是根因；`--verbose` 回溯中最靠近异常的 Ruby 库方法通常更有用。

### 13.1 本地依赖问题

- **`The Gemfile specifies no dependencies`，但 `bundle check` 成功**：空依赖全部满足。`cat Gemfile` 确认已保存、不是注释、大小写正确，重新 `bundle install`。不用重跑 `bundle init`。
- **`Could not find gem 'fastlane'` 或 Ruby 常量重复定义**：先看 `pwd`、`which ruby`、`rbenv which ruby`、`bundle info fastlane --path`。本例曾混入 Homebrew Ruby 和 rbenv Ruby，正确声明并安装项目 Gem 后消失。
- **`rbenv version` 正确，`ruby -v` 仍是系统版本**：看 PATH 和 `which -a ruby`，确保 shims 在 `/usr/bin` 前，重开终端。不要更改系统 Ruby。
- **依赖解析长时间不动**：区分元数据下载、版本求解、原生扩展编译。用 `bundle install --verbose` 看最后有进展的步骤。先解决网络或版本冲突，不要在 CI 删除锁文件。

### 13.2 Xcode 和 Fastlane 问题

- **`project.pbxproj` 不存在**：先检查错误路径的末尾。工程包存在不代表其内部是传统格式。用 `xcodebuild -list` 验证 Workspace，保留已成功的 `workspace:` 入口。第 7.4 节记录了本例的根因。
- **`Unsupported export_method 'release-testing'`**：归档已成功但导出参数被 Gym 拒绝。检查 `export_method: "ad-hoc"` 和 `export_options: ...` 同时存在。先不要换证书。
- **`No profiles ...` / `No signing certificate ...`**：确认编译所用的 Team、Bundle ID、证书及私钥和 Profile 相匹配；检查有效期、设备、Entitlements、钥匙串访问权限。Jenkins 后台不能依赖有人点击弹窗。团队环境采用受控的专用钥匙串和 Jenkins Credentials，不在日志中打印密码。
- **Archive 成功却找不到 IPA**：继续往下找 `-exportArchive` 的第一条错误。检查 `~/Library/Logs/gym/`、`~/Library/Developer/Xcode/Archives/` 和 Fastlane 输出路径。若上一行只是平台提示，后面已归档成功，优先解决真正中断的导出错误。
- **本地想查看哪个 Action 可用**：`bundle exec fastlane actions`、`bundle exec fastlane action build_app`。`build_app` 可与 `run_tests`、`match`、`upload_to_testflight` 等组合，但这些不是当前已启用功能。`Appfile`、`Gymfile`、`Matchfile`、`Scanfile`、`Pluginfile` 分别用于应用信息、打包、证书、测试和插件配置；当前无需为了目录齐全而创建空文件。

### 13.3 Jenkins 和 Git 问题

- **`Could not locate Gemfile` / exit code 10**：检查 `pwd` 和实际检出 SHA。现场第 2 次构建 `720dd9b` 已正确选 Ruby，但三个文件被用户级 Git 规则忽略。`git ls-tree -r --name-only 720dd9b -- Gemfile Gemfile.lock fastlane/Fastfile` 没有输出；`git check-ignore -v` 指向 `~/.gitignore_global`。按第 8 章精确添加、提交并推送后，第 3 次构建成功。其他仓库用自己日志里的 SHA，不要照抄 `720dd9b`。
- **`Selected Git installation does not exist. Using Default`**：若后面能成功 `git fetch` 并检出具体提交，这不是那次中断原因。后续可在 Manage Jenkins → Tools 校准 Git 路径。
- **`BUNDLE_FROZEN` 拒绝安装**：在开发机同步更新 Gemfile 与锁文件，检查目标平台和 Ruby；提交两者后再构建。不要让 CI 自行解锁。
- **本地正常、Jenkins 启动失败**：在同一节点核对 `whoami`、`HOME`、`PATH`、`rbenv version`、`bundle -v`、`xcode-select -p`。确认配置写在流水线 `environment` 而不是上一条已结束的 `sh` 中。
- **有下拉框却仍打 main**：确认旧的 `Checkout main` 已替换，检查实际 Cause 和 `TARGET_BRANCH`、远程引用是否存在。不要仅看 Git 插件最初检出 `main` 的日志；看切换后的 `git log`。
- **找不到归档文件**：确认运行的是 `adhoc_gym`，且 `dist/PetiteCamera.ipa` 在 Jenkins 工作目录内。`*.ipa` 被 Git 忽略很正常，Jenkins 归档读取磁盘文件而不是 Git 索引。
- **只有局域网地址下载失败**：按第 11 章先验证同一台 Mac 的 localhost，再确认当前 IP、服务监听、Jenkins URL 和访问权限。不要重新编译来修网络。

<a id="s14"></a>
## 14. 维护、回退与最终验收

### 14.1 日常使用速查

```bash
cd ~/Desktop/PeitiCamera
rbenv version
bundle check || bundle install
bundle exec fastlane lanes
bundle exec fastlane ios adhoc_gym
open ~/IPA/PetiteCamera
```

本地命令不会拉 Git，也不会上传 App Store。网页手动构建入口是 Build with Parameters；自动构建靠 `main` 更新。若要重启 Jenkins，确认没有正在构建的任务再执行 `brew services restart jenkins-lts`。

### 14.2 持续维护

- 定期检查证书、Profile 到期时间，设备列表和钥匙串状态。禁止把私钥和密码放进 Git。正式团队给构建机最小必要权限，并限制谁能改主线、选分支、执行带签名的任务。
- `buildDiscarder` 只管 Jenkins 记录。分别统计 `~/IPA/PetiteCamera/`、Xcode Archives、DerivedData、Gym 日志和 Jenkins Workspace 的用量。先制定保留周期，保存正式版归档和 dSYM，不要直接清空所有目录。
- Xcode、Ruby、Fastlane 升级时一次只改一个变量。先在测试 Job 验证签名、归档、导出、下载以及设备安装，再合并依赖文件。`bundle outdated fastlane xcodeproj` 可查看更新；现有约束不允许任意跨版本升级。
- 修改分支选择前记下已成功的 Jenkinsfile 提交。失败时通过一次正常的回退提交恢复第 10 章版本，重新跑主线验证。不要强推覆盖他人历史，也不要期望已删除的 Bash 文件自动恢复。

### 14.3 从零搭建验收单

以下是给每一台新机器重新执行的检查清单。完成后按实测勾选。

- [ ] Xcode 能列出正确 Scheme，团队签名身份、Profile、Bundle ID 匹配。
- [ ] 项目目录下 `ruby -v` 和 `.ruby-version` 相同，`bundle info fastlane` 显示项目依赖。
- [ ] `hello` 和 `project_info` 成功；`adhoc_gym` 生成新的非空 IPA，Finder 选中它。
- [ ] 模拟 Jenkins 构建时名称包含指定编号、不打开 Finder、生成 `dist/PetiteCamera.ipa`。
- [ ] GitHub 上实际存在 `.ruby-version`、Gemfile、锁文件、Fastfile、导出配置、Jenkinsfile、工程和 Workspace。
- [ ] Jenkins 首次手动构建成功，日志能定位实际签名构建使用的 Commit。
- [ ] `main` 更新会自动触发，网页可下载本次构建产物；局域网受权设备能访问正确的地址。
- [ ] 手动选择与 `main` 不同的 `develop` 时，分支、完整 SHA、下载包内容都与预期一致。
- [ ] 只更新 `develop` 不触发主线任务；随后更新 `main` 自动打的仍是 `main`。
- [ ] 至少用一台已登记的设备通过团队认可的安装方式验证可安装、可启动。

### 14.4 官方参考资料

- [Apple：分发方式](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) · [创建 Ad Hoc 描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/)
- [rbenv](https://github.com/rbenv/rbenv) · [ruby-build](https://github.com/rbenv/ruby-build) · [Bundler](https://bundler.io/)
- [Fastlane iOS 安装](https://docs.fastlane.tools/getting-started/ios/setup/) · [build_app](https://docs.fastlane.tools/actions/build_app/) · [Fastlane Actions](https://docs.fastlane.tools/actions/)
- [Jenkins macOS 安装](https://www.jenkins.io/doc/book/installing/macos/) · [Pipeline 语法](https://www.jenkins.io/doc/book/pipeline/syntax/) · [Git 插件](https://plugins.jenkins.io/git/) · [Git Parameter](https://plugins.jenkins.io/git-parameter/)
- [Git 忽略规则](https://git-scm.com/docs/gitignore) · [Git 分支切换](https://git-scm.com/docs/git-switch)

