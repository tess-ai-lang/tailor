# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project overview

Tailor 是 **Tess 语言包（`.tlb` 插件库）的管理与标准建设方案** 仓库：

- `doc/`：Tess 语言开发手册、L2 插件库项目规范与 Tailor Server API 对接文档（事实上的规则书）。
- `libs/`：随仓库分发的预构建 Tess 插件库 `.tlb`（`tess.http.0.2.1`、`tess.json.0.1.1`、`tess.thread.0.1.0`、`tess.zip.0.1.1`）。
- `runtime/openssl/win-x64/`：随仓库提交的 OpenSSL 3 运行时文件（`libssl-3-x64.dll`、`libcrypto-3-x64.dll`、`cert.pem`），由 `tess.toml` 的按目标 `[build.<三元组>] copy` 在编译阶段复制到输出目录（Windows 复制 DLL 与 `cert.pem`，Linux 仅复制 `cert.pem`）。
- `src/`、`tests/`、`tess.toml`：根工程实现的 `tailor` CLI（Tess 应用，按全局插件路径 `~/.tailor/plugins/` 静态链接 `tess.http` / `tess.json`），当前提供 `tailor search <关键词>`、`tailor service get`、`tailor service set <server_url>`、`tailor token get`、`tailor token set <token>`、`tailor push [--token <token>]`、`tailor install <package> <version>`、`tailor build` 与 `tailor version` 子命令，`search` 对接 Tailor Server 的包列表/搜索接口，`service get` 输出当前生效的服务地址，`service set` 设置并保存当前服务地址，`token get` 输出配置中的访问令牌，`token set` 设置并保存访问令牌，`push` 读取当前项目 `tess.toml` 定位 `.tlb` 产物并分片上传到服务端（未传 `--token` 时默认使用配置中的令牌），`install` 检查当前项目 `tess.toml` 后下载 `.tlb` 到 `~/.tailor/plugins/<package>/<version>/` 并更新清单设置，`build` 读取当前项目 `tess.toml` 自动组织参数调用 `tessc build`，`version` 输出当前版本号。

在此仓库工作，包括按规范编写/维护 Tess 工程与源码、审阅规范文档、管理 `.tlb` 预构建包。

## Reference documentation

- [doc/tailor服务API.md](doc/tailor服务API.md)：Tailor Server HTTP API 对接文档（接口、数据模型、错误码、分片上传、对接注意事项）。
- [doc/Tess项目规范.md](doc/Tess项目规范.md)：L2 插件库项目（如 `Tess.Net`、`Tess.Http`、`Tess.Thread`）的完整规范——目录布局、分层依赖、命名/元数据、`tess.toml`、`build.ps1`、测试、示例、文档、验证闭环、语言坑点与 Git 约定。**写任何插件库代码前先读它。**
- [doc/Tess开发手册-v0.6.7.md](doc/Tess开发手册-v0.6.7.md)：Tess 语言与 `tessc` 工具链手册（语法、类型、标准库、内存模型、插件/FFI/unsafe、诊断码、`.tlb` 机制）。语言语义以手册与《Tess 基础语法规范》为准；工具链以本机 `tessc --version` 为准。
- `README.md`：项目定位、`tailor search` / `tailor service get` / `tailor service set` / `tailor push` / `tailor install` / `tailor build` / `tailor version` 用法、构建与验证命令、目录结构。

## Current state

