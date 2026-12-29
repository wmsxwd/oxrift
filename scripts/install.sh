#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'Oxrift 操作失败：%s\n' "$*" >&2
    exit 1
}

config_dir=/etc/oxrift
config="$config_dir/oxrift.yaml"
unit=/etc/systemd/system/oxrift.service
binary=/usr/local/bin/oxrift
manager=/usr/local/bin/oxriftctl
script_url=https://raw.githubusercontent.com/wmsxwd/oxrift/main/scripts/install.sh

install_manager() (
    local staged
    staged=$(mktemp "$manager.XXXXXXXX")
    trap 'rm -f -- "$staged"' EXIT
    install -m 0755 "$1" "$staged"
    mv -fT -- "$staged" "$manager"
)

confirm() {
    local answer
    read -rp "$1 [y/N] " answer
    [[ $answer == [yY] ]] || { echo '已取消。'; exit 0; }
}

lock_install() {
    exec 9>/run/lock/oxrift-install.lock
    flock -n 9 || fail '另一个管理进程正在运行。'
}

edit_config() (
    local editor=${EDITOR:-vi} draft
    lock_install
    [[ -f $config && ! -L $config ]] || fail "请检查配置路径 $config。"
    draft=$(mktemp "$config_dir/.edit.XXXXXXXX.yaml")
    trap 'rm -f -- "$draft"' EXIT
    cp -- "$config" "$draft"
    "$editor" "$draft"
    if cmp -s "$draft" "$config"; then
        echo '配置未修改。'
        return
    fi
    chown --reference="$config" "$draft"
    chmod --reference="$config" "$draft"
    runuser -u oxrift -- "$binary" check --config "$draft"
    mv -fT -- "$draft" "$config"
    echo '配置已保存。'
    confirm '立即重启服务？'
    systemctl restart oxrift.service
)

open_ports() {
    local port proto
    read -rp '输入端口号，或输入 ALL 放行全部 TCP 和 UDP 端口：' port
    if [[ $port == ALL ]]; then
        echo '警告：所有监听端口都可能暴露到公网。'
        confirm '确认放行 1–65535 的所有 TCP 和 UDP 端口？'
    elif [[ ! $port =~ ^[1-9][0-9]{0,4}$ ]] || ((port > 65535)); then
        fail '端口范围为 1–65535。'
    else
        confirm "确认放行 TCP 和 UDP 端口 $port？"
    fi
    if systemctl is-active --quiet firewalld.service; then
        [[ $port != ALL ]] || port=1-65535
        for proto in tcp udp; do
            firewall-cmd --permanent --add-port="$port/$proto"
            firewall-cmd --add-port="$port/$proto"
        done
    elif command -v ufw >/dev/null && LC_ALL=C ufw status | grep -q '^Status: active'; then
        [[ $port != ALL ]] || port=1:65535
        ufw allow "$port/tcp"
        ufw allow "$port/udp"
    else
        fail '未检测到运行中的 firewalld 或 UFW。'
    fi
}

menu_action() (
    set -e
    local tmp
    case $1 in
        0) edit_config ;;
        1)
            [[ ! -e $binary ]] || fail '已安装，请选择更新。'
            bash "$0" --install ;;
        2)
            [[ -x $binary ]] || fail '请先安装。'
            confirm '更新核心并启用开机自启、重启服务？'
            bash "$0" --install ;;
        3)
            confirm "停止服务并删除 $unit 和 $binary？保留配置、用户和管理脚本。"
            lock_install
            if [[ -e $unit ]]; then
                systemctl disable --now oxrift.service
                rm -- "$unit"
                systemctl daemon-reload
            fi
            rm -f -- "$binary"
            echo '已卸载 Oxrift。' ;;
        4) systemctl start oxrift.service ;;
        5) systemctl stop oxrift.service ;;
        6) systemctl restart oxrift.service ;;
        7) systemctl --no-pager status oxrift.service || [[ $? == 3 ]] ;;
        8)
            echo '按 Ctrl+C 返回菜单。'
            journalctl -u oxrift.service -n 50 -f ;;
        9) systemctl enable oxrift.service ;;
        10) systemctl disable oxrift.service ;;
        11) "$binary" --version ;;
        12)
            confirm "从 $script_url 更新管理脚本？"
            lock_install
            tmp=$(mktemp)
            trap 'rm -f -- "$tmp"' EXIT
            curl -fsSL --retry 3 "$script_url" -o "$tmp"
            bash -n "$tmp"
            grep -q '^menu_action()' "$tmp"
            install_manager "$tmp"
            echo '已更新，重新运行 oxriftctl 生效。' ;;
        13)
            confirm '生成 V2Node 配置并安装最新核心、启用开机自启、重启服务？'
            bash "$0" --setup ;;
        14) open_ports ;;
        *) echo '请输入 0–15 之间的菜单编号。' ;;
    esac
)

