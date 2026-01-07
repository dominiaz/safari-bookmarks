#!/usr/bin/env bash

set -euo pipefail
set +o histexpand

PLIST="$HOME/Library/Safari/Bookmarks.plist"

usage() {
  echo "Usage:"
  echo "  $0 --list"
  echo "  $0 --add [Folder/Subfolder] \"TITLE\" \"URL\""
  echo "  $0 --delete [Folder/Subfolder] \"TITLE\""
  echo "  $0 --delete-all"
  exit 1
}

[[ $# -lt 1 ]] && usage

MODE="$1"
shift || true

python3 - "$MODE" "$@" <<'PY'
import sys, plistlib, uuid
from pathlib import Path

plist_path = Path.home() / "Library/Safari/Bookmarks.plist"
mode = sys.argv[1]
args = sys.argv[2:]

data = plistlib.load(plist_path.open("rb"))

# ------------------------------------------------------------
# Helpers
# ------------------------------------------------------------
def norm(s):
    if not s:
        return ""
    return " ".join(s.replace("\xa0", " ").split())

def ensure_children(node):
    node.setdefault("Children", [])
    return node["Children"]

def get_bookmarks_bar():
    root = ensure_children(data)
    for n in root:
        if n.get("Title") == "BookmarksBar":
            ensure_children(n)
            return n
    bar = {
        "Title": "BookmarksBar",
        "WebBookmarkType": "WebBookmarkTypeList",
        "Children": []
    }
    root.append(bar)
    return bar

def get_folder(path):
    bar = get_bookmarks_bar()
    cur = bar
    for part in path:
        found = None
        for c in ensure_children(cur):
            if (
                c.get("WebBookmarkType") == "WebBookmarkTypeList"
                and c.get("Title") == part
            ):
                found = c
                break
        if not found:
            found = {
                "Title": part,
                "WebBookmarkType": "WebBookmarkTypeList",
                "Children": []
            }
            ensure_children(cur).append(found)
        cur = found
    return cur

def walk(node, prefix):
    for c in node.get("Children", []):
        if c.get("WebBookmarkType") == "WebBookmarkTypeLeaf":
            title = c.get("URIDictionary", {}).get("title", "")
            url = c.get("URLString", "")
            print(f"{'/'.join(prefix + [title])} -> {url}")
        else:
            walk(c, prefix + [c.get("Title", "")])

# ------------------------------------------------------------
# LIST
# ------------------------------------------------------------
if mode == "--list":
    bar = get_bookmarks_bar()
    walk(bar, [])
    sys.exit(0)

# ------------------------------------------------------------
# DELETE ALL (HARD RESET SAFARI BOOKMARKS)
# ------------------------------------------------------------
if mode == "--delete-all":

    ROOT_CONTAINERS = {
        "BookmarksBar",
        "BookmarksMenu",
        "UnfiledBookmarks",
        "ReadingList",
        "ImportedBookmarks",
    }

    def wipe(node):
        if "Children" not in node:
            return

        new_children = []
        for c in node["Children"]:
            title = c.get("Title")
            wbt = c.get("WebBookmarkType")

            # zachowujemy tylko główne kontenery Safari
            if (
                node is data
                and wbt == "WebBookmarkTypeList"
                and title in ROOT_CONTAINERS
            ):
                c["Children"] = []
                new_children.append(c)

        node["Children"] = new_children

    wipe(data)

    plistlib.dump(data, plist_path.open("wb"))
    print("✔ delete-all OK (ALL bookmarks + folders removed)")
    sys.exit(0)

# ------------------------------------------------------------
# ADD
# ------------------------------------------------------------
if mode == "--add":
    if len(args) == 2:
        folder_path = []
        title, url = args

    elif len(args) == 3:
        folder_path = [] if args[0].lower() == "root" else args[0].split("/")
        title, url = args[1:]

    else:
        print("Invalid arguments for --add")
        sys.exit(1)

    folder = get_folder(folder_path)
    folder["Children"].append({
        "WebBookmarkType": "WebBookmarkTypeLeaf",
        "URIDictionary": {"title": title},
        "URLString": url,
        "WebBookmarkUUID": str(uuid.uuid4())
    })

    plistlib.dump(data, plist_path.open("wb"))

    path = "/".join(folder_path + [title]) if folder_path else title
    print(f"✔ add OK: {path}")
    sys.exit(0)

# ------------------------------------------------------------
# DELETE (EXACT TITLE MATCH, NORMALIZED)
# ------------------------------------------------------------
if mode == "--delete":
    if len(args) == 1:
        folder_path = []
        title = args[0]
    elif len(args) == 2:
        folder_path = args[0].split("/") if args[0] else []
        title = args[1]
    else:
        print("Invalid arguments for --delete")
        sys.exit(1)

    folder = get_folder(folder_path)
    needle = norm(title)

    before = len(folder["Children"])

    folder["Children"] = [
        c for c in folder["Children"]
        if not (
            c.get("WebBookmarkType") == "WebBookmarkTypeLeaf"
            and norm(c.get("URIDictionary", {}).get("title")) == needle
        )
    ]

    plistlib.dump(data, plist_path.open("wb"))

    if len(folder["Children"]) < before:
        print("✔ delete OK")
    else:
        print("✖ bookmark not found")

    sys.exit(0)

print("Unknown mode")
sys.exit(1)
PY
