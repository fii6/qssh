#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

C_BOLD_BLUE="\033[1;34m"
C_BOLD_GREEN="\033[1;32m"
C_BOLD_YELLOW="\033[1;33m"
C_BOLD_RED="\033[1;31m"
C_BOLD_CYAN="\033[1;36m"
C_BOLD_MAGENTA="\033[1;35m"
C_BOLD_WHITE="\033[1;37m"
C_RESET="\033[0m"

CONFIG_FILE="$HOME/.ssh/qssh.ini"
BIN_PATH="${PREFIX:-/data/data/com.termux/files/usr}/bin/qssh"

mkdir -p "$(dirname "$CONFIG_FILE")"
touch "$CONFIG_FILE"
chmod 600 "$CONFIG_FILE"

err() { echo -e "${C_BOLD_RED}错误: $*${C_RESET}" >&2; }
info() { echo -e "${C_BOLD_GREEN}$*${C_RESET}"; }
warn() { echo -e "${C_BOLD_YELLOW}$*${C_RESET}"; }

check_dependencies() {
    if ! command -v ssh &>/dev/null; then
        warn "安装 openssh..."
        pkg install -y openssh || { err "请手动安装 openssh (pkg install openssh)"; exit 1; }
    fi
    if ! command -v sshpass &>/dev/null; then
        warn "安装 sshpass..."
        pkg install -y sshpass || { err "请手动安装 sshpass (pkg install sshpass)"; exit 1; }
    fi
}

install_qssh() {
    if [[ ! -f "$BIN_PATH" ]] || ! cmp -s "$0" "$BIN_PATH"; then
        info "安装 qssh 全局命令到: $BIN_PATH"
        cp "$0" "$BIN_PATH"
        chmod +x "$BIN_PATH"
        info "安装完成: 可直接使用 'qssh' 运行"
    fi
}

