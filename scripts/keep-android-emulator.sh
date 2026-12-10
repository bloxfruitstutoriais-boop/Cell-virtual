#!/usr/bin/env bash
set -euo pipefail

DEVICE="$(adb devices | awk '$1 ~ /^emulator-/ && $2 == "device" {print $1; exit}')"
if [ -z "$DEVICE" ]; then
  adb devices
  echo "::error::Emulador ADB não encontrado."
  exit 1
fi

BOOTED=""
for _ in $(seq 1 60); do
  BOOTED="$(adb -s "$DEVICE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  [ "$BOOTED" = "1" ] && break
  sleep 2
done
if [ "$BOOTED" != "1" ]; then
  echo "::error::Android não concluiu o boot."
  exit 1
fi

sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends socat

TS_IP="${TAILSCALE_IP:?IP Tailscale não definido}"
sudo socat "TCP-LISTEN:5037,bind=$TS_IP,reuseaddr,fork" TCP:127.0.0.1:5037 >/tmp/adb-relay.log 2>&1 &
RELAY_PID=$!
sleep 2
if ! sudo ss -ltnH | grep -F "$TS_IP:5037" >/dev/null; then
  cat /tmp/adb-relay.log
  echo "::error::Falha ao abrir a conexão ADB privada."
  exit 1
fi

ANDROID_VERSION="$(adb -s "$DEVICE" shell getprop ro.build.version.release | tr -d '\r')"
echo "Android $ANDROID_VERSION ativo no dispositivo $DEVICE."
echo "Conexão disponível somente pelo Tailscale em $TS_IP:5037."

cat >> "$GITHUB_STEP_SUMMARY" <<EOF
## Android virtual pronto
- Android: $ANDROID_VERSION
- ADB privado: $TS_IP:5037 (Tailscale)
- Dispositivo: $DEVICE
- Para controlar a tela, conecte um computador ao mesmo Tailscale e use ADB + scrcpy.
- No computador, defina ADB_SERVER_SOCKET=tcp:$TS_IP:5037, depois rode adb devices e scrcpy -s $DEVICE.
- Instale Roblox pela Play Store no emulador. Alguns jogos podem bloquear dispositivos virtuais.
- Para desligar a VM, cancele este workflow.
EOF

while true; do
  STATE="$(adb -s "$DEVICE" get-state 2>/dev/null || true)"
  if [ "$STATE" != "device" ]; then
    echo "::error::O emulador deixou de responder via ADB."
    exit 1
  fi
  echo "Android ativo: $(date -u '+%H:%M:%S UTC')"
  sleep 60
done
