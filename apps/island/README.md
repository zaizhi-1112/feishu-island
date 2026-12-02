# 一切在岛 0.12.25 build119 候选

build119 增加差分更新，飞书接收进度变化时只写该账号的小文件。旧格式的消息、待播状态及进度可恢复。见[实测记录](../../docs/build119-verification.html)。

build118 候选只将 Codex 主对话当前轮次的完成作为结束提醒，排除内部子任务，并在继续运行时撤销候选、排队或已经显示的旧完成提醒。800 项 Agent 检查、514 项产品检查和 48 项冲屏断言通过；已安装到本人 Mac，尚未发布新下载。见 [本轮记录](../../docs/agent-status-alerts.md)。

保留 build117 的顶部导航、小锁、设置及共用按钮点击修复。桌面弹幕鼠标移入停留、移开继续，左上角 × 按下一次即关闭当前一条。冲屏使用 52pt 高、20pt 字号的动作按钮，并按实际播放到期时间显示剩余秒数；窄屏休息动作竖排。关闭不影响岛内消息与飞书已读状态，见 [交互记录](../../docs/build117-interactions.md)。

build115 修复后台消息补读的临时对象积累，保留 build111 功能。经维护者明确批准替换中台 build114，不宣称包含 build112–114 的独立改动。

build111 修复待办指定时间不能编辑时分，时间可直接输入为 `HH:mm`；弹幕和灵动岛接入飞书图片缩略图，点击展开大图；手动检查更新的进度、提示和错误窗口显示在灵动岛前，已打开或最小化的提示可以再次唤出。验证见 `../../docs/build111-update-window.md`。

发布状态及未完成的实机验收见仓库的 docs/build95-first-run.md。

macOS桌面APP：飞书消息、Agent状态、待办与提醒、中台入口和原生设置。当前只使用悬浮模式。

本目录为APP完整源码：原生代码、资源、依赖源码与许可证、测试和构建打包脚本。没有聊天记录、个人配置、任务数据、修复备份、逐轮工作记录、旧弹幕项目或协作平台。AuthService 提供现有公司登录下的飞书业务授权；不含凭据和下载安装包。

## 构建

macOS 15+，Swift工具链与兼容macOS SDK。本轮验证使用macOS 26.4 SDK；按本机实际环境设置路径。

```sh
export ISLAND_SDK="$(xcrun --sdk macosx --show-sdk-path)"
# 编译APP主程序
swift build --disable-sandbox --sdk "$ISLAND_SDK" -j 2 -c release --product YuIsland
# 打包.app：需要从官方渠道取得lark-cli可执行文件（build82安装包内置1.0.98）
export ISLAND_LARK_CLI="/absolute/path/to/official/lark-cli"
bash scripts/build.sh
```

输出为`dist/一切在岛.app`。Vendor包含OpenNook依赖与第三方许可，Sparkle 2.10.1由锁定版本与校验值的SwiftPM下载，构建不依赖弹幕子项目、网页服务或个人文件。安装包适用于Apple芯片Mac，尚未做Apple公证；每位使用者需要自己的账号授权。

## 检查与打包

```sh
# 交互检查与离屏渲染：仅使用合成数据，不连接飞书
swift run --disable-sandbox --sdk "$ISLAND_SDK" -j 2 AgentChecks --skin-preview
swift run --disable-sandbox --sdk "$ISLAND_SDK" -j 2 UnifiedProductChecks --skin-preview --button-interactions-only
swift run --disable-sandbox --sdk "$ISLAND_SDK" -j 2 UnifiedProductChecks --skin-preview --screen-controls-only
# 后台补读内存回归：仅使用合成 CLI
bash scripts/check-account-memory.sh
swift run --disable-sandbox --sdk "$ISLAND_SDK" -j 2 UnifiedProductChecks --skin-preview
swift run --disable-sandbox --sdk "$ISLAND_SDK" -j 2 FusionChecks --skin-preview
node --test AuthService/*.test.cjs
python3 Tests/package-pilot-test.py
# 打包工具需 ds_store==1.3.1、mac_alias==2.2.2（建议在独立 venv 中安装）
# 在项目打包环境中使用 scripts/dmg-layout/requirements.txt 指定的依赖版本。
python3 scripts/package-pilot.py dist/一切在岛.app --output releases
# 网站发布准备：包内容、SHA、版本与内置说明必须一致；不上传个人数据
python3 scripts/package-download-site.py /path/to/audited.dmg .build/site-release

```