list_sections() {
    local line section
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            section="${BASH_REMATCH[1]}"
            section="${section%$'\r'}"
            section="${section#"${section%%[![:space:]]*}"}"
            section="${section%"${section##*[![:space:]]}"}"
            if [[ -n "$section" ]]; then
                printf '%s\n' "$section"
            fi
        fi
    done < "$CONFIG_FILE"
}

ini_get() {
    local target_section="$1"
    local key="$2"
    local line cur_section val
    local in_section=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            cur_section="${cur_section#"${cur_section%%[![:space:]]*}"}"
            cur_section="${cur_section%"${cur_section##*[![:space:]]}"}"
            if [[ "$cur_section" == "$target_section" ]]; then
                in_section=1
            else
                in_section=0
            fi
            continue
        fi
        if [[ $in_section -eq 1 ]]; then
            if [[ "$line" =~ ^[[:space:]]*$key[[:space:]]*=[[:space:]]*(.*)$ ]]; then
                val="${BASH_REMATCH[1]}"
                val="${val#"${val%%[![:space:]]*}"}"
                val="${val%"${val##*[![:space:]]}"}"
                printf '%s' "$val"
                return 0
            fi
        fi
    done < "$CONFIG_FILE"
    return 1
}

ini_set_section() {
    local section="$1" username="$2" hostname="$3" port="$4" auth_type="$5" auth_value="$6"
    local tmp in_section line cur_section line_orig
    tmp="$(mktemp)"
    in_section=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_orig="$line"
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            cur_section="${cur_section#"${cur_section%%[![:space:]]*}"}"
            cur_section="${cur_section%"${cur_section##*[![:space:]]}"}"
            if [[ "$cur_section" == "$section" ]]; then
                in_section=1
                continue
            else
                in_section=0
            fi
        fi
        if [[ $in_section -eq 0 ]]; then
            printf '%s\n' "$line_orig" >> "$tmp"
        fi
    done < "$CONFIG_FILE"
    {
        printf '[%s]\n' "$section"
        printf 'username = %s\n' "$username"
        printf 'hostname = %s\n' "$hostname"
        printf 'port = %s\n' "$port"
        printf 'auth_type = %s\n' "$auth_type"
        printf 'auth_value = %s\n' "$auth_value"
        printf '\n'
    } >> "$tmp"
    mv "$tmp" "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
}

ini_delete_section() {
    local section="$1"
    local tmp in_section line cur_section line_orig
    tmp="$(mktemp)"
    in_section=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_orig="$line"
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            cur_section="${cur_section#"${cur_section%%[![:space:]]*}"}"
            cur_section="${cur_section%"${cur_section##*[![:space:]]}"}"
            if [[ "$cur_section" == "$section" ]]; then
                in_section=1
                continue
            else
                in_section=0
            fi
        fi
        if [[ $in_section -eq 0 ]]; then
            printf '%s\n' "$line_orig" >> "$tmp"
        fi
    done < "$CONFIG_FILE"
    mv "$tmp" "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
}

print_menu() {
    echo ""
    echo -e "${C_BOLD_BLUE}========== SSH快捷连接工具 ==========${C_RESET}"
    echo -e "${C_BOLD_GREEN}1. 添加配置${C_RESET}"
    echo -e "${C_BOLD_CYAN}2. 连接服务器${C_RESET}"
    echo -e "${C_BOLD_YELLOW}3. 查看配置${C_RESET}"
    echo -e "${C_BOLD_MAGENTA}4. 编辑配置${C_RESET}"
    echo -e "${C_BOLD_RED}5. 删除配置${C_RESET}"
    echo -e "${C_BOLD_BLUE}6. 退出${C_RESET}"
    echo -e "${C_BOLD_BLUE}================================${C_RESET}"
}

ensure_config_nonempty_message() {
    if [[ -z "$(list_sections)" ]]; then
        echo -e "${C_BOLD_YELLOW}当前没有任何 SSH 配置。使用 “1. 添加配置” 来新增服务器。${C_RESET}"
        return 1
    fi
    return 0
}

add_ssh_config() {
    echo -e "${C_BOLD_BLUE}=> 添加新配置${C_RESET}"
    echo -n "配置名称 (如 server1, 仅字母数字和下划线): "
    read section
    if [[ -z "$section" ]]; then err "配置名称不能为空"; return; fi
    if [[ ! "$section" =~ ^[A-Za-z0-9_-]+$ ]]; then err "配置名只能包含字母数字下划线或短横"; return; fi
    echo -n "用户名 (回车默认 root): "
    read username; username=${username:-root}
    echo -n "主机地址 (IP 或 域名): "
    read hostname
    if [[ -z "$hostname" ]]; then err "主机地址不能为空"; return; fi
    echo -n "端口 (回车默认 22): "
    read port; port=${port:-22}
    if ! [[ "$port" =~ ^[0-9]+$ ]]; then warn "端口必须为数字，使用 22"; port=22; fi
    echo -n "认证方式：密码(p) / 密钥(k) [p/k]: "
    read auth_choice
    if [[ "$auth_choice" == "k" ]]; then
        echo -n "私钥文件路径 (如 ~/.ssh/id_rsa): "
        read key_path
        key_path="${key_path/#\~/$HOME}"
        if [[ ! -f "$key_path" ]]; then err "密钥文件不存在: $key_path"; return; fi
        auth_type="key"
        auth_value="$key_path"
    else
        echo -n "密码 (不会在终端显示; 将以明文保存到 INI 文件): "
        read -s password
        echo
        auth_type="password"
        auth_value="$password"
    fi
    ini_set_section "$section" "$username" "$hostname" "$port" "$auth_type" "$auth_value"
    info "已保存配置 [$section] $username@$hostname:$port"
}

display_section_brief() {
    local section="$1"
    local u h p t
    u="$(ini_get "$section" "username" 2>/dev/null || true)"
    h="$(ini_get "$section" "hostname" 2>/dev/null || true)"
    p="$(ini_get "$section" "port" 2>/dev/null || true)"
    t="$(ini_get "$section" "auth_type" 2>/dev/null || true)"
    printf "[%s] %s@%s:%s (%s)\n" "$section" "${u:-}" "${h:-}" "${p:-}" "${t:-}"
}

list_configs() {
    if ! ensure_config_nonempty_message; then return; fi
    echo -e "${C_BOLD_BLUE}已保存的配置:${C_RESET}"
    local idx=1 s
    while IFS= read -r s; do
        s="${s%$'\r'}"
        s="${s#"${s%%[![:space:]]*}"}"
        s="${s%"${s##*[![:space:]]}"}"
        printf "%3d) " "$idx"
        display_section_brief "$s"
        idx=$((idx+1))
    done < <(list_sections)
}

SELECTED_SECTION=""
select_section_by_index() {
    local prompt="${1:-选择编号：}"
    local sections=() s
    while IFS= read -r s; do
        s="${s%$'\r'}"
        s="${s#"${s%%[![:space:]]*}"}"
        s="${s%"${s##*[![:space:]]}"}"
        sections+=("$s")
    done < <(list_sections)
    if [[ ${#sections[@]} -eq 0 ]]; then err "没有可选配置"; SELECTED_SECTION=""; return 1; fi
    echo "可选配置："
    for i in "${!sections[@]}"; do
        printf "%3d) " $((i+1))
        display_section_brief "${sections[$i]}"
    done
    while true; do
        echo -n "$prompt (回车/q 返回主菜单) "
        read idx
        if [[ -z "$idx" || "$idx" == "q" || "$idx" == "Q" ]]; then
            SELECTED_SECTION=""
            return 1
        fi
        if ! [[ "$idx" =~ ^[0-9]+$ ]]; then
            err "请输入有效数字编号或回车/q 返回主菜单"
            continue
        fi
        if (( idx < 1 || idx > ${#sections[@]} )); then
            err "编号超出范围 (1 - ${#sections[@]})，输入回车或 q 返回主菜单"
            continue
        fi
        SELECTED_SECTION="${sections[$((idx-1))]}"
        return 0
    done
}

ssh_connect_section() {
    local section="$1"
    local username hostname port auth_type auth_value
    username="$(ini_get "$section" "username" 2>/dev/null || true)"
    hostname="$(ini_get "$section" "hostname" 2>/dev/null || true)"
    port="$(ini_get "$section" "port" 2>/dev/null || true)"
    auth_type="$(ini_get "$section" "auth_type" 2>/dev/null || true)"
    auth_value="$(ini_get "$section" "auth_value" 2>/dev/null || true)"
    echo -e "${C_BOLD_BLUE}正在连接: ${C_BOLD_WHITE}$username@$hostname:$port${C_RESET}"
    if [[ "$auth_type" == "password" ]]; then
        sshpass -p "$auth_value" ssh -o StrictHostKeyChecking=no -p "$port" "$username@$hostname"
    else
        ssh -o StrictHostKeyChecking=no -p "$port" -i "$auth_value" "$username@$hostname"
    fi
}

connect_flow() {
    if ! ensure_config_nonempty_message; then return; fi
    if ! select_section_by_index "选择要连接的配置编号：" ; then return; fi
    ssh_connect_section "$SELECTED_SECTION"
}

edit_config() {
    if ! ensure_config_nonempty_message; then return; fi
    if ! select_section_by_index "选择要编辑的配置编号：" ; then return; fi
    local sec="$SELECTED_SECTION"
    local old_username old_hostname old_port old_auth_type old_auth_value
    old_username="$(ini_get "$sec" "username" 2>/dev/null || true)"
    old_hostname="$(ini_get "$sec" "hostname" 2>/dev/null || true)"
    old_port="$(ini_get "$sec" "port" 2>/dev/null || true)"
    old_auth_type="$(ini_get "$sec" "auth_type" 2>/dev/null || true)"
    old_auth_value="$(ini_get "$sec" "auth_value" 2>/dev/null || true)"
    echo -n "用户名 (当前: $old_username, 回车保留): "
    read username; username=${username:-$old_username}
    echo -n "主机 (当前: $old_hostname, 回车保留): "
    read hostname; hostname=${hostname:-$old_hostname}
    echo -n "端口 (当前: $old_port, 回车保留): "
    read port; port=${port:-$old_port}
    if ! [[ "$port" =~ ^[0-9]+$ ]]; then warn "端口无效，保留旧端口 $old_port"; port=$old_port; fi
    echo -n "认证类型 p/k (当前: $old_auth_type, 回车保留): "
    read auth_choice; auth_choice=${auth_choice:-$old_auth_type}
    if [[ "$auth_choice" == "k" ]]; then
        echo -n "私钥路径 (当前: $old_auth_value, 回车保留): "
        read key_path; key_path=${key_path:-$old_auth_value}
        key_path="${key_path/#\~/$HOME}"
        if [[ ! -f "$key_path" ]]; then err "密钥文件不存在: $key_path"; return; fi
        auth_type="key"; auth_value="$key_path"
    else
        echo -n "密码 (空回车保留当前密码; 将以明文保存): "
        read -s password; echo
        if [[ -z "$password" ]]; then
            auth_type="password"; auth_value="$old_auth_value"
        else
            auth_type="password"; auth_value="$password"
        fi
    fi
    ini_set_section "$sec" "$username" "$hostname" "$port" "$auth_type" "$auth_value"
    info "已更新配置 [$sec]"
}

delete_ssh_config() {
    if ! ensure_config_nonempty_message; then return; fi
    if ! select_section_by_index "选择要删除的配置编号：" ; then return; fi
    local sec="$SELECTED_SECTION"
    echo -n "确认删除 [$sec] ? (y/N): "; read yn
    if [[ "$yn" == "y" || "$yn" == "Y" ]]; then
        ini_delete_section "$sec"
        info "已删除 $sec"
    else
        info "已取消"
    fi
}

main() {
    check_dependencies
    install_qssh
    while true; do
        print_menu
        echo -n "请选择 (1-6): "
        read choice
        case "$choice" in
            1) add_ssh_config ;;
            2) connect_flow ;;
            3) list_configs ;;
            4) edit_config ;;
            5) delete_ssh_config ;;
            6) info "退出"; exit 0 ;;
            *) warn "无效输入，请输入 1-6" ;;
        esac
    done
}

main
