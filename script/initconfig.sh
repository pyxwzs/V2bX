#!/bin/bash

set -euo pipefail

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

[[ $EUID -ne 0 ]] && echo -e "${red}请使用 root 运行配置向导${plain}" && exit 1

add_node_config() {
  echo -e "${green}请选择节点核心类型：${plain}"
  echo -e "${green}1. xray      (vmess/vless/trojan/ss/socks)${plain}"
  echo -e "${green}2. singbox   (vmess/vless/trojan/ss/hysteria/hysteria2/tuic/anytls)${plain}"
  echo -e "${green}3. hysteria2 (仅 hysteria2 独立核心)${plain}"
  while true; do
    read -rp "请输入：" core_type
    if [[ "$core_type" == "1" ]]; then
      core="xray"
      core_xray=true
      break
    elif [[ "$core_type" == "2" ]]; then
      core="sing"
      core_sing=true
      break
    elif [[ "$core_type" == "3" ]]; then
      core="hysteria2"
      core_hy2=true
      break
    else
      echo "无效选择，请输入 1、2 或 3。"
    fi
  done

  while true; do
    read -rp "请输入节点 Node ID：" NodeID
    if [[ "$NodeID" =~ ^[0-9]+$ ]]; then
      break
    fi
    echo "错误：请输入正确的数字作为 Node ID。"
  done

  echo -e "${yellow}请选择节点传输协议：${plain}"
  echo -e "${green}1. Shadowsocks${plain}"
  echo -e "${green}2. Vless${plain}"
  echo -e "${green}3. Vmess${plain}"
  echo -e "${green}4. Hysteria${plain}"
  echo -e "${green}5. Hysteria2${plain}"
  echo -e "${green}6. Tuic${plain}"
  echo -e "${green}7. Trojan${plain}"
  echo -e "${green}8. Socks5${plain}"
  echo -e "${green}9. AnyTLS${plain}"
  read -rp "请输入：" NodeType
  case "$NodeType" in
    1) NodeType="shadowsocks" ;;
    2) NodeType="vless" ;;
    3) NodeType="vmess" ;;
    4) NodeType="hysteria" ;;
    5) NodeType="hysteria2" ;;
    6) NodeType="tuic" ;;
    7) NodeType="trojan" ;;
    8) NodeType="socks" ;;
    9) NodeType="anytls" ;;
    *) NodeType="shadowsocks" ;;
  esac

  if [[ "$NodeType" == "socks" && "$core" != "xray" ]]; then
    echo -e "${yellow}Socks5 仅支持 Xray 核心，已自动切换为 Xray${plain}"
    core="xray"
    core_xray=true
    core_sing=false
    core_hy2=false
  fi

  if [[ "$core" == "hysteria2" && "$NodeType" != "hysteria2" ]]; then
    echo -e "${yellow}hysteria2 独立核心仅支持 hysteria2 协议，已自动切换协议${plain}"
    NodeType="hysteria2"
  fi

  if [[ "$NodeType" == "hysteria" || "$NodeType" == "tuic" || "$NodeType" == "anytls" ]]; then
    if [[ "$core" != "sing" ]]; then
      echo -e "${yellow}${NodeType} 需使用 sing 核心，已自动切换为 sing${plain}"
      core="sing"
      core_sing=true
      core_xray=false
      core_hy2=false
    fi
  fi

  if [[ "$NodeType" == "hysteria2" && "$core" == "xray" ]]; then
    echo -e "${yellow}hysteria2 不支持 xray，已自动切换为 sing${plain}"
    core="sing"
    core_sing=true
    core_xray=false
  fi

  cert_mode="none"
  if [[ "$NodeType" != "socks" && "$NodeType" != "shadowsocks" ]]; then
    echo -e "${yellow}证书模式 (none/file/http/dns/self)，默认 none：${plain}"
    read -rp "请输入：" cert_mode_input
    cert_mode=${cert_mode_input:-none}
  fi

  nodes_config+=(
    "{
      \"Core\": \"$core\",
      \"ApiHost\": \"$ApiHost\",
      \"ApiKey\": \"$ApiKey\",
      \"NodeID\": $NodeID,
      \"NodeType\": \"$NodeType\",
      \"Timeout\": 30,
      \"ListenIP\": \"0.0.0.0\",
      \"SendIP\": \"0.0.0.0\",
      \"DeviceOnlineMinTraffic\": 100,
      \"EnableProxyProtocol\": false,
      \"EnableTFO\": true,
      \"DNSType\": \"UseIPv4\",
      \"CertConfig\": {
        \"CertMode\": \"$cert_mode\",
        \"CertFile\": \"/etc/V2bX/fullchain.cer\",
        \"KeyFile\": \"/etc/V2bX/cert.key\"
      }
    }"
  )
}

