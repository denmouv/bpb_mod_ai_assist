"""本机轻测。只运行合成商店，不需要游戏、Steam、联网或模型账号。"""

import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
from threading import Thread
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener
from zipfile import ZipFile

import pytest

from advisor import Handler, LocalServer, ask_model, decide
from skin_fixture import prepare
from build import (
    ROOT,
    SCRIPT,
    MEMBERS,
    PLACEHOLDER,
    RUNTIME,
    RUNTIME_SHA,
    RUNTIME_BYTES,
    build,
    manifest,
    sources,
)

RELEASE = b'{"schema":"test"}'
SHA = hashlib.sha256(RELEASE).hexdigest()
INSTALLER = b"non-executable-test-data" * 64000
PINS = hashlib.sha256(INSTALLER).hexdigest(), len(INSTALLER)


def test_package():
    with tempfile.TemporaryDirectory() as temp:
        for invalid in ["", SHA.upper(), "z" * 64, SHA + "\n"]:
            with pytest.raises(ValueError):
                build(Path(temp), invalid, *PINS)
        archive = build(Path(temp), SHA, *PINS)
        first = archive.read_bytes()
        for invalid in [("bad", 1), (SHA, 0), (SHA, 2**31), (SHA, True)]:
            with pytest.raises(ValueError):
                build(Path(temp), SHA, *invalid)
        assert RUNTIME_SHA not in first and RUNTIME_BYTES not in first
        assert build(Path(temp), SHA, SHA, 1).read_bytes() != first
        assert build(Path(temp), SHA, *PINS).read_bytes() == first
        assert PLACEHOLDER not in first
        assert build(Path(temp), "0" * 64, *PINS).read_bytes() != first
        files = sources()
        files[SCRIPT] = files[SCRIPT].replace(PLACEHOLDER, SHA.encode())
        files[RUNTIME] = (
            files[RUNTIME]
            .replace(RUNTIME_SHA, PINS[0].encode())
            .replace(RUNTIME_BYTES, str(PINS[1]).encode())
        )
        archive = build(Path(temp), SHA, *PINS)
        with ZipFile(archive) as package:
            assert package.read("mod.json") == manifest(files)
            assert set(package.namelist()) == {"mod.json", "README.md", *MEMBERS}
            for entry in json.loads(package.read("mod.json"))["files"]:
                body = package.read(entry["src"])
                assert body == files[entry["src"]]
                assert entry["sha256"] == hashlib.sha256(body).hexdigest()
                assert entry["bytes"] == len(body)


def test_model_format():
    expected = [{"type": "combat", "probability": 1}]
    content = json.dumps({"advice": "示例", "actions": expected})
    reply = json.dumps({"choices": [{"message": {"content": content}}]}).encode()
    with patch("advisor.build_opener") as builder:
        builder.return_value.open.return_value = io.BytesIO(reply)
        result = ask_model({"gold": 7}, ("https://example.invalid/test", "test", "test-model"))
        assert result == ("模型建议\n示例", expected)
        request = builder.return_value.open.call_args.args[0]
        assert json.loads(request.data)["model"] == "test-model"


def test_server():
    with LocalServer(port=8765 if os.getenv("BPB_ASSIST_CHECK_RELEASE") else 0) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = f"http://127.0.0.1:{server.server_port}/decide"
            http = build_opener(ProxyHandler({}))
            for body, headers, code in [
                (b"{}", {"Origin": "https://example.org"}, 400),
                (b"{}", {"Host": "example.org"}, 400),
                (b"{}", {"Content-Type": "text/plain"}, 400),
                (b"invalid", {}, 400),
                (b"{}", {}, 502),
            ]:
                req = Request(url, body, {"Content-Type": "application/json", **headers})
                try:
                    http.open(req, timeout=3)
                except HTTPError as error:
                    assert error.code == code, error.code
                else:
                    raise AssertionError("无效请求获准")
            data = {
                "schema": "bpb.decision.v1",
                "mode": "assist",
                "request_id": "1",
                "state": {
                    "round": 1,
                    "gold": 0,
                    "shop": [],
                    "board": [],
                    "can_combat": True,
                    "can_reroll": False,
                    "choose_one": False,
                    "reroll_cost": 1,
                },
            }
            req = Request(url, json.dumps(data).encode(), {"Content-Type": "application/json"})
            with http.open(req, timeout=3) as response:
                doc = json.load(response)
            assert (
                doc["request_id"] == "1"
                and doc["actions"] == [{"type": "combat", "probability": 1}]
                and "规则示例" in doc["advice"]
            )
            data.update(mode="ladder", request_id="arena-1")
            data["state"].update(
                steps_left=7,
                storage=[{"index": 3, "auto": True}],
                shop=[{"buyable": False}, {"buyable": True, "slot": 2, "price": 0, "sale": True}],
            )
            for steps, expected in [(7, "auto_place"), (6, "buy"), (0, "combat")]:
                data["state"]["steps_left"] = steps
                req = Request(url, json.dumps(data).encode(), {"Content-Type": "application/json"})
                with http.open(req, timeout=3) as response:
                    result = json.load(response)
                assert result["request_id"] == "arena-1"
                actions = result["actions"]
                assert abs(sum(a["probability"] for a in actions) - 1) < 1e-7
                assert max(actions, key=lambda a: a["probability"])["type"] == expected
                data["state"]["storage"][0]["auto"] = False
            data["state"].update(
                steps_left=6, storage=[{"index": i, "auto": True} for i in range(16)]
            )
            req = Request(url, json.dumps(data).encode(), {"Content-Type": "application/json"})
            with http.open(req, timeout=3) as response:
                result = json.load(response)
            actions = result["actions"]
            assert len(actions) == 8 and abs(sum(a["probability"] for a in actions) - 1) < 1e-7
            assert [a["index"] for a in actions] == list(range(8))
            with (
                patch("advisor.decide", side_effect=mock_p3),
                patch.object(Handler, "do_GET", mock_health, create=True),
            ):
                godot(server.server_port)
        finally:
            server.shutdown()
            thread.join()


