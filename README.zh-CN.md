<p align="center">
  <img src="assets/logo.svg" width="132" alt="LinkSync">
</p>

[English](README.md) · [简体中文](README.zh-CN.md)

# LinkSync

**内容只存一份，任意目录都能用。**

LinkSync 是一个 Windows 小工具：把**源目录**下的一级子文件夹，逐个以**目录联接（Junction）**的形式映射进**目标目录**。文件始终只有一份，目标目录只是"指向"它的入口。

典型场景：把所有的 agent 技能（提示词、规则、脚本、工具）集中放在 `D:\my-skills` 这一个库里，再把每个技能链接到各个工具实际读取的目录——`~\.claude\skills`、`~\.codex\skills`、`~\.gemini\skills`、项目的 `.cursor\rules` 等等。磁盘上只占一份空间，只需维护一个位置，不用再手动同步。

```
D:\my-skills\                       C:\Users\you\.claude\skills\
├─ pdf-tools\      ───────────►     ├─ pdf-tools\      → D:\my-skills\pdf-tools
├─ web-search\     ───────────►     ├─ web-search\     → D:\my-skills\web-search
└─ code-review\    ───────────►     └─ code-review\    → D:\my-skills\code-review
                                     （三个都是 Junction，不是副本）
```

## 为什么不直接复制

|                              | 复制 | 符号链接 | Junction（本工具） |
| ---------------------------- | :--: | :------: | :----------------: |
| 额外占用磁盘                 |  ×N  |   无     |        无          |
| 改一处，所有位置同步生效     |  ✗   |    ✓     |         ✓          |
| 需要管理员权限 / 开发者模式  |  –   | 通常需要 |       不需要       |
| 资源管理器、终端、普通程序可用 | ✓  |    ✓     |         ✓          |

Junction 是文件系统层面的重定向：任何程序打开那个路径，拿到的都是真实文件——没有复制，也不需要任何包装脚本。

## 环境要求

- Windows 10 / 11，目标位于本地 **NTFS** 卷
- Windows PowerShell 5.1（系统自带）或 PowerShell 7+
- 免安装、无依赖——两个文件就是全部
- 控制台输出为中文；日志标签（`CREATE`、`SKIP`、`SYNC_ADD`、`LIST_OK` 等）是英文

> Junction 是 Windows / NTFS 的特性。macOS 和 Linux 请直接用 `ln -s`。

## 文件说明

```
linksync/
├─ LinkSync.bat    # 双击即可运行的启动器，把参数原样转交给脚本
├─ LinkSync.ps1    # 工具本体（v1.0.8）
├─ README.md       # English
├─ README.zh-CN.md # 本文件
└─ LICENSE         # MIT
```

`LinkSync.bat` 内部使用 `-ExecutionPolicy Bypass` 调起 PowerShell，所以不需要改系统的脚本执行策略。双击（不带参数）会直接显示内置帮助。

## 快速开始

```bat
:: 1. 先预览——不创建、不移动、不删除任何东西
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -WhatIf

:: 2. 确认无误后执行
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills"
```

也可以直接调 PowerShell：

```powershell
.\LinkSync.ps1 -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -WhatIf
```

`~` 会自动展开为用户目录，所以 `"~\.claude\skills"` 和 `"C:\Users\you\.claude\skills"` 等价。路径里有空格时加引号即可。

`-SyncNow` 是 `-Action sync -SyncBack` 的简写：补建缺失的链接、清掉失效的链接，并把目标目录里原本就存在的真实文件夹收编进源库。日常就用它。

## 动作（-Action）

| 动作     | 说明                                                                                                                      |
| -------- | ------------------------------------------------------------------------------------------------------------------------- |
| `create` | 为 `-Src` 下每个一级子文件夹，在 `-Dst` 里建立同名 Junction；目标已存在的条目跳过。                                       |
| `sync`   | 双向对齐：源里新增的建链接；目标里名字在源中找不到对应目录的 Junction 会被删掉（目标按镜像管理）。配合 `-SyncBack` 时，目标里的真实文件夹先搬进源，再原地建链接。 |
| `clean`  | 只清理**失效**的 Junction（链接在、目标不存在）。正常链接和真实文件夹不动。                                                |
| `prune`  | 删除 `-Dst` 里**全部** Junction，真实目录和文件保留。                                                                      |
| `list`   | 列出 `-Dst` 一级条目的状态：正常链接 / 失效链接 / 真实目录 / 普通文件。只读。                                             |

