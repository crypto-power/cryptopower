"""Generate the embedded exchange configuration in a Codemagic checkout."""

import json
import os
from pathlib import Path

# Go embeds these values in the app. Only use keys approved for distribution.
config = Path(__file__).resolve().parents[1] / "backend/libwallet/instantswap/instant.json"
keys = {
    "trocador": os.getenv("TROCADOR_API_KEY", ""),
    "changenow": os.getenv("CHANGENOW_API_KEY", ""),
    "godex": os.getenv("GODEX_API_KEY", ""),
}
config.write_text(json.dumps(keys, indent=2) + "\n", encoding="utf-8")
