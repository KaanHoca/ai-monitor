#!/usr/bin/env python3
"""AI Monitor prototipi: üç CLI'nin limitlerini ve anlık durumunu okur.

Token'lar asla ekrana yazılmaz. Claude token'ı sadece okunur, yenilenmez.
"""
import glob
import json
import os
import re
import subprocess
import time
import urllib.request
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
ACTIVE_SECONDS = 15  # son yazma bu kadar yeniyse "çalışıyor"


def fmt_reset(dt):
    if dt is None:
        return "?"
    delta = dt - datetime.now(timezone.utc)
    secs = max(0, int(delta.total_seconds()))
    d, rem = divmod(secs, 86400)
    h, m = divmod(rem // 60, 60)
    return f"{d}g {h}s {m}dk" if d else f"{h}s {m}dk"


# --- Claude -----------------------------------------------------------------
def claude_limits():
    raw = subprocess.run(
        ["security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
        capture_output=True, text=True,
    ).stdout
    oauth = json.loads(raw)["claudeAiOauth"]
    if oauth["expiresAt"] / 1000 < time.time():
        return {"hata": "Token süresi dolmuş — Mac'te `claude` bir kez açılmalı"}
    req = urllib.request.Request(
        "https://api.anthropic.com/api/oauth/usage",
        headers={
            "Authorization": f"Bearer {oauth['accessToken']}",
            "anthropic-beta": "oauth-2025-04-20",
            "User-Agent": "ai-monitor/0.1",
        },
    )
    data = json.load(urllib.request.urlopen(req, timeout=10))

    def win(key):
        w = data.get(key) or {}
        return w.get("utilization"), datetime.fromisoformat(w["resets_at"]) if w.get("resets_at") else None

    return {"5s": win("five_hour"), "haftalık": win("seven_day")}


def find_key(obj, key):
    if isinstance(obj, dict):
        if key in obj:
            return obj[key]
        obj = list(obj.values())
    if isinstance(obj, list):
        for v in obj:
            r = find_key(v, key)
            if r is not None:
                return r
    return None


# --- Codex ------------------------------------------------------------------
def codex_limits():
    files = sorted(glob.glob(f"{HOME}/.codex/sessions/**/rollout-*.jsonl", recursive=True),
                   key=os.path.getmtime, reverse=True)
    for path in files[:5]:
        last = None
        with open(path, encoding="utf-8") as f:
            for line in f:
                if '"rate_limits"' in line:
                    last = line
        if last:
            rl = find_key(json.loads(last), "rate_limits")
            def win(w):
                return w["used_percent"], datetime.fromtimestamp(w["resets_at"], timezone.utc)

            return {"5s": win(rl["primary"]), "haftalık": win(rl["secondary"]),
                    "kaynak_yaşı_dk": int((time.time() - os.path.getmtime(path)) / 60)}
    return {"hata": "Codex oturum dosyasında limit verisi yok"}


# --- agy (kendi /quota komutuyla, ~6 sn) -----------------------------------
def agy_limits():
    """Her model grubu için (ad, kullanılan %, yenilenme) döndürür."""
    out = subprocess.run(["agy", "-p", "/quota", "--print-timeout", "30s"],
                         capture_output=True, text=True, timeout=45).stdout
    groups = []
    for line in out.splitlines():
        cols = line.split("\t")
        if len(cols) == 4 and cols[2].endswith("%"):
            name, _, remaining, reset = cols
            groups.append((name, 100 - float(remaining[:-1]),
                           datetime.fromisoformat(reset.replace("Z", "+00:00"))))
    return groups


# --- Kim çalışıyor? ---------------------------------------------------------
def activity():
    ps = subprocess.run(["ps", "-axo", "pid=,pcpu=,comm="], capture_output=True, text=True,
                        env={**os.environ, "LC_ALL": "C"}).stdout
    procs = {"claude": [], "codex": [], "agy": []}
    for line in ps.splitlines():
        pid, cpu, comm = line.split(None, 2)
        name = os.path.basename(comm.strip())
        if name in procs:
            procs[name].append(float(cpu))

    def newest(pattern):
        files = glob.glob(pattern, recursive=True, include_hidden=True)
        return time.time() - max(map(os.path.getmtime, files)) if files else None

    ages = {
        "claude": newest(f"{HOME}/.claude/projects/**/*.jsonl"),
        "codex": newest(f"{HOME}/.codex/sessions/**/*.jsonl"),
        "agy": newest(f"{HOME}/.gemini/antigravity-cli/brain/**/transcript.jsonl"),
    }
    out = {}
    for tool, cpus in procs.items():
        age = ages[tool]
        if cpus and age is not None and age < ACTIVE_SECONDS:
            state = "🟢 ÇALIŞIYOR"
        elif cpus:
            state = "🟡 açık, boşta"
        else:
            state = "⚪ kapalı"
        out[tool] = (state, len(cpus), age)
    return out


def main():
    print("=== Limitler ===")
    for name, fn in (("Claude", claude_limits), ("Codex", codex_limits)):
        try:
            r = fn()
        except Exception as e:  # prototip: her kaynağı bağımsız dene
            r = {"hata": repr(e)}
        if "hata" in r:
            print(f"{name:7} HATA: {r['hata']}")
            continue
        for k in ("5s", "haftalık"):
            pct, reset = r[k]
            print(f"{name:7} {k:9} %{pct:5.1f}  yenilenme: {fmt_reset(reset)}")
    try:
        for name, pct, reset in agy_limits():
            label = name.replace(" Models", "").replace(" models", "")
            print(f"{'agy':7} {label[:20]:20} haftalık %{pct:5.1f}  yenilenme: {fmt_reset(reset)}")
    except Exception as e:
        print(f"{'agy':7} HATA: {e!r}")

    print("\n=== Kim çalışıyor? ===")
    for tool, (state, n, age) in activity().items():
        age_txt = f"son yazma {int(age)} sn önce" if age is not None else "dosya yok"
        print(f"{tool:7} {state:16} süreç: {n}  ({age_txt})")


if __name__ == "__main__":
    main()