## 参数

| 参数                | 适用动作          | 说明                                                                                                     |
| ------------------- | ----------------- | -------------------------------------------------------------------------------------------------------- |
| `-Src <路径>`       | `create`、`sync`  | 源库。它的一级子文件夹就是被链接的对象。                                                                 |
| `-Dst <路径>`       | 全部              | 目标目录。`create` / `sync` 时若不存在会自动创建。                                                       |
| `-WhatIf`           | 全部              | 预览模式：只打印将要发生的操作，不改文件系统。**建议每次都先跑这个。**                                   |
| `-SyncBack`         | `sync`            | 把目标里同名的真实文件夹搬进源，再原地建 Junction。同名冲突自动跳过，绝不覆盖。                          |
| `-AllowCrossDrive`  | `sync` + SyncBack | 允许上述搬移跨盘符。默认禁止，因为跨盘的"移动"实际是复制 + 删除，风险高。                                |
| `-Strict`           | `sync`            | SyncBack 之后，如果目标里还残留源中没有的真实文件夹，直接以退出码 1 失败。适合放进脚本做校验。           |
| `-SyncNow`          | —                 | 等价于 `-Action sync -SyncBack`。                                                                         |
| `-NoColor`          | 全部              | 关闭彩色输出，适合管道重定向和写日志。                                                                   |
| `-Help`             | —                 | 打印帮助。                                                                                               |

## 常见用法

### 1. 一个技能库，喂给多个 agent

```bat
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills"
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.codex\skills"
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.gemini\skills"
```

在 `D:\my-skills` 里加一个技能，重跑一次，每个 agent 目录立刻都能看到；从库里删掉，重跑一次，各处的失效链接同步消失。数据自始至终只有一份。

### 2. 把目标目录里已有的文件夹收编进库

`~\.claude\skills` 里已经有一堆真实文件夹，现在想让源库成为唯一事实来源：

```bat
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -Strict -WhatIf
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -Strict
```

SyncBack 会把每个真实文件夹搬进源库，然后原地留一个 Junction。如果 `D:\my-skills` 里已有同名文件夹，则跳过——不合并、不覆盖，并打印冲突。加 `-Strict` 后，只要还残留未纳管的真实文件夹，本次运行就以失败告终，很适合写进自动化脚本。

### 3. 动手之前先体检

```bat
LinkSync.bat -Action list  -Dst "~\.claude\skills"
LinkSync.bat -Action clean -Dst "~\.claude\skills" -WhatIf
LinkSync.bat -Action clean -Dst "~\.claude\skills"
```

`list` 告诉你哪些是链接、哪些坏了、哪些是真实目录；`clean` 只清坏的那些，源库永远不碰。

### 4. 项目内的局部链接

```bat
LinkSync.bat -Action create -Src "D:\shared\rules" -Dst "D:\repo\.cursor\rules"
```

多个仓库共用一套规则时很方便——但请先看下面关于 Git 的注意事项。

### 5. 推倒重来，但数据不丢

```bat
LinkSync.bat -Action prune -Dst "~\.claude\skills" -WhatIf
LinkSync.bat -Action prune -Dst "~\.claude\skills"
```

所有 Junction 被移除，目标里每一个真实目录和文件都原样保留，源库完全不受影响。

## 实现说明

- 链接由 `cmd /c mklink /J` 创建——是真正的 NTFS Junction，不是快捷方式，也不是符号链接。
- **只处理一级目录**，从不递归，因此在大目录上也很安全，更不会顺着刚建好的链接钻进源数据里。
- 名称比较不区分大小写，与 Windows 语义一致。
- `create` / `sync` 会自动创建缺失的 `-Dst`；其它动作要求 `-Dst` 已存在。
- 非管理员权限下创建链接时会给出提示。Junction 通常并不需要提权，这行提示是为权限受限的机器准备的。
- `-WhatIf` 不产生任何文件系统写入。
- 成功退出码为 `0`；参数错误、链接创建/删除失败或 `-Strict` 校验失败返回非 0，方便嵌入脚本和 CI。

## 安全模型