- 根工程为 Tess CLI 应用（`tess.toml` + `src/main.tess` + `src/config.tess` + `src/search.tess` + `src/push.tess` + `src/install.tess` + `src/build.tess` + `src/version.tess` + `tests/*_logic_test.tess`）：
  - `src/config.tess`：纯逻辑层（配置默认 JSON 文本、`~/.tailor` 路径拼接、服务端 URL 强校验（`http://`/`https://` 前缀且前缀后非空）与归一化/回退、访问令牌归一化/格式化（trim，未配置为空串）、JSON 字符串转义、指定地址的规范配置文本、含 `server_url` 与 `token` 的规范配置文本、`service get` 输出内容），无插件依赖，可 `tessc test`。
  - `src/search.tess`：纯逻辑层（URL 构造、关键词校验、表头/行/空结果格式化、用法说明），无插件依赖，可 `tessc test`。
  - `src/install.tess`：纯逻辑层（全局插件目录 `~/.tailor/plugins` 与 `<package>/<version>/<package>.<version>.tlb` 路径拼接、插件相对路径与别名推导（`.`/`-` 转 `_`）、分页下载 URL 构造（`encoding=base64&offset=&limit=1048576`，每页最多 1 MiB）、单页下载读超时/重试次数常量（60 秒、3 次）与 `Content-Length` 解析、响应体完整性判断、无损 Base64 解码为 `[UInt8]`、`tess.toml` 更新（`[package]` 写入 `plugins_dir = "~/.tailor/plugins/"`，已有则忽略；追加 `[plugins.<alias>] tlb = "<package>/<version>/<package>.<version>.tlb"`；已存在同别名 `[plugins.<alias>]` 时解析其 `tlb` 路径中的版本值，与命令版本不同或指向 `libs/...` 等非全局路径则把该 `tlb` 行替换为目标版本全局路径，版本相同则忽略；同 tlb 路径已存在于其它别名则忽略；均存在/无需变更时返回原文本且 `changed = false`；缺少 `[package]` 报错）与 `installed <package>@<version>` 输出格式化），无插件依赖，可 `tessc test`。
  - `src/build.tess`：纯逻辑层（`tess.toml` 最小 TOML 扫描读取 `[package].name/version`、`[build].plugin-mode`、宿主目标的 `[build.<三元组>].plugin-mode`（`x86_64-pc-windows-msvc` / `x86_64-unknown-linux-gnu`，优先于基础 `[build]` 并回退基础值，校验生效值合法）、`[lib].root` 与 `[plugins.*]` 声明；存在 `[lib].root` 时按插件库计划（源=`[lib].root`、缺省 `dynamic`、产物 `dist/<包名点分>.<version>.tlb`），否则按宿主应用计划（源=`src/main.tess`、缺省 `static`、Windows `dist/<包名>.exe` / POSIX `dist/<包名>`）；仅在声明 `[plugins.*]` 或显式配置 `plugin-mode`（含目标表）时传入 `--plugin-mode`；`tessc build` 参数列表与命令回显格式化），无插件依赖，可 `tessc test`。
  - `src/version.tess`：纯逻辑层（版本号常量 `VERSION` 与 `version` 输出格式化），无插件依赖，可 `tessc test`。
  - `src/push.tess`：纯逻辑层（当前目录列表文件名、最小 TOML 扫描解析 `[package].name` 与 `[plugins.*].tlb` 声明、产物选择优先级（`dist/` 下与包名匹配优先，其次 `dist/` 下任意声明，仅 `libs/` 依赖不算产物）、`.tlb` 文件名解析包名/版本与包名/SemVer 校验、分片计算与大小校验（≤ 16 MiB、单片 12288 字节）、Token 校验、上传 URL/请求体/请求头构造与 `pushed <name>@<version>` 输出格式化），无插件依赖，可 `tessc test`。
  - `src/main.tess`：入口层，启动时自动确保 `~/.tailor/setting.json` 存在（不存在则 `std::fs::mkdir` + 写入默认 `server_url: https://tailor.tessc.org`，已存在不覆盖）；读取该 `server_url`（缺失/非法回退默认）；`std::cli::args()` 解析 `search <关键词>`（经 `plugin::tess_http` 请求服务、`plugin::tess_json` 解析响应并输出纯文本表格）、`service get`（输出当前生效服务地址一行，已归一化）、`service set <server_url>`（校验 URL、归一化后更新 `server_url` 并输出归一化地址一行；现有配置为合法 JSON 对象时用 `tess_json::json_pointer_set` 仅更新该字段并保留其它字段，文件缺失或内容非法时用规范 JSON 覆盖写入）、`token get`（读取配置 `token` 字段并输出一行，缺失/非法/未配置时输出空行）、`token set <token>`（复用 `push::is_valid_token` 校验（非空、不含换行）、归一化后更新 `token` 并输出归一化令牌一行；合法 JSON 对象保留其它字段，否则以含当前生效 `server_url` 与 `token` 的规范 JSON 覆盖）与 `push [--token <token>]`（未传 `--token` 时默认读取配置 `token`（非空且合法则使用，空则不带 Authorization 头，非法则报错），显式参数优先；读取当前目录 `tess.toml` → 定位并校验 `.tlb` 产物 → 经 `std::fs::read_text` + `tess_http::string_to_bytes` 取字节 → 分片 Base64 经 `tess_http::post/put/delete` 创建会话/上传分片/完成上传，失败时尽力 `DELETE` 中止会话；成功输出 `pushed <name>@<version>`）、`install <package> <version>`（检查当前目录 `tess.toml` → 校验包名与 SemVer → 目标文件不存在时逐级创建 `~/.tailor/plugins/<package>/<version>` 并分页 `GET .../download?encoding=base64&offset=&limit=1048576` 下载（每页最多 1 MiB，典型包单次请求完成）（60 秒读超时，按 `Content-Length` 校验响应体完整性，传输失败/响应不完整按页重试最多 3 次，非 200 不重试）经 `std::fs::write_bytes` 落盘 → 更新 `tess.toml` 并在有变化时写回 → 输出 `installed <package>@<version>`）、`build`（无参数；读取当前目录 `tess.toml` → `build::plan_build` → 校验源文件存在并确保 `dist/` 存在 → 回显 `> tessc build ...` → 经 `std::process::run("tessc", args)` 执行并透传 stdout/stderr，退出码非 0 或启动失败报错非 0）与 `version`（输出当前版本号一行）。
  - 已确认 CLI 契约：`tailor search <关键词>`、`tailor service get`、`tailor service set <server_url>`、`tailor token get`、`tailor token set <token>`、`tailor push [--token <token>]`、`tailor install <package> <version>`、`tailor build` 与 `tailor version`，服务地址与访问令牌来自 `~/.tailor/setting.json` 的 `server_url`（默认 `https://tailor.tessc.org`）与 `token`（可选，默认空），纯文本输出；除 `push` 的可选 `--token` 外无 `--server`/`--json`/`--help`。
  - 已知限制：`install` 写入的 `tess.toml` 全局插件目录约定（`[package].plugins_dir = "~/.tailor/plugins/"` 与 `[plugins.<alias>].tlb = "<package>/<version>/<package>.<version>.tlb"`）需使用支持 `plugins_dir` 的 `tessc`（v0.6.22+ 解析并展开 `~`）；旧版 `tessc 0.6.21` 忽略 `[package].plugins_dir` 且要求 `tlb` 为相对清单目录的现有文件。版本号变更时需人工同步 `VERSION`、`tess.toml` 的 `[package].version` 与 `src/version.tess` 的 `VERSION`。`build` 对 `tess.toml` 为最小 TOML 扫描（不支持数组/多行字符串等复杂写法），仅调用 `tessc` 不自行复制文件，运行时文件由 `tessc` 按 `tess.toml` 的 `[build.<三元组>] copy` 在编译阶段复制（`copy` 不参与计划扫描）。`[build.<目标三元组>]`（v0.6.29）需 `tessc` v0.6.29+（旧版 0.6.28 报 `E9004`）；当前 `tessc` 清单解析仅支持单行数组，`[build.<三元组>] copy` 须写在同一行内（多行写法报 `E9004`）。`libs/*.tlb` 为 Windows 目标预构建包，Linux 宿主通过 `[build.x86_64-unknown-linux-gnu] ignore-os = true` 消费并重编译打包源码；`tess.http 0.2.1` 仅打包 Windows 后端（ELF 仍动态引用 `libssl-3-x64.dll`/`libcrypto-3-x64.dll`/`ws2_32.dll`），Linux 运行期网络/TLS 需待插件提供 POSIX 后端。
  - 构建产物 `dist/tailor.exe`（被 `.gitignore` 忽略）。