def mock_health(handler):
    assert handler.path == "/health"
    data = {
        "layout_schema": "bpb.arrange.v1",
        "model": "A2A-P3",
        "generation": 332,
        "precision": "fp32",
        "sha256": "86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad",
        "manifest_sha": SHA,
    }
    body = json.dumps(data).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "application/json")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)


def mock_public(payload):
    assert set(payload) == {"schema", "request_id", "event", "state"}
    nonce = payload["request_id"]
    assert len(nonce) == 32 and int(nonce, 16) > 0
    event = payload["event"]
    state = payload["state"]
    assert "wins" in state and "mode" in state and "class_id" in state
    result = {"schema": "bpb.ai.v1", "request_id": nonce}
    if event == "shop":
        assert "gem" in state["board"][0] and "tradable" in state["storage"][0]
        result["action"] = {"type": "combat"}
        result["highlights"] = [{"type": "combat", "probability": 0.9}]
    elif event == "survival":
        result["action"] = {"type": "survive"}
    else:
        assert event in ("round_result", "run_result")
        result["action"] = {"type": "continue"}
    return result


def mock_p3(payload, config):
    if payload.get("schema") == "bpb.ai.v1":
        return mock_public(payload)
    result = decide(payload, config)
    if "rerolls" in payload["state"]:
        assert payload["layout_schema"] == "bpb.arrange.v1"
        result.update(
            layout_schema="bpb.arrange.v1",
            model="A2A-P3",
            phase="combat",
            highlights=[],
            wins=613,
            count=1000,
            candidates=10,
            sha256="86ec9cda4a4a71d4898994084ea04458597dd5f87a86c2632c1e1753413a45ad",
            generation=332,
            precision="fp32",
            actions=[{"type": "combat", "probability": 1}],
        )
        state = payload["state"]
        if not state["board"]:
            item, bag = [
                {key: row[key] for key in ("index", "uid", "gid")} for row in state["storage"]
            ]
            plan = {
                "schema": "bpb.arrange.v1",
                "round": state["round"],
                "placements": [dict(bag, x=2, y=1, rot=270)],
                "storage": [item],
            }
            result.update(
                phase="layout", actions=[{"type": "arrange", "plan": plan, "probability": 1}]
            )
    return result


def mock_install(root):
    home = root / "背包 乱斗" / "bpb_ai"
    core = home / "core"
    python = core / "python"
    python.mkdir(parents=True)
    (core / "release.json").write_bytes(RELEASE)
    prefix = Path(sys.executable).parent
    shutil.copy(prefix / "pythonw.exe", python)
    (python / "pyvenv.cfg").write_text(f"home = {prefix}\n", encoding="utf8")
    (core / "api").mkdir()
    (core / "api/launch.py").write_text(
        "import json, sys\n"
        "with open(__file__ + '.log', 'a', encoding='utf8') as out:\n"
        "    print(json.dumps([sys.flags.isolated, sys.flags.dont_write_bytecode, sys.argv]), file=out)\n",
        encoding="utf8",
    )
    shutil.copy(ROOT / "weight_tool_fixture.py", core / "api/weight_tool.py")
    return home


