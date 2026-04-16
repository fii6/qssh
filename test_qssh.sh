#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$SCRIPT_DIR/qssh.sh"
TMP_BASE="${TMPDIR:-$HOME/tmp}"
TEST_ROOT="$(mktemp -d "$TMP_BASE/qssh-test.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

pass() {
    printf 'PASS %s\n' "$1"
}

make_fake_openssh() {
    local fakebin="$1"
    cat > "$fakebin/ssh" <<'SH'
#!/data/data/com.termux/files/usr/bin/bash
exit 0
SH
    cat > "$fakebin/sftp" <<'SH'
#!/data/data/com.termux/files/usr/bin/bash
exit 0
SH
    chmod +x "$fakebin/ssh" "$fakebin/sftp"
}

make_fake_sshpass_logger() {
    local fakebin="$1"
    local protocol="$2"

    cat > "$fakebin/sshpass" <<'SH'
#!/data/data/com.termux/files/usr/bin/bash
printf 'SSHPASS=%s\n' "$SSHPASS" >> "$TEST_LOG"
printf 'SSHPASS_ARGS=%s\n' "$*" >> "$TEST_LOG"
exit 0
SH
    chmod +x "$fakebin/sshpass"

    cat > "$fakebin/$protocol" <<SH
#!/data/data/com.termux/files/usr/bin/bash
printf '${protocol^^}_ARGS=%s\\n' "\$*" >> "\$TEST_LOG"
exit 0
SH
    chmod +x "$fakebin/$protocol"
}

run_app() {
    local case_dir="$1"
    local input="$2"
    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<EOF >/dev/null 2>/dev/null
$input
EOF
}

assert_python() {
    local code="$1"
    bash -lc "python - <<'PY'
$code
PY"
}

case_menu_has_colors() {
    local case_dir="$TEST_ROOT/menu_has_colors"
    mkdir -p "$case_dir/home" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"

    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >"$case_dir/menu.out" 2>/dev/null
0
EOF

    MENU_OUT="$case_dir/menu.out" bash -lc '
python - <<PY
from pathlib import Path
text = Path("$MENU_OUT").read_text()
assert "\x1b[1;32m1) 添加配置\x1b[0m" in text
assert "\x1b[1;36m2) SSH 连接\x1b[0m" in text
assert "\x1b[1;35m3) SFTP 连接\x1b[0m" in text
PY
'
    pass menu_has_colors
}

case_add_password_saved() {
    local case_dir="$TEST_ROOT/add_password_saved"
    mkdir -p "$case_dir/home" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"

    run_app "$case_dir" $'1\ntest\n\n1.2.3.4\n\np\ny\nsecret123\n0'

    HOME="$case_dir/home" assert_python '
from pathlib import Path
lines = Path.home().joinpath(".ssh/qssh.ini").read_text().splitlines()
assert "[test]" in lines
assert "username = root" in lines
assert "hostname = 1.2.3.4" in lines
assert "port = 22" in lines
assert "auth_type = password_saved" in lines
assert "auth_value = secret123" in lines
'
    pass add_password_saved
}

case_add_password_prompt() {
    local case_dir="$TEST_ROOT/add_password_prompt"
    mkdir -p "$case_dir/home" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"

    run_app "$case_dir" $'1\nprompt-only\n\n2.2.2.2\n\np\nn\n0'

    HOME="$case_dir/home" assert_python '
from pathlib import Path
lines = Path.home().joinpath(".ssh/qssh.ini").read_text().splitlines()
idx = lines.index("auth_type = password_prompt")
assert lines[idx + 1] == "auth_value = ", lines[idx + 1]
'
    pass add_password_prompt
}

case_edit_keep_key() {
    local case_dir="$TEST_ROOT/edit_keep_key"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"
    printf 'dummy' > "$case_dir/home/.ssh/mykey"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[server1]
username = root
hostname = host.example
port = 22
auth_type = key
auth_value = $case_dir/home/.ssh/mykey

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"

    run_app "$case_dir" $'4\n1\n\n\n\n\n\n\n0'

    HOME="$case_dir/home" assert_python '
from pathlib import Path
lines = Path.home().joinpath(".ssh/qssh.ini").read_text().splitlines()
idx = lines.index("auth_type = key")
assert lines[idx + 1].startswith("auth_value = ")
assert lines[idx + 1] != "auth_value = key"
'
    pass edit_keep_key
}