- `build.ps1`：极简 CLI 构建脚本（参数 `-OutputDir` 默认 `dist`、`-Platform` 默认宿主平台），仅检查 `tessc` 在 PATH，读取 `tess.toml` 的 `[package].name/version` 确定输出文件名，将 `-Platform` 映射为目标三元组（`win` → `x86_64-pc-windows-msvc`、`posix` → `x86_64-unknown-linux-gnu`），逐步回显并执行 `tessc build --target <triple> --plugin-mode=static -o <OutputDir>/tailor[.exe] "src/main.tess"`，失败即 `throw`；不校验 tlb/源文件、不复制任何文件——OpenSSL 运行时文件由 `tess.toml` 对应目标表的 `[build.<三元组>] copy` 在编译阶段由 `tessc` 自动复制到输出目录（与 exe 同级，Windows 复制 DLL 与 `cert.pem`，Linux 仅复制 `cert.pem`）。插件桥接仅支持宿主目标，跨目标（如 Linux 宿主 `-Platform win`）报 `E4020`。
- `build.sh`：`build.ps1` 的 POSIX bash 等价构建脚本（`-o|--output-dir` 默认 `dist/linux64`、`-p|--platform win|posix` 默认按 `OS=Windows_NT` 判定为 `win` 否则 `posix`，另有 `-h|--help`），行为一致：检查 `tessc` 在 PATH、读取 `tess.toml` 的 `[package].name/version`、按平台传 `--target <triple>`、逐步回显并执行 `tessc build --target <triple> --plugin-mode=static -o <OutputDir>/<name>[.exe] "src/main.tess"`、失败非 0 退出；不复制任何文件，运行时文件由 `[build.<三元组>] copy` 在编译阶段复制。
- `tess_http` 0.2.1 支持 `http://` 与 `https://`（HTTPS 由 OpenSSL 3 实现，严格校验证书链与主机名）；Windows 运行时依赖上述 OpenSSL 3 DLL（exe 同目录或 PATH）与 CA 证书库（`SSL_CERT_FILE`、DLL 相对目录 `cert.pem` 或 Git for Windows 常见证书路径），Linux 构建仅复制 `cert.pem`（不复制 Windows DLL；CA 证书库亦可由系统路径 / `SSL_CERT_FILE` 提供）；`build.ps1`、`build.sh` 与 `tailor build` 均通过 `tessc build` 按目标表自动复制 `runtime/openssl/win-x64/` 下的运行时文件。0.2.1 修复 TLS/网络层 C `int` 返回值零扩展（`SSL_read`/`SSL_write`/`send`/`recv` 失败 `-1` 误当长度导致崩溃）、增加读写越界防护，Windows 非阻塞 `connect` 同时监听 `writefds`/`exceptfds` 快速报告真实错误，并对多地址连接施加总超时预算。
- 无 `examples/`；`libs/*.tlb` 为确定性 STORE zip，内含 `tlb.json`、`*.tessabi.json`、`*.h`、`plugin.mb` 与 `src/` 源码；视为预构建上游产物，非任务需要不要改写。
- `.claude/skills/eazy-rag-*` 为 EAZY.RAG 协作技能；`.mcp.json` 含 RAG 鉴权令牌，被 `.gitignore` 忽略且绝不提交。