show_menu() {
    local green='' reset='' choice state boot
    if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
        green=$'\033[32m'
        reset=$'\033[0m'
    fi
    while true; do
        if [[ -x $binary ]]; then
            state=$(systemctl is-active oxrift.service 2>/dev/null) || :
            boot=$(systemctl is-enabled oxrift.service 2>/dev/null) || :
            state="${state:-未知}    开机自启：${boot:-未知}"
        else
            state=未安装
        fi
        cat <<MENU

  ${green}Oxrift 后端管理脚本${reset} · Linux / systemd
  https://github.com/wmsxwd/oxrift
  服务状态：$state
  ---------------------------------------
  ${green} 0.${reset} 修改配置文件
  ---------------------------------------
  ${green} 1.${reset} 安装 Oxrift
  ${green} 2.${reset} 更新 Oxrift
  ${green} 3.${reset} 卸载 Oxrift
  ---------------------------------------
  ${green} 4.${reset} 启动 Oxrift
  ${green} 5.${reset} 停止 Oxrift
  ${green} 6.${reset} 重启 Oxrift
  ${green} 7.${reset} 查看服务状态
  ${green} 8.${reset} 查看实时日志
  ---------------------------------------
  ${green} 9.${reset} 设置开机自启
  ${green}10.${reset} 取消开机自启
  ---------------------------------------
  ${green}11.${reset} 查看核心版本
  ${green}12.${reset} 更新管理脚本
  ${green}13.${reset} 生成 V2Node 配置并安装
  ${green}14.${reset} 放行网络端口
  ${green}15.${reset} 退出脚本

MENU
        read -rp '请选择 [0–15]：' choice || return 0
        [[ $choice != 15 ]] || return 0
        # Keep failures and Ctrl+C in the selected action local to that action.
        trap ':' INT
        set +e
        menu_action "$choice"
        case $? in 0|130) ;; *) echo '操作失败，请检查上方提示。' >&2 ;; esac
        set -e
        trap - INT
        read -rp '按回车返回菜单…' || return 0
    done
}

require_systemd() {
    [[ $EUID -eq 0 ]] || fail '请用 root 用户运行。'
    [[ $(uname -s) == Linux && -d /run/systemd/system ]] || fail '需要运行 systemd 的 Linux 系统。'
}

if [[ ${1:-} == --menu || ( ${0##*/} == oxriftctl && $# == 0 ) ]]; then
    require_systemd
    show_menu
    exit 0
fi

version=
panel_interface=
api_host=
api_key=
node_ids=
while (($#)); do
    case $1 in
        --install) shift ;;
        --setup)
            panel_interface=v2node
            read -rp '面板地址（含 https:// 或 http://）：' api_host
            read -rp '节点 ID（多个用英文逗号分隔）：' node_ids
            read -rsp '节点通讯密钥：' api_key
            echo
            shift ;;
        --interface|--api-host|--api-key|--node-id)
            [[ -n ${2:-} ]] || fail "$1 需要填写值。"
            case $1 in
                --interface) panel_interface=$2 ;;
                --api-host) api_host=$2 ;;
                --api-key) api_key=$2 ;;
                --node-id) node_ids=$2 ;;
            esac
            shift 2
            ;;
        -h|--help)
            printf '用法：bash install.sh [--menu] 或 bash install.sh [版本号] [--interface v2node --api-host URL --node-id ID[,ID] --api-key KEY]\n'
            exit 0
            ;;
        --*) fail "未知选项：$1" ;;
        *)
            [[ -z $version ]] || fail '只接受一个版本号。'
            version=$1
            shift
            ;;
    esac
done

case $panel_interface in
    '')
        [[ -z $api_host && -z $api_key && -z $node_ids ]] || fail '使用面板参数时请填写 --interface v2node。'
        ;;
    v2node)
        [[ -n $api_host && -n $api_key && -n $node_ids ]] || fail '接入 V2Node 时需要同时填写 --api-host、--node-id 和 --api-key。'
        [[ $node_ids =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || fail '节点 ID 必须是正整数，多个 ID 用英文逗号分隔。'
        [[ $api_host != *[[:cntrl:]]* && $api_key != *[[:cntrl:]]* ]] || fail '面板地址和密钥不能包含控制字符。'
        ;;
    *) fail '不支持指定的面板接口。当前可用接口为 v2node。' ;;
esac

yaml_string() {
    local value=${1//\\/\\\\}
    value=${value//\"/\\\"}
    printf '"%s"' "$value"
}

write_config() {
    printf 'schema_version: 2\n'
    case $panel_interface in
        v2node)
            printf '\nremote_configs:\n  panel:\n    interface: %s\n' "$panel_interface"
            printf '    url: %s\n' "$(yaml_string "$api_host")"
            printf '    token: %s\n' "$(yaml_string "$api_key")"
            printf '    node_ids: [%s]\n' "${node_ids//,/, }"
            ;;
    esac
}

require_systemd

case $(uname -m) in
    x86_64) asset=oxrift-linux-amd64 ;;
    aarch64) asset=oxrift-linux-arm64 ;;
    *) fail '支持 x86_64 和 aarch64。' ;;
