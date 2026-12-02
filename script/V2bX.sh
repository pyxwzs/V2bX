#!/bin/bash

set -euo pipefail

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

SERVICE="V2bX"
REPO_RAW_BASE="${REPO_RAW_BASE:-https://raw.githubusercontent.com/pyxwzs/V2bX/dev_new}"
INSTALL_SCRIPT_URL="${INSTALL_SCRIPT_URL:-${REPO_RAW_BASE}/script/install.sh}"

show_menu() {
  cat <<EOF
V2bX 管理脚本 (pyxwzs/V2bX)
------------------------------------------
Usage: V2bX <command>

Commands:
  menu         显示本菜单
  start        启动 V2bX
  stop         停止 V2bX
  restart      重启 V2bX
  status       查看运行状态
  enable       设置开机自启
  disable      取消开机自启
  log          查看实时日志
  generate     运行配置向导
  version      查看版本信息
  x25519       生成 X25519 密钥
  install      输出安装提示
  uninstall    停止并移除 V2bX
  update       重新执行在线安装脚本
------------------------------------------
EOF
}

ensure_root() {
  if [[ $EUID -ne 0 ]]; then
    echo -e "${red}请使用 root 用户执行。${plain}"
    exit 1
  fi
}

case "${1:-menu}" in
  menu)
    show_menu
    ;;
  start)
    ensure_root
    systemctl start "${SERVICE}.service"
    systemctl status "${SERVICE}.service" --no-pager
    ;;
  stop)
    ensure_root
    systemctl stop "${SERVICE}.service"
    ;;
  restart)
    ensure_root
    systemctl restart "${SERVICE}.service"
    systemctl status "${SERVICE}.service" --no-pager
    ;;
  status)
    systemctl status "${SERVICE}.service" --no-pager
    ;;
  enable)
    ensure_root
    systemctl enable "${SERVICE}.service"
    ;;
  disable)
    ensure_root
    systemctl disable "${SERVICE}.service"
    ;;
  log)
    journalctl -u "${SERVICE}.service" -e --no-pager -f
    ;;
  generate)
    ensure_root
    if [[ -x /usr/local/V2bX/initconfig.sh ]]; then
      /usr/local/V2bX/initconfig.sh
    else
      bash <(curl -fsSL "${REPO_RAW_BASE}/script/initconfig.sh")
    fi
    ;;
  version)
    /usr/local/V2bX/V2bX version
    ;;
  x25519)
    /usr/local/V2bX/V2bX x25519
    ;;
  install)
    echo -e "请重新运行在线安装脚本："
    echo -e "${green}bash <(curl -fsSL ${INSTALL_SCRIPT_URL})${plain}"
    ;;
  uninstall)
    ensure_root
    systemctl stop "${SERVICE}.service" || true
    systemctl disable "${SERVICE}.service" || true
    rm -f /etc/systemd/system/"${SERVICE}.service"
    systemctl daemon-reload
    rm -rf /usr/local/V2bX
    rm -f /usr/bin/V2bX /usr/bin/v2bx
    echo -e "${green}V2bX 已卸载。${plain}"
    echo -e "${yellow}配置目录 /etc/V2bX 已保留，如需删除请手动执行: rm -rf /etc/V2bX${plain}"
    ;;
  update)
    ensure_root
    bash <(curl -fsSL "${INSTALL_SCRIPT_URL}") "${2:-}"
    ;;
  *)
    echo -e "${red}未知命令：$1${plain}"
    show_menu
    exit 1
    ;;
esac