case_connect_saved_password_ssh() {
    local case_dir="$TEST_ROOT/connect_saved_password_ssh"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin" "$case_dir/logs"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[s1]
username = admin
hostname = 10.0.0.1
port = 2222
auth_type = password_saved
auth_value = topsecret

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    make_fake_sshpass_logger "$case_dir/fakebin" ssh

    TEST_LOG="$case_dir/logs/run.log" HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >/dev/null
2
1
0
EOF

    TEST_LOG="$case_dir/logs/run.log" bash -lc '
set -e
log="$TEST_LOG"
grep -q "SSHPASS=topsecret" "$log"
grep -q "SSHPASS_ARGS=-e ssh -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=yes -p 2222 admin@10.0.0.1" "$log"
'
    pass connect_saved_password_ssh
}

case_connect_prompt_password_ssh() {
    local case_dir="$TEST_ROOT/connect_prompt_password_ssh"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin" "$case_dir/logs"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[s1]
username = admin
hostname = 10.0.0.2
port = 2200
auth_type = password_prompt
auth_value = should_be_ignored

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    make_fake_sshpass_logger "$case_dir/fakebin" ssh

    TEST_LOG="$case_dir/logs/run.log" HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >/dev/null
2
1
entered-pass
0
EOF

    TEST_LOG="$case_dir/logs/run.log" bash -lc '
set -e
log="$TEST_LOG"
grep -q "SSHPASS=entered-pass" "$log"
grep -q "SSHPASS_ARGS=-e ssh -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=yes -p 2200 admin@10.0.0.2" "$log"
'
    pass connect_prompt_password_ssh
}

case_connect_saved_password_sftp() {
    local case_dir="$TEST_ROOT/connect_saved_password_sftp"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin" "$case_dir/logs"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[s1]
username = admin
hostname = 10.0.0.3
port = 2022
auth_type = password_saved
auth_value = sftpsecret

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    make_fake_sshpass_logger "$case_dir/fakebin" sftp

    TEST_LOG="$case_dir/logs/run.log" HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >/dev/null
3
1
0
EOF

    TEST_LOG="$case_dir/logs/run.log" bash -lc '
set -e
log="$TEST_LOG"
grep -q "SSHPASS=sftpsecret" "$log"
grep -q "SSHPASS_ARGS=-e sftp -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=yes -P 2022 admin@10.0.0.3" "$log"
'
    pass connect_saved_password_sftp
}

case_connect_prompt_password_sftp() {
    local case_dir="$TEST_ROOT/connect_prompt_password_sftp"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin" "$case_dir/logs"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[s1]
username = admin
hostname = 10.0.0.4
port = 2023
auth_type = password_prompt
auth_value = should_be_ignored

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    make_fake_sshpass_logger "$case_dir/fakebin" sftp

    TEST_LOG="$case_dir/logs/run.log" HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >/dev/null
3
1
entered-sftp-pass
0
EOF

    TEST_LOG="$case_dir/logs/run.log" bash -lc '
set -e
log="$TEST_LOG"
grep -q "SSHPASS=entered-sftp-pass" "$log"
grep -q "SSHPASS_ARGS=-e sftp -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=yes -P 2023 admin@10.0.0.4" "$log"
'
    pass connect_prompt_password_sftp
}

case_ssh_auth_failure_returns_menu() {
    local case_dir="$TEST_ROOT/ssh_auth_failure_returns_menu"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[s1]
username = admin
hostname = 10.0.0.5
port = 22
auth_type = password_saved
auth_value = wrongpass

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    cat > "$case_dir/fakebin/sshpass" <<'SH'
#!/data/data/com.termux/files/usr/bin/bash
exit 5
SH
    chmod +x "$case_dir/fakebin/sshpass"

    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" <<'EOF' >"$case_dir/output.log" 2>&1
2
1
0
EOF

    OUTPUT_LOG="$case_dir/output.log" bash -lc '
python - <<PY
from pathlib import Path
text = Path("$OUTPUT_LOG").read_text()
assert "SSH 认证失败：密码可能不正确" in text
assert "已返回主菜单，可修改配置后重试。" in text
assert text.count("qssh · SSH / SFTP 快捷连接") >= 2
PY
'
    pass ssh_auth_failure_returns_menu
}

