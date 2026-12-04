# 空间分析与显式删除

空间分析是 Shou 的核心使用流程：找出磁盘占用，并直接删除用户明确选中的文件和文件夹，无需先创建清理规则。重复性清理由内置规则或外部 AI Agent 定制规则承担。

可切换的“简洁／详细”视图、扩展名汇总、嵌套空间图及同一扫描的 Agent 上下文，见 [空间分析协作设计](../engineering/space-analysis-agent-design.md)。首次默认简洁，后续记住选择；切换复用当前扫描，保留路径、筛选和勾选项。两种视图均支持直接清理及 Agent 交接。两种视图均可一键“复制给 AI”，把本次扫描证据与分析请求写入本机剪贴板；不调用模型，不自动上传。

## 历史分析比较

macOS 分析操作菜单的“比较空间分析”与 CLI `analysis history`／`analysis compare` 共用 Core。用户选择同一根目录的较早索引，查看当前目录直接子项的变化并进入子目录。弹窗沿用[最新工作台](../engineering/interface-design.md)的宽对象行、渐进明细和共享资源。比较不启动扫描、不产生清理选择或计划、不修改历史。完成清理后先刷新权威计量，才能比较。

要求较早时间、相同根路径、卷／对象身份、所有者及大小写口径；子目录身份也必须一致。仅在两次扫描及该目录完整覆盖时输出分配容量差值。对象替换、仅在一次观察到或覆盖不完整的项目不输出数值增长结论。新增观察不等于创建，缺失观察不等于删除；硬链接归属、共享块和稀疏文件使容量成为估算，不代表可释放空间。

历史读取当前记录和至多 127 个枚举条目，单份至多 4 MiB、累计 8 MiB，只解码索引元数据，不展开旧版大清单。有界目录枚举使用两秒预算；候选仅在已检查范围按时间排序，截断时不承诺包含全部最新历史。旧格式、不可读和已清理索引保留为缺口。比较以每页至多 256 个名称的有序流合并，默认检查至多 100000 个直接子项、10 秒，返回变化幅度最大的 50 项；`limit` 为 1–100、`max-entries` 为 1–100000、`max-seconds` 为 1–30。预算耗尽返回部分结果，排序仅限已检查范围，不冒充全盘增长榜；不持久化比较副本。索引被清理后返回 `analysis_unavailable`，要求重扫。

源码、专项测试、原生 UI 和 Windows 差异分别记录于 [SYNC.md](../../../SYNC.md)。Windows 已有独立的 C# 分页历史、比较、CLI 与 WinUI 入口；原生运行和界面验收分别记录。

Windows 的 `analysis scan` 与空间页扫描会把观察聚合为不可变节点页，复用私有记录、摘要校验和元数据最后发布合同；扫描对象不变更。该存储用于历史观察，不替代当前扫描或执行证据。历史最多枚举 4096 个目录条目，读取 127 份元数据、累计 8 MiB，五秒到期停止。比较读取两份节点页合计不超过 128 MiB；默认十秒，可选 1–30 秒，最多检查 100000 个直接子项并返回前 50 项，可调 `limit` 为 1–100。读取超限返回 `resource_limit`／退出 `6`；可用但子项检查截断时返回部分结果。部分扫描保持无数值增长结论，缺页或摘要不符拒绝比较。Windows 当前按有界页重建观察，尚不是 macOS 的 SQLite 随机访问索引，也未开放扫描记录的显式删除。

```sh
shou analysis history --scan-id storage_current --json
shou analysis compare --baseline-id storage_earlier --scan-id storage_current --path . --limit 50 --json
```

## 产品行为

