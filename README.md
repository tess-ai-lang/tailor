# tailor

Tess language pack management and standard construction scheme

## Tailor CLI

本仓库以 Tess 应用形式提供 `tailor` 命令行工具，当前实现 `tailor search`、`tailor service get`、`tailor service set`、`tailor token get`、`tailor token set`、`tailor push`、`tailor install`、`tailor build` 与 `tailor version` 子命令：`search` 调用 Tailor Server 的包列表/搜索接口（`GET /api/v1/packages?q=<关键词>`，详见 [doc/tailor服务API.md](doc/tailor服务API.md) §5.2），以纯文本表格输出匹配的 `.tlb` 包信息；`service get` 输出当前生效的服务地址；`service set` 设置并保存当前服务地址；`token get` 输出配置中的访问令牌；`token set` 设置并保存访问令牌；`push` 读取当前项目 `tess.toml` 并将 `.tlb` 产物分片上传到服务端（详见 [doc/tailor服务API.md](doc/tailor服务API.md) §5.6–5.9），未传 `--token` 时使用配置中的令牌；`install` 将服务的 `.tlb` 包下载到全局插件目录并写入当前项目 `tess.toml`；`build` 读取当前项目 `tess.toml` 自动组织参数调用 `tessc` 构建；`version` 输出当前版本号。

### 用法

```bash
tailor search <keyword>
tailor service get
tailor service set <server_url>
tailor token get
tailor token set <token>
tailor push [--token <token>]
tailor install <package> <version>
tailor build
tailor version
```

