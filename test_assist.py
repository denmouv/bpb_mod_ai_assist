"""本机轻测。只运行合成商店，不需要游戏、Steam、联网或模型账号。"""

import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from threading import Thread
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener
from zipfile import ZipFile

from advisor import LocalServer, ask_model
from skin_fixture import prepare
from build import ROOT, SCRIPT, MEMBERS, build, manifest


def test_package():
    with tempfile.TemporaryDirectory() as temp:
        archive = build(Path(temp))
        first = archive.read_bytes()
        assert build(Path(temp)).read_bytes() == first
        with ZipFile(archive) as package:
            assert package.read("mod.json") == manifest()
            assert set(package.namelist()) == {"mod.json", "README.md", *MEMBERS}
            for name in package.namelist():
                assert package.read(name) == (ROOT / name).read_bytes()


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
            godot(server.server_port)
        finally:
            server.shutdown()
            thread.join()


def godot(port):
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        (root / "project.godot").write_text(
            'config_version=4\n[application]\nconfig/name="AI_Assist_Test"\n'
            "[display]\nwindow/size/width=1920\nwindow/size/height=1080\n"
            '[rendering]\nquality/driver/driver_name="GLES2"\n',
            encoding="utf-8",
        )
        shutil.copy(ROOT / "probe.gd", root)
        shutil.copy(ROOT / "action_probe.gd", root)
        shutil.copy(ROOT / "skin_probe.gd", root)
        prepare(root)
        with ZipFile(build(root)) as package, ZipFile(root / "candidate.zip", "w") as runtime:
            for name in MEMBERS:
                body = package.read(name)
                if name == SCRIPT and port != 8765:
                    assert body.count(b":8765/decide") == 1
                    body = body.replace(b":8765/decide", f":{port}/decide".encode())
                runtime.writestr(name[6:], body)
        godot3 = os.getenv("GODOT3", "D:/Godot_v3.6.2/Godot_v3.6.2-stable_win64.exe")
        process = subprocess.run(
            [
                godot3,
                "--no-window",
                "--audio-driver",
                "Dummy",
                "--path",
                temp,
                "--script",
                "res://probe.gd",
            ],
            cwd=temp,
            timeout=20,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            env=dict(os.environ, APPDATA=temp, LOCALAPPDATA=temp, XDG_DATA_HOME=temp),
        )
        log = process.stdout + process.stderr
        print(log)
        assert process.returncode == 0 and "AI_ASSIST checks=" in log
        assert "ERROR:" not in log and "FAILED:" not in log


if __name__ == "__main__":
    test_package()
    test_model_format()
    test_server()