- 可选择本地挂载卷、用户主目录或任意文件夹。启动磁盘分析其 APFS 数据卷，避免 firmlink 重复计量；这不代表已测量只读系统卷及其他挂载卷。
- 扫描仅只读统计，与其他进度页共用聚拢动效、单行缩略路径和停止操作；仅在当前阶段总量已知时展示实际百分比，省略详细计数与耗时。停止会丢弃中断的 worker 结果，并保留此前已有的分析。权限或扫描限额造成的缺口必须显示为部分结果。
- 左侧为按大小排序的目录列表，右侧为按实际占用比例划分的矩形树图。支持单击查看、双击进入、后退、前进、返回上级、路径导航、当前目录筛选及按大小、名称、文件数排序。浏览时空格打开原生快速查看，⌘A 选中当前可选项目，Escape 清空选择；文本输入保留自身快捷键。
- 页面标题放在原生工具栏；返回、前进、向上、面包屑、扫描详情图标、刷新与重新开始合并为一条 42 点高的导航栏。扫描详情按需展开；删除后，刷新按钮的提示说明需要重新测量容量。文件列表与空间图填满剩余高度。Windows 对应原生界面待实现，按相同路径披露与信息密度要求验收。
- 文件与目录均可勾选；列表和树图共用选择状态。全选作用于当前筛选目录中的可选项目，清空选择作用于全部选择。目录右键可通过“通过 AI 定制”把精确目录带入 Agent 请求。跨目录保留选择；父项覆盖子项，取消父项下某个子项时保留其兄弟项。
- macOS 浏览 Shou 记录目录、其子目录或包含该目录的直接上级时，导航下方显示“Shou 存储”入口。目录本身保持保护；通过独立审阅回收扫描数据，并可勾选同时删除已完成的清理历史、对应文件清单及摘要。可恢复、未完成和结果不确定的记录保留，配置与凭据不进入范围；按钮一次确认审阅的确切记录，执行时持锁重新核验，完成后清空两页旧分析并提示重新扫描。
- 操作栏只展示所选数量、容量估计、清空选择和醒目的红色“永久删除”大按钮，不重复列出路径。范围通过列表和树图中的勾选审阅，不可恢复说明放在按钮提示和辅助技术提示中；点击即确认当前具体范围，校验后执行，不再弹窗或要求重新选择。“移入废纸篓”保留在旁边的独立菜单，后者不会释放空间。点击时冻结路径集合和动作，内部生成完整清单计划并在执行前重新核验；校验失败不会扩大范围或自动重试。
- 逐项展示成功、失败、取消和未知结果。成功项从列表和树图同步移除；刷新重新获取权威计量，移除已处理项不等于完成新扫描。废纸篓项目可从共享历史恢复且不覆盖已有文件，也可单独确认永久移除。

在 Shou 记录目录中，`storage-catalogs` 和 `history-manifests` 两行提供“审阅记录清理”。前者审阅扫描索引及对应扫描记录，保留活动计划和仍在生成的索引。后者审阅有文件清单的已完成操作及其依赖，保留可恢复、未完成和结果不确定的记录。

macOS 可在 `.sqlite`、`.sqlite3` 和 `.db` 文件菜单中选择“检查 SQLite 存储”，查看实际占用与空闲页估算。符合条件的本地普通数据库可通过“压缩数据库”回收空闲页，并显示压缩前后实际占用。压缩使用 SQLite 自身的事务和锁，保留现有记录。WAL、辅助文件、活动事务、虚拟表和使用隐式行 ID 的库只提供检查或显示阻断原因。WAL 库的估算来自主文件，可能滞后。

macOS 在 Colima、Docker 配置及 Docker Desktop 存储目录附近显示“Docker 存储”，分析菜单也可进入。本机 Unix socket context 不自动切换。专项列表按构建缓存、容器、镜像和卷分别审阅。构建缓存限未使用范围，容器限停止状态，镜像及普通本地卷须无容器引用。删除卷数据须在行内单独同意。

镜像列表或空间统计超时时，仍可审阅和清理已核实的停止容器及本地卷。未核实的类别保留状态，卷大小在统计可用时才显示。清理前复核所选类别和当前引用，磁盘回收单独复核后端与虚拟磁盘。

点击“复制 AI 清理提示词”，把当前 context、优先展示所选对象的盘点摘要和已核实的回收信息复制到剪贴板。粘贴给 AI Agent 后，可让它只读核实用途、引用和重建成本，提出精确的清理及回收范围，经用户确认后继续。盘点摘要最多带 40 个对象及省略数量。

