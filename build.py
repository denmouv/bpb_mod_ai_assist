"""构建 AI 辅助 1.5.3。复现发行包仅需公开源码和相同版本已核验的 ZIP。"""

import argparse
import hashlib
import io
import json
from pathlib import Path
import re
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parent
VERSION = "1.5.3"
COMPONENT_VERSION = "1.5.2"
ID = "ai_assist"
BASE = f"{ID}-{VERSION}"
LIMIT = 16 << 20
DEFAULT_SHA = "6b3a21b39f85bc9aaf7e77c84272b7d4784bcb4b5fa3ff9125c45fb12ffc20ca"
PREFIX = f"files/mods/{ID}/"
SCRIPT = PREFIX + "main.gd"
ENGINE = PREFIX + "launcher.gd"
RUNTIME = PREFIX + "runtime_install.gd"
PAYLOAD = PREFIX + "p3-runtime.bin"
MEMBERS = [
    PREFIX + name + ".gd"
    for name in (
        "main",
        "policy",
        "shop_enable",
        "frames",
        "steps",
        "interactions",
        "recipes",
        "mount",
        "ui",
        "board",
        "cycle",
        "arrange",
        "launcher",
        "merchant_journal",
        "manual_signals",
        "manual_history",
        "worker_lifetime",
        "merchant_checkpoint",
        "merchant_event_adapter",
        "weight_store",
        "weight_download",
        "weight_panel",
        "runtime_install",
    )
]
PUBLIC = [
    "README.md",
    "protocol.txt",
    "build.py",
    "mod.json",
    "test_assist.py",
    "skin_fixture.py",
    "assist_fixture.gd",
    "shop_fixture.gd",
    "action_probe.gd",
    "recipe_probe.gd",
    "mount_probe.gd",
    "socket_fixture.gd",
    "arrange_probe.gd",
    "probe.gd",
    "carry_probe.gd",
    "finish_probe.gd",
    "skin_probe.gd",
    "weight_mock.gd",
    "weight_probe.gd",
    "ipc_probe.gd",
    "manual_signals_probe.gd",
    "manual_history_probe.gd",
    "layout_probe.gd",
    "fixture_worker.py",
    ".gitattributes",
    ".gitignore",
    *MEMBERS,
]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(doc):
    return (json.dumps(doc, indent=2, ensure_ascii=False) + "\n").encode()


def sources():
    return {name: (ROOT / name).read_bytes() for name in MEMBERS}


def manifest(files):
    return encode(
        dict(
            schema="bpb.modpack.v1",
            id=ID,
            label="AI 辅助",
            version=VERSION,
            base_game_version="1.1.10",
            install_order=100,
            conflict_policy="merge",
            entrypoint="res://" + SCRIPT[6:],
            files=[
                dict(
                    res_path="res://" + name[6:],
                    src=name,
                    kind="add",
                    bytes=len(body),
                    sha256=sha(body),
                )
                for name, body in files.items()
            ],
        )
    )


def archive(files):
    if sum(map(len, files.values())) > LIMIT:
        raise ValueError("未压缩文件总量超过 16 MiB")
    buffer = io.BytesIO()
    with ZipFile(buffer, "w") as package:
        for name, blob in sorted(files.items()):
            info = ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            package.writestr(info, blob)
    output = buffer.getvalue()
    if len(output) > LIMIT:
        raise ValueError("ZIP 超过 16 MiB")
    return output


def pin(assets, member, marker, value):
    marker = marker.encode("ascii")
    if assets[member].count(marker) != 1:
        raise ValueError(f"{member} 缺少唯一的摘要占位符")
    assets[member] = assets[member].replace(marker, str(value).encode("ascii"))


