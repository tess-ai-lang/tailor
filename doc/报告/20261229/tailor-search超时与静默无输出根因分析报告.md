# tailor search 间歇性超时与静默无输出根因分析报告

- 日期：2026-12-29
- 分析对象：Tailor CLI（`tailor search tess`），已安装可执行文件 `C:\Users\郑琳\AppData\Local\Programs\Tess\tailor.exe`
- 工具链环境：`tessc 0.6.21.0`、Tess 运行时 0.6.21、`libs/tess.http.0.2.0.tlb`、`libs/tess.json.0.1.1.tlb`、OpenSSL 3（`libssl-3-x64.dll` / `libcrypto-3-x64.dll`）
- 结论性质：**已复现，已定位到具体指令与源码位置**（非推测）

---

## 1. 结论摘要

原始现象由**两个独立问题**组成，且交替出现：

| 现象 | 实际含义 | 退出码（Git Bash / PowerShell） | 根因 |
| --- | --- | --- | --- |
| 直接返回提示符、无任何输出 | **进程崩溃**（访问违例，不是“没搜到结果”） | `139` / `-1073741819`（`0xC0000005`） | `tess.http 0.2.0` 的 TLS 读取路径把 C `int` 返回值 `-1` 零扩展成 `0x00000000FFFFFFFF`（4294967295），被当作“读取到 4294967295 字节”，`buffer_to_bytes` 越界读取 8192 字节缓冲区直至访问未提交内存页 |
| `error: timeout: connect timed out` | TCP 建连阶段 10 秒超时（网络/服务端不可达） | `1` | 本机到 `tailor.tessc.org:443`（`103.149.91.177`）的 TCP 建连间歇失败；另 `tess_net` 的 Windows 非阻塞 `connect` 未监听 `select` 的 `exceptfds`，导致连接被拒绝/立即失败时也拖满 10 秒并统一报成 `connect timed out` |
| 正常输出表格 | 服务端正常响应 200 | `0` | — |

正常输出应为：无结果时输出 `no packages found`（`src/search.tess` 的 `format_empty()`），有结果时输出表头与行；因此“零输出”绝不可能是搜索结果分支产生的。

---

## 2. 测试过程与结果

### 2.1 网络连通性探测（curl）

对 `https://tailor.tessc.org/api/v1/packages?q=tess` 连续探测 3 次（超时 8～10s）：

| 次数 | 结果 | 建连耗时 | TLS 握手完成 | 总耗时 |
| --- | --- | --- | --- | --- |
| 1 | `curl: (28) Connection timed out` | 未建连 | 否 | 8.0s |
| 2 | `curl: (28) Connection timed out` | 未建连 | 否 | 9.9s |
| 3 | HTTP 200 | 0.134s | 0.349s | 1.2s |

说明：目标服务器 `tailor.tessc.org` 解析为单个 A 记录 `103.149.91.177`；本机到该地址的 TCP 建连本身存在高概率丢包/超时（2/3 失败），属于网络侧不稳定，后续失败是“建连成功之后 TLS 读取阶段”的另一个问题。

### 2.2 真实服务多次运行统计

使用已安装的 `tailor.exe search tess` 多批次实测（真实 `~/.tailor/setting.json`，默认 `https://tailor.tessc.org`）：

| 批次 | 运行次数 | rc=0 正常表格 | rc=1 `error: timeout: connect timed out` | rc=139 无输出（崩溃） |
| --- | --- | --- | --- | --- |
| 第 1 批 | 5 | 2 | 0 | 3 |
| 第 2 批 | 3 | 3 | 0 | 0 |
| 第 3 批 | 12 | 8 | 3（10s / 10s / 11s） | 1（18s） |
| 第 4 批 | 10 | 5 | 2（10s / 10s） | 3（11s / 11s / 18s） |
| 合计 | 30 | 18 | 5 | 7 |

- 所有 `rc=139` 的运行：标准输出与标准错误**完全为空**，耗时约 10～20 秒。
- 所有 `rc=1` 的运行：耗时约 10 秒，stderr 为 `error: timeout: connect timed out`。
- 正常运行的输出示例：

```text
NAME	LATEST	VERSIONS	DESCRIPTION
tess.net	0.1.3	1	
```

### 2.3 Windows 事件日志确认崩溃

`Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000}` 多次记录到完全一致的异常：

```text
出错应用程序名称： tailor.exe，版本： 0.0.0.0
出错模块名称： tailor.exe
异常代码： 0xc0000005
错误偏移： 0x00000000000c1789
```

