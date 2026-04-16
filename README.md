# qssh

> Termux 下的交互式 SSH / SFTP 快捷连接工具。

`qssh` 是一个面向 **Android Termux** 的 Bash 小工具，用来把常用远程主机整理成可复用配置，通过菜单或命令行快速发起 **SSH** 或 **SFTP** 连接。

适合这样的场景：

- 手机上经常连多台服务器
- 不想每次重复输入主机、端口、用户名
- 想在同一套配置里同时支持 SSH 与 SFTP
- 需要命令行直连，也想保留交互式菜单

---

## 特性

- 支持 **交互式菜单** 和 **CLI 命令行** 两种使用方式
- SSH / SFTP 连接
- 密钥认证 / 密码认证（连接时输入或保存到本地）
- 配置列表展示主机、端口、认证方式
- 彩色输出，适合 Termux 触屏环境
- 首次连接默认 `StrictHostKeyChecking=accept-new`
- 配置文件权限自动收紧为 `600`
- 首次运行自动安装到 `$PREFIX/bin/qssh`
- 自带回归测试脚本

---

## 运行环境

- Android + [Termux](https://termux.dev/)
- Bash
- OpenSSH（提供 `ssh` / `sftp`）
- `sshpass`（仅密码认证时需要）

缺少依赖时脚本会提示自动安装。

---

## 安装

```bash
chmod +x qssh.sh
./qssh.sh
```

脚本首次运行时会自动安装到 `$PREFIX/bin/qssh`，之后可直接执行 `qssh`。

如需手动准备依赖：

```bash
pkg update && pkg install openssh sshpass
```

---

## 使用方式

### CLI 命令行模式

```bash
qssh ssh myserver          # 直连指定配置
qssh sftp myserver         # SFTP 直连指定配置
qssh ssh                   # 交互选择后 SSH 连接
qssh sftp                  # 交互选择后 SFTP 连接
qssh add                   # 添加配置
qssh edit                  # 编辑配置
qssh delete                # 删除配置
qssh list                  # 列出所有配置
qssh help                  # 显示帮助
```

### 交互式菜单模式

直接运行 `qssh`（不带参数）进入交互菜单：

```text
1) 添加配置      新建连接配置
2) SSH 连接      打开远程终端
3) SFTP 连接     进入文件传输会话
4) 编辑配置      修改主机、端口、认证
5) 删除配置      移除已有配置
0) 退出          结束程序
```

### SFTP 会话常用命令

进入 SFTP 后可使用：

```text
pwd / lpwd          远程 / 本地当前目录
ls / lls            远程 / 本地列表
put file.txt        上传文件
get remote.log      下载文件
mkdir backup        创建远程目录
exit                退出会话
```

---

## 配置文件

路径：`~/.ssh/qssh.ini`（权限 `600`，自动创建）

### 密钥认证

```ini
[server-prod]
username = root
hostname = 192.168.1.10
port = 22
auth_type = key
auth_value = /data/data/com.termux/files/home/.ssh/id_rsa
```

### 密码认证（保存密码）

```ini
[server-test]
username = admin
hostname = 10.0.0.8
port = 22
auth_type = password_saved
auth_value = your-password
```

### 密码认证（连接时输入）

```ini
[server-temp]
username = ubuntu
hostname = demo.example.com
port = 22
auth_type = password_prompt
auth_value =
```

---

## 认证方式

| 方式 | 说明 | 安全性 |
|------|------|--------|
| 密钥认证 | 使用 SSH 私钥文件，推荐长期使用 | 高 |
| 密码（连接时输入） | 每次连接手动输入，不写入配置 | 中 |
| 密码（保存到本地） | 密码明文存储在配置文件中 | 低 |

密码认证通过 `sshpass -e` + `SSHPASS` 环境变量传递，避免密码出现在命令行参数中。

---

## 安全设计

- `StrictHostKeyChecking=accept-new`：首次连接自动接受指纹，后续连接严格校验
- `UpdateHostKeys=yes`：自动更新已知主机密钥
- `ConnectTimeout=10` / `ServerAliveInterval=30`：连接超时与保活
- 配置名、主机、用户名、端口、认证值均做输入校验
- 写入配置时阻止换行注入
- `~/` 私钥路径自动展开

> 保存密码本质仍为明文存储，仅文件权限收紧。生产环境优先使用密钥认证。

---

## 错误处理

连接失败时不会退出程序，而是给出具体提示并返回菜单：

- 退出码 5 — 密码可能不正确
- 退出码 6 — 主机指纹校验失败
- 退出码 255 — 密码/密钥错误、网络不可达或指纹异常
- 配置不完整 — 明确提示缺少哪些必要字段

---

## 测试

```bash
bash test_qssh.sh
```

当前测试覆盖（14 个用例）：

- 菜单颜色输出
- 添加配置（保存密码 / 连接时输入密码）
- 编辑已有密钥配置并保持认证方式不变
- SSH 连接链路（已保存密码 / 连接时输入密码）
- SFTP 连接链路（已保存密码 / 连接时输入密码）
- SSH 认证失败后返回主菜单
- CLI 直连模式
- CLI 列出配置
- 不完整配置的错误处理
- 多次编辑后无空行堆积
- 不存在的配置名报错

---

## 已知限制

- 轻量交互式脚本，不是完整的 SSH 配置管理器
- 配置文件为简易 INI 格式，不支持注释和复杂字段
- 主要面向 Termux 使用场景优化
- 未实现配置分组、搜索、最近使用排序等功能

---

## License

[MIT](LICENSE)
