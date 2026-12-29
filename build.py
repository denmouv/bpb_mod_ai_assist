"""固定文件列表构建 Mod，不读游戏文件。"""

import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parent
SCRIPT = "files/mods/ai_assist/main.gd"
MEMBERS = [
    f"files/mods/ai_assist/{name}.gd" for name in ("main", "policy", "frames", "steps", "ui")
]
VERSION = "1.0.1"


def manifest():
    entries = []
    for member in MEMBERS:
        code = (ROOT / member).read_bytes()
        entries.append(
            {
                "res_path": "res://" + member[6:],
                "src": member,
                "kind": "add",
                "bytes": len(code),
                "sha256": hashlib.sha256(code).hexdigest(),
            }
        )
    data = {
        "schema": "bpb.modpack.v1",
        "id": "ai_assist",
        "label": "AI 辅助",
        "version": VERSION,
        "base_game_version": "1.1.10",
        "install_order": 100,
        "conflict_policy": "merge",
        "entrypoint": "res://" + SCRIPT[6:],
        "files": entries,
    }
    return (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode()


def build(output):
    if manifest() != (ROOT / "mod.json").read_bytes():
        raise ValueError("mod.json 与源码不符，检查改动后用 --update 更新清单。")
    output.mkdir(parents=True, exist_ok=True)
    path = output / f"ai_assist-{VERSION}.zip"
    with ZipFile(path, "w") as package:
        for member in ("README.md", *MEMBERS, "mod.json"):
            info = ZipInfo(member)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            package.writestr(info, (ROOT / member).read_bytes())
    return path


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    parser.add_argument("--update", action="store_true", help="更新 mod.json 后打包")
    args = parser.parse_args()
    if args.update:
        (ROOT / "mod.json").write_bytes(manifest())
    result = build(args.out)
    print(result, hashlib.sha256(result.read_bytes()).hexdigest())