Shou 核实 Colima VZ、运行状态、ext4 容器数据挂载和原始稀疏磁盘后，选中对象时默认勾选“清理后回收虚拟磁盘空间”。可以取消，也可以在未选对象时单独勾选回收。最终审阅按钮显示是否包含回收，清理成功后执行在线 TRIM。执行期间，Docker 窗口显示当前核验、已移除对象数或磁盘回收阶段。结果展示来宾空闲、磁盘逻辑容量、实际分配量和同卷可用空间变化。Docker Desktop、QEMU 及离线重写不获得回收资格，不自动停机或创建特权辅助容器。

## 共享架构

```mermaid
flowchart LR
  UI[原生浏览界面：紧凑导航、列表与空间图] --> Core[ShouEngine]
  CLI[analysis 命令] --> Core
  Core --> Worker[只读流式统计]
  Worker --> Catalog[SQLite：条目、子树汇总与完整性]
  Core --> Scan[StorageScan：身份与索引引用]
  Scan --> Catalog
  Catalog --> Query[按需查询当前目录]
  Query --> Cache[已访问目录缓存与选择]
  Cache --> UI
  Core --> Plan[删除计划：所选路径与当前完整清单]
  Plan --> Journal[共享执行日志]
  Journal --> FS[拒绝跟随链接核验与原生删除]
  Journal --> History[共享历史]
```

`StorageSession` 缓存已访问目录，按需加载文件列表，不再在 UI 内存中构造整盘所有文件的 Dictionary。`ShouEngine` 管理不可变分析记录、目录查询、具体删除目标与当前排除策略。平台层只读遍历本地元数据，将条目和子树汇总流式写入共享 SQLite 索引；删除仍独立生成所选目标的完整清单，复用原生删除、互斥、日志与历史。不引入模型、Agent 运行时、守护进程或特权辅助服务。

永久删除复用当前目录祖先的原生句柄，逐次核验目录仍位于原位置，避免每个文件从文件系统根重新打开路径；新增文件、目录替换和链接仍阻止越界处理。预检与删除共用固定动作标题，预检不推进删除数量；首个实际删除条目立即报告，之后节流更新。单项权限或普通 I/O 错误记账后继续处理清单内的其他条目及后续所选项目；未删完的目录保留，结果标为部分完成并列出有界失败明细。身份变化、链接替换、取消、未知结果与日志失败仍停止相应执行。

macOS 与 Windows 桌面的空间分析／大文件批量准备逐项保留不可处理原因：权限或普通 I/O 错误、目标已消失、保护／排除项及无法完整读取的目标不进入执行计划，其余独立、完整且通过策略的所选项目继续。macOS 在写入执行意图前发现单项计划清单损坏时，也只跳过该项。清单按实际路径识别根条目 `.`，支持 `-cache` 等名称。全部跳过时不启动删除。结果页显示跳过项及原因，点击“路径”可展开完整路径。历史只记录已进入执行阶段的项目。Windows 的共享预算和全来源执行预检保持原合同，活动或活动未知的项目在准备时跳过。CLI 计划入口继续严格拒绝不可处理选择，不增加自动重试或提权。

## 流程

```mermaid
flowchart TD
  A[选择磁盘或目录] --> B[流式写入所有可访问条目]
  B --> C[逐目录汇总容量与完整性]
  C --> D[完成索引后发布元数据]
  D --> E[紧凑导航下加载目录列表与空间图]
  E --> F[进入目录：查询已保存的直接子项]
  F --> E
  E --> G[选中具体文件或目录]
  G --> H[重新完整核验所选目标]
  H --> I{确认路径与删除方式}
  I -->|Cancel| E
  I -->|Confirm| J[再次核验、记录意图并删除]
  J --> K[逐项结果并更新显示缓存]
  K --> L[刷新获取新计量]
  L --> B
```

## 时序

