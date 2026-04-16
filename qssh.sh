#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
umask 077

readonly C_BOLD_BLUE="\033[1;34m"
readonly C_BOLD_GREEN="\033[1;32m"
readonly C_BOLD_YELLOW="\033[1;33m"
readonly C_BOLD_RED="\033[1;31m"
readonly C_BOLD_CYAN="\033[1;36m"
readonly C_BOLD_MAGENTA="\033[1;35m"
readonly C_BOLD_WHITE="\033[1;37m"
readonly C_DIM="\033[2m"
readonly C_RESET="\033[0m"

readonly CONFIG_FILE="$HOME/.ssh/qssh.ini"
readonly BIN_PATH="$PREFIX/bin/qssh"

init_storage() {
    mkdir -p "$(dirname "$CONFIG_FILE")"
    touch "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
}

err() {
    echo -e "${C_BOLD_RED}错误: $*${C_RESET}" >&2
}

info() {
    echo -e "${C_BOLD_GREEN}$*${C_RESET}"
}

warn() {
    echo -e "${C_BOLD_YELLOW}$*${C_RESET}" >&2
}

note() {
    echo -e "${C_BOLD_CYAN}$*${C_RESET}"
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

print_hidden_prompt_newline() {
    printf '\n' >&2
}

print_line() {
    printf '%b%s%b\n' "$C_DIM" "────────────────────────────────────────" "$C_RESET"
}

print_title() {
    local title="$1"
    print_line
    echo -e "${C_BOLD_BLUE}${title}${C_RESET}"
    print_line
}

show_stats_line() {
    local count
    count="$(list_sections | grep -c . || true)"
    echo -e "${C_DIM}配置文件:${C_RESET} ${CONFIG_FILE}  ${C_DIM}配置数:${C_RESET} ${count}"
}

print_menu_item() {
    local color="$1"
    local index="$2"
    local label="$3"
    local desc="${4:-}"

    printf ' %b%s) %s%b' "$color" "$index" "$label" "$C_RESET"
    if [[ -n "$desc" ]]; then
        printf '  %b%s%b' "$C_DIM" "$desc" "$C_RESET"
    fi
    printf '\n'
}

prompt_text() {
    local -n out_ref="$1"
    local prompt="$2"
    local default="${3-__NO_DEFAULT__}"
    local input_value

    if [[ "$default" == "__NO_DEFAULT__" ]]; then
        printf '%b%s%b' "$C_BOLD_CYAN" "$prompt: " "$C_RESET" >&2
        IFS= read -r input_value
    else
        printf '%b%s [%s]: %b' "$C_BOLD_CYAN" "$prompt" "$default" "$C_RESET" >&2
        IFS= read -r input_value
        input_value=${input_value:-$default}
    fi

    out_ref="$input_value"
}

prompt_secret() {
    local -n out_ref="$1"
    local prompt="$2"
    local input_value

    printf '%b%s%b' "$C_BOLD_CYAN" "$prompt: " "$C_RESET" >&2
    IFS= read -rs input_value
    print_hidden_prompt_newline
    out_ref="$input_value"
}

prompt_yes_no() {
    local prompt="$1"
    local default_answer="${2:-N}"
    local answer

    while true; do
        printf '%b%s%b' "$C_BOLD_CYAN" "$prompt" "$C_RESET" >&2
        IFS= read -r answer
        answer=${answer:-$default_answer}
        case "$answer" in
            y|Y|yes|YES) return 0 ;;
            n|N|no|NO) return 1 ;;
            *) err "请输入 y 或 n" ;;
        esac
    done
}