LinkSync 的设计围绕几条硬性规则：

1. **只删链接，不删数据。** 包括 `prune` 在内，所有动作都不会动目标目录里的真实文件夹和文件。
2. **绝不覆盖。** SyncBack 遇到源里已有的同名文件夹就跳过，并报告冲突。
3. **跨盘移动默认禁止。** 除非显式传 `-AllowCrossDrive`——因为在 Windows 上跨盘"移动"其实是复制 + 删除，值得你专门做一次决定。
4. **先预览。** `-WhatIf` 会明确打印将要创建、移动、删除的每一条。
5. **天然不递归**，所以即使出错，影响范围也只在一级目录之内。
6. **源和目标不能重叠。** `create` / `sync` 检测到两者互相嵌套时会直接拒绝执行——否则会把目录链接进自己的子目录，形成无限循环。

需要清醒认识的一点：Junction 是真实的文件系统对象，会"跟着走"的备份或同步工具会把同一份数据复制两遍。见下文。

## 日志

每次运行都会往 `LinkSync.ps1` 同目录的 `link_log.txt` 追加记录（首次运行即创建，跑 `-Help` 也会创建）。单文件达到 10 MB 自动滚动为 `link_log.old.txt`——只留一份备份，下次滚动时覆盖。加 `-NoColor` 可以让控制台输出适合管道重定向。

日志里会有本机绝对路径，已由 `.gitignore` 覆盖（`link_log*.txt`、`*.log`），不要提交、也不要随发布包分发。不确定时用 `git status --ignored` 检查。

## 已知限制

- **只管 Junction。** 目标里的**目录符号链接**不归本工具管理：`list` 会显示成 `LIST_SYMLINK`，`create` / `sync` / `clean` / `prune` 都不会创建、搬动或删除它。不建议在同一个目录里混用两类链接。
- **一个目标只对一个源库。** `sync` 会删掉名字在 `-Src` 中找不到的**任何** Junction，哪怕它指向别处。一个目标目录只指向一个源库。
- **仅本地 NTFS。** Junction 目标必须在本地 NTFS 卷上，网络共享、FAT/exFAT 都不支持。
- **只看一级、只看可见项。** 只处理顶层子文件夹，且沿用 `Get-ChildItem` 的语义——隐藏/系统条目会被跳过。
- **路径长度。** 超过经典 260 字符限制的路径可能在 `mklink` 阶段失败，本工具没有长路径特殊处理。

## 常见问题

**提示"在此系统上禁止运行脚本"。**
用 `LinkSync.bat`——它已经带上 `-ExecutionPolicy Bypass`。或者自己这样调：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\LinkSync.ps1 -Action list -Dst "~\.claude\skills"
```

从网上下载的文件还可以先 `Unblock-File .\LinkSync.ps1`。

**出现 `CREATE_FAIL`，或链接建了但打不开。**
Junction 要求目标位于本地 NTFS 卷。网络共享、FAT/exFAT 以及部分虚拟化目录都不支持。请确认目标目录有写权限，必要时用管理员终端再试。

**链接突然变成失效状态（`LIST_BROKEN` / `DEL_BROKEN`）。**
源文件夹被移动、改名或删除了。把 `-Src` 指向新位置重跑 `sync`，或者用 `clean` 清掉死链。

**备份工具现在把数据备份了两份。**
多数备份和云同步客户端会跟随 Junction。把目标里被链接的目录排除掉，改为备份源库——那份才是真正要保的数据。

**Git 把链接里的内容也算进了仓库。**
Git 会把 Junction 当成普通目录，并把里面的内容全部索引进来。不要把链接放进需要提交的仓库；确实需要时，把链接名加进 `.gitignore`。这也是"项目内局部链接"（用法 4）应当谨慎使用的主要原因。

**在资源管理器里删掉 Junction，数据会没吗？**
不会。删除 Junction 只移除链接本身，目标文件夹及其内容原封不动——LinkSync 内部的删除动作也是这个语义。

## 参与贡献

欢迎提 issue 和 PR。整个工具就是一个 PowerShell 文件——请保持零依赖、纯 Windows 原生实现；改动前先用 `-WhatIf` 在真实数据上验证一遍。

## 许可证

[MIT](LICENSE) © 2026 Oscar Wang