```mermaid
sequenceDiagram
  actor User
  participant UI as Desktop / CLI
  participant Engine as ShouEngine
  participant Worker as Read-only worker
  participant FS as Native filesystem
  participant Store as Catalog / record store
  User->>UI: Choose location, scan
  UI->>Engine: scanStorage(path)
  Engine->>Worker: measureStorage(path, catalog)
  loop Every accessible directory and file
    Worker->>FS: Read no-follow metadata
    Worker->>Store: Append row, accumulate subtree totals and coverage
    Worker-->>UI: Current path and measured entry count
  end
  Worker->>Store: Seal catalog and child index
  Worker-->>Engine: Root identity, measured count and issues
  Engine->>Store: Publish StorageScan metadata last
  UI->>Engine: storageDirectory(scanId, path)
  Engine->>Store: Query saved totals and direct children
  Engine-->>UI: Directory list and completeness
  UI-->>User: Compact navigation, list and map, partial sizes use ≥
  opt Inspect incomplete coverage
    User->>UI: Open coverage icon
    UI-->>User: Coverage details and available actions
  end
  User->>UI: Review checked selection, click Delete Permanently
  UI->>Engine: createStorageRemovalPlan(paths, mode)
  Engine->>FS: Fresh complete manifests for selected targets
  Engine-->>UI: Complete plan for the frozen selection
  UI->>Engine: Execute with that plan digest, no second dialog
  Engine->>Store: Acquire mutation lease, record intent
  Engine->>FS: Reverify current targets, remove
  Engine->>Store: Save each outcome
  Engine-->>UI: Shared history and per-item results
```

## 数据与边界

`StorageScan` 包含扫描 ID、绝对根路径、根身份、时间、覆盖情况、测量条目数与可选 `catalog_id`。私有 `storage-catalogs` 保存 SQLite 索引，`storage-scans` 保存少量 JSON 元数据，索引完成后才发布扫描记录。每个已测量文件都保留；文件行只保存名称和父目录 ID，完整目录路径仅保存一次。遍历时累加子树容量；硬链接去重集合也放在磁盘，避免整盘身份集合占用内存。每个节点提供 `is_complete`，部分目录容量显示 `≥`，不影响完整兄弟目录。旧单记录和摘要分页记录继续可读，以 `completedPaths` 恢复目录完整性，不改写旧记录。`StorageRemovalPlan` 仍保存具体路径、当前完整清单、动作、有效期与确认摘要，空间索引不充当删除授权。

分析整盘不授予删除卷根的权限。系统位置、容器根、凭据、云同步目录、Shou 配置与执行／恢复记录、链接目标及特殊文件受保护。Shou 记录目录下 `storage-catalogs` 的直接、单链接普通 `.sqlite` 文件属于可重建索引，可以在空间分析和大文件页逐项勾选，按原有确认执行永久删除或移入废纸篓，包括被旧计划引用或供当前分析使用的索引；不开放整个记录目录或索引目录的删除。准备计划时重新计量索引，执行前仍核验精确清单与身份。清理索引使依赖它的旧分析及待执行计划不可用，后续查询明确要求重新扫描；删除当前索引时，两页对应的浏览与选择缓存被清空。小型扫描元数据、计划防重放状态和独立历史清单保留，已记录的废纸篓恢复仍可使用。每个所选根目标必须属于当前用户；已注册工作区的当前排除配置也保护对应选中项及已测量后代。确认后文件发生变化会拒绝处理该项目，错误不会记作成功。停止扫描结束只读 worker；停止删除在已记账项目之间生效。

