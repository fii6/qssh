# qssh

> Termux 下的交互式 SSH / SFTP 快捷连接工具。

`qssh` 是一个面向 **Android Termux** 的 Bash 小工具，用来把常用远程主机整理成可复用配置，通过菜单快速发起 **SSH** 或 **SFTP** 连接。

适合这样的场景：

- 手机上经常连多台服务器
- 不想每次重复输入主机、端口、用户名
- 想保留交互式体验，但比手敲命令更快
- 想在同一套配置里同时支持 SSH 与 SFTP

---

## 特性

- 交互式菜单，适合 Termux 触屏环境
- 支持 **SSH** 连接
- 支持 **SFTP** 连接
- 支持 **密钥认证**
- 支持 **密码认证**
  - 连接时输入密码
  - 保存密码到本地配置文件
- 配置列表展示主机、端口、认证方式
- 菜单、提示、状态信息带彩色输出
- 首次连接默认使用 `StrictHostKeyChecking=accept-new`
- 配置文件权限自动收紧为 `600`
- 自带回归测试脚本

---

## 运行环境

- Android
- [Termux](https://termux.dev/)
- Bash
- OpenSSH（提供 `ssh` / `sftp`）
- `sshpass`（仅密码认证时需要）

---

## 安装

### 方式一：直接运行脚本

```bash
chmod +x qssh.sh
./qssh.sh
```

脚本首次运行时会自动把自己安装到：

```bash
$PREFIX/bin/qssh
```

之后可直接执行：

```bash
qssh
```

### 方式二：手动准备依赖

如果你希望先手动安装依赖：

```bash
pkg update
pkg install openssh sshpass
```

---

## 主菜单

```text
1) 添加配置      新建连接配置
2) SSH 连接      打开远程终端
3) SFTP 连接     进入文件传输会话
4) 编辑配置      修改主机、端口、认证
5) 删除配置      移除已有配置
0) 退出          结束程序
```

---

## 配置文件

默认配置文件位置：

```bash
~/.ssh/qssh.ini
```

脚本会自动确保权限为：

```bash
600
```

### 配置示例

#### 密钥认证

```ini
[server-prod]
username = root
hostname = 192.168.1.10
port = 22
auth_type = key
auth_value = /data/data/com.termux/files/home/.ssh/id_rsa
```

#### 密码认证（保存密码）

```ini
[server-test]
username = admin
hostname = 10.0.0.8
port = 22
auth_type = password_saved
auth_value = your-password
```

#### 密码认证（连接时输入）

```ini
[server-temp]
username = ubuntu
hostname = demo.example.com
port = 22
auth_type = password_prompt
auth_value =
```

---

## 使用方式

### SSH 连接

在菜单中选择：

```text
2) SSH 连接
```

然后选择目标配置即可进入远程终端。

### SFTP 连接

在菜单中选择：

```text
3) SFTP 连接
```

然后选择目标配置即可进入 SFTP 会话。

进入后可直接使用常见命令，例如：

```text
pwd
lpwd
ls
lls
put file.txt
get remote.log
mkdir backup
exit
```

---

## 认证策略说明

### 1. 密钥认证（推荐）

适合长期使用，安全性更高，也是默认更推荐的方式。

### 2. 密码认证

支持两种模式：

- **连接时输入**：密码不写入配置文件，更安全
- **保存到本地**：更方便，但密码会写入本地配置文件，仅建议在受保护设备上使用

---

## 安全设计

相比简单粗暴地直接拼 SSH 命令，这个脚本做了几层基础收紧：

- 不再使用 `StrictHostKeyChecking=no`
- 改为 `StrictHostKeyChecking=accept-new`
- 使用 `UpdateHostKeys=yes`
- SSH 与 SFTP 统一使用相同的安全连接参数
- 密码认证通过 `sshpass -e` + `SSHPASS` 环境变量传递，避免密码直接出现在命令行参数中
- 对配置名、主机、用户名、端口、认证值做了基础校验
- 自动展开 `~/...` 私钥路径
- 配置写入时阻止换行污染，避免交互提示误写进配置文件

> 说明：如果你选择“保存密码到本地”，那本质上仍然是明文存储，只是文件权限被收紧了。对生产环境来说，优先建议使用密钥认证。

---

## 错误处理

连接失败时，脚本不会直接退出，而是：

- 尝试给出更明确的失败提示
- 返回主菜单，方便你直接修改配置后重试

例如：

- 密码错误
- 密钥无效
- 网络不可达
- 主机指纹校验失败

---

## 测试

运行回归测试：

```bash
./test_qssh.sh
```

当前测试覆盖：

- 菜单颜色输出
- 添加“保存密码”配置
- 添加“连接时输入密码”配置
- 编辑已有密钥配置并保持认证方式不变
- SSH 已保存密码连接链路
- SSH 连接时输入密码链路
- SFTP 已保存密码连接链路
- SFTP 连接时输入密码链路
- SSH 认证失败后返回主菜单

---

## 已知限制

- 这是一个轻量交互式脚本，不是完整的 SSH 配置管理器
- 配置文件为简易 INI 格式，不支持复杂注释和高级字段
- 目前主要面向 **Termux** 使用场景优化
- 未实现配置分组、搜索、最近使用排序等增强功能

---

## 建议

- 默认优先使用密钥认证
- 能不保存密码就不保存
- 首次连接服务器后，最好人工再核对一次主机指纹
- 如果你维护的主机较多，建议为配置名建立统一命名规则

---

## License

MIT
