# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project overview

Tailor 是 **Tess 语言包（`.tlb` 插件库）的管理与标准建设方案** 仓库：它不包含可编译的 `.tess` 源码，而是集中维护两类资产——

- `doc/`：Tess 语言开发手册与 L2 插件库项目规范（事实上的规则书）。
- `libs/`：随仓库分发的预构建 Tess 插件库 `.tlb`（`tess.http.0.1.4`、`tess.json.0.1.1`、`tess.thread.0.1.0`、`tess.zip.0.1.1`）。

在此仓库工作，本质上是**按规范编写/维护 Tess 插件库工程、审阅规范文档、管理 `.tlb` 预构建包**，而不是修改 Tailor 自身的源代码。

## Reference documentation

- [doc/Tess项目规范.md](doc/Tess项目规范.md)：L2 插件库项目（如 `Tess.Net`、`Tess.Http`、`Tess.Thread`）的完整规范——目录布局、分层依赖、命名/元数据、`tess.toml`、`build.ps1`、测试、示例、文档、验证闭环、语言坑点与 Git 约定。**写任何插件库代码前先读它。**
- [doc/Tess开发手册-v0.6.7.md](doc/Tess开发手册-v0.6.7.md)：Tess 语言与 `tessc` 工具链手册（语法、类型、标准库、内存模型、插件/FFI/unsafe、诊断码、`.tlb` 机制）。语言语义以手册与《Tess 基础语法规范》为准；工具链以本机 `tessc --version` 为准。
- `README.md`：仅一句话定位（Tess language pack management and standard construction scheme）。

## Current state

- 无 `src/`、`tests/`、`examples/`、`tess.toml`、`build.ps1`——本仓库自身不是插件库工程。
- `libs/*.tlb` 为确定性 STORE zip，内含 `tlb.json`、`*.tessabi.json`、`*.h`、`plugin.mb` 与 `src/` 源码；视为预构建上游产物，非任务需要不要改写。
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
- 诊断按稳定错误码（`E1xxx`–`E9xxx`、`R1xxx`）修复；`E9004` 清单未知键、`E9007` 插件/`.tlb` 失败、`E4020` 能力边界。
- v0.6.7 起 `[plugins.*]` 移除 `path`，改用 `source` 或 `tlb`。

### 仓库与协作约定
- 不修改/删除 `doc/` 中的历史规范与手册，新增规范独立成文；改动规范时同步更新 `Tess项目规范.md`、`README.md`、`CLAUDE.md` 三处。
- 不得修改非任务需要的 `.claude/skills/eazy-rag-*` 与 MCP 配置。
- **除非用户明确要求，不创建新分支**；仅在用户要求时提交/推送；不要提交构建产物与 `.mcp.json`。
- `.gitignore` 中 `deploy/debain/packages` 拼写按历史原样保留。
- 文本文件统一 UTF-8 无 BOM；`.tess` 源码格式化以 `tessc fmt` 为准。

## Commands

本仓库当前无构建/测试脚本；以下命令用于在**本仓库内处理插件库工程或校验 `.tess` 源码**（需本机安装 `tessc`）：

```bash
tessc --version                                            # 确认工具链版本
tessc check --diagnostics=json <file-or-dir>               # 静态检查（JSON Lines 诊断）
tessc fmt <file-or-dir>                                    # 规范格式化
tessc fmt --check <file-or-dir>                            # 仅校验格式（有差异退出码 1）
tessc test --format=json tests/<name>_logic_test.tess      # 纯逻辑层单测
tessc test --format=json tests/<name>_backend_test.tess    # 封装层 + 后端测试
tessc run tests/<name>_plugin_smoke.tess                   # 插件导出层冒烟
tessc build --plugin-mode=dynamic -o <out.tlb> <root.tess> # 构建插件 .tlb（v0.6.7）
powershell -File build.ps1 [-Platform win|posix] [-OutputDir <dir>]   # 插件库打包（其他工程）
```

退出码：`0` 成功；`1` 编译错误/测试失败；`2` 参数/IO/工具链错误。

## Layout and conventions

```text
tailor/
├── CLAUDE.md                     # 本文件
├── README.md                     # 一句话项目定位
├── LICENSE
├── .gitignore                    # 忽略产物、敏感文件（含 .mcp.json）
├── doc/
│   ├── Tess开发手册-v0.6.7.md     # 语言与 tessc 工具链手册
│   └── Tess项目规范.md            # L2 插件库工程规范
├── libs/                         # 预构建 .tlb 依赖包（tess.<name>.<version>.tlb）
└── .claude/skills/eazy-rag-*/    # EAZY.RAG 协作技能（项目 ID: 22）
```

- 插件库工程（在其他仓库中）遵循 `src/<name>/`、`tests/`、`examples/`、`dist/`、`output/` 布局；包名 `tess_<name>`、产物 `tess.<name>.<version>.tlb`、导出符号 `tess_<name>_<fn>`。
- 规范细节一律以 `doc/Tess项目规范.md` 为准，本文件仅做速查。