结论：无输出不是逻辑分支，而是进程在打印前发生访问违例（`EXCEPTION_ACCESS_VIOLATION`），PowerShell 对未处理崩溃不打印提示，仅表现为空输出；此时 `$LASTEXITCODE` 为 `-1073741819`（Git Bash 下信号化显示为 `139`）。

### 2.4 隔离失败场景测试

通过隔离 `USERPROFILE` 指向临时目录（不触碰真实 `~/.tailor/setting.json`）构造各类失败：

| 用例 | server_url | 预期故障阶段 | 实测结果 |
| --- | --- | --- | --- |
| A | `https://10.255.255.1:443`（黑洞地址） | TCP connect 超时 | `rc=1`，10s，`error: timeout: connect timed out`；重复 6 次均一致，**不崩溃** |
| B | `https://127.0.0.1:1`（端口拒绝） | TCP connect 被拒 | `rc=1`，10s，`error: timeout: connect timed out` |
| C | `http://10.255.255.1:80`（明文黑洞） | TCP connect 超时 | `rc=1`，10s，`error: timeout: connect timed out` |
| D | `http://127.0.0.1:1`（明文端口拒绝） | TCP connect 被拒 | `rc=1`，10s，`error: timeout: connect timed out` |

观察：
1. 只要失败发生在 **TCP 建连阶段**，程序都能正常返回 `rc=1` 和错误文本（不会崩溃）。
2. 连接被拒绝（B/D）也耗时 10 秒并报成 `connect timed out`：`tess_net/win.tess` 的非阻塞 `connect` 用 `select` 只监听 `writefds`，未监听 Windows 下反映失败连接的 `exceptfds`，因此失败连接一直等到 10s 超时，而不是立即读取 `SO_ERROR` 报告真实原因。

### 2.5 本地 TLS 服务器确定性复现（关键验证）

在临时目录搭建本地 HTTPS 服务（自签证书含 `IP SAN 127.0.0.1`，通过 `SSL_CERT_FILE` 指定信任该证书；`server_url = https://127.0.0.1:18443`），完成 TLS 握手并收到请求后分两种模式：

| 服务端行为 | 实测结果 |
| --- | --- |
| 正常返回 `HTTP/1.1 200` + `{"total":0,"packages":[]}` | `rc=0`，即时输出 `no packages found`，无错误 |
| 完成握手并读完请求后**保持沉默 30 秒**（不发送响应） | **10 秒后 `rc=139`、标准输出与标准错误全空，与线上现象完全一致** |

该复现与网络抖动无关，100% 稳定触发，证明崩溃发生在“TCP 与 TLS 已建立成功、但 TLS `SSL_read` 读取失败”的路径上。10 秒恰好等于 `tess.http::default_timeout_ms()` = 10000ms 的 `SO_RCVTIMEO` 接收超时。

### 2.6 崩溃现场定位（符号与指令级）

1. **映射二进制符号**：用仓库源码 `tessc build --plugin-mode=static` 重建（`output/tailor_cur.exe`，与已安装 `tailor.exe` 同为 1,631,232 字节，仅 2 个字节不同，代码布局一致）；用 `--emit-asm --no-link` 导出汇编；用 `--emit-obj --no-link` 导出 COFF 后用 `tess-objdump` 获取符号表，并用 `tess-link --print-map` 获取最终地址映射。
2. **自研调试器捕获异常**（Windows `WaitForDebugEvent` + `GetThreadContext` + `ReadProcessMemory`），实际捕获到崩溃：
   - 异常：`0xC0000005`，访问类型 `0`（读），故障地址 `0x0000027846858000`
   - `RIP` 的 RVA = `0xC1789` → `tess_fn_tls_common__load_u8_at + 0x121`（`movzbq (%rax), %rax`，即读取越界地址）
   - 关键寄存器：`RAX = 0x0000027846858000`（即 `buf + offset`）
   - 栈回溯（按对象符号表还原）：

| 帧 | RVA | 符号 |
| --- | --- | --- |
| 崩溃点 | `0xC1789` | `tls_common::load_u8_at +0x121` |
| 帧 0 | `0xBF933` | `tls_common::buffer_to_bytes +0x1b4`（调用 `load_u8_at`） |
| 帧 1 | `0xBD0D4` | `tls::impl_read +0x9b4`（源码 `tls.tess:189` 调用 `buffer_to_bytes`） |
| 帧 2 | `0x172A9` | `client::read_text_chunk` |
| 帧 3 | `0x164B7` | `client::read_response_over` |
| 帧 4 | `0x14DDA` | `client::impl_request_tls` |
| 帧 5 | `0x15E8D` | `client::impl_request_url` |

