#!/bin/sh
# Builds the sing-box core into core/bin/.
set -eu
cd "$(dirname "$0")/core/sing-box"
mkdir -p ../bin
# KaringX adds a second CLI (an HTTP service mode) that clashes with the stock
# one outside its own build. Hide those files instead of editing the submodule.
overlay=../bin/overlay.json
printf '{"Replace":{"%s":"","%s":""}}' \
  "$PWD/cmd/sing-box/cmd_extension_karing.go" \
  "$PWD/cmd/sing-box/cmd_run_extension_karing.go" > $overlay
GOTOOLCHAIN=auto GOPROXY="${GOPROXY:-https://proxy.golang.org|direct}" go build -trimpath -overlay $overlay \
  -tags "with_gvisor,with_quic,with_dhcp,with_wireguard,with_utls,with_clash_api,with_shadowsocksr,with_sudoku,with_masque,with_trusttunnel" \
  -ldflags "$(cat release/LDFLAGS) -s -w" \
  -o ../bin/sing-box ./cmd/sing-box
