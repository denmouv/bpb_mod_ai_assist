"""1.5.2 单包和隔离 Godot 测试。测试用替身不运行组件或游戏。"""

import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from threading import Thread
from zipfile import ZipFile

import pytest
import build as pack
from fixture_worker import Worker, WEIGHT, MANIFEST, PAYLOAD, ENGINE, sha
from skin_fixture import prepare

DEFAULT_SHA = "6b3a21b39f85bc9aaf7e77c84272b7d4784bcb4b5fa3ff9125c45fb12ffc20ca"


def fake_engine(root):
    engine = root / "fake"
    (engine / "core").mkdir(parents=True)
    (engine / "core/release.json").write_bytes(MANIFEST)
    (engine / "core/p3.exe").write_bytes(ENGINE)
    (engine / "p3-runtime.bin").write_bytes(PAYLOAD)
    pins = dict(
        sha256=sha(PAYLOAD),
        size=len(PAYLOAD),
        name="p3-runtime.bin",
        version=pack.COMPONENT_VERSION,
        manifest=sha(MANIFEST),
        native=sha(ENGINE),
        weights=DEFAULT_SHA,
    )
    (engine / "receipt.json").write_bytes(pack.encode(pins))
    return engine


def test_package(tmp_path):
    engine = fake_engine(tmp_path)
    for name in pack.PUBLIC:
        if name.endswith((".gd", ".py")):
            assert len((pack.ROOT / name).read_bytes().splitlines()) <= 400, name
    out = tmp_path / "dist"
    receipt = (engine / "receipt.json").read_bytes()
    lock = pack.build(out, engine=engine)
    assert (engine / "receipt.json").read_bytes() == receipt
    src = out / f"{pack.BASE}-source.zip"
    original = out / f"{pack.BASE}.zip"
    runtime = out / f"{pack.BASE}-runtime.zip"
    for archive in (original, runtime):
        with ZipFile(archive) as z:
            assert archive.stat().st_size <= pack.LIMIT
            assert sum(i.file_size for i in z.infolist()) <= pack.LIMIT
    with ZipFile(original) as z, ZipFile(runtime) as r:
        assert set(z.namelist()) == {*pack.MEMBERS, pack.PAYLOAD, "mod.json", "README.md"}
        spec = json.loads(z.read("mod.json"))
        assert spec["version"] == lock["version"] == "1.5.2"
        assert z.read(pack.PAYLOAD) == PAYLOAD
        assert len(r.namelist()) == len(spec["files"])
        for entry in spec["files"]:
            data = z.read(entry["src"])
            assert data == r.read(entry["res_path"][6:])
            assert sha(data) == entry["sha256"] and len(data) == entry["bytes"]
            assert b"__BPB" not in data
        code = b"\n".join(z.read(key) for key in pack.MEMBERS)
        manual = z.read(pack.PREFIX + "interactions.gd") + z.read(pack.PREFIX + "steps.gd")
        assert b"hoveredSocket =" not in manual and b".addToSocket(" not in manual
        for gate in (b"canBeDropped()", b"canBeSold()", b"canBeLocked()", b"item.drop()"):
            assert gate in manual
        for privileged in (b"pushItemsToStorage(", b".gainGold(", b".spendGold(", b".sellItem("):
            assert privileged not in code
        assert all(
            x not in code for x in (b"127.0.0.1", b"HTTPRequest", b"bpb_ai_precision", b"pythonw")
        )
    public = tmp_path / "source"
    with ZipFile(src) as z:
        assert not any(n.endswith((".bin", ".exe", ".npz")) for n in z.namelist())
        z.extractall(public)
    copy = tmp_path / "copy"
    subprocess.run(
        [sys.executable, "-B", public / "build.py", "--release", original, "--out", copy],
        check=True,
    )
    for path in out.iterdir():
        assert (copy / path.name).read_bytes() == path.read_bytes()
    with pytest.raises(ValueError):
        pack.render(PAYLOAD + b"!", lock)
    with pytest.raises(ValueError):
        pack.render(PAYLOAD, dict(lock, engine=""))
    with pytest.raises(ValueError):
        pack.archive({"a": b"x" * pack.LIMIT})


def runtime(root):
    lock = dict(
        version=pack.VERSION,
        runtime=sha(PAYLOAD),
        bytes=len(PAYLOAD),
        engine=sha(ENGINE),
        manifest=sha(MANIFEST),
    )
    _, raw = pack.render(PAYLOAD, lock)
    with ZipFile(io.BytesIO(raw)) as source, ZipFile(root / "candidate.zip", "w") as dst:
        for name in source.namelist():
            body = source.read(name)
            if name.endswith(".gd"):
                body = body.replace(DEFAULT_SHA.encode(), sha(WEIGHT).encode())
                body = body.replace(
                    b"OS.execute(",
                    b'Engine.get_main_loop().root.get_node("WeightFixture").execute(',
                )
                body = body.replace(b"OS.is_process_running(",b'Engine.get_main_loop().root.get_node("WeightFixture").process_running(')
                body = body.replace(b"HTTPClient.new()", b'load("res://weight_mock.gd").new()')
                assert b"OS.execute" not in body and b"HTTPClient.new" not in body
            dst.writestr(name, body)