- 自动创建配置文件 `~/.tailor/setting.json`：CLI 启动时若配置目录或文件不存在则创建，默认内容为 `{"server_url": "https://tailor.tessc.org"}`（2 空格缩进）；文件已存在时不覆盖、不改动。
- 服务地址读取自配置文件的 `server_url` 字段；字段缺失、JSON 非法或读取失败时回退默认地址 `https://tailor.tessc.org`。
- `tailor service get`：仅输出当前生效的服务地址一行（经过去首尾空白与尾部斜杠归一化，异常配置回退默认地址），不发起网络请求。
- `tailor service set <server_url>`：要求地址以 `http://` 或 `https://` 开头（前缀后须有内容），否则按参数错误处理；归一化（去首尾空白与尾部斜杠）后写入 `~/.tailor/setting.json` 的 `server_url` 字段并输出归一化地址一行。现有配置文件为合法 JSON 对象时仅更新 `server_url` 并保留其它字段（2 空格缩进美化输出）；文件缺失或内容非法时以仅含 `server_url` 的规范 JSON 覆盖写入。
- `tailor token get`：输出配置文件的 `token` 字段一行（去首尾空白）；字段缺失、JSON 非法或读取失败时输出空行，退出码 0，不发起网络请求。
- `tailor token set <token>`：令牌去首尾空白后须非空且不含换行，否则按参数错误处理；归一化后写入 `~/.tailor/setting.json` 的 `token` 字段并输出归一化令牌一行。现有配置文件为合法 JSON 对象时仅更新 `token` 并保留 `server_url` 等字段（2 空格缩进美化输出）；文件缺失或内容非法时以含当前生效 `server_url` 与 `token` 的规范 JSON 覆盖写入。
- 关键词经 URL 编码后作为 `q` 查询参数。
- 正常输出：首行表头 `NAME\tLATEST\tVERSIONS\tDESCRIPTION`，随后每个包一行 `name\tlatest\tversion_count\tdescription`。
- 无匹配（`total == 0`）：输出 `no packages found`。
- 参数错误、连接失败或服务端非 `200` 响应：向 stderr 输出说明（含服务端 `error.code` / `error.message`），进程退出码非 0。
- `tailor push [--token <token>]`：读取当前目录 `tess.toml`，在 `[plugins.<alias>]` 的 `tlb = "..."` 声明中定位 `.tlb` 产物（优先 `dist/` 下与 `[package].name`（`_` 转 `.`）匹配的自产物，其次 `dist/` 下任意声明；仅 `libs/` 等依赖声明不算产物）。`tess.toml` 缺失、无可用产物声明或产物文件不存在时报错并返回非 0。
- 上传时从产物文件名 `<name>.<version>.tlb` 解析包名与版本（按服务端规则校验包名 `[a-z0-9][a-z0-9._-]{0,63}` 与 SemVer 2.0.0），按每片 12288 原始字节分片：`POST /api/v1/packages/{name}/versions/{version}/uploads` 创建会话，逐片 `PUT /api/v1/uploads/{upload_id}/chunks/{index}`（请求体为纯 Base64 文本），最后 `PUT /api/v1/uploads/{upload_id}/complete` 完成入库；中途失败会尽力调用 `DELETE /api/v1/uploads/{upload_id}` 中止会话。
- `--token <token>`：可选，非空时在全部写请求附加 `Authorization: Bearer <token>`（不含换行）；不传 `--token` 时默认使用 `~/.tailor/setting.json` 的 `token` 字段（若有；传入 `--token` 时以参数为准）；配置无令牌且未传参数时不带该头。空 token 或多余参数按参数错误处理。
- 成功输出 `pushed <name>@<version>` 一行，退出码 0；失败输出服务端 `error.code` / `error.message` 并返回非 0。
- `tailor install <package> <version>`：检查当前目录是否存在 `tess.toml`，不存在时报错并返回非 0；校验包名（`[a-z0-9][a-z0-9._-]{0,63}`）与具体 SemVer 2.0.0 版本号（拒绝 `latest` 等别名）。目标文件 `~/.tailor/plugins/<package>/<version>/<package>.<version>.tlb` 不存在时，按 `GET /api/v1/packages/{name}/versions/{version}/download?encoding=base64&offset=<offset>&limit=1048576` 分页下载并写入（每页最多 1 MiB，典型 `.tlb` 单次请求即可下载完成；已存在则跳过下载）；每页下载使用 60 秒读超时并按响应 `Content-Length` 校验响应体完整性，传输失败或响应不完整时按页重试（最多 3 次，非 200 立即失败），持续失败输出含期望/实际字节数的明确错误；随后在 `tess.toml` 的 `[package]` 段写入 `plugins_dir = "~/.tailor/plugins/"`，并追加 `[plugins.<alias>]` 的 `tlb = "<package>/<version>/<package>.<version>.tlb"`（`<alias>` 由包名中的 `.`/`-` 转 `_` 得到）。当 `tess.toml` 中已存在同名别名 `[plugins.<alias>]` 时，检查其 `tlb` 路径中的版本值与命令指定版本：不同（或指向 `libs/...` 等非全局插件路径）则将该 `tlb` 行替换为命令指定版本的全局路径（`<package>/<version>/<package>.<version>.tlb`）并回写 `tess.toml`；版本相同则忽略不改写。其它别名引用同一目标 `tlb` 相对路径时同样忽略不改写，`tess.toml` 无变化时不写回文件。
- `install` 成功输出 `installed <package>@<version>` 一行，退出码 0；参数错误、缺少 `tess.toml`、连接失败、下载响应不完整或服务端非 `200` 响应时向 stderr 输出说明并返回非 0。
- `tailor build`：无参数，读取当前目录 `tess.toml` 自动组织参数并调用 `tessc build`。存在 `[lib].root` 时视为插件库：源为 `[lib].root`、`--plugin-mode` 取生效配置（宿主目标的 `[build.<宿主三元组>].plugin-mode` 优先于 `[build].plugin-mode`，缺省 `dynamic`）、产物 `dist/<包名点分>.<version>.tlb`（包名 `_` 转 `.`，如 `tess_thread` 0.1.0 → `dist/tess.thread.0.1.0.tlb`）；否则视为宿主应用：源为 `src/main.tess`、`--plugin-mode` 取生效配置（宿主目标表优先，缺省 `static`）、Windows 产物 `dist/<包名>.exe`（POSIX 为 `dist/<包名>`）。清单声明 `[plugins.*]` 或显式配置 `plugin-mode`（含目标表）时传入 `--plugin-mode`，否则省略；构建前回显 `> tessc build ...` 命令并确保 `dist/` 存在，透传 `tessc` 的 stdout/stderr；`tessc` 退出码非 0 或无法启动时报错并返回非 0。该命令仅调用 `tessc build`，不自行复制文件；OpenSSL 运行时文件由 `tess.toml` 的按目标 `[build.<三元组>] copy` 在编译阶段由 `tessc` 自动复制到输出目录。`tess.toml` 缺失、缺少 `[package].name`、插件库缺少 version、源文件不存在或 `plugin-mode` 非法时报错并返回非 0；多余参数按参数错误处理。
- `tailor version`：输出当前版本号一行（如 `0.1.0`），不发起网络请求；版本号内置于程序（`src/version.tess`），须与根目录 `VERSION` 及 `tess.toml` 的 `[package].version` 保持一致。多余参数按参数错误处理。