默认空间分析不设文件条目数上限；运行边界为 1 小时、512 层目录和 4 GiB 磁盘索引。无法读取、扫描期间变化、跨卷和云占位边界均报告为覆盖缺口。索引写入失败会终止尚未发布的分析，取消也不发布新记录。每个目录独立记录完整性；未测量字节属于未知，不能当作零。删除仍接受最多 5,000 个具体路径，所选目标必须分别通过既有有界、完整的清单与内容核验；空间统计范围扩大不改变删除授权。单条 JSON 记录仍限制为 256 MiB；CLI 显式指定扫描预算时保留旧版有界快照与摘要分页。符号链接不跟随，云占位和跨卷边界显示为不可删除条目，不触发云内容下载。容量采用 `st_blocks × 512`，硬链接按统计遍历顺序只计一次；APFS 克隆、快照和废纸篓决定其不等于必然释放量。简洁树图最多展示 160 块，其余合并；详细图按占用优先展开，最多 8,192 节点、32 层、每目录 256 个子项，使用共享扩展名配色；省略的后代文件归入最近显示的目录，最多增加 2,048 个类型合并块。剪贴板上下文使用独立的 512 节点预算。所有已测量条目均可在各自目录分页访问。成功删除只更新显示缓存，刷新才生成新的权威计量。

索引构建直到最后排序、封存阶段都需要可用磁盘空间。SQLite 存储耗尽返回 `storage_full` 并保留数字形式的 SQLite 诊断，不再误报为索引损坏；桌面用当前语言提示释放空间或扫描较小目录。写入条目和封存失败都只丢弃未发布的新索引，保留之前的分析。扫描失败与用户主动停止分别标明，不增加自动重试、删除或使用不完整清理证据的降级路径。

## CLI

macOS 全量扫描使用本机分配量统计未下载的云端文件。遇到未展开的云端目录时保留测量缺口，无需下载。读取目录前刷新元数据，读取期间变化且尚未写入索引的小目录自动重读一次。

```sh
shou analysis scan --path "/absolute/local/folder" --json
shou analysis summary --scan-id "storage_…" --json
shou analysis children --scan-id "storage_…" --path "." --limit 50 --json
shou analysis plan --scan-id "storage_…" --path "build" --path "large.bin" --mode permanent --json
shou analysis plan show --plan-id "storage-plan_…" --json
shou analysis remove --plan-id "storage-plan_…" --json
```

`analysis plan` 路径为相对分析根的字面值，不解释为通配符。`--mode permanent` 直接永久删除；CLI 为兼容保留默认 `trash`。`analysis remove` 复用现有真实终端确认。非交互 Agent 可以发现、分析和准备，JSON 输出不构成删除授权。部分结果沿用现有信封与退出码 6；已有工作区版 `analysis summary`、`analysis children` 保持可用。

## 验证

`shou-tests --storage-only` 覆盖选择展开、根保护、变更拒绝、部分分析、当前排除项与新增后代、20 MiB 文件与目录的废纸篓及恢复，以及生成夹具的永久删除和历史核验。`scripts/verify-storage-cli.py` 覆盖发现、分页、父子去重、普通文件选择、非法输入、部分结果与无 TTY 拒绝，不授权删除。桌面验收使用独立 Bundle ID、独立记录目录与生成文件。详见[验收记录](../engineering/acceptance-and-testing.md)与[参考鸣谢](../engineering/interface-design.md)。

默认 `analysis scan` 使用完整空间索引；显式提供 `--max-entries` 或 `--max-seconds` 时采用旧版有界快照。`analysis summary` 返回测量条目数；`analysis children` 为每个节点返回 `is_complete`。

macOS 空间计量仅在身份字段完整时通过 `getattrlistbulk` 批量读取普通文件元数据；目录与链接继续使用 `fstatat`，不支持或字段缺失时回退原 stat 枚举。遍历直接向 SQLite 传递已知父目录行 ID，减少重复路径解析和父项查询。单目录批量元数据保留达到 65,536 条时改走完整回退路径，并不会截断扫描。优化保留准确元数据与实际占用口径。[权限引导](installation-and-access.md)在广泛扫描前提供，并如实记录受保护边界。


## 跨目录大文件清理

原生“大文件清理”页面从已有空间分析中跨目录查询普通文件，不要求清理规则。可以开始新的只读扫描，也可以主动复用最近一份未经过清理修改的空间分析结果；两个页面分别维护选择。