generate_config_file() {
  echo -e "${yellow}V2bX 配置文件生成向导 (pyxwzs/V2bX)${plain}"
  echo -e "${red}生成的配置将写入 /etc/V2bX/config.json，旧文件备份为 config.json.bak${plain}"
  read -rp "确定继续？(y/n): " continue_prompt
  if [[ "$continue_prompt" =~ ^[Nn] ]]; then
    exit 0
  fi

  nodes_config=()
  first_node=true
  core_xray=false
  core_sing=false
  core_hy2=false
  fixed_api_info=false

  mkdir -p /etc/V2bX

  while true; do
    if [[ "$first_node" == true ]]; then
      read -rp "请输入机场网址 (ApiHost): " ApiHost
      read -rp "请输入面板对接 API Key: " ApiKey
      read -rp "是否固定机场网址和 API Key？(y/n): " fixed_api
      if [[ "$fixed_api" =~ ^[Yy]$ ]]; then
        fixed_api_info=true
      fi
      first_node=false
      add_node_config
    else
      read -rp "是否继续添加节点？(回车继续，n 退出): " continue_adding_node
      if [[ "$continue_adding_node" =~ ^[Nn] ]]; then
        break
      fi
      if [[ "$fixed_api_info" == false ]]; then
        read -rp "请输入机场网址 (ApiHost): " ApiHost
        read -rp "请输入面板对接 API Key: " ApiKey
      fi
      add_node_config
    fi
  done

  # Release 二进制默认编入 xray + sing + hysteria2，这里按实际用到的核心写 Cores
  cores_parts=()
  if [[ "$core_xray" == true ]]; then
    cores_parts+=('{
      "Type": "xray",
      "Log": { "Level": "error", "ErrorPath": "/etc/V2bX/error.log" },
      "AssetPath": "/etc/V2bX/",
      "OutboundConfigPath": "/etc/V2bX/custom_outbound.json",
      "RouteConfigPath": "/etc/V2bX/route.json"
    }')
  fi
  if [[ "$core_sing" == true ]]; then
    cores_parts+=('{
      "Type": "sing",
      "Log": { "Level": "error", "Timestamp": true },
      "NTP": { "Enable": true, "Server": "time.apple.com", "ServerPort": 0 }
    }')
  fi
  if [[ "$core_hy2" == true ]]; then
    cores_parts+=('{
      "Type": "hysteria2",
      "Log": { "Level": "error" }
    }')
  fi
  if [[ ${#cores_parts[@]} -eq 0 ]]; then
    cores_parts+=('{
      "Type": "xray",
      "Log": { "Level": "error", "ErrorPath": "/etc/V2bX/error.log" },
      "AssetPath": "/etc/V2bX/",
      "OutboundConfigPath": "/etc/V2bX/custom_outbound.json",
      "RouteConfigPath": "/etc/V2bX/route.json"
    }')
  fi
  cores_config="[$(IFS=,; echo "${cores_parts[*]}")]"

  formatted_nodes_config=$(IFS=,; echo "${nodes_config[*]}")

  if [[ -f /etc/V2bX/config.json ]]; then
    cp /etc/V2bX/config.json /etc/V2bX/config.json.bak
  fi

  cat > /etc/V2bX/config.json <<EOF
{
  "Log": {
    "Level": "info",
    "Output": ""
  },
  "Cores": $cores_config,
  "Nodes": [
    $formatted_nodes_config
  ]
}
EOF

  if [[ ! -f /etc/V2bX/custom_outbound.json ]]; then
    cat > /etc/V2bX/custom_outbound.json <<'EOF'
[
  {
    "tag": "IPv4_out",
    "protocol": "freedom",
    "settings": {
      "domainStrategy": "UseIPv4"
    }
  },
  {
    "tag": "IPv6_out",
    "protocol": "freedom",
    "settings": {
      "domainStrategy": "UseIPv6"
    }
  },
  {
    "tag": "direct",
    "protocol": "freedom"
  },
  {
    "protocol": "blackhole",
    "tag": "block"
  }
]
EOF
  fi

  if [[ ! -f /etc/V2bX/route.json ]]; then
    cat > /etc/V2bX/route.json <<'EOF'
{
  "domainStrategy": "AsIs",
  "rules": [
    {
      "type": "field",
      "outboundTag": "block",
      "ip": ["geoip:private"]
    },
    {
      "type": "field",
      "outboundTag": "block",
      "protocol": ["bittorrent"]
    },
    {
      "type": "field",
      "outboundTag": "IPv4_out",
      "network": "tcp,udp"
    }
  ]
}
EOF
  fi

  if [[ ! -f /etc/V2bX/dns.json ]]; then
    cat > /etc/V2bX/dns.json <<'EOF'
{
  "servers": ["1.1.1.1", "8.8.8.8", "localhost"],
  "tag": "dns_inbound"
}
EOF
  fi

  echo -e "${green}配置已写入 /etc/V2bX/config.json${plain}"
  if command -v v2bx >/dev/null 2>&1; then
    echo -e "${green}正在重启服务...${plain}"
    v2bx restart || systemctl restart V2bX || true
  fi
}

generate_config_file