### 构建与验证

根清单 `tess.toml` 以 `plugin-mode = "static"` 静态链接全局插件目录（`[package] plugins_dir = "~/.tailor/plugins/"`）中的 `tess.http/0.2.1/tess.http.0.2.1.tlb` 与 `tess.json/0.1.1/tess.json.0.1.1.tlb`；运行时文件按 v0.6.29 的 `[build.<目标三元组>]` 分平台声明（未写字段回退基础 `[build]`，数组字段整体替换）：

- `[build.x86_64-pc-windows-msvc]`：`copy` 在编译阶段将 `runtime/openssl/win-x64/` 下的 `libssl-3-x64.dll`、`libcrypto-3-x64.dll`、`cert.pem` 复制到输出目录。
- `[build.x86_64-unknown-linux-gnu]`：`ignore-os = true` 允许 Linux 宿主静态消费 Windows 目标的预构建 `.tlb`；`copy` 仅复制 `cert.pem`，不再将 Windows DLL 复制到 Linux 输出目录。

`[build.<目标三元组>]` 需 `tessc` v0.6.29+（旧版 0.6.28 报 `E9004`）：

```bash
tessc fmt src tests
tessc check --diagnostics=json src tests
tessc test --format=json tests/search_logic_test.tess
tessc test --format=json tests/config_logic_test.tess
tessc test --format=json tests/push_logic_test.tess
tessc test --format=json tests/build_logic_test.tess
tessc test --format=json tests/install_logic_test.tess
tessc test --format=json tests/version_logic_test.tess
tessc build --target x86_64-pc-windows-msvc --plugin-mode=static -o dist/tailor.exe src/main.tess  # Windows 宿主
tessc build --target x86_64-unknown-linux-gnu --plugin-mode=static -o dist/tailor src/main.tess    # Linux 宿主
powershell -File build.ps1 [-OutputDir <dir>] [-Platform win|posix]   # 等价构建脚本（按 -Platform 选择 --target，运行时文件由 tess.toml [build.<三元组>] copy 复制）
./build.sh [-o|--output-dir <dir>] [-p|--platform win|posix]          # 等价 POSIX bash 构建脚本（默认输出目录 dist/linux64；默认平台按 OS 环境变量判定，POSIX 为 posix）
dist/tailor.exe search thread
dist/tailor.exe service get
dist/tailor.exe service set http://127.0.0.1:8080
dist/tailor.exe token get
dist/tailor.exe token set secret
dist/tailor.exe push [--token secret]
dist/tailor.exe install tess.thread 0.1.0
dist/tailor.exe build
dist/tailor.exe version
```

`build.ps1` / `build.sh` 的 `-Platform win|posix` 分别映射为 `--target x86_64-pc-windows-msvc` / `x86_64-unknown-linux-gnu`；插件桥接仅支持宿主目标，请使用与当前宿主一致的值（否则报 `E4020`）。

