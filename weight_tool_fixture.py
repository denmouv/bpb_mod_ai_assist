"""仅用于隔离 Godot 测试，临时目录中模拟核心的原子回执。"""

import hashlib
import json
from pathlib import Path
import re
import sys


def main():
    here = Path(__file__).resolve()
    fixture = here.parents[4]
    root = Path((fixture / "user_root.txt").read_text(encoding="utf8")).resolve()
    assert root.is_relative_to(fixture) and root.name == "AI_Assist_Test"
    assert sys.flags.isolated and sys.flags.dont_write_bytecode
    assert sys.argv[1::2] == ["--manifest-sha", "--action", "--digest", "--request"]
    manifest, operation, digest, request = sys.argv[2::2]
    assert manifest == hashlib.sha256((here.parents[1] / "release.json").read_bytes()).hexdigest()
    assert re.fullmatch("[0-9a-f]{32}", request)
    assert re.fullmatch("[0-9a-f]{64}", digest)
    source = root / "bpb_ai_inbox" / f"{request}.npz"
    target = root / "bpb_ai_weights" / f"{digest}.npz"
    config = root / "bpb_ai_provider.json"
    ok = True
    if operation == "save":
        target.parent.mkdir(exist_ok=True)
        raw = source.read_bytes()
        assert hashlib.sha256(raw).hexdigest() == digest and len(raw) == 455612
        ok = raw.startswith(b"TEST")
        if ok:
            target.write_bytes(raw)
    elif operation == "use":
        assert hashlib.sha256(target.read_bytes()).hexdigest() == digest
        config.write_text(json.dumps({"kind": "npz", "sha256": digest}), encoding="utf8")
    elif operation in ("http", "builtin"):
        assert digest == "0" * 64
        config.write_text(json.dumps({"kind": operation}), encoding="utf8")
    elif operation == "delete":
        assert json.loads(config.read_text(encoding="utf8")).get("sha256") != digest
        target.unlink()
    else:
        raise ValueError(operation)
    tmp = source.with_suffix(".tmp")
    tmp.write_text(
        json.dumps({"ok": ok, "message": "ok" if ok else "invalid model"}), encoding="utf8"
    )
    tmp.replace(source.with_suffix(".json"))


if __name__ == "__main__":
    main()
