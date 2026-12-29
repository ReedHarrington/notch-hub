#!/usr/bin/env python3
"""Connects Claude Code to Notch Hub by adding hooks to ~/.claude/settings.json.

connect-claude.py --show     print the lines, change nothing
connect-claude.py            add them, after saving a copy of the file
connect-claude.py --remove   take them out again
"""
import json, os, shutil, sys, time

path = os.path.realpath(os.path.expanduser("~/.claude/settings.json"))
helper = "/Applications/Notch Hub.app/Contents/Helpers/claude-status"
# Does nothing when Notch Hub is not installed.
hook = {"type": "command", "command": f'[ ! -x "{helper}" ] || "{helper}"', "timeout": 5}
# Waits for an answer from the notch, while Claude's own question stays open.
patient = {"type": "command", "command": hook["command"] + " --answer", "timeout": 600}
events = ("UserPromptSubmit", "PreToolUse", "PostToolBatch", "PermissionRequest", "Stop", "StopFailure", "Interrupt", "SessionEnd")
ours = {name: {"hooks": [patient if name == "PermissionRequest" else hook]} for name in events}

if sys.argv[1:] == ["--show"]:
    print(json.dumps({"hooks": {name: [group] for name, group in ours.items()}}, indent=2))
    sys.exit()
if sys.argv[1:] not in ([], ["--remove"]):
    sys.exit(__doc__)

text = open(path).read() if os.path.exists(path) else "{}"
settings = json.loads(text or "{}")  # stops here, changing nothing, if the file is not valid
hooks = settings.setdefault("hooks", {})
for name in list(hooks):
    hooks[name] = [group for group in hooks[name] if not any(helper in h.get("command", "") for h in group.get("hooks", []))]
    if not hooks[name]:
        del hooks[name]
if not sys.argv[1:]:
    for name, group in ours.items():
        hooks.setdefault(name, []).append(group)
if not hooks:
    del settings["hooks"]

os.makedirs(os.path.dirname(path), exist_ok=True)
if os.path.exists(path):
    copy = f"{path}.before-notch-hub-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy2(path, copy)
    print("Saved a copy as", copy)
with open(path + ".new", "w") as file:
    file.write(json.dumps(settings, indent=2, ensure_ascii=False) + "\n")
if os.path.exists(path):
    shutil.copymode(path, path + ".new")
os.replace(path + ".new", path)
print("Removed from" if sys.argv[1:] else "Added to", path)
