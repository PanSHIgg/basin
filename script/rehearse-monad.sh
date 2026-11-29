#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"
export FOUNDRY_PROFILE=monad

for command in forge cast anvil python3; do
    command -v "$command" >/dev/null || { printf 'Install %s in WSL first.\n' "$command" >&2; exit 1; }
done

upstream="${MONAD_RPC_URL:-https://testnet-rpc.monad.xyz}"
case "$upstream" in *@*) echo 'Do not put credentials in MONAD_RPC_URL.' >&2; exit 1 ;; esac
[[ "$(cast chain-id --rpc-url "$upstream")" == 10143 ]]
[[ "$(cast code 0xFb8bf4c1CC7a94c73D209a149eA2AbEa852BC541 --rpc-url "$upstream")" != 0x ]]

scratch="$(mktemp -d)"
export FOUNDRY_BROADCAST="$scratch/broadcast"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
rpc="http://127.0.0.1:$port"
anvil --silent --host 127.0.0.1 --port "$port" --chain-id 10143 \
    --fork-url "$upstream" >"$scratch/anvil.log" 2>&1 &
anvil_pid=$!
trap 'kill "$anvil_pid" 2>/dev/null || true; wait "$anvil_pid" 2>/dev/null || true' EXIT
for _ in {1..100}; do
    if ! kill -0 "$anvil_pid" 2>/dev/null; then cat "$scratch/anvil.log" >&2; exit 1; fi
    if cast block-number --rpc-url "$rpc" >/dev/null 2>&1; then break; fi
    sleep 0.2
done
[[ "$(cast chain-id --rpc-url "$rpc")" == 10143 ]]

accounts="$(cast rpc eth_accounts --rpc-url "$rpc")"
deployer="$(python3 -c 'import json, sys; print(json.load(sys.stdin)[0])' <<<"$accounts")"
forge script script/Deploy.s.sol:Deploy --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast
read -r router wmon_pair token_pair < <(python3 - "$FOUNDRY_BROADCAST/Deploy.s.sol/10143/run-latest.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as artifact:
    result = json.load(artifact)["returns"]
print(result["router"]["value"], result["wmonPair"]["value"], result["tokenPair"]["value"])
PY
)
forge script script/Seed.s.sol:Seed --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast \
    --sig 'run(address,address,address)' "$router" "$wmon_pair" "$token_pair"

mapfile -t wmon_reserves < <(cast call "$wmon_pair" 'getReserves()(uint256,uint256)' --rpc-url "$rpc" | awk '{print $1}')
mapfile -t token_reserves < <(cast call "$token_pair" 'getReserves()(uint256,uint256)' --rpc-url "$rpc" | awk '{print $1}')
python3 - "$wmon_pair" "${wmon_reserves[0]}" "${wmon_reserves[1]}" "${token_reserves[0]}" "${token_reserves[1]}" <<'PY'
import sys

pair = sys.argv[1]
wmon, usd, token_a, token_b = map(int, sys.argv[2:])
assert wmon * 40 == usd and wmon == 10**18
assert token_a * 10 == token_b and token_a == 100 * 10**18
print(f"Monad fork rehearsal passed: {pair} seeded 1:40 and TokenA/TokenB seeded 1:10")
print("No public transaction was sent; all writes stayed on the disposable local fork.")
PY
printf 'Artifacts: %s\n' "$scratch"