3. **读取崩溃帧局部变量**（`tls::impl_read` 栈帧 `rbp = 0x...d590`）：

| 变量 | 栈槽 | 实际值 | 含义 |
| --- | --- | --- | --- |
| `ssl` | `rbp-1704` | `0x278489067f0` | SSL* 句柄 |
| `buf` | `rbp-1712` | `0x00000278468542f0` | 本次分配的读缓冲区（大小 = `max_len`） |
| `rc` | `rbp-1728` | **`0x00000000FFFFFFFF`** | `SSL_read` 的返回值被零扩展成 4294967295 |
| `max_len` | `rbp-1672` | `0x2000`（8192） | 缓冲区实际大小 |
| `timeout_ms` | `rbp-1680` | `0x2710`（10000） | 接收超时 |

- 校验：`buf + 0x3d10 = 0x278468542f0 + 0x3d10 = 0x27846858000`（即故障地址）。`buffer_to_bytes` 的循环下标已走到 `15632`，远超缓冲区大小 `8192`，说明 `buffer_to_bytes(buf, rc)` 收到的是一个巨大的长度。
- 另一组崩溃样本中同样成立：`buf = 0x1f211c42170`，故障地址 `0x1f211c46000`（页边界），偏移 `0x3e90 = 16016`，`rc` 槽同样为 `0x00000000FFFFFFFF`。

---

## 3. 根因分析

### 3.1 根因 A：TLS `SSL_read` 失败返回值 `-1` 被零扩展，越界读取导致进程崩溃（直接造成静默无输出）

调用链与源码位置（`libs/tess.http.0.2.0.tlb` 内置源码）：

1. `src/tls_win.tess`：

```tess
extern "libssl-3-x64.dll" fn SSL_read(ssl: Int, buffer: Int, num: Int) -> Int;

pub fn ssl_read(ssl: Int, buffer: Int, len: Int) -> Int {
    var rc: Int = 0;
    unsafe {
        rc = SSL_read(ssl, buffer, len);
    };
    return rc;
}
```

2. `src/tls.tess` 的 `impl_read`（约 172～240 行，关键分支）：

```tess
let buf = backend::alloc_zero(max_len);          // max_len = 8192
...
backend::sock_set_timeouts(sock, timeout_ms);    // 10000ms
while (true) {
    backend::ssl_clear_errors();
    let rc = backend::ssl_read(ssl, buf, max_len);
    if (rc > 0) {                                 // ← 问题分支
        let out = common::buffer_to_bytes(buf, rc);   // tls.tess:189
        backend::free_mem(buf);
        return ok(out);
    }
    let code = backend::ssl_get_error(ssl, rc);
    if (rc == 0 || code == SSL_ERROR_ZERO_RETURN) { ... }
    ...
```

3. `src/tls_common.tess`：

```tess
pub fn load_u8_at(ptr: Int, offset: Int) -> Int {
    var value: Int = 0;
    unsafe { value = load_u8(ptr + offset); };
    return value & 0xFF;
}

pub fn buffer_to_bytes(buffer: Int, length: Int) -> [UInt8] {
    var out: [UInt8] = [];
    var i = 0;
    while (i < length) {
        out.push(load_u8_at(buffer, i) as UInt8);
        i += 1;
    }
    return out;
}
```

原因链：

- OpenSSL 的 `SSL_read` 声明返回 C `int`（32 位有符号）。读取超时（`SO_RCVTIMEO=10s` 触发 `WSAETIMEDOUT`）、对端 RST/异常关闭等失败场景下，`SSL_read` 返回 `-1`（EAX = `0xFFFFFFFF`）。
- Tess 的 `extern fn` 仅支持 64 位 `Int` 返回；Windows x64 调用约定下 32 位返回值只保证 EAX，写入 EAX 时高 32 位被清零，插件直接按 64 位 `Int` 读取，得到 `0x00000000FFFFFFFF` = **4294967295**，而不是 `-1`。
- `tls.tess` 先执行 `if (rc > 0)`：`4294967295 > 0` 为真，于是走“成功读取”分支，把 `rc` 当作读取字节数传给 `buffer_to_bytes(buf, rc)`。
- `buffer_to_bytes` 从 8192 字节的 `buf` 连续读取 40 多亿字节，很快越过已分配的堆内存页边界，触发访问违例 `0xC0000005`；崩溃发生在任何 `print` 之前，因此终端**无任何输出**、退出码为非零异常码。

