#!/usr/bin/env python3
"""Write the web deployment manifest and deployments/10143.json from a Foundry broadcast artifact."""
import json
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("usage: update-testnet-manifest.py broadcast/Deploy.s.sol/10143/run-latest.json")

root = Path(__file__).resolve().parents[1]
artifact_path = Path(sys.argv[1])
if not artifact_path.is_absolute():
    artifact_path = root / artifact_path
with artifact_path.open() as artifact_file:
    result = json.load(artifact_file)["returns"]
value = lambda key: result[key]["value"]
manifest = {
    "chainId": 10143,
    "chainName": "Monad Testnet",
    "rpcUrl": "https://testnet-rpc.monad.xyz",
    "explorer": "https://testnet.monadscan.com",
    "nativeCurrency": {"name": "MON", "symbol": "MON", "decimals": 18},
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
if manifest["markets"][0]["tokens"][0]["address"].lower() != "0xfb8bf4c1cc7a94c73d209a149ea2abea852bc541":
    raise SystemExit("The artifact does not use the canonical Monad Testnet WMON address.")

web_manifest = root / "web" / "public" / "deployment.json"
deployment_record = root / "deployments" / "10143.json"
deployment_record.parent.mkdir(exist_ok=True)
for path in (web_manifest, deployment_record):
    with path.open("w") as output:
        json.dump(manifest, output, indent=2)
        output.write("\n")
print(f"wrote {web_manifest.relative_to(root)} and {deployment_record.relative_to(root)}")
