#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p lib

install_snapshot() {
    local repo=$1 tag=$2 destination=$3 marker=$4 staging
    if [[ -f "$destination/$marker" ]]; then
        printf 'Keeping existing dependency at %s\n' "$destination"
        return
    fi
    if [[ -e "$destination" || -L "$destination" ]]; then
        printf 'Move the incomplete dependency out of %s before reinstalling.\n' "$destination" >&2
        return 1
    fi

    staging=$(mktemp -d "lib/.${destination##*/}.XXXXXX")
    curl --fail --location --silent --show-error --retry 2 --max-time 120 \
        "https://codeload.github.com/$repo/tar.gz/refs/tags/$tag" |
        tar -xz --no-same-owner --strip-components=1 -C "$staging"
    [[ -f "$staging/$marker" ]]
    mv -T -- "$staging" "$destination"
    printf 'Installed %s %s\n' "$repo" "$tag"
}

install_snapshot foundry-rs/forge-std v1.9.7 lib/forge-std src/Test.sol
install_snapshot OpenZeppelin/openzeppelin-contracts v5.4.0 lib/openzeppelin-contracts contracts/token/ERC20/ERC20.sol
