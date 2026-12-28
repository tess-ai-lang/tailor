# tailor

Tess language pack management and standard construction scheme

## Tailor CLI

本仓库以 Tess 应用形式提供 `tailor` 命令行工具，当前实现 `tailor search` 子命令：调用 Tailor Server 的包列表/搜索接口（`GET /api/v1/packages?q=<关键词>`，详见 [doc/tailor服务API.md](doc/tailor服务API.md) §5.2），以纯文本表格输出匹配的 `.tlb` 包信息。

### 用法

```bash
tailor search <keyword>
```

- 固定服务地址 `http://127.0.0.1:8080`；关键词经 URL 编码后作为 `q` 查询参数。
- 正常输出：首行表头 `NAME\tLATEST\tVERSIONS\tDESCRIPTION`，随后每个包一行 `name\tlatest\tversion_count\tdescription`。
- 无匹配（`total == 0`）：输出 `no packages found`。
- 参数错误、连接失败或服务端非 `200` 响应：向 stderr 输出说明（含服务端 `error.code` / `error.message`），进程退出码非 0。

### 构建与验证

根清单 `tess.toml` 以 `plugin-mode = "static"` 静态链接 `libs/` 中的 `tess.http.0.1.4.tlb` 与 `tess.json.0.1.1.tlb`：

```bash
tessc check --diagnostics=json src tests
tessc test --format=json tests/search_logic_test.tess
tessc build --plugin-mode=static -o dist/tailor.exe src/main.tess
dist/tailor.exe search thread
```

退出码：`0` 成功；`1` 编译/测试失败或命令执行失败；`2` 参数/IO/工具链错误。

### 目录结构

```text
tailor/
├── tess.toml                    # 根工程清单（Tess 应用 + 插件依赖）
├── src/
│   ├── main.tess                # CLI 入口：参数解析、HTTP 请求、JSON 解析、输出
│   └── search.tess              # 纯逻辑层：URL 构造、关键词校验、输出格式化
├── tests/
│   └── search_logic_test.tess   # 纯逻辑层单元测试（tessc test）
├── libs/                        # 预构建 .tlb 依赖（tess.http / tess.json / tess.thread / tess.zip）
├── doc/
│   ├── tailor服务API.md         # Tailor Server HTTP API 对接文档
│   ├── Tess开发手册-v0.6.7.md    # 语言与 tessc 工具链手册
│   └── Tess项目规范.md           # L2 插件库工程规范
└── .claude/skills/eazy-rag-*/   # EAZY.RAG 协作技能
```

### 已知限制

- 仅实现 `search` 子命令；服务地址固定为默认值，不提供 `--server` / `--json` / `--help` 选项。
- Windows 下 `std::cli::args()` 按系统 ANSI 代码页返回命令行参数，非 ASCII（如中文）关键词可能无法按 UTF-8 与服务端包名/描述正确匹配；ASCII 关键词不受影响。