## Important constraints

### Tess 语言与插件（常见坑）
- 语句以 `;` 结尾（块状语句 `}` 后不加；`unsafe { ... };` 加）；条件必须加括号；函数必须显式 `return`；空块非法；无 `format!`，用 `format(...)`。
- 无隐式转换、无重载/宏/异常/null/链式比较/三元/自增；错误用 `Result` + `?`，可空用 `T?`。
- `where` 是保留字；`&T` 只能用于函数参数且只能借用局部变量。
- 插件分层单向：纯逻辑层（无 `extern`，可单测）← 控制/句柄层 ← 封装层 ← 根导出层；`win.tess`/`posix.tess` 后端签名与语义必须一致。
- 根导出层函数只用 FFI 安全类型（`&String`、`&[UInt8]`、`String`、`[UInt8]`、`Int`、`Bool`、`Unit`、`Result<...>`）；`pub fn` 与 `tess.toml` 的 `[lib.exports]` 一一对应。
- 外部系统调用经 `extern fn`（参数仅 `Int`/`Float64`，返回可为 `Unit`），只能在 `unsafe` 内调用；工作线程上不得执行 Tess 代码或触发分配。
- 跨模块 `pub const` 直接参与二元比较可能触发 MIR `E4008`：先绑定带类型局部变量；避免两个编译期常量做二元运算。
- MIR 阶段 `E4008` 实战坑：
  - 插件调用统一返回 `Result<T, Error>`（即使 `tess.*.tess` 源码声明返回裸 `String`/`Int`），必须用 `?` 解包。
  - 不能对 `pub const` 调用 `.to_string()`；先 `let x: String = CONST;` 绑定带类型局部变量。
  - `&String` 参数不能直接传入 `format(...)`（报 `ptr<string>`），先用 `.to_string()` 复制为局部 `String`。
  - `print(...)` 不追加换行（`eprintln` 才换行）；输出行需自行拼接 `"\n"`。