expand_path() {
    local path="${1:-}"
    if [[ "$path" == "~" ]]; then
        printf '%s' "$HOME"
    elif [[ "$path" == ~/* ]]; then
        printf '%s/%s' "$HOME" "${path#~/}"
    else
        printf '%s' "$path"
    fi
}

trim_trailing_blank_lines() {
    local file="$1"
    if [[ ! -s "$file" ]]; then
        return 0
    fi
    local content
    content="$(<"$file")"
    if [[ -n "$content" ]]; then
        printf '%s\n' "$content" > "$file"
    else
        : > "$file"
    fi
}

is_valid_section_name() {
    [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]]
}

is_valid_username() {
    [[ -n "$1" && "$1" != *[[:space:]]* ]]
}

is_valid_hostname() {
    [[ -n "$1" && "$1" != *[[:space:]]* ]]
}

is_valid_port() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= 65535 ))
}

normalize_auth_type() {
    local raw="${1:-}"
    case "$raw" in
        key|KEY|k|K) printf '%s' "key" ;;
        password_prompt|PASSWORD_PROMPT|prompt|PROMPT) printf '%s' "password_prompt" ;;
        password_saved|PASSWORD_SAVED|password|PASSWORD|p|P) printf '%s' "password_saved" ;;
        *) return 1 ;;
    esac
}

auth_type_label() {
    local auth_type="${1:-}"
    case "$auth_type" in
        key) printf '%s' "密钥" ;;
        password_prompt) printf '%s' "密码(连接时输入)" ;;
        password_saved) printf '%s' "密码(已保存)" ;;
        *) printf '%s' "$auth_type" ;;
    esac
}

auth_type_color() {
    local auth_type="${1:-}"
    case "$auth_type" in
        key) printf '%s' "$C_BOLD_GREEN" ;;
        password_prompt) printf '%s' "$C_BOLD_CYAN" ;;
        password_saved) printf '%s' "$C_BOLD_YELLOW" ;;
        *) printf '%s' "$C_BOLD_WHITE" ;;
    esac
}

section_exists() {
    local section="$1"
    awk -v s="[$section]" '$0 == s { found=1; exit } END { exit !found }' "$CONFIG_FILE"
}

assert_single_line_value() {
    local field_name="$1"
    local field_value="${2:-}"
    if [[ "$field_value" == *$'\n'* || "$field_value" == *$'\r'* ]]; then
        err "$field_name 不能包含换行符"
        return 1
    fi
}

check_openssh_tools() {
    if command_exists ssh && command_exists sftp; then
        return 0
    fi

    warn "未检测到完整的 openssh 工具（需要 ssh + sftp）"
    if command_exists pkg && prompt_yes_no "是否现在安装 openssh? [Y/n]: " "Y"; then
        pkg install -y openssh || {
            err "安装 openssh 失败，请手动安装后重试"
            exit 1
        }
        info "openssh 安装完成"
    fi

    if command_exists ssh && command_exists sftp; then
        return 0
    fi

    err "缺少 ssh 或 sftp，请先安装 openssh"
    exit 1
}

ensure_sshpass() {
    if command_exists sshpass; then
        return 0
    fi

    warn "当前连接方式需要 sshpass"
    if command_exists pkg && prompt_yes_no "是否现在安装 sshpass? [Y/n]: " "Y"; then
        pkg install -y sshpass || {
            err "安装 sshpass 失败，请手动安装后重试"
            exit 1
        }
        info "sshpass 安装完成"
        return 0
    fi

    err "缺少 sshpass，无法使用密码认证连接"
    return 1
}

install_qssh() {
    if [[ ! -f "$BIN_PATH" ]] || ! cmp -s "$0" "$BIN_PATH"; then
        info "安装 qssh 到 $BIN_PATH"
        cp "$0" "$BIN_PATH"
        chmod +x "$BIN_PATH"
        info "安装完成，可用 qssh 启动"
    fi
}

ini_get() {
    local target_section="$1"
    local key="$2"
    local line cur_section val in_section=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            [[ "$cur_section" == "$target_section" ]] && in_section=1 || in_section=0
            continue
        fi
        if [[ $in_section -eq 1 && "$line" =~ ^[[:space:]]*$key[[:space:]]*=[[:space:]]*(.*)$ ]]; then
            val="${BASH_REMATCH[1]}"
            printf '%s' "$val"
            return 0
        fi
    done < "$CONFIG_FILE"

    return 1
}

ini_get_all() {
    local target_section="$1"
    local line cur_section in_section=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            if [[ "$cur_section" == "$target_section" ]]; then
                in_section=1
            elif [[ $in_section -eq 1 ]]; then
                break
            fi
            continue
        fi
        if [[ $in_section -eq 1 && "$line" =~ ^[[:space:]]*([^[:space:]=]+)[[:space:]]*=[[:space:]]*(.*)$ ]]; then
            printf '%s=%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
        fi
    done < "$CONFIG_FILE"
}

ini_set_section() {
    local section="$1"
    local username="$2"
    local hostname="$3"
    local port="$4"
    local auth_type="$5"
    local auth_value="$6"
    local tmp
    local in_section=0
    local line cur_section line_orig

    assert_single_line_value "配置名称" "$section" || return 1
    assert_single_line_value "用户名" "$username" || return 1
    assert_single_line_value "主机" "$hostname" || return 1
    assert_single_line_value "端口" "$port" || return 1
    assert_single_line_value "认证类型" "$auth_type" || return 1
    assert_single_line_value "认证值" "$auth_value" || return 1

    tmp="$(mktemp)"
    # shellcheck disable=SC2064
    trap "rm -f '$tmp'" RETURN
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_orig="$line"
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            [[ "$cur_section" == "$section" ]] && in_section=1 || in_section=0
        fi
        [[ $in_section -eq 0 ]] && printf '%s\n' "$line_orig" >> "$tmp"
    done < "$CONFIG_FILE"

    trim_trailing_blank_lines "$tmp"

    {
        printf '[%s]\n' "$section"
        printf 'username = %s\n' "$username"
        printf 'hostname = %s\n' "$hostname"
        printf 'port = %s\n' "$port"
        printf 'auth_type = %s\n' "$auth_type"
        printf 'auth_value = %s\n\n' "$auth_value"
    } >> "$tmp"

    mv "$tmp" "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
}

ini_delete_section() {
    local section="$1"
    local tmp
    local line cur_section line_orig
    local in_section=0

    tmp="$(mktemp)"
    # shellcheck disable=SC2064
    trap "rm -f '$tmp'" RETURN
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_orig="$line"
        line="${line%$'\r'}"
        if [[ "$line" =~ ^\[(.*)\]$ ]]; then
            cur_section="${BASH_REMATCH[1]}"
            [[ "$cur_section" == "$section" ]] && in_section=1 || in_section=0
        fi
        [[ $in_section -eq 0 ]] && printf '%s\n' "$line_orig" >> "$tmp"
    done < "$CONFIG_FILE"

    trim_trailing_blank_lines "$tmp"

    mv "$tmp" "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
}

list_sections() {
    awk '/^\[.*\]$/ { gsub(/\[|\]/, ""); print $0 }' "$CONFIG_FILE"
}

print_menu() {
    echo
    print_title "qssh · SSH / SFTP 快捷连接"
    show_stats_line
    print_menu_item "$C_BOLD_GREEN" "1" "添加配置" "新建连接配置"
    print_menu_item "$C_BOLD_CYAN" "2" "SSH 连接" "打开远程终端"
    print_menu_item "$C_BOLD_MAGENTA" "3" "SFTP 连接" "进入文件传输会话"
    print_menu_item "$C_BOLD_WHITE" "4" "编辑配置" "修改主机、端口、认证"
    print_menu_item "$C_BOLD_RED" "5" "删除配置" "移除已有配置"
    print_menu_item "$C_BOLD_BLUE" "0" "退出" "结束程序"
}

ensure_config_nonempty() {
    [[ -z "$(list_sections)" ]] && {
        warn "当前没有任何配置，请先添加"
        return 1
    }
    return 0
}

prompt_for_section_name() {
    local -n out_ref="$1"
    local current="${2:-}"
    local value

    while true; do
        if [[ -n "$current" ]]; then
            prompt_text value "配置名称" "$current"
        else
            prompt_text value "配置名称"
        fi

        [[ -n "$value" ]] || {
            err "配置名不能为空"
            continue
        }
        is_valid_section_name "$value" || {
            err "配置名仅支持字母、数字、点、下划线和短横线"
            continue
        }
        if [[ "$value" != "$current" ]] && section_exists "$value"; then
            err "配置名已存在，请重新输入"
            continue
        fi

        out_ref="$value"
        return 0
    done
}

prompt_for_username() {
    local -n out_ref="$1"
    local current="${2:-root}"
    local value

    while true; do
        prompt_text value "用户名" "$current"
        is_valid_username "$value" || {
            err "用户名不能为空且不能包含空白字符"
            continue
        }
        out_ref="$value"
        return 0
    done
}

prompt_for_hostname() {
    local -n out_ref="$1"
    local current="${2:-}"
    local value

    while true; do
        if [[ -n "$current" ]]; then
            prompt_text value "主机" "$current"
        else
            prompt_text value "主机"
        fi

        is_valid_hostname "$value" || {
            err "主机不能为空且不能包含空白字符"
            continue
        }
        out_ref="$value"
        return 0
    done
}

prompt_for_port() {
    local -n out_ref="$1"
    local current="${2:-22}"
    local value

    while true; do
        prompt_text value "端口" "$current"
        is_valid_port "$value" || {
            err "端口必须是 1-65535 之间的数字"
            continue
        }
        out_ref="$value"
        return 0
    done
}

prompt_for_key_path() {
    local -n out_ref="$1"
    local current="${2:-$HOME/.ssh/id_rsa}"
    local value expanded

    while true; do
        prompt_text value "私钥路径" "$current"
        expanded="$(expand_path "$value")"

        if [[ ! -f "$expanded" ]]; then
            warn "文件不存在: $expanded"
            if ! prompt_yes_no "仍然保存这个路径吗? [y/N]: " "N"; then
                continue
            fi
        elif [[ ! -r "$expanded" ]]; then
            err "私钥文件不可读: $expanded"
            continue
        fi

        out_ref="$expanded"
        return 0
    done
}

prompt_for_password_mode() {
    local -n out_ref="$1"
    local current_type="${2:-password_prompt}"
    local default_choice="N"

    [[ "$current_type" == "password_saved" ]] && default_choice="Y"

    if prompt_yes_no "保存密码到本地配置文件? [${default_choice}/$( [[ "$default_choice" == "Y" ]] && printf 'n' || printf 'y' )]: " "$default_choice"; then
        out_ref="password_saved"
    else
        out_ref="password_prompt"
    fi
}

prompt_for_saved_password() {
    local -n out_ref="$1"
    local current_password="${2:-}"
    local value

    while true; do
        if [[ -n "$current_password" ]]; then
            prompt_secret value "密码（留空则保持当前已保存密码）"
            value=${value:-$current_password}
        else
            prompt_secret value "密码（不显示）"
        fi

        [[ -n "$value" ]] || {
            err "密码不能为空"
            continue
        }

        assert_single_line_value "认证值" "$value" || continue
        out_ref="$value"
        return 0
    done
}

prompt_for_auth_settings() {
    local -n out_type_ref="$1"
    local -n out_value_ref="$2"
    local current_type="${3:-password_prompt}"
    local current_value="${4:-}"
    local auth_choice
    local selected_auth_type
    local selected_auth_value
    local default_choice="p"

    [[ "$current_type" == "key" ]] && default_choice="k"

    note "认证方式：${C_BOLD_GREEN}k${C_RESET}${C_BOLD_CYAN}=密钥  ${C_BOLD_YELLOW}p${C_RESET}${C_BOLD_CYAN}=密码${C_RESET}"

    while true; do
        prompt_text auth_choice "认证方式 密码(p)/密钥(k)" "$default_choice"
        case "$auth_choice" in
            k|K|key|KEY)
                selected_auth_type="key"
                if [[ "$current_type" == "key" ]]; then
                    prompt_for_key_path selected_auth_value "$current_value"
                else
                    prompt_for_key_path selected_auth_value
                fi
                out_type_ref="$selected_auth_type"
                out_value_ref="$selected_auth_value"
                return 0
                ;;
            p|P|password|PASSWORD)
                prompt_for_password_mode selected_auth_type "$current_type"
                if [[ "$selected_auth_type" == "password_saved" ]]; then
                    if [[ "$current_type" == "password_saved" ]]; then
                        prompt_for_saved_password selected_auth_value "$current_value"
                    else
                        prompt_for_saved_password selected_auth_value
                    fi
                    warn "已选择保存密码到本地配置文件，请确认设备本身受保护"
                else
                    selected_auth_value=""
                fi
                out_type_ref="$selected_auth_type"
                out_value_ref="$selected_auth_value"
                return 0
                ;;
            *) err "请输入 p 或 k" ;;
        esac
    done
}

load_section_config() {
    local section="$1"
    local -n out_username_ref="$2"
    local -n out_hostname_ref="$3"
    local -n out_port_ref="$4"
    local -n out_auth_type_ref="$5"
    local -n out_auth_value_ref="$6"
    local username_value="" hostname_value="" port_value="" auth_type_value="" auth_value_value=""
    local key val

    while IFS='=' read -r key val; do
        case "$key" in
            username) username_value="$val" ;;
            hostname) hostname_value="$val" ;;
            port) port_value="$val" ;;
            auth_type) auth_type_value="$val" ;;
            auth_value) auth_value_value="$val" ;;
        esac
    done < <(ini_get_all "$section")

    if [[ -z "$username_value" || -z "$hostname_value" || -z "$port_value" || -z "$auth_type_value" ]]; then
        err "配置 [$section] 不完整，缺少必要字段"
        return 1
    fi

    if ! auth_type_value="$(normalize_auth_type "$auth_type_value")"; then
        err "未知认证类型: $auth_type_value"
        return 1
    fi

    if [[ "$auth_type_value" == "password_prompt" ]]; then
        auth_value_value=""
    fi

    out_username_ref="$username_value"
    out_hostname_ref="$hostname_value"
    out_port_ref="$port_value"
    out_auth_type_ref="$auth_type_value"
    out_auth_value_ref="$auth_value_value"
}

add_ssh_config() {
    local section username hostname port auth_type auth_value

    print_title "添加新配置"
    prompt_for_section_name section
    prompt_for_username username "root"
    prompt_for_hostname hostname
    prompt_for_port port "22"
    prompt_for_auth_settings auth_type auth_value

    ini_set_section "$section" "$username" "$hostname" "$port" "$auth_type" "$auth_value"
    info "已保存配置 [$section]"
}

display_section_brief() {
    local section="$1"
    local username="" hostname="" port="" auth_type="" auth_label auth_color
    local key val

    while IFS='=' read -r key val; do
        case "$key" in
            username) username="$val" ;;
            hostname) hostname="$val" ;;
            port) port="$val" ;;
            auth_type) auth_type="$val" ;;
        esac
    done < <(ini_get_all "$section")

    if auth_type="$(normalize_auth_type "$auth_type" 2>/dev/null)"; then
        auth_label="$(auth_type_label "$auth_type")"
        auth_color="$(auth_type_color "$auth_type")"
    else
        auth_label="未知认证"
        auth_color="$C_BOLD_RED"
    fi

    printf '%b[%s]%b %b%s@%s:%s%b  %b%s%b\n' \
        "$C_BOLD_WHITE" "$section" "$C_RESET" \
        "$C_BOLD_CYAN" "$username" "$hostname" "$port" "$C_RESET" \
        "$auth_color" "$auth_label" "$C_RESET"
}

select_section() {
    local -n _select_out_ref="$1"
    local prompt="${2:-输入编号}"
    local sections=()
    local idx

    while IFS= read -r s; do
        sections+=("$s")
    done < <(list_sections)

    [[ ${#sections[@]} -gt 0 ]] || {
        err "没有配置可选"
        return 1
    }

    print_title "选择配置"
    for i in "${!sections[@]}"; do
        printf '%b%3d%b) ' "$C_BOLD_MAGENTA" $((i + 1)) "$C_RESET"
        display_section_brief "${sections[$i]}"
    done

    while true; do
        prompt_text idx "$prompt（回车/q 返回）"
        [[ -z "$idx" || "$idx" =~ ^[qQ]$ ]] && return 1
        if [[ "$idx" =~ ^[0-9]+$ ]] && (( idx >= 1 && idx <= ${#sections[@]} )); then
            _select_out_ref="${sections[$((idx - 1))]}"
            return 0
        fi
        err "无效输入"
    done
}

build_connection_options() {
    local -n out_ref="$1"
    out_ref=(
        -o ConnectTimeout=10
        -o ServerAliveInterval=30
        -o ServerAliveCountMax=3
        -o StrictHostKeyChecking=accept-new
        -o UpdateHostKeys=yes
    )
}

show_connection_banner() {
    local protocol="$1"
    local section="$2"
    local username="$3"
    local hostname="$4"
    local port="$5"
    local auth_type="$6"
    local auth_label
    local auth_color

    auth_label="$(auth_type_label "$auth_type")"
    auth_color="$(auth_type_color "$auth_type")"

    print_title "准备建立 ${protocol} 连接"
    echo -e "${C_DIM}配置:${C_RESET} [${section}]"
    echo -e "${C_DIM}目标:${C_RESET} ${C_BOLD_WHITE}${username}@${hostname}:${port}${C_RESET}"
    echo -e "${C_DIM}认证:${C_RESET} ${auth_color}${auth_label}${C_RESET}"
}

resolve_password_for_session() {
    local -n out_ref="$1"
    local auth_type="$2"
    local auth_value="$3"
    local protocol_label="$4"
    local value

    if [[ "$auth_type" == "password_prompt" ]]; then
        prompt_secret value "${protocol_label} 密码（不显示）"
    else
        value="$auth_value"
        warn "正在使用本地已保存密码进行 ${protocol_label} 连接"
    fi

    [[ -n "$value" ]] || {
        err "密码不能为空"
        return 1
    }

    out_ref="$value"
}

report_connection_failure() {
    local protocol="$1"
    local exit_code="$2"

    case "$exit_code" in
        5)
            err "${protocol} 认证失败：密码可能不正确"
            ;;
        6)
            err "${protocol} 连接失败：主机指纹未被接受或校验失败"
            ;;
        255)
            err "${protocol} 连接失败：可能是密码/密钥错误、网络不可达，或主机指纹异常"
            ;;
        *)
            err "${protocol} 连接失败，退出码: ${exit_code}"
            ;;
    esac
    note "已返回主菜单，可修改配置后重试。"
}

ssh_connect_section() {
    local section="$1"
    local username hostname port auth_type auth_value password exit_code
    local -a connection_opts

    build_connection_options connection_opts
    load_section_config "$section" username hostname port auth_type auth_value || return 1
    show_connection_banner "SSH" "$section" "$username" "$hostname" "$port" "$auth_type"

    if [[ "$auth_type" == "key" ]]; then
        auth_value="$(expand_path "$auth_value")"
        [[ -f "$auth_value" && -r "$auth_value" ]] || {
            err "私钥文件不存在或不可读: $auth_value"
            return 1
        }
        if ssh "${connection_opts[@]}" -i "$auth_value" -p "$port" "$username@$hostname"; then
            return 0
        else
            exit_code=$?
            report_connection_failure "SSH" "$exit_code"
            return 1
        fi
    fi

    ensure_sshpass || return 1
    resolve_password_for_session password "$auth_type" "$auth_value" "SSH" || return 1
    if SSHPASS="$password" sshpass -e ssh "${connection_opts[@]}" -p "$port" "$username@$hostname"; then
        return 0
    else
        exit_code=$?
        report_connection_failure "SSH" "$exit_code"
        return 1
    fi
}

sftp_connect_section() {
    local section="$1"
    local username hostname port auth_type auth_value password exit_code
    local -a connection_opts

    build_connection_options connection_opts
    load_section_config "$section" username hostname port auth_type auth_value || return 1
    show_connection_banner "SFTP" "$section" "$username" "$hostname" "$port" "$auth_type"

    if [[ "$auth_type" == "key" ]]; then
        auth_value="$(expand_path "$auth_value")"
        [[ -f "$auth_value" && -r "$auth_value" ]] || {
            err "私钥文件不存在或不可读: $auth_value"
            return 1
        }
        if sftp "${connection_opts[@]}" -i "$auth_value" -P "$port" "$username@$hostname"; then
            return 0
        else
            exit_code=$?
            report_connection_failure "SFTP" "$exit_code"
            return 1
        fi
    fi

    ensure_sshpass || return 1
    resolve_password_for_session password "$auth_type" "$auth_value" "SFTP" || return 1
    if SSHPASS="$password" sshpass -e sftp "${connection_opts[@]}" -P "$port" "$username@$hostname"; then
        return 0
    else
        exit_code=$?
        report_connection_failure "SFTP" "$exit_code"
        return 1
    fi
}

ssh_flow() {
    local section
    ensure_config_nonempty || return 0
    select_section section "输入要 SSH 连接的编号" || return 0
    ssh_connect_section "$section" || return 0
    return 0
}

sftp_flow() {
    local section
    ensure_config_nonempty || return 0
    select_section section "输入要 SFTP 连接的编号" || return 0
    sftp_connect_section "$section" || return 0
    return 0
}

edit_config() {
    local section old username hostname port auth_type auth_value
    local new_section new_username new_hostname new_port new_auth_type new_auth_value

    ensure_config_nonempty || return 0
    select_section section "输入要编辑的配置编号" || return 0
    old="$section"

    load_section_config "$old" username hostname port auth_type auth_value || {
        warn "检测到当前配置存在异常，将按密码(连接时输入)重新设置认证"
        username="$(ini_get "$old" "username" || true)"
        hostname="$(ini_get "$old" "hostname" || true)"
        port="$(ini_get "$old" "port" || true)"
        auth_type="password_prompt"
        auth_value=""
    }

    print_title "编辑配置 [$old]"
    prompt_for_section_name new_section "$old"
    prompt_for_username new_username "$username"
    prompt_for_hostname new_hostname "$hostname"
    prompt_for_port new_port "$port"
    prompt_for_auth_settings new_auth_type new_auth_value "$auth_type" "$auth_value"

    if ! ini_set_section "$new_section" "$new_username" "$new_hostname" "$new_port" "$new_auth_type" "$new_auth_value"; then
        err "保存配置失败"
        return 1
    fi
    if [[ "$new_section" != "$old" ]]; then
        ini_delete_section "$old"
    fi
    info "已更新配置 [$new_section]"
}

delete_ssh_config() {
    local section

    ensure_config_nonempty || return 0
    select_section section "输入要删除的配置编号" || return 0

    if prompt_yes_no "确认删除 [$section] ? [y/N]: " "N"; then
        ini_delete_section "$section"
        info "已删除 $section"
    else
        info "已取消"
    fi
}

list_configs() {
    ensure_config_nonempty || return 0
    local sections=()
    while IFS= read -r s; do
        sections+=("$s")
    done < <(list_sections)

    print_title "配置列表"
    for s in "${sections[@]}"; do
        printf '  '
        display_section_brief "$s"
    done
}

show_usage() {
    cat <<EOF
用法: qssh [命令] [参数]

命令:
  ssh [名称]    SSH 连接（可指定配置名直连）
  sftp [名称]   SFTP 连接（可指定配置名直连）
  add           添加配置
  edit          编辑配置
  delete        删除配置
  list          列出所有配置
  help          显示帮助信息

无参数运行进入交互式菜单。
EOF
}

main() {
    local choice

    check_openssh_tools
    install_qssh

    if [[ $# -gt 0 ]]; then
        case "$1" in
            ssh)
                if [[ -n "${2:-}" ]]; then
                    section_exists "$2" || { err "配置 [$2] 不存在"; exit 1; }
                    ssh_connect_section "$2"
                else
                    ssh_flow
                fi
                ;;
            sftp)
                if [[ -n "${2:-}" ]]; then
                    section_exists "$2" || { err "配置 [$2] 不存在"; exit 1; }
                    sftp_connect_section "$2"
                else
                    sftp_flow
                fi
                ;;
            add) add_ssh_config ;;
            edit) edit_config ;;
            delete|rm) delete_ssh_config ;;
            list|ls) list_configs ;;
            help|-h|--help) show_usage ;;
            *) err "未知命令: $1"; show_usage; exit 1 ;;
        esac
        return 0
    fi

    while true; do
        print_menu
        prompt_text choice "请输入菜单编号"
        case "$choice" in
            1) add_ssh_config ;;
            2) ssh_flow ;;
            3) sftp_flow ;;
            4) edit_config ;;
            5) delete_ssh_config ;;
            0) info "退出"; exit 0 ;;
            *) warn "无效输入，请输入 0-5" ;;
        esac
    done
}

init_storage

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