本轮基于柚子的 build82 修复会话打开、接收调度、长消息弹幕、日程同步、待办历史与设置交互。普通用户点击「连接飞书」直接进入本人授权，日历使用只读的 `schedule` 用途。原本已绑定的本机账号保持可用。

当前事实见[仓库首页](../../README.md)和[当前验证记录](../../docs/验证记录.md)，逐版实现与安装结果见[工作记录](../../docs/build82-refinements.md)；面向用户的离线说明为 [开始使用.html](Distribution/开始使用.html)。SOURCE-MANIFEST.sha256 是 build82 导入快照，不能用作修改后源码的校验清单。

build84 修复完整展开时向上移入硬件刘海导致误收回的问题；点击区域不覆盖两侧菜单栏。新增向上移动、停在顶边、侧向离开和快速重复进出的原生回归检查。


build85 使用 openChatId 打开飞书会话。快捷轮盘为透明圆盘，默认首页、OKR、资料、数据、异常项、应用、Skill、审批；设置中拖动入口分配方向，支持本人中台常用应用和本机设置。计划卡片只保留一个“工作计划”标题；弹幕支持直接选色以及独立的背景、边线开关。中台 helper 新增只读 list_home_applications，应用入口仅在内存缓存，凭据仍由原独立 helper 服务持有。


build86 补齐快捷键轮盘手势：轻按唤出后滑出目标方向外圈打开；按住快捷键滑向目标，松开打开；保留点击和按住鼠标拖选。方向高亮与鼠标/快捷键共用几何，回中央松键取消；屏幕边缘初始落点、重复事件和鼠标拖选不会误触发。鼠标监听只在轮盘显示期间存在。build85 会话跳转已由本人确认能进入正确聊天。


build87 新增默认 DeepSeek Harness 入口与 DeepSeek 官方蓝色鲸鱼主题。复用本人 Harness 的既有登录，只读账户余额和赠送余额，每3分钟刷新；不读取对话、不派发任务、不存储或输出凭据。新入口不会自动替换已有岛上位置，也不会在其他使用者电脑上自动启用。


build88 新增首次使用的六步原生引导：移入方式、外观、飞书连接、桌面弹幕、提醒预览、Agent 选择。图标跟随当前操作，支持返回、跳过和重新体验。升级保留已有设置，新安装未选择的 Agent 不会自动读取。DMG 下方包含 macOS 26.4.1 实际拦截截图和「仍要打开」位置示意；打包时根据实际磁盘生成 Finder 背景引用。安装实测和发布记录见 ../../docs/build88-installation.html。


build89 将默认冲屏素材换为用户提供的透明「猫咪走动」，新增 What a Day 与 Gemini 人物视频。内置和导入素材均可删除；使用中的引用自动换用剩余素材，删空后保留原时间并改为岛内文字提醒。删除状态持久保存，内置素材仅手动恢复；原下载文件不变。

build90 将内置视频副本压缩至中台50 MB发布限制以内，保留完整时长与透明通道；原始素材不改动。下载打包增加体积预检，避免上传后才失败。

build91 修复设置侧栏的残留蓝色焦点框，保留键盘整行焦点提示。中台岛内卡片按实际控件宽度排列，短项并排、长项独行，保持选择与显示顺序。布局与原生截图检查：`UnifiedProductChecks --skin-preview --platform-settings-only --render-platform-settings /absolute/output`。

## GitHub 应用内更新