def run_godot_fixture(tmp_path, script, marker):
    root = tmp_path.resolve()
    (root / "project.godot").write_text(
        'config_version=4\n[application]\nconfig/name="AI_Assist_Test"\n'
        "[display]\nwindow/size/width=1920\nwindow/size/height=1080\n"
        '[rendering]\nquality/driver/driver_name="GLES2"\n',
        encoding="utf8",
    )
    for name in pack.PUBLIC:
        if name.endswith(".gd") and "/" not in name:
            shutil.copy(pack.ROOT / name, root)
    (root / "candidate.npz").write_bytes(b"TEST" * (455612 // 4))
    prepare(root)
    runtime(root)
    worker = Worker(root)
    thread = Thread(target=worker.loop, daemon=True)
    worker.game.mkdir()
    godot3 = os.getenv("GODOT3", "D:/Godot_v3.6.2/Godot_v3.6.2-stable_win64.exe")
    local = shutil.copy(godot3, worker.game)
    thread.start()
    try:
        process = subprocess.run(
            [
                local,
                "--no-window",
                "--verbose",
                "--audio-driver",
                "Dummy",
                "--path",
                root,
                "--script",
                "res://" + script,
            ],
            cwd=root,
            timeout=45,
            capture_output=True,
            env=dict(
                os.environ, APPDATA=str(root), LOCALAPPDATA=str(root), XDG_DATA_HOME=str(root)
            ),
        )
    finally:
        worker.done.set()
        thread.join()
        if worker.failure:
            raise worker.failure
    raw = process.stdout + process.stderr
    log = raw.decode("gbk", errors="replace")
    print(log)
    assert process.returncode == 0 and marker in log
    # Exact environment-only startup diagnostic reproduced with original 1.4.1.
    checked = log.replace("ERROR: Couldn't initialize DirectInput. Error: -2147467259", "DIRECTINPUT_BASELINE:")
    assert "ERROR:" not in checked and "FAILED:" not in checked
    return root, worker, log


def test_godot(tmp_path):
    root, worker, _ = run_godot_fixture(tmp_path,"probe.gd","AI_ASSIST checks=")
    before, after = json.loads((root / "recipe-pair.json").read_bytes())
    assert before["bindings"][0]["product"] == 351 and after["bindings"][0]["product"] == 29
    assert before["bindings"][0]["inputs"] == after["bindings"][0]["inputs"]
    assert [r["gid"] for r in after["board"] if r["locked"]] == [3]
    protected, resolved = json.loads((root / "special-pair.json").read_bytes())
    assert protected["special_bindings"] == resolved["special_bindings"]
    assert len(resolved["special_bindings"]) == 1
    assert protected["bindings"] != resolved["bindings"]
    assert [r["gid"] for r in resolved["board"] if r["locked"]] == [3]
    root_frame, one, two = json.loads((root / "mount-frames.json").read_bytes())
    gems = [row["uid"] for row in root_frame["storage"]]
    assert one["board"][1]["gems_uids"] == [gems[0], None]
    assert two["board"][1]["gems_uids"] == gems
    assert root_frame["board"][2]["uid"] == two["board"][2]["uid"]
    assert [len(frame["storage"]) for frame in [root_frame, one, two]] == [2, 1, 0]
    assert worker.counts.count("install") == 3
    assert set(worker.counts) >= {
        "save",
        "use",
        "delete",
        "disable-and-delete",
        "restore",
        "serve",
        "stopped",
        "response",
        "remove",
    }


def test_room_carry(tmp_path):
    _, _, log = run_godot_fixture(tmp_path,"carry_probe.gd","ROOM_AUTO_CARRY checks=34 failed=0")


def test_finish_safety(tmp_path):
    _, _, log = run_godot_fixture(tmp_path,"finish_probe.gd","FINISH_SAFETY checks=21 failed=0")


def test_receipt_mismatch(tmp_path):
    path = fake_engine(tmp_path)
    receipt = path / "receipt.json"
    raw = receipt.read_bytes()
    receipt.write_bytes(pack.encode(dict(json.loads(raw), version="1.3.0")))
    with pytest.raises(ValueError):
        pack.build(tmp_path / "out", engine=path)
    receipt.write_bytes(raw)
    (path / "core/p3.exe").write_bytes(b"corrupt")
    with pytest.raises(ValueError):
        pack.build(tmp_path / "out", engine=path)
