# AgentDust

<img src="Scripts/AgentDust.png" width="112" alt="AgentDust">

[下载最新版本](https://github.com/7inspire/AgentDust/releases/latest) · Apple Silicon · macOS 14+

下载版本号对应的 AgentDust ZIP，解压后将 AgentDust.app 移到「应用程序」。首次从 0.5.3 或更早版本升级需要先退出旧版，手动安装一次。当前发行包使用临时签名，未经 Apple Developer ID 签名及公证，macOS 可能阻止首次打开。也可按下方说明从源码构建。

原名 AgentDisk。为兼容已有设置和历史记录，沿用原应用标识和数据目录。

原生 macOS 磁盘占用查看器。使用 SwiftUI 和 Darwin，最低 macOS 14。磁盘分析完全在本机进行。不会自动清理或清空废纸篓。

## 使用

打开 AgentDust。默认启动时自动扫描，之后按 ⌘R 更新。关闭主窗口后，可以从菜单栏的磁盘图标重新打开窗口或退出应用。

- **存储概览** 按工具归类，点击来源筛选。点击目录逐层查看，点行尾箭头在访达中定位。右键可复制路径。
- **空间变化** 对比同范围的完整快照，包含消失的条目。默认按变化绝对值排序。可切换到最接近 24 小时前的历史样本，实际基准时间见表格下方。历史不足一天时会使用现有最早的可比快照。
- **项目目录** 显示内置工具的 worktrees、projects、repos 目录下的条目，以及自选路径下的一级条目。自选项目在来源中单独统计，不推断创建它的 Agent。此列表仅统计空间，风险检查位于智能清理页。
- **设置** 可通过侧栏、菜单栏或 ⌘, 打开。修改设置后立即生效，并保存在本机。此版本沿用 0.5 的扫描和智能清理规则，不包含 0.6 的数据库整理功能。

## 应用内更新

从 0.5.4 开始，应用运行时默认每天通过 [Sparkle](https://sparkle-project.org/documentation/) 向 GitHub Releases 检查更新。可在「设置 → 通用」关闭，或从应用菜单、菜单栏和「设置 → 关于」手动检查。检查请求会向 GitHub 提供常规网络请求信息和应用版本，不会上传文件路径、扫描结果或清理记录。

发现新版本后可选择稍后处理，或确认下载、安装并重启。更新列表和 ZIP 都使用 EdDSA 签名。更新窗口使用系统语言。

## 设置

- **通用** 切换简体中文、English 或跟随系统。默认跟随系统语言，中文系统使用简体中文，其余使用英文。macOS 提供的系统菜单和文件选择器部分文字取决于系统语言。可选择是否在启动时扫描、是否在应用运行期间每小时扫描。定时扫描默认关闭。
- **外观** 可预览和切换跟随系统、浅色和深色主题。默认沿用 0.5 深色外观。标准和紧凑模式控制占用和变化列表的行距。
- **扫描范围** 查看内置目录、添加项目或项目父目录。工具的非标准数据路径可能需要手动添加。变更扫描范围会重置对比历史，移除路径不会删除文件。
- **关于** 查看版本、构建号、隐私和清理记录说明。

## Settings

Open Settings from the sidebar, the menu bar, or with ⌘,. Changes apply immediately and are saved on this Mac.

- **General** chooses the app language and controls launch and hourly scans.
- **Appearance** offers System, Light and Dark themes and two list densities.
- **Scan folders** lists built-in paths and custom projects. Changing folders resets comparisons and keeps your files intact.
- **About** shows the current build and how local data is handled.

This release uses the 0.5 cleanup engine. It has no Codex database maintenance feature. Review your selection before moving anything to the Trash.

## 智能清理

在侧栏进入智能清理。默认不勾选任何项目。查看来源、完整路径、占用、最后写入时间和原因，点行尾图标可先在访达中核对内容。选择条目后点击「预览清理」，再次确认才会逐项移到系统废纸篓。应用不提供永久删除。移走后占用统计会减少，但磁盘可用空间通常要到废纸篓清空后才会增加。

- **当前可选** 包括符合条件的缓存、依赖、旧版程序和副本。批量选择不包括旧版程序、安装包解压件和录屏副本。三组空间数字来自同一次扫描，均为路径占用估算，实际释放量还会受后台写入、重建和共享数据块影响。
- **退出后复查** 列出需要先退出相应工具的缓存、安装包解压件及已核对的录屏副本。会查看本机进程的可执行文件名称和路径，不采集命令参数。ChatGPT 的内置 Codex 也会触发保护。退出相应应用后重新扫描。进程列表不可用时，这些目录会保持锁定。只对已知应用路径下、结构符合预期的网页缓存、代码缓存、着色器缓存、下载包和 Codex 远程插件/应用目录缓存使用退出检查取代固定 24 小时等待。不会清理 IndexedDB、会话、Cookie、Service Worker 或安全组件本体。
- **其余保留** 包括工作树、受保护的项目、数据库、会话及未匹配内容。「已保护」仅展示其中部分重点路径。Antigravity 的 scratch 和主录屏目录不会整目录移动。项目中可单独匹配构建缓存和依赖。
- **项目分析** 在智能清理页查看 Antigravity 的 scratch 总量、可选和保留空间，按占用列出至少 50 MB 的文件。原始备份和会话快照即使内容相同也可能用于多次读取校验，不能仅凭重复判定可清理。
- **安装包解压件** 仅匹配 ~/.gemini/antigravity/scratch 下与 installer.cab 同级的 cab 目录内的普通 .dat 文件。用系统 tar 将包内对应文件流式输出，与磁盘解压件逐字节比较，始终保留安装包。两者 24 小时内有写入、存在链接、安装包异常、进程状态不明或对应应用未退出时不可勾选。此规则允许未被 Git 忽略的解压件，要求索引和 HEAD 均未跟踪它，且没有已跟踪文件的改动。手动选择后移走前再次核对，脚本如依赖该路径可能需要先从安装包重新解压。
- **Python 字节码** 仅处理含 pyvenv.cfg 的 .venv 下 lib/python3.x/site-packages 内的 __pycache__ 目录。核对文件名版本、字节码头部特征、对应的 .py 文件、链接及 Git 忽略状态等。可以整组勾选或展开逐项选择。不会移走整个虚拟环境。
- **重复录屏** 仅在智能清理时本地读取和比较。以 ~/.gemini/antigravity/browser_recordings 下的各会话目录为原件，始终保留。对 antigravity-ide 和 antigravity-backup 下同名录屏会话逐一检查。同一会话的文件名集合和内容逐字节相同，才会列为可手动勾选的副本。主目录缺失时不会用另一份副本替代原件。列表中的「查看原件」可在访达中定位保留路径。
- **录屏保护** 仅处理由普通媒体文件组成的单层会话目录，支持 jpg、jpeg、png、webp、mp4、mov、webm。发现链接、额外文件、子目录、空文件、无法识别的结构或原件及副本最近 24 小时有写入时会跳过。移走前会复查应用和文件占用、原件身份、双方元数据及内容。原先依赖副本路径的任务可能无法回放，必要时可从清理记录放回。移走备份会降低冗余度。
- **Claude Code 旧版本** 限于 ~/.local/share/claude/versions 下距最后修改至少 30 天的独立可执行文件。必须能解析 ~/.local/bin/claude 链接，版本号小于当前版本，并通过当前和旧版的开发者签名验证。检查无法判断脚本是否引用固定版本，或用户是否需要回退，故须逐项勾选。建议保留最近一个可回退版本。
- 在自选项目和部分内置工作目录中，识别同时具备 package.json 和锁文件的 node_modules、带标记的 Cargo target 与 pytest 缓存、Next.js 和 Turbo 的 cache、SwiftPM 的部分平台构建目录。还会检查 OpenCode 的依赖和 Codex 指定的 Chromium 缓存路径。不会将整个 scratch、sessions、.build 或任意名为 build、dist 的目录列为清理项。
- Git 链接工作树的根目录只供查看，14 天无写入会标为闲置。它的依赖和缓存可单独评估。不会移除分支、工作树注册信息或整个项目。该规则不判断提交是否已推送。
- 项目依赖和构建缓存保留最近 24 小时写入的目录。含嵌套仓库、部分敏感配置或特殊文件、未完整扫描的目录会被保护。对检测到的 Git 项目使用本机 Git 检查索引、忽略规则和工作区状态。项目目录须被忽略且未被跟踪，仓库存在可见改动、状态不明或自定义过滤器时会跳过。检查忽略子模块状态，不检查被忽略文件内部的人工修改，也不能证明依赖可完整重建。
- 执行时复查路径、目录身份、文件元数据和 lsof 可见的进程占用。检查存在时间窗口，不能识别所有后台任务。请先关闭相关程序，确认没有保存在缓存中的独有内容，并确认有可用的重装环境。
- 「清理记录」保留最近 200 条移入记录，存于 ~/Library/Application Support/AgentDisk/trash.json。原目录未被替换且目标不存在时可尝试放回。若权限不足、同名目录已经重建、项目已移动或废纸篓已清空，恢复可能失败。可在访达中检查废纸篓。手动放回或清空后旧记录不会自动消失。

## 统计边界

使用普通文件的 st_blocks × 512，十进制单位。占用统计不打开普通文件，不跟随目录内的符号链接，按设备和 inode 去重硬链接。共享硬链接的占用归到第一次遍历到的路径。单独打开子目录时会独立重算。目录本身的元数据、APFS 克隆、可清除空间等会导致结果与系统界面不同。目录占用不能当作可释放空间。活跃进程正在写入时扫描也可能产生小幅波动。

内置路径不存在时自动跳过。出现访问错误会标记不完整，暂停该快照的差值比较。路径、来源、文件计数和大小等摘要写入本机 ~/Library/Application Support/AgentDisk/history.json。每次成功保存时裁剪到最近七天，保留近似每小时的样本和最近两次扫描。范围变化后重新建立基线。

## 从源码构建

安装带 macOS SDK 的 Xcode，在项目根目录执行以下命令。也可在 Xcode 中打开 Package.swift。

```sh
swift test
AGENTDISK_CHECK=1 swift test
AGENTDISK_TRASH_CHECK=1 swift test
./build.sh
open dist/AgentDust.app
```

第一条命令使用临时项目和模拟回收目录。第二条额外对本机内置路径执行只读测试。第三条使用临时项目验证进程占用检测和真实 macOS 废纸篓移入、放回。构建脚本生成当前机器架构的 .app 和 .zip，使用本机临时签名，未做 Developer ID 签名与公证。

## 应用图标

图标母版为 `Scripts/AgentDust.png`，1024 × 1024，包含透明边距。运行 `./build.sh` 时会在母版或图标脚本更新后生成 10 种尺寸与倍率的 PNG，并打包为 AgentDust.icns。主窗口和设置窗口使用同一份应用图标。

## 发布新版本

在持有发布密钥的 Apple Silicon Mac 上，递增 `Scripts/Info.plist` 中的版本号和构建号，运行 `swift test` 和 `./Scripts/release.sh`。脚本使用钥匙串账号 `dev.agentdisk.mac.AgentDust`，检查公钥、签名并验证 ZIP 和更新列表。私钥不进入仓库。普通本地构建只需 `./build.sh`。

提交并推送对应版本的源码和标签后，使用以下命令将两个附件发布到同一正式版本。应用读取 latest 指向的 appcast.xml，请勿修改签名后的附件。

```sh
version=$(plutil -extract CFBundleShortVersionString raw -o - Scripts/Info.plist)
gh release create "v$version" "dist/release/AgentDust-$version.zip" dist/release/appcast.xml --verify-tag --title "AgentDust $version" --generate-notes
```