- `tessc check` 不做 MIR 降级，`E4008` 类错误只在 `tessc test` / `tessc build` 阶段暴露。
- 诊断按稳定错误码（`E1xxx`–`E9xxx`、`R1xxx`）修复；`E9004` 清单未知键、`E9007` 插件/`.tlb` 失败、`E4020` 能力边界。
- v0.6.7 起 `[plugins.*]` 移除 `path`，改用 `source` 或 `tlb`。
- Windows 下 `std::cli::args()` 按系统 ANSI 代码页返回参数，非 ASCII 关键词（如中文）可能与服务端 UTF-8 匹配不一致。

### 仓库与协作约定
- 不修改/删除 `doc/` 中的历史规范与手册，新增规范独立成文；改动规范时同步更新 `Tess项目规范.md`、`README.md`、`CLAUDE.md` 三处。
- 不得修改非任务需要的 `.claude/skills/eazy-rag-*` 与 MCP 配置。
- **除非用户明确要求，不创建新分支**；仅在用户要求时提交/推送；不要提交构建产物与 `.mcp.json`。
- `.gitignore` 中 `deploy/debain/packages` 拼写按历史原样保留。
- 文本文件统一 UTF-8 无 BOM；`.tess` 源码格式化以 `tessc fmt` 为准。

## Commands

本仓库根工程为 Tess CLI 应用（`tess.toml` 声明 `plugin-mode = "static"`、`plugins_dir = "~/.tailor/plugins/"` 全局插件路径与按目标三元组的 `[build.<三元组>] copy` 运行时文件清单），以下命令在仓库根执行（需本机安装 `tessc` v0.6.29+）：

```bash
tessc --version                                                      # 确认工具链版本（[build.<三元组>] 需 0.6.29+）
tessc fmt src tests                                                  # 规范格式化
tessc fmt --check src tests                                          # 仅校验格式（有差异退出码 1）
tessc check --diagnostics=json src tests                             # 静态检查（JSON Lines 诊断）
tessc test --format=json tests/search_logic_test.tess                # 查询纯逻辑层单测
tessc test --format=json tests/config_logic_test.tess                # 配置纯逻辑层单测
tessc test --format=json tests/push_logic_test.tess                  # 发布纯逻辑层单测
tessc test --format=json tests/install_logic_test.tess               # 安装纯逻辑层单测
tessc test --format=json tests/build_logic_test.tess                 # 构建纯逻辑层单测
tessc test --format=json tests/version_logic_test.tess               # 版本纯逻辑层单测
tessc build --target x86_64-pc-windows-msvc --plugin-mode=static -o dist/tailor.exe src/main.tess  # 构建 CLI（Windows 宿主）
tessc build --target x86_64-unknown-linux-gnu --plugin-mode=static -o dist/tailor src/main.tess    # 构建 CLI（Linux 宿主）
powershell -File build.ps1 [-OutputDir <dir>] [-Platform win|posix]  # 等价构建脚本（按 -Platform 选择 --target，运行时文件由 tess.toml [build.<三元组>] copy 复制）
./build.sh [-o|--output-dir <dir>] [-p|--platform win|posix]         # build.ps1 的 POSIX bash 等价构建脚本（默认输出目录 dist/linux64，默认 --target x86_64-unknown-linux-gnu）
dist/tailor.exe search thread                                        # 运行 tailor search（读取 ~/.tailor/setting.json 的 server_url，默认 https://tailor.tessc.org）
dist/tailor.exe service get                                          # 输出当前生效的服务地址一行
dist/tailor.exe service set http://127.0.0.1:8080                    # 设置当前服务器 URL（校验 http/https 前缀并归一化写入 setting.json）
dist/tailor.exe token get                                            # 输出 ~/.tailor/setting.json 中当前 token 一行（未配置输出空行）
dist/tailor.exe token set secret                                     # 设置当前访问令牌（校验非空且不含换行，归一化写入 setting.json）
dist/tailor.exe push [--token secret]                                # 读取当前目录 tess.toml 的 dist/ .tlb 产物并分片上传到服务端（--token 缺省时使用配置 token）
dist/tailor.exe install tess.thread 0.1.0                            # 下载 .tlb 到 ~/.tailor/plugins/<package>/<version>/ 并更新当前目录 tess.toml
dist/tailor.exe build                                                # 读取当前目录 tess.toml 自动组织参数调用 tessc 构建（宿主 dist/<name>.exe，插件库 dist/<name>.<version>.tlb）
dist/tailor.exe version                                              # 输出当前版本号一行（如 0.1.0）
tessc build --plugin-mode=dynamic -o <out.tlb> <root.tess>           # 构建插件 .tlb（v0.6.7，其他工程）
powershell -File build.ps1 [-Platform win|posix] [-OutputDir <dir>]  # 插件库打包（其他工程）
```

