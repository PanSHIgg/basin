#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"
export FOUNDRY_PROFILE=monad

: "${DEPLOYER:?Set DEPLOYER to the public testnet deployer address.}"
: "${FOUNDRY_ACCOUNT:?Set FOUNDRY_ACCOUNT to the local encrypted Foundry keystore name.}"
password_file="${FOUNDRY_PASSWORD_FILE:-}"
signer=(--account "$FOUNDRY_ACCOUNT")
if [[ -n "$password_file" ]]; then
    [[ -f "$password_file" ]] || { echo "FOUNDRY_PASSWORD_FILE does not exist." >&2; exit 1; }
    signer+=(--password-file "$password_file")
fi

[[ "$(cast chain-id --rpc-url monad_testnet)" == 10143 ]]
[[ "$(cast code 0xFb8bf4c1CC7a94c73D209a149eA2AbEa852BC541 --rpc-url monad_testnet)" != 0x ]]
printf 'Deployer balance (wei): '
cast balance "$DEPLOYER" --rpc-url monad_testnet

forge script script/Deploy.s.sol:Deploy --rpc-url monad_testnet --sender "$DEPLOYER" \
    "${signer[@]}" --broadcast
artifact=broadcast/Deploy.s.sol/10143/run-latest.json
python3 script/update-testnet-manifest.py "$artifact"
read -r router wmon_pair token_pair < <(python3 -c 'import json; m = json.load(open("web/public/deployment.json")); print(m["router"], m["markets"][0]["pair"], m["markets"][1]["pair"])')

forge script script/Seed.s.sol:Seed --rpc-url monad_testnet --sender "$DEPLOYER" \
    "${signer[@]}" --broadcast \
    --sig 'run(address,address,address)' "$router" "$wmon_pair" "$token_pair"

printf 'Remaining balance (wei): '
cast balance "$DEPLOYER" --rpc-url monad_testnet
printf 'Router: %s\nWMON pair: %s\nToken pair: %s\n' "$router" "$wmon_pair" "$token_pair"
