#!/usr/bin/env python3
"""核对两套本地化资源、源码使用的键和可选的已打包快捷指令。"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parent.parent
QUOTED = r'"((?:[^"\\]|\\.)*)"'
FORMAT = re.compile(r"%%|%(?:\d+\$)?[-+#0]*\d*(?:\.\d+)?(?:hh|ll|[hlztjL])?[@diuoxXfFeEgGaAcCsSp]|[$][{]\w+[}]")
errors = []


def load_table(folder, language):
    path = folder / (language + ".lproj") / "Localizable.strings"
    contents = path.read_text(encoding="utf-8")
    keys = re.findall(r"^\s*" + QUOTED + r"\s*=", contents, re.M)
    for key, count in Counter(keys).items():
        if count > 1:
            errors.append(f"{language} 重复定义 {key}")
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


def required_keys():
    result = set()
    literal = re.compile(r"(?:L10n\.t\(\s*|toastKey:\s*)" + QUOTED)
    choices = re.compile(r"L10n\.t\([^()\n\"]+\?\s*" + QUOTED + r"\s*:\s*" + QUOTED)
    for path in (ROOT / "Sources").rglob("*.swift"):
        source = path.read_text(encoding="utf-8")
        texts = literal.findall(source)
        for pair in choices.findall(source):
            texts.extend(pair)
        for text in texts:
            try:
                result.add(json.loads('"' + text + '"'))
            except json.JSONDecodeError:
                errors.append(f"无法核对 {path.name} 中的文案 {text}")
    return result


def metadata_keys(value):
    if isinstance(value, list):
        for item in value:
            yield from metadata_keys(item)
    elif isinstance(value, dict):
        if "alternatives" in value and isinstance(value.get("key"), str):
            yield value["key"]
        for item in value.values():
            yield from metadata_keys(item)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="同时检查指定 .app 中的资源与 AppIntents 元数据")
    args = parser.parse_args()
    languages = ["zh-Hans", "en"]
    tables = {lang: load_table(ROOT / "Resources", lang) for lang in languages}
    required = required_keys()
    if args.app:
        resources = args.app / "Contents/Resources"
        for lang in languages:
            if tables[lang] != load_table(resources, lang):
                errors.append(f"产物与源码的 {lang} 文案不同")
        blob = json.loads((resources / "Metadata.appintents/extract.actionsdata").read_text(encoding="utf-8"))
        actions, shortcuts = blob["actions"], blob["autoShortcuts"]
        names = set(re.findall(r"struct\s+(\w+):\s*AppIntent\s*\{",
                               (ROOT / "Sources/DeskGlow/Services/DeskGlowIntents.swift").read_text(encoding="utf-8")))
        if not actions or set(actions) != names:
            errors.append(f"快捷指令动作不匹配 {sorted(set(actions) ^ names)}")
        if not shortcuts or any(s["actionIdentifier"] not in names or not s["phraseTemplates"] for s in shortcuts):
            errors.append("快捷短语为空或引用了未知的动作")
        required.update(metadata_keys(blob))
        print(f"已检查 {len(actions)} 个快捷指令动作和 {len(shortcuts)} 个快捷入口")
    all_keys = required.union(*tables.values())
    for lang, table in tables.items():
        for key in sorted(all_keys):
            if not table.get(key, "").strip():
                errors.append(f"{lang} 缺少文案 {key}")
    zh, en = tables["zh-Hans"], tables["en"]
    for key in zh.keys() & en.keys():
        if Counter(FORMAT.findall(zh[key])) != Counter(FORMAT.findall(en[key])):
            errors.append(f"中英文占位符不一致 {key}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"中英文各 {len(zh)} 条文案，{len(required)} 个引用键、重复项及格式占位符检查通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
