Shou v0.27.0 improves Space Analysis, cleanup and Docker storage on macOS.

- Space Analysis and Large Files now read valid cleanup lists that include names beginning with a hyphen. If a selected item's saved file list fails verification before removal, Shou reports that item and continues with independently verified selections.
- Find Cleanup Candidates opens AI investigation for the current or selected folder. Results prioritize paths ready for review and folders that need a closer look. Cleanup still uses the existing local review and confirmation.
- Space Analysis counts local disk usage for cloud placeholders and retries small folders that change while being read. Coverage details identify the folders that need access or another scan.
- Docker storage retains independently verified containers and volumes when image or disk-usage queries time out. Cleanup rechecks the selected categories and their current references.

Windows 11 x64 and ARM64 are available as unsigned, self-contained previews. Windows already reviews eligible storage selections separately and keeps unavailable items out of the removal plan. Public cleanup, uninstall and startup changes remain gated. The macOS AI investigation, Docker and Colima storage tools, SQLite compaction and cloud-file accounting changes are macOS features.

macOS 14 or later on Apple Silicon and Intel. App downloads use Developer ID signing and Apple notarization.

简体中文

Shou v0.27.0 改进 macOS 的空间分析、清理和 Docker 存储管理。

- 空间分析和大文件清理可读取包含连字符开头文件名的有效清单。若某项保存的清单在删除前无法通过核验，结果页会显示该项及原因，其余通过核验的独立选择继续处理。
- “查找可清理项”直接打开当前或所选目录的 AI 调查。结果优先展示可审阅路径和需要进一步核实的目录，清理仍使用本地审阅和确认。
- 空间分析按本机占用统计云端占位文件，读取期间变化的小目录会重新测量。覆盖详情指出哪些目录需要访问权限或重扫。
- Docker 镜像或占用统计超时后，仍可查看独立核实的容器和卷。清理前复核所选类别和当前引用。

Windows 11 x64 和 ARM64 提供未签名自包含预览。Windows 已支持逐项审阅空间选择，并将不可处理项排除在计划之外。公开清理、卸载和启动项变更仍受限。内置 AI 调查、Docker 和 Colima 存储专项、SQLite 压缩及云端文件计量改进由 macOS 提供。

支持 macOS 14 及以上、Apple Silicon 和 Intel。macOS 应用下载使用 Developer ID 签名并通过 Apple 公证。
