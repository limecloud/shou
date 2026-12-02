Shou v0.26.0 improves feedback during long operations and expands storage maintenance on macOS.

- Developer Tools names the package and action while Homebrew works. The installation review opens on the version page, and the inventory refresh continues in the background after the result is ready.
- Software Updates checks Homebrew or mise in the background. Search and navigation stay available during the check.
- Docker cleanup shows the current verification or removal step, verified removal counts and the disk reclamation phase. Copy an AI cleanup prompt with the selected Docker context and a bounded inventory summary. Eligible Colima VZ cleanup defaults to online disk reclamation.
- Space Analysis inspects unused SQLite pages and can compact eligible local databases through SQLite while preserving existing records. The Shou storage directory has direct reviews for rebuildable indexes and finished cleanup records with file lists.
- Smart Cleanup shows per-app quit outcomes inline. Cleanup history and retention reviews use a more efficient lookup for saved file lists.

macOS 14 or later on Apple Silicon and Intel. App downloads are Developer ID signed and Apple notarized. Windows 11 x64 and ARM64 downloads remain unsigned self-contained previews with restricted mutation capabilities.

简体中文

Shou v0.26.0 改善 macOS 长任务的反馈，并增加存储维护入口。

- 开发者工具安装或卸载时会显示 Homebrew 正在处理的软件。安装审阅在版本页展开，结果就绪后自动在后台刷新安装列表。
- 软件更新在后台检查 Homebrew 或 mise，期间可继续搜索和切换页面。
- Docker 清理显示当前核验或移除阶段、已核实的移除数量和磁盘回收进度。可复制包含 Docker 环境与盘点摘要的 AI 清理提示词，符合条件的 Colima VZ 清理默认启用在线回收。
- 空间分析可检查 SQLite 空闲页，支持对符合条件的本地数据库压缩并保留现有记录。Shou 存储目录提供扫描索引和已完成清理记录的直接审阅入口。
- 智能清理在列表内逐项显示应用退出结果。操作记录和存储审阅减少了查找文件清单的重复工作。

支持 macOS 14 及以上、Apple Silicon 和 Intel。macOS 应用下载使用 Developer ID 签名并通过 Apple 公证。Windows 11 x64 和 ARM64 下载为未签名自包含预览，变更能力受限。