退出码：`0` 成功；`1` 编译错误/测试失败/命令执行失败；`2` 参数/IO/工具链错误。

## Layout and conventions

```text
tailor/
├── CLAUDE.md                     # 本文件
├── README.md                     # 项目说明、tailor search / service get / service set / push / install / build / version 用法与构建验证
├── LICENSE
├── .gitignore                    # 忽略产物、敏感文件（含 .mcp.json）
├── VERSION                       # 版本号（0.1.0，与 tess.toml [package].version 一致）
├── tess.toml                     # 根工程清单（全局插件路径静态链接 tess_http / tess_json + 按目标三元组的 [build.<三元组>] copy 运行时文件清单）
├── build.ps1                     # 极简 CLI 构建脚本（检查 tessc 后按 -Platform 传 --target 调用 tessc build 产出 dist/tailor.exe，不复制文件）
├── build.sh                      # build.ps1 的 POSIX bash 等价构建脚本（默认输出到 dist/linux64，默认 --target x86_64-unknown-linux-gnu）
├── src/
│   ├── main.tess                 # CLI 入口（配置初始化、参数解析、service get/set 与 token get/set 写配置、search、push 分片上传、install 下载与清单更新、build 调用 tessc、version、HTTP 请求、JSON 解析、表格输出）
│   ├── config.tess               # 纯逻辑层（配置默认内容、路径拼接、URL/令牌校验与归一化、JSON 转义、规范配置文本）
│   ├── search.tess               # 纯逻辑层（URL 构造、关键词校验、输出格式化、用法说明）
│   ├── push.tess                 # 纯逻辑层（tess.toml 产物定位、.tlb 文件名解析、分片校验、上传请求构造与输出格式化）
│   ├── install.tess              # 纯逻辑层（全局插件路径、下载 URL、下载超时/重试与响应完整性校验、无损 Base64 解码、tess.toml 插件设置更新与输出格式化）
│   ├── build.tess                # 纯逻辑层（tess.toml 最小扫描、宿主/插件库构建计划、tessc 参数与命令回显格式化）
│   └── version.tess              # 纯逻辑层（版本号常量与 version 输出格式化）
├── tests/
│   ├── search_logic_test.tess    # 查询纯逻辑层单元测试
│   ├── config_logic_test.tess    # 配置纯逻辑层单元测试
│   ├── push_logic_test.tess      # 发布纯逻辑层单元测试
│   ├── install_logic_test.tess   # 安装纯逻辑层单元测试
│   ├── build_logic_test.tess     # 构建纯逻辑层单元测试
│   └── version_logic_test.tess   # 版本纯逻辑层单元测试
├── doc/
│   ├── tailor服务API.md          # Tailor Server API 对接文档
│   ├── Tess开发手册-v0.6.7.md     # 语言与 tessc 工具链手册
│   └── Tess项目规范.md            # L2 插件库工程规范
├── libs/                         # 预构建 .tlb 依赖包（tess.<name>.<version>.tlb）
├── runtime/
│   └── openssl/win-x64/          # OpenSSL 3 运行时文件（libssl-3-x64.dll / libcrypto-3-x64.dll / cert.pem），[build.<三元组>] copy 源文件（Windows 复制 DLL 与 cert.pem，Linux 仅复制 cert.pem）
├── dist/                         # 构建产物（tailor.exe，不纳入 Git）
├── output/                       # 临时校验输出（不纳入 Git）
└── .claude/skills/eazy-rag-*/    # EAZY.RAG 协作技能（项目 ID: 22）
```

- 插件库工程（在其他仓库中）遵循 `src/<name>/`、`tests/`、`examples/`、`dist/`、`output/` 布局；包名 `tess_<name>`、产物 `tess.<name>.<version>.tlb`、导出符号 `tess_<name>_<fn>`。
- 规范细节一律以 `doc/Tess项目规范.md` 为准，本文件仅做速查。
