#!/usr/bin/env python3
"""Prepare an isolated, pinned module graph for the experimental BTC mixer."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[1] / "backend"
if len(sys.argv) != 2:
    raise SystemExit("Usage: btc_mixing.py EMPTY_DIRECTORY")
out = Path(sys.argv[1]).resolve()
if out.exists() and any(out.iterdir()):
    raise SystemExit("Use an empty directory for the experimental module graph.")
out.mkdir(parents=True, exist_ok=True)
mod = out / "mix.mod"
shutil.copyfile(root / "go.mod", mod)
shutil.copyfile(root / "go.sum", mod.with_suffix(".sum"))

def go(*args):
    return subprocess.check_output(["go", *args], cwd=root, text=True).strip()

for module, fork in {
    "btcsuite/btcwallet": "btcwallet@v0.0.0-20260602144217-4f2cc01d05c1",
    "btcsuite/btcd": "btcd@v0.0.0-20260602134757-68c871ce2c0c",
    "lightninglabs/neutrino": "neutrino@v0.0.0-20260602143234-fdd845f4817e",
}.items():
    go("mod", "edit", f"-modfile={mod}", "-replace",
       f"github.com/{module}=github.com/itswisdomagain/{fork}")

# DCRDEX calls the old loader and Neutrino APIs. Patch a disposable copy,
# leaving the module cache untouched. DEX wallets must never enable mixing.
dex = "decred.org/dcrdex"
source = Path(json.loads(go("mod", "download", "-json", dex))["Dir"])
dest = out / "dex"
shutil.copytree(source, dest, copy_function=shutil.copyfile)
for name, loaders, starts in [("btc.go", 1, 0), ("spv.go", 2, 2)]:
    path = dest / "client/asset/btc" / name
    text = path.read_text()
    if text.count("dbTimeout, 250)") != loaders or text.count("w.chainClient.Start()") != starts:
        raise SystemExit("DCRDEX changed. Review BTC mixer compatibility.")
    text = text.replace("dbTimeout, 250)", "dbTimeout, 250, wallet.MixingConfig{})")
    text = text.replace("w.chainClient.Start()", "w.chainClient.Start(context.Background())")
    path.write_text(text)
go("mod", "edit", f"-modfile={mod}", "-replace", f"{dex}={dest}")
go("list", "-mod=mod", f"-modfile={mod}", "-tags=btcmixing,simnet",
   "-deps", "-test", "./flutterbridge", "github.com/btcsuite/btcd")