esac

for command in curl sha256sum systemctl useradd runuser flock; do
    command -v "$command" >/dev/null || fail "缺少命令 $command。"
done

repository=https://github.com/hajidishu/oxrift
if [[ -z $version ]]; then
    latest=$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' "$repository/releases/latest")
    version=${latest##*/}
fi
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail '版本格式应为 v0.0.1。'
release_url="$repository/releases/download/$version"

work_dir=$(mktemp -d)
staged_binary=
staged_config=
cleanup() {
    rm -rf -- "$work_dir"
    if [[ -n $staged_binary ]]; then
        rm -f -- "$staged_binary"
    fi
    if [[ -n $staged_config ]]; then
        rm -f -- "$staged_config"
    fi
}
trap cleanup EXIT

curl -fsSL --retry 3 "$release_url/SHA256SUMS" -o "$work_dir/SHA256SUMS"
expected=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$work_dir/SHA256SUMS")
if [[ -z $expected && $version == v0.0.1 ]]; then
    command -v tar >/dev/null || fail '安装旧版压缩包需要 tar。'
    asset+=.tar.gz
    expected=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$work_dir/SHA256SUMS")
fi
[[ $expected =~ ^[0-9a-f]{64}$ ]] || fail "找不到 $asset 的 SHA-256。"
download="$work_dir/$asset"
curl -fsSL --retry 3 "$release_url/$asset" -o "$download"
(cd "$work_dir" && printf '%s  %s\n' "$expected" "$asset" | sha256sum --check --status) \
    || fail '下载文件的 SHA-256 校验失败。'
if [[ $asset == *.tar.gz ]]; then
    tar --no-same-owner -xzf "$download" -C "$work_dir" oxrift
    download="$work_dir/oxrift"
else
    chmod u+x "$download"
fi
[[ $("$download" --version) == "oxrift ${version#v}" ]] || fail '无法运行当前版本的二进制文件。'

lock_install

create_config=false
if [[ ! -e $config && ! -L $config ]]; then
    create_config=true
elif [[ -n $panel_interface ]] && ! cmp -s "$config" <(write_config); then
    if [[ ! -L $config ]] && cmp -s "$config" <(printf 'schema_version: 2\n'); then
        create_config=true
    else
        fail "已有配置 $config，请在文件的 remote_configs 下修改或添加面板。"
    fi
fi

if ! id oxrift >/dev/null 2>&1; then
    useradd --system --user-group --no-create-home --shell /usr/sbin/nologin oxrift
fi
if [[ ! -d $config_dir ]]; then
    install -d -m 0750 -o root -g oxrift "$config_dir"
fi
if [[ ! -d $config_dir/.oxrift-cache ]]; then
    install -d -m 0750 -o oxrift -g oxrift "$config_dir/.oxrift-cache"
fi
config_to_check=$config
if [[ $create_config == true ]]; then
    staged_config=$(mktemp "$config_dir/.oxrift.yaml.XXXXXXXX")
    write_config > "$staged_config"
    chgrp oxrift "$staged_config"
    chmod 0640 "$staged_config"
    config_to_check=$staged_config
fi

install -d "${binary%/*}"
staged_binary=$(mktemp "${binary}.XXXXXXXX")
install -m 0755 "$download" "$staged_binary"
runuser -u oxrift -- "$staged_binary" check --config "$config_to_check"
if [[ -n $staged_config ]]; then
    mv -fT -- "$staged_config" "$config"
fi
mv -fT -- "$staged_binary" "$binary"

if [[ ! -e $unit && ! -L $unit ]]; then
    cat > "$work_dir/oxrift.service" <<'UNIT'
[Unit]
Description=Oxrift proxy core
Wants=network-online.target
After=network-online.target

[Service]
Type=exec
User=oxrift
Group=oxrift
WorkingDirectory=/etc/oxrift
ExecStart=/usr/local/bin/oxrift run --config /etc/oxrift/oxrift.yaml
Restart=on-failure
RestartSec=3s
LimitNOFILE=262144
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT
    install -m 0644 "$work_dir/oxrift.service" "$unit"
fi

if [[ -f $0 && ! $0 -ef $manager ]]; then
    install_manager "$0"
    echo '运行 oxriftctl 打开管理菜单。'
fi
systemctl daemon-reload
systemctl enable oxrift.service
systemctl restart oxrift.service
systemctl is-active --quiet oxrift.service
printf 'Oxrift %s 已安装并启动。配置文件：%s\n' "$version" "$config"
