"""只处理临时目录中的合成资源和请求，不执行任何二进制。"""

import hashlib
import json
import os
from pathlib import Path
import re
import threading
import time

WEIGHT = b"G432" * (455612 // 4)
if path := os.environ.get("BPB_ASSIST_G432"):
    WEIGHT = Path(path).read_bytes()
    if (
        hashlib.sha256(WEIGHT).hexdigest()
        != "6b3a21b39f85bc9aaf7e77c84272b7d4784bcb4b5fa3ff9125c45fb12ffc20ca"
    ):
        raise ValueError("G432 截图夹具摘要不符")
ENGINE = b"p3 fixture"
MANIFEST = b'{"version":"1.5.2","fake":true}'
PAYLOAD = b"mock-package" * 128000


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def save(path, obj):
    tmp = path.with_suffix(".fixture")
    tmp.write_text(json.dumps(obj, ensure_ascii=False), encoding="utf8")
    tmp.replace(path)


def read(path):
    # Bounded retry for Windows fixture file-sharing while Godot finishes rename.
    end = time.monotonic() + 0.25
    while True:
        try:
            return json.loads(path.read_text(encoding="utf8"))
        except PermissionError:
            if path.name != "request.json" or time.monotonic() >= end:
                raise
            time.sleep(0.005)


class Worker:
    def __init__(self, root):
        self.root = root.resolve()
        self.game = self.root / "背包 乱斗"
        self.core = self.game / "bpb_ai/core"
        self.calls = self.root / "calls"
        self.calls.mkdir()
        self.sessions = {}
        self.done = threading.Event()
        self.failure = None
        self.counts = []

    def loop(self):
        try:
            while not self.done.is_set():
                for call in self.calls.glob("*.json"):
                    self.dispatch(read(call))
                    call.unlink()
                for folder, identity in list(self.sessions.items()):
                    if (folder / "stop").exists():
                        del self.sessions[folder]
                        (folder / "fixture-exited").write_text("fixture child exited",encoding="ascii")
                        self.counts.append("stopped")
                    elif (folder / "request.json").exists():
                        self.decide(folder, identity)
                time.sleep(0.004)
        except BaseException as error:
            self.failure = error

    def dispatch(self, call):
        home = Path(call["home"]).resolve()
        assert home.is_relative_to(self.root) and home.name == "AI_Assist_Test"
        inbox = home / "bpb_ai_inbox"
        weights = home / "bpb_ai_weights"
        config = home / "bpb_ai_provider.json"
        args = call["args"]
        assert len(args) % 2 == 0 and call["blocking"] is False
        flags = dict(zip(args[::2], args[1::2], strict=True))
        token = flags.get("--request", flags.get("--session"))
        assert re.fullmatch("[a-f0-9]{32}", token)
        path = Path(call["path"])
        op = flags.get("--action", "serve")
        self.counts.append(op)
        ok = True
        message = "ok"
        receipt = inbox / f"{token}.json"
        if op in ("install", "remove"):
            assert path == inbox / f"runtime-{token}.exe" and path.read_bytes() == PAYLOAD
            assert args == ["--game", self.game.as_posix(), "--request", token, "--action", op]
            receipt = inbox / f"runtime-{token}.json"
            if op == "install":
                old = self.core / "release.json"
                if old.exists() and old.read_bytes() == b"1.3.0":
                    message = "旧组件已替换，新版已生效。个人权重已保留。"
                self.core.mkdir(exist_ok=True, parents=True)
                (self.core / "p3.exe").write_bytes(ENGINE)
                (self.core / "release.json").write_bytes(MANIFEST)
                weights.mkdir(exist_ok=True)
                if not config.exists() or read(config)["kind"] != "disabled":
                    (weights / (sha(WEIGHT) + ".npz")).write_bytes(WEIGHT)
                    if not config.exists() or read(config)["kind"] != "npz":
                        save(config, {"kind": "npz", "sha256": sha(WEIGHT)})
            else:
                (self.core / "p3.exe").unlink()
                (self.core / "release.json").unlink()
        else:
            assert path == self.core / "p3.exe" and path.read_bytes() == ENGINE
            assert flags["--manifest-sha"] == sha(MANIFEST)
            if op == "serve":
                assert flags.keys() == {"--session", "--parent-pid", "--manifest-sha"}
                assert int(flags["--parent-pid"]) == call["pid"]
                folder = home / "bpb_ai_ipc" / token
                folder.mkdir(parents=True)
                digest = read(config)["sha256"]
                identity = dict(
                    ok=True,
                    model="A2A-P3" if digest == sha(WEIGHT) else "A2A-P3-custom",
                    generation=432 if digest == sha(WEIGHT) else 0,
                    sha256=digest,
                    layout_schema="bpb.arrange.v1",
                )
                self.sessions[folder] = identity
                save(folder / "health.json", dict(identity, manifest_sha=sha(MANIFEST)))
                return
            assert flags.keys() == {"--request", "--manifest-sha", "--action", "--digest"}
            digest = flags["--digest"]
            assert re.fullmatch("[a-f0-9]{64}", digest)
            target = weights / (digest + ".npz")
            if op == "save":
                raw = (inbox / f"{token}.npz").read_bytes()
                ok = raw.startswith(b"TEST") and sha(raw) == digest and len(raw) == 455612
                if ok:
                    target.write_bytes(raw)
            elif op == "restore":
                assert digest == sha(WEIGHT)
                target.write_bytes(WEIGHT)
            elif op == "use":
                assert sha(target.read_bytes()) == digest
                save(config, {"kind": "npz", "sha256": digest})
            elif op in ("delete", "disable-and-delete"):
                selected = read(config)
                if op == "disable-and-delete":
                    assert selected == {"kind":"npz","sha256":digest}
                    assert not self.sessions, "no delete while fixture inference lives"
                    save(config, {"kind":"disabled"})
                else:
                    assert selected.get("sha256") != digest
                # Isolated fixture injects a filesystem failure without deleting anything.
                if (self.root / "deny-delete").exists():
                    ok = False
                else:
                    ok = target.is_file() and sha(target.read_bytes()) == digest
                    if ok:
                        target.unlink()
            else:
                raise ValueError(op)
        save(receipt, dict(ok=ok, message=message if ok else "invalid model"))

    def decide(self, folder, identity):
        request = folder / "request.json"
        payload = read(request)
        request.unlink()
        assert payload["schema"] == "bpb.decision.v1"
        assert payload["layout_schema"] == "bpb.arrange.v1"
        assert payload["mode"] == "assist"
        context = payload.get("context", "")
        assert context in ("", "merchant_resume.v1", "merchant_refresh.v1")
        if context == "merchant_refresh.v1":
            assert payload.get("previous_id") == identity.get("_last_ticket")
        else:
            assert "previous_id" not in payload
        if context:
            self.counts.append(context)
        identity["_last_ticket"] = payload["request_id"]
        state = payload["state"]
        assert isinstance(state["bindings"], list) and isinstance(state["special_bindings"], list)
        assert all("neighbors" in row and "recipe_products" in row for row in state["board"])
        result = dict(
            {k:v for k,v in identity.items() if not k.startswith("_")},
            schema="bpb.action.v1",
            request_id=payload["request_id"],
            advice="模拟决策",
            phase="combat",
            highlights=[],
            wins=613,
            count=1000,
            candidates=10,
            actions=[dict(type="combat", probability=1)],
        )
        if (self.root / "resume-test").exists():
            result.update(phase="shop", actions=[dict(type="reroll", probability=1)])
        elif not state["board"]:
            bag, item = [
                {key: row[key] for key in ("index", "uid", "gid")} for row in state["storage"]
            ]
            plan = dict(
                schema="bpb.arrange.v1",
                round=state["round"],
                placements=[dict(bag, x=2, y=1, rot=270)],
                storage=[item],
            )
            result.update(phase="layout", actions=[dict(type="arrange", plan=plan, probability=1)])
            identity["_arranged"] = state["round"]
        elif identity.get("_arranged") == state["round"]:
            result.update(expected_bindings=state["bindings"], expected_special_bindings=state["special_bindings"])
        else:
            result.update(phase="entry", actions=[dict(type="store_all", probability=1)])
        assert not (folder / "response.json").exists()
        save(folder / "response.json", result)
        self.counts.append("response")
