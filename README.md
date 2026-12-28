# tailor

Tess language pack management and standard construction scheme

## Tailor CLI

本仓库以 Tess 应用形式提供 `tailor` 命令行工具，当前实现 `tailor search`、`tailor service get` 与 `tailor service set` 子命令：`search` 调用 Tailor Server 的包列表/搜索接口（`GET /api/v1/packages?q=<关键词>`，详见 [doc/tailor服务API.md](doc/tailor服务API.md) §5.2），以纯文本表格输出匹配的 `.tlb` 包信息；`service get` 输出当前生效的服务地址；`service set` 设置并保存当前服务地址。

### 用法

```bash
tailor search <keyword>
tailor service get
tailor service set <server_url>
```

- 自动创建配置文件 `~/.tailor/setting.json`：CLI 启动时若配置目录或文件不存在则创建，默认内容为 `{"server_url": "https://tailor.tessc.org"}`（2 空格缩进）；文件已存在时不覆盖、不改动。
- 服务地址读取自配置文件的 `server_url` 字段；字段缺失、JSON 非法或读取失败时回退默认地址 `https://tailor.tessc.org`。
- `tailor service get`：仅输出当前生效的服务地址一行（经过去首尾空白与尾部斜杠归一化，异常配置回退默认地址），不发起网络请求。
- `tailor service set <server_url>`：要求地址以 `http://` 或 `https://` 开头（前缀后须有内容），否则按参数错误处理；归一化（去首尾空白与尾部斜杠）后写入 `~/.tailor/setting.json` 的 `server_url` 字段并输出归一化地址一行。现有配置文件为合法 JSON 对象时仅更新 `server_url` 并保留其它字段（2 空格缩进美化输出）；文件缺失或内容非法时以仅含 `server_url` 的规范 JSON 覆盖写入。
- 关键词经 URL 编码后作为 `q` 查询参数。
- 正常输出：首行表头 `NAME\tLATEST\tVERSIONS\tDESCRIPTION`，随后每个包一行 `name\tlatest\tversion_count\tdescription`。
- 无匹配（`total == 0`）：输出 `no packages found`。
- 参数错误、连接失败或服务端非 `200` 响应：向 stderr 输出说明（含服务端 `error.code` / `error.message`），进程退出码非 0。

### 构建与验证

根清单 `tess.toml` 以 `plugin-mode = "static"` 静态链接 `libs/` 中的 `tess.http.0.1.4.tlb` 与 `tess.json.0.1.1.tlb`：

```bash
tessc fmt src tests
tessc check --diagnostics=json src tests
tessc test --format=json tests/search_logic_test.tess
tessc test --format=json tests/config_logic_test.tess
tessc build --plugin-mode=static -o dist/tailor.exe src/main.tess
dist/tailor.exe search thread
dist/tailor.exe service get
dist/tailor.exe service set http://127.0.0.1:8080
```

退出码：`0` 成功；`1` 编译/测试失败或命令执行失败；`2` 参数/IO/工具链错误。

### 目录结构

```text
tailor/
├── tess.toml                    # 根工程清单（Tess 应用 + 插件依赖）
├── src/
│   ├── main.tess                # CLI 入口：配置初始化、参数解析、service get/set、HTTP 请求、JSON 解析
│   ├── config.tess              # 纯逻辑层：配置文件默认内容、路径拼接、URL 校验/归一化、规范配置文本
│   └── search.tess              # 纯逻辑层：URL 构造、关键词校验、输出格式化、用法说明
├── tests/
│   ├── search_logic_test.tess   # 查询逻辑层单元测试（tessc test）
│   └── config_logic_test.tess   # 配置逻辑层单元测试（tessc test）
├── libs/                        # 预构建 .tlb 依赖（tess.http / tess.json / tess.thread / tess.zip）
├── doc/
│   ├── tailor服务API.md         # Tailor Server HTTP API 对接文档
│   ├── Tess开发手册-v0.6.7.md    # 语言与 tessc 工具链手册
│   └── Tess项目规范.md           # L2 插件库工程规范
└── .claude/skills/eazy-rag-*/   # EAZY.RAG 协作技能
```

### 已知限制

- 仅实现 `search`、`service get` 与 `service set` 子命令；服务地址通过 `~/.tailor/setting.json` 配置或 `service set` 修改，不提供 `--server` / `--json` / `--help` 选项。
- Windows 下主目录取 `USERPROFILE`，POSIX 下取 `HOME`；两者均未设置时 CLI 返回错误。
- Windows 下 `std::cli::args()` 按系统 ANSI 代码页返回命令行参数，非 ASCII（如中文）关键词可能无法按 UTF-8 与服务端包名/描述正确匹配；ASCII 关键词不受影响。