- 默认扫描范围为启动磁盘，与空间分析一致；macOS 实际分析 APFS 数据卷，用户可主动改选其他卷、主目录或文件夹。
- 默认最小占用为 50 MiB。桌面提供 50／100／500 MiB 和 1 GiB，CLI 接受整数的字节阈值。
- 类型包含全部、视频、音频、图片、压缩文件、文档、AI 模型与其他。只按文件扩展名分类，不读取内容；磁盘映像、安装包和含义不明确的原始二进制归为其他。
- 按已计费占用空间降序、完整相对路径 UTF-8 二进制升序排列。硬链接遵循已有扫描的计费规则。
- 切换阈值、类型只查询保存的证据，不重新扫描磁盘。每页最多 500 条，游标绑定扫描与筛选条件，不建立全盘 UI 内存字典。
- 支持逐文件选择、选择已载入文件、“选择全部符合条件的文件”、清空选择、快速查看、访达定位与复制路径。全选遍历所有查询页，只选符合既有删除条件的文件；支持取消，完成后才发布整份选择。
- 底部固定展示权威所选数量、占用估计和操作，不重复显示路径；永久删除按钮提供不可恢复提示。默认永久删除，点击操作栏大按钮即确认并校验执行，无额外弹窗；废纸篓是可选动作。两者继续使用完整目标重新验证、执行日志与操作历史。
- 离开页面后返回会按需载入已完成的扫描，已载入的筛选与选择保持不变。中断结果读取会明确保留未完成状态并支持继续；复用分析期间可查看进度并停止。
- 清理成功后移除对应行；更新容量汇总需要重新扫描，原索引保持不可变。未读位置继续显示覆盖缺口，不能按零容量处理。

```mermaid
flowchart TD
  Entry[大文件清理] --> Source{已有测量？}
  Source -->|复用最近空间分析| Query[查询保存的索引]
  Source -->|新位置| Scan[流式只读扫描]
  Scan --> Query
  Query --> Filter[占用阈值与扩展名类型]
  Filter --> Page[稳定有界分页]
  Page --> Select[选择文件或全部符合条件的文件]
  Select --> Plan[既有删除计划与完整目标重新验证]
  Plan --> Confirm{确认精确路径与动作}
  Confirm -->|取消| Page
  Confirm -->|确认| Execute[共享执行与逐项历史]
  Execute --> Refresh[重新扫描更新容量]
```

```mermaid
sequenceDiagram
  actor User as 用户
  participant UI as 原生大文件页面或CLI
  participant Engine as ShouEngine
  participant Catalog as 不可变扫描索引
  User->>UI: 设置最小占用与文件类型
  UI->>Engine: storageLargeFiles(scanId, filters, cursor)
  Engine->>Catalog: 查询数量、占用汇总及排序分页
  Catalog-->>Engine: 有界匹配结果
  Engine-->>UI: 条目、总量与下一页游标
  Note over UI,Catalog: 不遍历文件系统，不读取文件内容
  User->>UI: 选择文件并清理
  UI->>Engine: createStorageRemovalPlan(scanId, paths, action)
  Note over Engine: 重新核验完整目标，复用既有确认与执行
```

CLI 示例：

```sh
shou analysis scan --path "$HOME" --json
shou analysis large-files --scan-id "storage_example" --minimum-bytes 52428800 --type ai-model --limit 100 --json
```

返回的相对路径可传入 `analysis plan`。查询结果不授予执行权限，CLI 仍遵循既有确认合同。部分扫描返回已测量匹配项，并保留原覆盖问题。

“复制给 AI”要求深入分析主要占用并按独立决策拆规则；每条可单独预览、启用或保留。Agent 完成停用草稿后，点击“审阅 AI 规则…”返回个人规则，逐条“审阅并清理… → 启用并扫描此规则”，调整文件后在既有确认中清理。没有回执不代表已清理；清理后核验结果、失败项与相关范围剩余占用。详细合同与跟踪见[空间分析与 Agent 协作设计](../engineering/space-analysis-agent-design.md)。