def godot(port):
    with tempfile.TemporaryDirectory() as temp, socket.socket() as cold, socket.socket() as slow:
        cold.bind(("127.0.0.1", 0))
        slow.bind(("127.0.0.1", 0))
        slow.listen()
        root = Path(temp)
        (root / "project.godot").write_text(
            'config_version=4\n[application]\nconfig/name="AI_Assist_Test"\n'
            "[display]\nwindow/size/width=1920\nwindow/size/height=1080\n"
            '[rendering]\nquality/driver/driver_name="GLES2"\n',
            encoding="utf-8",
        )
        shutil.copy(ROOT / "probe.gd", root)
        shutil.copy(ROOT / "assist_fixture.gd", root)
        shutil.copy(ROOT / "action_probe.gd", root)
        shutil.copy(ROOT / "skin_probe.gd", root)
        shutil.copy(ROOT / "arrange_probe.gd", root)
        shutil.copy(ROOT / "provider_probe.gd", root)
        samples = [
            json.loads(line)
            for line in (ROOT / "protocol.txt").read_text(encoding="utf8").splitlines()
            if line.startswith(('{"schema":', '{"type":"arrange"'))
        ]
        assert [item["gid"] for item in samples[0]["state"]["storage"]] == [11, 0, 5]
        (root / "examples.json").write_text(
            json.dumps(dict(zip(("request", "reply", "arrange"), samples, strict=True))),
            encoding="utf8",
        )
        shutil.copy(ROOT / "weight_probe.gd", root)
        (root / "mock_runtime.dat").write_bytes(INSTALLER)
        shutil.copy(ROOT / "weight_mock.gd", root)
        (root / "candidate.npz").write_bytes(b"TEST" * (455612 // 4))
        prepare(root)
        home = mock_install(root)
        with (
            ZipFile(build(root, SHA, *PINS)) as package,
            ZipFile(root / "candidate.zip", "w") as runtime,
        ):
            for name in MEMBERS:
                body = package.read(name)
                if name == SCRIPT:
                    assert body.count(b":8766") == 1
                    body = body.replace(b":8766", f":{port}".encode())
                if name.endswith("/provider.gd"):
                    assert body.count(b"127.0.0.1:8765/decide") == 1
                    body = body.replace(b":8765/decide", f":{port}/decide".encode())
                if name.endswith(("/launcher.gd","/weight_store.gd")):
                    tool = "launch.py" if name.endswith("launcher.gd") else "weight_tool.py"
                    location = "root" if tool == "launch.py" else "launcher.root"
                    body = body.replace(b"core/p3.exe", b"core/python/pythonw.exe")
                    installed = hashlib.sha256((home / "core/python/pythonw.exe").read_bytes()).hexdigest()
                    body = body.replace(b"b4a2ade8a3ecae7743fd50221db9f072307147f111fbbbc745b35499aa32e8d6", installed.encode())
                    body = body.replace(b'["--manifest-sha"', f'["-I", "-B", {location}.plus_file("core/api/{tool}"), "--manifest-sha"'.encode())
                if name == RUNTIME:
                    assert body.count(b"OS.execute(") == 2
                    body = body.replace(
                        b"OS.execute(",
                        b'Engine.get_main_loop().root.get_node("WeightFixture").mock_execute(',
                    )
                if name.endswith("/weight_download.gd"):
                    assert body.count(b"HTTPClient.new()") == 1
                    body = body.replace(b"HTTPClient.new()", b'load("res://weight_mock.gd").new()')
                runtime.writestr(name[6:], body)
        godot3 = os.getenv("GODOT3", "D:/Godot_v3.6.2/Godot_v3.6.2-stable_win64.exe")
        # 只替换回环端口。由 Godot 实际可执行文件定位含中文和空格的隔离安装。
        local_godot = shutil.copy(godot3, home.parent)
        process = subprocess.run(
            [
                local_godot,
                "--no-window",
                "--audio-driver",
                "Dummy",
                "--path",
                temp,
                "--script",
                "res://probe.gd",
            ],
            cwd=temp,
            timeout=40,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            env=dict(
                os.environ,
                APPDATA=temp,
                LOCALAPPDATA=temp,
                XDG_DATA_HOME=temp,
                TEST_COLD_PORT=str(cold.getsockname()[1]),
                TEST_SLOW_PORT=str(slow.getsockname()[1]),
            ),
        )
        log = process.stdout + process.stderr
        print(log)
        assert process.returncode == 0 and "AI_ASSIST checks=" in log
        assert "ERROR:" not in log and "FAILED:" not in log
        stub = home / "core/api/launch.py"
        isolated, no_bytecode, argv = json.loads(stub.with_suffix(".py.log").read_text())
        assert (isolated, no_bytecode) == (1, 1)
        assert Path(argv[0]) == stub
        assert argv[1:4] == ["--manifest-sha", SHA, "--parent-pid"]
        assert len(argv) == 5 and int(argv[4]) > 0


if __name__ == "__main__":
    test_package()
    test_model_format()
    test_server()