触发条件解释（为什么间歇）：
- 正常响应：`SSL_read` 返回实际字节数（>0 且 ≤ 8192）→ 一切正常。
- 连接在 TLS 建立后读响应阶段超时/被重置/异常关闭：`SSL_read` 返回 `-1` → 误判为 4294967295 字节 → 崩溃。线上崩溃耗时 11s / 18s 分别对应“快速建连 + 10s 读取超时”与“慢建连 + 10s 读取超时”。
- 若在 TCP 建连阶段就失败，则不会进入 TLS 读取，因此只得到 `error: timeout: connect timed out`（rc=1），与用例 A～D 一致。

### 3.2 根因 B：`error: timeout: connect timed out` 来自 TCP 建连超时（及错误分类缺陷）

- 错误文本 `timeout: connect timed out` 由 `tess_net` / `tls_win::tcp_connect` 的 `connect_with_timeout` 在等待 10 秒后产生，属于网络层 TCP 建连失败。
- 本机实测到 `tailor.tessc.org:443` 的建连本身存在高概率超时（curl 3 次 2 次超时），说明链路/服务端入口不稳定是直接外部原因。
- 代码层面存在错误处理缺陷（放大了误报）：`tls_win.tess` 与 `deps/tess_net/win.tess` 的非阻塞连接只对 `writefds` 调用 `select`，Windows 下连接失败应在 `exceptfds` 上就绪，导致 `connect refused` 等快速失败也拖满 10 秒并被归类为 `timeout: connect timed out`（用例 B/D 中 `127.0.0.1:1` 拒绝连接也耗时 10s 报同一错误）。
- 同样的 32 位返回值零扩展问题也潜伏在其它返回 C `int` 的 FFI 声明中（见 3.3）。

### 3.3 同类潜在风险点（同一根因类别，建议一并修复）

| 位置 | 问题 |
| --- | --- |
| `tls_win.tess::ssl_write` → `tls.tess::impl_write_all` | `SSL_write` 失败返回 `-1` → 零扩展为 `4294967295`；`if (rc > 0)` 为真 → `offset += 4294967295` 直接跳出循环并 `return ok(offset)`，把写失败当成功（`tailor push` 的 HTTPS 上传受影响） |
| `tls_win.tess::ssl_connect` | 失败返回 `-1` 零扩展；当前握手判断 `rc == 1` 碰巧不误判，但传给 `SSL_get_error` 的 64 位值不规范，依赖低 32 位巧合正确 |
| `deps/tess_net/win.tess` 的 `send` / `recv` / `select` | `send`/`recv` 的 `SOCKET_ERROR = -1` 零扩展后 `sent < 0` / `got < 0` 判断失效（`recv` 可把 4294967295 当成长度返回，明文 HTTP 路径存在同类越界风险；`send` 误判成功） |

---

## 4. 修复建议

### 4.1 修复根因 A（必须，解决静默崩溃）

在 `tls_win` 的 OpenSSL 包装层对所有返回 C `int` 的外部函数做 32 位符号扩展（Tess 无 `Int32` 返回值 FFI 形式，需显式归一化）：

```tess
// 把 32 位 int 返回值（位于低 32 位、高 32 位被清零）还原为有符号 Int
fn sign_extend_i32(value: Int) -> Int {
    let sign_bit = 0x80000000;
    if ((value & sign_bit) != 0) {
        return value - 0x100000000;
    }
    return value;
}
```

（上述为示意写法，落地时按 Tess 位运算语法与 `tessc test` 验证。）对 `ssl_read`、`ssl_write`、`ssl_connect`、`ssl_get_error`、`SSL_CTX_*` 等 int 返回包装统一返回 `sign_extend_i32(rc)`；`tess_net/win.tess` 中 `send`、`recv`、`connect`、`select` 等同样处理。

同时建议加固 `tls.tess::impl_read` 的防御性检查：

- 在 `buffer_to_bytes(buf, rc)` 之前校验 `rc > 0 && rc <= max_len`，不满足按协议/IO 错误处理（返回 `tls: read failed` 等），避免任何异常返回值导致越界。
- `impl_write_all` 中同样校验 `rc > 0 && rc <= total - offset`。

临时规避（无法立即更新插件时）：在未修复的版本中客户端无本地规避手段，只能重试；建议尽快发布新插件版本。或者若上游允许，对 `tls.tess` 将 `if (rc > 0)` 改为同时判断 `rc <= max_len`，可立即阻断崩溃（错误会被后续 `ssl_get_error` 处理为 `timeout: tls read`）。

