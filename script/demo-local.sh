#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
export PATH="$HOME/.foundry/bin:$PATH"
export FOUNDRY_PROFILE=default

for command in forge cast anvil node python3; do
    command -v "$command" >/dev/null || { printf 'Install %s in WSL first.\n' "$command" >&2; exit 1; }
done
[[ -f web/node_modules/vite/bin/vite.js ]] || { echo 'Run npm ci in web/ from WSL first.' >&2; exit 1; }

rpc_port="${ANVIL_PORT:-8545}"
web_port="${DEMO_WEB_PORT:-5173}"
python3 - "$rpc_port" "$web_port" <<'PY'
import socket
import sys

ports = [int(raw) for raw in sys.argv[1:]]
if not all(0 < port <= 65535 for port in ports) or ports[0] == ports[1]:
    raise SystemExit("Choose two different ports between 1 and 65535.")
for port in ports:
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind(("127.0.0.1", port))
        except OSError as error:
            raise SystemExit(f"Cannot bind local port {port}: {error.strerror}. Set ANVIL_PORT and DEMO_WEB_PORT.")
PY

scratch="$(mktemp -d)"
rpc="http://127.0.0.1:$rpc_port"
export ANVIL_RPC_URL="$rpc"
export DEMO_DEPLOYMENT_FILE="$scratch/deployment.json"
export FOUNDRY_BROADCAST="$scratch/broadcast"
printf 'Starting local integration demo. Logs and receipts: %s\n' "$scratch"
anvil --silent --host 127.0.0.1 --port "$rpc_port" --chain-id 31337 --hardfork cancun >"$scratch/anvil.log" 2>&1 &
anvil_pid=$!
web_pid=""
cleanup() {
    if [[ -n "$web_pid" ]]; then
        kill "$web_pid" 2>/dev/null || true
        wait "$web_pid" 2>/dev/null || true
    fi
    kill "$anvil_pid" 2>/dev/null || true
    wait "$anvil_pid" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for _ in {1..40}; do
    if ! kill -0 "$anvil_pid" 2>/dev/null; then cat "$scratch/anvil.log" >&2; exit 1; fi
    if cast block-number --rpc-url "$rpc" >/dev/null 2>&1; then break; fi
    sleep 0.1
done
[[ "$(cast chain-id --rpc-url "$rpc")" == 31337 ]]

accounts="$(cast rpc eth_accounts --rpc-url "$rpc")"
deployer="$(python3 -c 'import json, sys; print(json.load(sys.stdin)[0])' <<<"$accounts")"
forge script script/Deploy.s.sol:Deploy --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast
python3 - "$FOUNDRY_BROADCAST/Deploy.s.sol/31337/run-latest.json" "$DEMO_DEPLOYMENT_FILE" "$rpc" <<'PY'
import json
import sys

with open(sys.argv[1]) as artifact:
    result = json.load(artifact)["returns"]
value = lambda key: result[key]["value"]
manifest = {
    "chainId": 31337,
    "chainName": "Anvil Local",
    "rpcUrl": sys.argv[3],
    "nativeCurrency": {"name": "Ether", "symbol": "ETH", "decimals": 18},
    "router": value("router"),
    "factory": value("factory"),
    "markets": [
        {
            "id": "wmon-mockusd",
            "label": "WMON / MockUSD",
            "pair": value("wmonPair"),
            "tokens": [
                {"symbol": "WMON", "address": value("wmon"), "wrappedNative": True},
                {"symbol": "MockUSD", "address": value("mockUsd"), "faucet": True},
            ],
        },
        {
            "id": "tokena-tokenb",
            "label": "TokenA / TokenB",
            "pair": value("tokenPair"),
            "tokens": [
                {"symbol": "TokenA", "address": value("tokenA"), "faucet": True},
                {"symbol": "TokenB", "address": value("tokenB"), "faucet": True},
            ],
        },
    ],
}
with open(sys.argv[2], "w") as output:
    json.dump(manifest, output)
PY
read -r router wmon_pair token_pair < <(python3 -c 'import json, sys; m = json.load(open(sys.argv[1])); print(m["router"], m["markets"][0]["pair"], m["markets"][1]["pair"])' "$DEMO_DEPLOYMENT_FILE")
forge script script/Seed.s.sol:Seed --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast \
    --sig 'run(address,address,address)' "$router" "$wmon_pair" "$token_pair"

cd "$root/web"
node node_modules/vite/bin/vite.js --host 127.0.0.1 --port "$web_port" --strictPort &
web_pid=$!
wait "$web_pid"