def render(payload, lock):
    if (
        lock.get("version") != VERSION
        or type(lock.get("bytes")) is not int
        or not 0 < len(payload) == lock["bytes"] <= LIMIT
        or sha(payload) != lock.get("runtime")
        or not all(
            isinstance(lock.get(k), str) and re.fullmatch("[a-f0-9]{64}", lock[k])
            for k in ("manifest", "engine")
        )
    ):
        raise ValueError("组件版本、大小或摘要不符")
    files = sources()
    if manifest(files) != (ROOT / "mod.json").read_bytes():
        raise ValueError("mod.json 与脚本不符，确认修改后用 --update 更新源码清单。")
    pin(files, ENGINE, "__BPB_MANIFEST_SHA__", lock["manifest"])
    pin(files, ENGINE, "__BPB_ENGINE_SHA__", lock["engine"])
    pin(files, RUNTIME, "__BPB_RUNTIME_SHA__", lock["runtime"])
    pin(files, RUNTIME, "__BPB_RUNTIME_BYTES__", lock["bytes"])
    files[PAYLOAD] = payload
    runtime = archive({name[6:]: body for name, body in files.items()})
    release = archive(
        {**files, "mod.json": manifest(files), "README.md": (ROOT / "README.md").read_bytes()}
    )
    return release, runtime


def build(output, *, engine=None, release=None):
    if (engine is None) == (release is None):
        raise ValueError("只选择一种构建来源")
    if engine is not None:
        receipt = json.loads((engine / "receipt.json").read_bytes())
        payload = (engine / "p3-runtime.bin").read_bytes()
        lock = dict(
            version=VERSION,
            bytes=len(payload),
            runtime=sha(payload),
            manifest=sha((engine / "core/release.json").read_bytes()),
            engine=sha((engine / "core/p3.exe").read_bytes()),
        )
        if (
            receipt.get("name") != "p3-runtime.bin"
            or receipt.get("version") != COMPONENT_VERSION
            or receipt.get("sha256") != lock["runtime"]
            or receipt.get("size") != lock["bytes"]
            or receipt.get("native") != lock["engine"]
            or receipt.get("manifest") != lock["manifest"]
            or receipt.get("weights") != DEFAULT_SHA
        ):
            raise ValueError("组件与构建回执不符")
    else:
        lock = json.loads((ROOT / "release-lock.json").read_bytes())
        if release.stat().st_size > LIMIT or sha(release.read_bytes()) != lock["release"]:
            raise ValueError("发行包与源码中的锁定摘要不符")
        with ZipFile(release) as z:
            if z.getinfo(PAYLOAD).file_size != lock["bytes"] or lock["bytes"] > LIMIT:
                raise ValueError("组件大小不符")
            payload = z.read(PAYLOAD)
    original, runtime = render(payload, lock)
    if release is not None and (sha(original) != lock["release"] or sha(runtime) != lock["market"]):
        raise ValueError("无法复现已登记的发行包")
    lock.update(release=sha(original), market=sha(runtime))
    lockfile = encode(lock)
    source = archive(
        {**{name: (ROOT / name).read_bytes() for name in PUBLIC}, "release-lock.json": lockfile}
    )
    output.mkdir(parents=True, exist_ok=True)
    for leaf, data in [
        (BASE + ".zip", original),
        (BASE + "-runtime.zip", runtime),
        (BASE + "-source.zip", source),
        ("release-lock.json", lockfile),
    ]:
        dest = output / leaf
        if release is not None and dest.resolve() == release.resolve():
            raise ValueError("输出目录不能覆盖参考包")
        dest.write_bytes(data)
        print(dest, len(data), sha(data))
    return lock


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--engine", type=Path, help="发布方已核验的组件构建目录")
    source.add_argument("--release", type=Path, help="与 release-lock.json 配套的发行 ZIP")
    source.add_argument("--update", action="store_true", help="更新模板源码清单")
    args = parser.parse_args()
    if args.update:
        (ROOT / "mod.json").write_bytes(manifest(sources()))
    else:
        build(args.out, engine=args.engine, release=args.release)
