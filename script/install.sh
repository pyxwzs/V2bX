#!/bin/bash

set -euo pipefail

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

# 默认指向你的仓库；可通过环境变量覆盖
RELEASE_REPO="${RELEASE_REPO:-pyxwzs/V2bX}"
REPO_BRANCH="${REPO_BRANCH:-dev_new}"
ASSET_BASE="${ASSET_BASE:-https://raw.githubusercontent.com/${RELEASE_REPO}/${REPO_BRANCH}/script}"

cur_dir=$(pwd)

[[ $EUID -ne 0 ]] && echo -e "${red}错误：${plain}必须使用 root 用户运行此脚本。" && exit 1

download_asset() {
  local name="$1"
  local dest="$2"
  if ! curl -fsSL "${ASSET_BASE}/${name}" -o "${dest}"; then
    echo -e "${red}下载 ${name} 失败：${ASSET_BASE}/${name}${plain}"
    exit 1
  fi
}

detect_os() {
  if [[ -f /etc/redhat-release ]]; then
    release="centos"
  elif grep -Eqi "debian" /etc/issue >/dev/null 2>&1; then
    release="debian"
  elif grep -Eqi "ubuntu" /etc/issue >/dev/null 2>&1; then
    release="ubuntu"
  elif grep -Eqi "centos|red hat|redhat|rocky|alma|oracle linux" /etc/issue >/dev/null 2>&1; then
    release="centos"
  elif grep -Eqi "debian" /proc/version >/dev/null 2>&1; then
    release="debian"
  elif grep -Eqi "ubuntu" /proc/version >/dev/null 2>&1; then
    release="ubuntu"
  elif grep -Eqi "centos|red hat|redhat|rocky|alma|oracle linux" /proc/version >/dev/null 2>&1; then
    release="centos"
  else
    echo -e "${red}未检测到支持的系统版本。${plain}"
    exit 1
  fi
}

detect_arch() {
  arch=$(uname -m)
  case "$arch" in
    x86_64 | x64 | amd64) arch="64" ;;
    aarch64 | arm64) arch="arm64-v8a" ;;
    s390x) arch="s390x" ;;
    *)
      arch="64"
      echo -e "${yellow}未识别架构，默认使用：${arch}${plain}"
      ;;
  esac
}

check_bits() {
  if [[ "$(getconf WORD_BIT)" != "32" ]] && [[ "$(getconf LONG_BIT)" != "64" ]]; then
    echo -e "${red}不支持 32 位系统，请使用 64 位系统。${plain}"
    exit 2
  fi
}

install_base() {
  if [[ x"${release}" == x"centos" ]]; then
    yum install -y epel-release
    yum install -y wget curl unzip tar crontabs socat ca-certificates
    update-ca-trust force-enable || true
  else
    apt-get update -y
    apt-get install -y wget curl unzip tar cron socat ca-certificates
    update-ca-certificates || true
  fi
}

latest_release_tag() {
  curl -fsSL "https://api.github.com/repos/${RELEASE_REPO}/releases/latest" \
    | grep '"tag_name":' \
    | head -n1 \
    | sed -E 's/.*"([^"]+)".*/\1/'
}

download_release() {
  local version="$1"
  # 与 .github/build/friendly-filenames.json / release.yml 产物名一致
  local url="https://github.com/${RELEASE_REPO}/releases/download/${version}/V2bX-linux-${arch}.zip"
  echo -e "下载：${url}"
  if ! wget -q -O /usr/local/V2bX/V2bX-linux.zip --no-check-certificate "${url}"; then
    echo -e "${red}下载失败。请确认已在 GitHub 创建 Release，并包含 V2bX-linux-${arch}.zip${plain}"
    exit 1
  fi
}

install_script_assets() {
  mkdir -p /usr/local/V2bX /etc/V2bX

  download_asset "initconfig.sh" "/usr/local/V2bX/initconfig.sh"
  chmod +x /usr/local/V2bX/initconfig.sh

  download_asset "V2bX.service" "/etc/systemd/system/V2bX.service"
  systemctl daemon-reload
  systemctl stop V2bX >/dev/null 2>&1 || true
  systemctl enable V2bX >/dev/null 2>&1 || true

  download_asset "V2bX.sh" "/usr/bin/V2bX"
  chmod +x /usr/bin/V2bX
  ln -sfn /usr/bin/V2bX /usr/bin/v2bx
  chmod +x /usr/bin/v2bx
}

install_V2bX() {
  local specified_version="${1:-}"

  if systemctl is-active --quiet V2bX 2>/dev/null; then
    systemctl stop V2bX || true
  fi

  rm -rf /usr/local/V2bX
  mkdir -p /usr/local/V2bX /etc/V2bX
  cd /usr/local/V2bX

  local version
  if [[ -z "$specified_version" ]]; then
    version=$(latest_release_tag || true)
    if [[ -z "$version" ]]; then
      echo -e "${red}获取最新 Release 失败。${plain}"
      echo -e "${yellow}请先在 https://github.com/${RELEASE_REPO}/releases 发布版本（上传 CI 构建的 zip）。${plain}"
      exit 1
    fi
    echo -e "检测到最新版本：${version}"
  else
    version="$specified_version"
    echo -e "安装指定版本：${version}"
  fi

  download_release "${version}"
  unzip -qo V2bX-linux.zip
  rm -f V2bX-linux.zip
  chmod +x V2bX

  # 示例配置与 geo 数据（release zip 内通常已包含）
  [[ -f geoip.dat ]] && cp -n geoip.dat /etc/V2bX/ || true
  [[ -f geosite.dat ]] && cp -n geosite.dat /etc/V2bX/ || true
  for f in config.json custom_outbound.json route.json dns.json; do
    if [[ -f "$f" && ! -f "/etc/V2bX/$f" ]]; then
      cp "$f" "/etc/V2bX/$f"
    fi
  done
  if [[ -f config.json && ! -f /etc/V2bX/config.json.example ]]; then
    cp config.json /etc/V2bX/config.json.example
  fi

  install_script_assets

  cd "${cur_dir}"
  echo -e "${green}V2bX ${version} 安装完成${plain}"
}

show_help() {
  cat <<EOF
管理命令：
  V2bX              显示菜单
  V2bX start|stop|restart|status|log
  V2bX generate     生成配置
  V2bX update       更新
  V2bX uninstall    卸载
EOF
}

prompt_generate_config() {
  echo ""
  echo -e "${green}===========================================================${plain}"
  echo -e "${green}安装完成（仓库: ${RELEASE_REPO}）${plain}"
  echo -e "${green}===========================================================${plain}"
  echo -ne "${yellow}是否立即生成配置文件? (y/n): ${plain}"
  read -r if_generate
  if [[ $if_generate =~ ^[Yy]$ ]]; then
    /usr/local/V2bX/initconfig.sh
    systemctl restart V2bX
    sleep 2
    if systemctl is-active --quiet V2bX; then
      echo -e "${green}V2bX 已启动${plain}"
    else
      echo -e "${red}启动失败，请执行: V2bX log${plain}"
    fi
  else
    echo -e "稍后可执行: ${green}V2bX generate && V2bX restart${plain}"
  fi
}

echo -e "${green}开始安装 V2bX (${RELEASE_REPO})${plain}"
detect_os
detect_arch
check_bits
install_base
install_V2bX "${1:-}"
show_help
prompt_generate_config
