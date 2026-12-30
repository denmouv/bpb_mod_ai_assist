"""固定文件列表构建 Mod，不读游戏文件。"""

import argparse
import hashlib
import json
import re
from pathlib import Path
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parent
SCRIPT = "files/mods/ai_assist/main.gd"
MEMBERS = [
    f"files/mods/ai_assist/{name}.gd"
    for name in (
        "main",
        "policy",
        "frames",
        "steps",
        "ui",
        "board",
        "cycle",
        "arrange",
        "launcher",
        "provider",
        "weight_store",
        "weight_download",
        "weight_panel",
        "runtime_install",
    )
]
VERSION = "1.1.3"
PLACEHOLDER = b"a6e58136c75c2fce2eaed280e87bf3c43c195e0265d7b3ae29b4dca15ffe3a0f"
RUNTIME = "files/mods/ai_assist/runtime_install.gd"
RUNTIME_SHA = b"86e82fdd06bf0078ed5f2a9ec83731813f086db760c196e0ca4dd52d733fd08d"
RUNTIME_BYTES = b"14012928"


def sources():
    return {member: (ROOT / member).read_bytes() for member in MEMBERS}


def manifest(files):
    entries = []
    for member in MEMBERS:
        code = files[member]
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


def build(output, manifest_sha, runtime_sha, runtime_bytes):
    if not re.fullmatch(r"[0-9a-f]{64}", runtime_sha):
        raise ValueError("需要运行环境安装程序的小写 SHA256。")
    if type(runtime_bytes) is not int or not 0 < runtime_bytes <= 2_147_483_647:
        raise ValueError("运行环境安装程序大小无效。")
    if not re.fullmatch(r"[0-9a-f]{64}", manifest_sha):
        raise ValueError("需要 core/release.json 的小写 SHA256。")
    files = sources()
    if manifest(files) != (ROOT / "mod.json").read_bytes():
        raise ValueError("mod.json 与源码不符，检查改动后用 --update 更新清单。")
    if files[SCRIPT].count(PLACEHOLDER) != 1:
        raise ValueError("启动脚本内应有且仅有一处核心清单摘要占位符。")
    files[SCRIPT] = files[SCRIPT].replace(PLACEHOLDER, manifest_sha.encode("ascii"))
    for marker, value in [(RUNTIME_SHA, runtime_sha), (RUNTIME_BYTES, str(runtime_bytes))]:
        if files[RUNTIME].count(marker) != 1:
            raise ValueError("运行环境安装脚本中缺失或重复的占位符。")
        files[RUNTIME] = files[RUNTIME].replace(marker, value.encode("ascii"))
    files["mod.json"] = manifest(files)
    files["README.md"] = (ROOT / "README.md").read_bytes()
    output.mkdir(parents=True, exist_ok=True)
    path = output / f"ai_assist-{VERSION}.zip"
    with ZipFile(path, "w") as package:
        for member in ("README.md", "mod.json", *MEMBERS):
            info = ZipInfo(member)
            info.create_system = 0
            info.external_attr = 0o600 << 16
            package.writestr(info, files[member])
    return path


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    parser.add_argument("--manifest-sha", help="与安装包配套的 core/release.json 的 SHA256")
    parser.add_argument("--runtime-sha", help="GitHub 运行环境安装程序的 SHA256")
    parser.add_argument("--runtime-bytes", type=int, help="运行环境安装程序的字节数")
    parser.add_argument("--update", action="store_true", help="更新源码清单 mod.json")
    args = parser.parse_args()
    if args.update:
        (ROOT / "mod.json").write_bytes(manifest(sources()))
    pins = (args.manifest_sha, args.runtime_sha, args.runtime_bytes)
    if not any(pins) and not args.update:
        pins = (PLACEHOLDER.decode(), RUNTIME_SHA.decode(), int(RUNTIME_BYTES))
    if all(pin is not None for pin in pins):
        result = build(args.out, *pins)
        print(result, hashlib.sha256(result.read_bytes()).hexdigest())
    elif not args.update or any(pin is not None for pin in pins):
        parser.error("构建安装包须提供 --manifest-sha、--runtime-sha 和 --runtime-bytes")