`tess.http.0.2.1` 支持 `http://` 与 `https://`（HTTPS 由 OpenSSL 3 实现，严格校验证书链与主机名）。Windows 下运行时需要 `libssl-3-x64.dll`、`libcrypto-3-x64.dll`（位于 `tailor.exe` 同目录或 PATH）及 CA 证书库（`SSL_CERT_FILE` 指定，或与 DLL 同目录的 `cert.pem` 等）；Linux 构建输出仅复制 `cert.pem`（不复制 Windows DLL），CA 证书库亦可由系统路径 / `SSL_CERT_FILE` 提供。上述运行时文件随仓库放在 `runtime/openssl/win-x64/`，由 `tess.toml` 对应目标三元组的 `[build.<三元组>] copy` 在 `tessc build` 成功编译后自动复制到可执行文件所在目录（`build.ps1`、`build.sh` 与 `tailor build` 均复用该机制，脚本本身不复制文件）；源文件缺失时 `tessc` 报 `E9007`（退出码 2）且不产出构建产物。

退出码：`0` 成功；`1` 编译/测试失败或命令执行失败；`2` 参数/IO/工具链错误。

### 目录结构

```text
tailor/
├── VERSION                      # 版本号（0.1.0，与 tess.toml [package].version 一致）
├── tess.toml                    # 根工程清单（Tess 应用 + 全局插件依赖 + 按目标三元组的 [build.<三元组>] 运行时文件复制清单）
├── build.ps1                    # 极简构建脚本：检查 tessc 后按 -Platform 传 --target 调用 tessc build 产出 dist/tailor.exe（不复制文件，复制由 tess.toml [build.<三元组>] copy 在编译阶段完成）
├── build.sh                     # build.ps1 的 POSIX bash 等价构建脚本（默认输出到 dist/linux64；-o/--output-dir、-p/--platform win|posix）
├── src/
│   ├── main.tess                # CLI 入口：配置初始化、参数解析、service get/set、token get/set、search、push 上传流程、install 下载与清单更新、build 调用 tessc、version、HTTP 请求、JSON 解析
│   ├── config.tess              # 纯逻辑层：配置文件默认内容、路径拼接、URL/令牌校验与归一化、规范配置文本
│   ├── search.tess              # 纯逻辑层：URL 构造、关键词校验、输出格式化、用法说明
│   ├── push.tess                # 纯逻辑层：tess.toml 产物定位、.tlb 文件名解析、分片校验、上传请求构造与输出格式化
│   ├── install.tess             # 纯逻辑层：全局插件路径与相对路径、下载 URL、无损 Base64 解码、tess.toml 插件设置更新与输出格式化
│   ├── build.tess               # 纯逻辑层：tess.toml 最小扫描、宿主/插件库构建计划、tessc 参数与命令回显格式化
│   └── version.tess             # 纯逻辑层：版本号常量与 `version` 输出格式化
├── tests/
│   ├── search_logic_test.tess   # 查询逻辑层单元测试（tessc test）
│   ├── config_logic_test.tess   # 配置逻辑层单元测试（tessc test）
│   ├── push_logic_test.tess     # 发布逻辑层单元测试（tessc test）
│   ├── install_logic_test.tess  # 安装逻辑层单元测试（tessc test）
│   ├── build_logic_test.tess    # 构建逻辑层单元测试（tessc test）
│   └── version_logic_test.tess  # 版本逻辑层单元测试（tessc test）
├── libs/                        # 预构建 .tlb 依赖（tess.http / tess.json / tess.thread / tess.zip）
├── runtime/
│   └── openssl/win-x64/         # OpenSSL 3 运行时文件（libssl-3-x64.dll、libcrypto-3-x64.dll、cert.pem），由 [build.<三元组>] copy 在编译阶段复制到输出目录（Windows 复制 DLL 与 cert.pem，Linux 仅复制 cert.pem）
├── doc/
│   ├── tailor服务API.md         # Tailor Server HTTP API 对接文档
│   ├── Tess开发手册-v0.6.7.md    # 语言与 tessc 工具链手册
│   └── Tess项目规范.md           # L2 插件库工程规范
└── .claude/skills/eazy-rag-*/   # EAZY.RAG 协作技能
```