case_cli_ssh_direct() {
    local case_dir="$TEST_ROOT/cli_ssh_direct"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin" "$case_dir/logs"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[myserver]
username = deploy
hostname = 10.0.0.10
port = 2222
auth_type = password_saved
auth_value = clipass

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"
    make_fake_openssh "$case_dir/fakebin"
    make_fake_sshpass_logger "$case_dir/fakebin" ssh

    TEST_LOG="$case_dir/logs/run.log" HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" ssh myserver >/dev/null

    TEST_LOG="$case_dir/logs/run.log" bash -lc '
set -e
log="$TEST_LOG"
grep -q "SSHPASS=clipass" "$log"
grep -q "SSHPASS_ARGS=-e ssh -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UpdateHostKeys=yes -p 2222 deploy@10.0.0.10" "$log"
'
    pass cli_ssh_direct
}

case_cli_list() {
    local case_dir="$TEST_ROOT/cli_list"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[server-a]
username = root
hostname = 1.1.1.1
port = 22
auth_type = key
auth_value = /path/to/key

[server-b]
username = admin
hostname = 2.2.2.2
port = 3322
auth_type = password_saved
auth_value = pw123

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"

    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" list >"$case_dir/list.out" 2>/dev/null

    LIST_OUT="$case_dir/list.out" bash -lc '
python - <<PY
from pathlib import Path
text = Path("$LIST_OUT").read_text()
assert "server-a" in text
assert "server-b" in text
assert "root@1.1.1.1:22" in text
assert "admin@2.2.2.2:3322" in text
PY
'
    pass cli_list
}

case_incomplete_config_handled() {
    local case_dir="$TEST_ROOT/incomplete_config"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"
    cat > "$case_dir/home/.ssh/qssh.ini" <<EOF
[broken]
username = root
hostname = 1.2.3.4

EOF
    chmod 600 "$case_dir/home/.ssh/qssh.ini"

    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" ssh broken >"$case_dir/out.log" 2>&1 || true

    OUTPUT_LOG="$case_dir/out.log" bash -lc '
python - <<PY
from pathlib import Path
text = Path("$OUTPUT_LOG").read_text()
assert "不完整" in text or "缺少必要字段" in text, f"Expected incomplete config error, got: {text}"
PY
'
    pass incomplete_config_handled
}

case_no_blank_line_accumulation() {
    local case_dir="$TEST_ROOT/no_blank_accumulation"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"

    run_app "$case_dir" $'1\ntest1\n\n1.1.1.1\n\np\nn\n0'
    run_app "$case_dir" $'4\n1\n\n\n\n\n\n\n0'
    run_app "$case_dir" $'4\n1\n\n\n\n\n\n\n0'
    run_app "$case_dir" $'4\n1\n\n\n\n\n\n\n0'

    HOME="$case_dir/home" assert_python '
from pathlib import Path
text = Path.home().joinpath(".ssh/qssh.ini").read_text()
lines = text.splitlines()
consecutive_blanks = 0
max_blanks = 0
for line in lines:
    if line.strip() == "":
        consecutive_blanks += 1
        if consecutive_blanks > max_blanks:
            max_blanks = consecutive_blanks
    else:
        consecutive_blanks = 0
assert max_blanks <= 1, f"Found {max_blanks} consecutive blank lines after multiple edits"
'
    pass no_blank_line_accumulation
}

case_cli_nonexistent_section() {
    local case_dir="$TEST_ROOT/cli_nonexistent"
    mkdir -p "$case_dir/home/.ssh" "$case_dir/prefix/bin" "$case_dir/fakebin"
    make_fake_openssh "$case_dir/fakebin"
    touch "$case_dir/home/.ssh/qssh.ini"
    chmod 600 "$case_dir/home/.ssh/qssh.ini"

    HOME="$case_dir/home" PREFIX="$case_dir/prefix" PATH="$case_dir/fakebin:$PATH" bash "$APP" ssh nosuch >"$case_dir/out.log" 2>&1 || true

    OUTPUT_LOG="$case_dir/out.log" bash -lc '
python - <<PY
from pathlib import Path
text = Path("$OUTPUT_LOG").read_text()
assert "不存在" in text, f"Expected not-found error, got: {text}"
PY
'
    pass cli_nonexistent_section
}

case_menu_has_colors
case_add_password_saved
case_add_password_prompt
case_edit_keep_key
case_connect_saved_password_ssh
case_connect_prompt_password_ssh
case_connect_saved_password_sftp
case_connect_prompt_password_sftp
case_ssh_auth_failure_returns_menu
case_cli_ssh_direct
case_cli_list
case_incomplete_config_handled
case_no_blank_line_accumulation
case_cli_nonexistent_section

echo 'ALL TESTS PASSED'