### 4.2 修复根因 B（提升诊断准确度）

- `connect_with_timeout` 在 Windows 上 `select` 同时监听 `writefds` 与 `exceptfds`；任一就绪即用 `getsockopt(SO_ERROR)` 取真实错误码并立即返回 `connection refused` / `network unreachable` 等，不再统一等满 10 秒误报 `timeout: connect timed out`。
- `tcp_connect` 可对多地址总等待时间做预算控制，避免多地址逐个等满超时。
- 服务端/网络侧：`tailor.tessc.org` 的建连丢包问题需要检查线路/反代；客户端可提供重试或可配置备用地址（当前契约仅有 `tailor service set <server_url>`）。

### 4.3 回归验证用例（建议纳入测试）

1. 本地 TLS 服务正常响应 → `rc=0` 且输出正确（已验证）。
2. 本地 TLS 服务完成握手后沉默（读超时）→ 应输出 `error: timeout: tls read`、`rc=1`，**不得崩溃/不得无输出**（当前实测：10 秒后 `rc=139` 空输出）。
3. 本地 TLS 服务发送部分响应后 RST / 提前关闭 → 应输出明确错误、`rc=1`。
4. 本地 `127.0.0.1` 未监听端口 → 应立即输出 `connection refused` 类错误而非 10 秒 `connect timed out`。
5. `tailor push` 的 HTTPS 在服务端提前断开时，`SSL_write` 失败应报错并以非零退出码返回。

---

## 5. 附录：原始证据摘要

### 5.1 崩溃寄存器与栈（自研调试器捕获）

```text
CRASH rip=00007ff695fb1789 base=00007ff695ef0000 rva=c1789 fault=0000027846858000 access=0
REGS rax=0000027846858000 rcx=0000000000003d10 rdx=00007ff69606bb48 rsp=000000de68bfcc40 rbp=000000de68bfcd00
...
FRAME 0 rbp=000000de68bfcd00 ret=00007ff695faf933 rva=0xbf933   -> tls_common::buffer_to_bytes +0x1b4
FRAME 1 rbp=000000de68bfce60 ret=00007ff695fad0d4 rva=0xbd0d4   -> tls::impl_read +0x9b4
FRAME 2 rbp=000000de68bfd590 ret=00007ff695f072a9 rva=0x172a9   -> client::read_text_chunk
FRAME 3 rbp=000000de68bfd730 ret=00007ff695f064b7 rva=0x164b7   -> client::read_response_over
FRAME 4 rbp=000000de68bfdca0 ret=00007ff695f04dda rva=0x14dda   -> client::impl_request_tls
FRAME 5 rbp=000000de68bfdf90 ret=00007ff695f05e8d rva=0x15e8d   -> client::impl_request_url
```

`tls::impl_read` 帧内局部变量（`rbp=0x...d590`）：
`[rbp-1712]=buf=0x278468542f0`，`[rbp-1728]=rc=0x00000000ffffffff`，`[rbp-1672]=max_len=0x2000`，`[rbp-1680]=timeout_ms=0x2710`。

### 5.2 本地复现命令概要

```bash
# 生成含 IP SAN 的自签证书（临时目录，不写入仓库）
openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem \
  -days 2 -subj "/CN=127.0.0.1" -addext "subjectAltName=IP:127.0.0.1"

# 临时配置：server_url = https://127.0.0.1:18443（隔离 USERPROFILE）
# 服务端模式：
#   ok    -> 正常返回 HTTP 200 JSON
#   stall -> 完成 TLS 握手并读完请求后保持连接不响应
# 运行：
USERPROFILE=<临时目录> SSL_CERT_FILE=<cert.pem> tailor.exe search tess
```

实测：
- `ok` 模式：`rc=0`，输出 `no packages found`；
- `stall` 模式：耗时 10s，`rc=139`，stdout/stderr 全空（退出码对应 `0xC0000005`）。

### 5.3 相关本地文件与产物

- 仓库源码：`src/main.tess`（`run_search` 调用 `tess_http::get`）、`src/search.tess`（空结果输出 `no packages found`）
- 插件内置源码（`libs/tess.http.0.2.0.tlb`）：`src/tls.tess`、`src/tls_win.tess`、`src/tls_common.tess`、`src/client.tess`、`src/deps/tess_net/win.tess`
- 说明：本次分析只在 `output/` 临时生成重建产物与汇编/对象文件用于符号映射，未修改任何仓库源码与 `libs/*.tlb`。