安装包内置 Sparkle 2.10.1，默认每 4 小时检查 GitHub Release；用户点击后才下载、安装、重启。更新包和更新说明均验证 Ed25519 签名。密钥只存在发布者 Mac 的钥匙串 `feishu-island-release`；不要导出或上传。build91 及以前需要先手动安装一次新版本。

准备更新时，脚本读取最近一个公开的稳定 Mac 版本，核验旧更新源和完整包的签名。生成的更新源同时列出新全包与适用的差分包。首次发布、差分体积不合适或用户版本不匹配时走全包。发布前可用临时密钥和合成安装包验证完整流程。

上传源码不会产生可安装更新。每次完成检查、提高 Info.plist 的 build 号后，先打包，再用正式脚本准备和发布。必须保留现有公钥，并把签名 feed 和 DMG 放入同一个非预览 Release；发布过程先上传草稿的全部资源，再将该版本设为 latest。

```sh
python3 scripts/release-github-update.py --manifest /path/to/package-manifest.json --output /new/local/release-folder
# 下列命令仅在本次版本已获发布授权、源码已提交且工作区干净时执行。
python3 scripts/release-github-update.py --prepared /new/local/release-folder/prepared.json --publish
```

本地验证用以下命令。仓库应包含 build118 开发提交（完整克隆默认具备），用作写盘对照。通过环境变量 `ISLAND_SCRATCH_PATH` 可指定已构建的 Sparkle 工具所在 SwiftPM 缓存。

```sh
python3 Tests/release-delta-test.py
bash scripts/check-message-archive.sh --benchmark
```

固定 feed：https://github.com/zaizhi-1112/feishu-island/releases/latest/download/appcast.xml 。GitHub 的开发分支同步与 main 合并仍是不同操作。本脚本不合并 main，也不修改公司网站。

## 消息保留

默认 7 天，可选 1/3/7/14/30 天或仅本次使用，默认每天 03:00 清理过期内容；启动时补做过期清理。私有目录 `~/Library/Application Support/FeishuIsland/MessageHistory` 按验证后的账号 hash 隔离，目录 0700、文件 0600。只保留本人消息、阅读状态、待播集合与会话读取进度，不存凭据，不写正文日志、不上传。旧格式迁移、消息或提醒状态变动，以及按期清理时会保存完整历史。单独的进度文件按账号及历史版本匹配；文件缺失或损坏时会回到最后一份完整存档的进度重新检查。首次启用保留且没有历史时补读最近 24 小时仍未读的消息，无法恢复旧版已丢失且已读的历史。原有免打扰、提醒和飞书只读边界继续生效。

## build97 首次使用与提醒

DMG 内双击 App 后可安装并打开七步引导；所有表面展开入口受首次设置状态约束。退出未完成引导保持 pending。新的 Agent 偏好默认未选择，一键发现只查看应用元数据，点击连接才启用读取。飞书连接统一入口依次核对消息、只读日程和中台。

日程本机删除 ID 按账号存储，重同步仍忽略；不请求远端删除权限。Hub helper 输出结构化分组，原生卡片在窄宽布局中换行。虚实主题采用官方资产和纯色背景。提醒 3 秒后可鼠标或按键关闭，跨应用键盘需本人系统授权；个人视频经 Vision 本机主体分离后写入 HEVC Alpha，保留原视频和音轨。


build106：Claude 桌面 Code 重置时间复用本人客户端已产生的两个固定 usage 缓存文件，不读取会话和认证数据。缓存解压使用本机 Node（支持 zstd 的版本）；无可用 Node 或有效缓存时保留历史额度并明确时间暂未提供，不伪造重置时间。设置窗口为普通层级；展开岛仅在锁定时置顶。发布检查要求包含 claude-desktop-usage.cjs，拒绝打包个人用量历史。


build107：Gemini 人物素材替换为「杰哥提醒」透明人物视频，已有选择沿用；KUN 使用原 MP4，保留完整背景与音轨。其他素材和个人导入规则不变。
