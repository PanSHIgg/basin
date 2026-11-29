#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"
export FOUNDRY_PROFILE=default

scratch=$(mktemp -d)
export FOUNDRY_BROADCAST="$scratch/broadcast"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
rpc="http://127.0.0.1:$port"

anvil --silent --host 127.0.0.1 --port "$port" --chain-id 31337 --hardfork cancun >"$scratch/anvil.log" 2>&1 &
anvil_pid=$!
trap 'kill "$anvil_pid" 2>/dev/null || true; wait "$anvil_pid" 2>/dev/null || true' EXIT
for _ in {1..40}; do
    if ! kill -0 "$anvil_pid" 2>/dev/null; then
        cat "$scratch/anvil.log" >&2
        exit 1
    fi
    if cast block-number --rpc-url "$rpc" >/dev/null 2>&1; then break; fi
    sleep 0.1
done
[[ $(cast chain-id --rpc-url "$rpc") == 31337 ]]

accounts=$(cast rpc eth_accounts --rpc-url "$rpc")
read -r deployer trader < <(python3 -c 'import json, sys; print(*json.load(sys.stdin)[:2])' <<<"$accounts")
one=1000000000000000000
two=2000000000000000000
usd_cap=500000000000000000000

forge script script/Deploy.s.sol:Deploy --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast
read -r usd token_a token_b wmon router factory wmon_pair token_pair < <(python3 - "$FOUNDRY_BROADCAST/Deploy.s.sol/31337/run-latest.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as artifact:
    result = json.load(artifact)["returns"]
print(*(result[name]["value"] for name in ("mockUsd", "tokenA", "tokenB", "wmon", "router", "factory", "wmonPair", "tokenPair")))
PY
)
forge script script/Seed.s.sol:Seed --rpc-url "$rpc" --sender "$deployer" --unlocked --broadcast \
    --sig 'run(address,address,address)' "$router" "$wmon_pair" "$token_pair"

send() {
    cast send "$@" --rpc-url "$rpc" --from "$trader" --unlocked >/dev/null
}

uints() {
    cast call "$@" --rpc-url "$rpc" | awk '{print $1}'
}

deadline=$(($(date +%s) + 900))
send "$usd" 'claim()'
send "$wmon" 'deposit()' --value 12ether
send "$wmon" 'approve(address,uint256)' "$wmon_pair" "$two"
send "$usd" 'approve(address,uint256)' "$wmon_pair" "$usd_cap"

swap_quote=$(uints "$router" 'previewSwapExactIn(address,address,uint256)(uint256)' "$wmon_pair" "$wmon" "$one")
send "$router" 'swapExactIn(address,address,uint256,uint256,uint256)' "$wmon_pair" "$wmon" "$one" "$swap_quote" "$deadline"

add_quote=$(uints "$router" 'previewAddLiquidity(address,uint256,uint256)(uint256,uint256,uint256)' "$wmon_pair" "$one" "$usd_cap")
mapfile -t add_amounts <<<"$add_quote"
send "$router" 'addLiquidity(address,uint256,uint256,uint256,uint256)' "$wmon_pair" "$one" "$usd_cap" "${add_amounts[2]}" "$deadline"

lp=$(uints "$wmon_pair" 'balanceOf(address)(uint256)' "$trader")
[[ "$lp" == "${add_amounts[2]}" && "$lp" != 0 ]]
remove_quote=$(uints "$router" 'previewRemoveLiquidity(address,uint256)(uint256,uint256)' "$wmon_pair" "$lp")
mapfile -t remove_amounts <<<"$remove_quote"
send "$router" 'removeLiquidity(address,uint256,uint256,uint256,uint256)' "$wmon_pair" "$lp" \
    "${remove_amounts[0]}" "${remove_amounts[1]}" "$deadline"
[[ $(uints "$wmon_pair" 'balanceOf(address)(uint256)' "$trader") == 0 ]]

before_unwrap=$(uints "$wmon" 'balanceOf(address)(uint256)' "$trader")
send "$wmon" 'withdraw(uint256)' "$one"
after_unwrap=$(uints "$wmon" 'balanceOf(address)(uint256)' "$trader")
python3 -c 'import sys; before, after, unwrapped = map(int, sys.argv[1:]); assert before - after == unwrapped' \
    "$before_unwrap" "$after_unwrap" "$one"

mapfile -t token_reserves < <(cast call "$token_pair" 'getReserves()(uint256,uint256)' --rpc-url "$rpc" | awk '{print $1}')
python3 -c 'import sys; a, b = int(sys.argv[1]), int(sys.argv[2]); assert a * 10 == b and a == 100 * 10**18' "${token_reserves[0]}" "${token_reserves[1]}"
printf 'Anvil smoke passed: claim -> wrap -> swap -> add LP -> remove LP -> unwrap; TokenA/TokenB seeded 1:10\nArtifacts: %s\n' "$scratch"