### 已知限制

- 仅实现 `search`、`service get`、`service set`、`token get`、`token set`、`push`、`install`、`build` 与 `version` 子命令；服务地址与访问令牌通过 `~/.tailor/setting.json` 配置或 `service set` / `token set` 修改，除 `push` 的可选 `--token <token>` 外不提供 `--server` / `--json` / `--help` 选项。
- `token get` 会直接输出明文令牌；配置文件为明文 JSON，请自行保护 `~/.tailor/setting.json` 的访问权限。
- 版本号变更时需人工同步 `VERSION`、`tess.toml` 的 `[package].version` 与 `src/version.tess` 的 `VERSION` 三处。
- `push` 仅读取当前目录的 `tess.toml` 与其中声明的 `dist/` 下 `.tlb` 产物；HTTPS 请求依赖 OpenSSL 3 运行时 DLL 与 CA 证书库（编译阶段按 `tess.toml` 目标表的 `[build.<三元组>] copy` 自动复制到输出目录；移动可执行文件后需自行保证 DLL 位于 exe 同目录或 PATH，并提供 CA 证书或 `SSL_CERT_FILE`）。
- `install` 写入 `tess.toml` 的全局插件目录约定（`[package].plugins_dir = "~/.tailor/plugins/"` 与 `[plugins.<alias>].tlb = "<package>/<version>/<package>.<version>.tlb"`）需使用支持 `plugins_dir` 的 `tessc`（v0.6.22+ 解析并展开 `~`）；旧版 `tessc 0.6.21` 会忽略 `[package].plugins_dir` 且要求 `tlb` 为相对清单目录的现有文件。
- `build` 对 `tess.toml` 采用最小 TOML 文本扫描（仅支持 `key = "string"` 形式的 `[package].name/version`、`[build].plugin-mode`、`[build.x86_64-pc-windows-msvc]`/`[build.x86_64-unknown-linux-gnu]` 的 `plugin-mode`、`[lib].root`），不支持数组/多行字符串等复杂写法；脚本自身不复制文件，运行时文件由 `tessc` 按 `tess.toml` 的 `[build.<三元组>] copy` 在编译阶段复制（`copy` 不参与 `tailor build` 的计划扫描）。
- `[build.<目标三元组>]`（v0.6.29）需 `tessc` v0.6.29+（旧版 0.6.28 报 `E9004`）；`build.ps1` / `build.sh` 按 `-Platform` 传入 `--target`，但插件桥接仅支持宿主目标，跨目标构建报 `E4020`（如 Linux 宿主执行 `./build.sh -p win`）；当前 `tessc` 清单解析仅支持单行数组，`[build.<三元组>] copy` 须写在同一行内。`libs/*.tlb` 为 Windows 目标预构建包，Linux 宿主通过 `[build.x86_64-unknown-linux-gnu] ignore-os = true` 消费并重编译打包源码；`tess.http 0.2.1` 仅打包 Windows 后端（ELF 仍动态引用 `libssl-3-x64.dll`/`libcrypto-3-x64.dll`/`ws2_32.dll`），Linux 运行期网络/TLS 需待插件提供 POSIX 后端。
- Windows 下主目录取 `USERPROFILE`，POSIX 下取 `HOME`；两者均未设置时 CLI 返回错误。
- Windows 下 `std::cli::args()` 按系统 ANSI 代码页返回命令行参数，非 ASCII（如中文）关键词可能无法按 UTF-8 与服务端包名/描述正确匹配；ASCII 关键词不受影响。
