#!/usr/bin/env python3
"""从 swiftc -emit-const-values-path 导出的常量值 JSON 生成标准 Metadata.appintents 包。

Command Line Tools 环境不带 Xcode 的 appintentsmetadataprocessor，但 Swift 编译器本身可以
直接提取 AppIntent / AppShortcutsProvider 的 const 属性值。本脚本把这些值整理成
LNMetadataProvider 可直接解码的 extract.actionsdata 与 version.json。
"""
import json
import os
import sys


def localized(value):
    return {"alternatives": [], "key": str(value)}


def property_map(type_entry):
    result = {}
    for prop in type_entry.get("properties", []):
        label = prop.get("label", "")
        if label.startswith("_") or label.startswith("$"):
            continue
        result[label] = prop
    return result


def string_arg(args, label, default=None):
    for arg in args or []:
        if arg.get("label") == label:
            value = arg.get("value")
            if isinstance(value, str):
                return value
    return default


def phrase_string(entry):
    """把 AppShortcutPhrase 的常量描述还原为含 ${applicationName} 的字符串。"""
    value = entry.get("value")
    if isinstance(value, str):
        return value
    if isinstance(value, dict) and isinstance(value.get("segments"), list):
        parts = []
        for seg in value["segments"]:
            sv = seg.get("value")
            if seg.get("valueKind") == "Enum" and isinstance(sv, dict):
                name = sv.get("name", "")
                parts.append("${" + str(name) + "}")
            elif isinstance(sv, str):
                parts.append(sv)
            elif isinstance(sv, dict) and "value" in sv:
                parts.append(str(sv["value"]))
        return "".join(parts)
    return ""


def parameter_from_property(prop):
    label = prop["label"]
    wrapper_args = None
    value = prop.get("value")
    if isinstance(value, dict) and isinstance(value.get("arguments"), list):
        wrapper_args = value["arguments"]
    wrappers = prop.get("propertyWrappers") or []
    if wrappers and isinstance(wrappers[0].get("arguments"), list):
        wrapper_args = wrappers[0]["arguments"]

    prop_type = prop.get("type", "Swift.String")
    if "Bool" in prop_type:
        type_id = 1
    elif "Int" in prop_type:
        type_id = 7
    elif "Double" in prop_type or "Float" in prop_type:
        type_id = 7
    else:
        type_id = 0

    default_value = None
    has_default = False
    for arg in wrapper_args or []:
        if arg.get("label") == "default" and arg.get("valueKind") != "NilLiteral":
            default_value = arg.get("value")
            has_default = True

    param = {
        "name": label,
        "title": localized(string_arg(wrapper_args, "title", label)),
        "isOptional": has_default,
        "isInput": True,
        "capabilities": 0,
        "inputConnectionBehavior": 0,
        "valueType": {"primitive": {"wrapper": {"typeIdentifier": type_id}}},
        "typeSpecificMetadata": [],
        "resolvableInputTypes": [
            {
                "kindValue": 0,
                "valueType": {"primitive": {"wrapper": {"typeIdentifier": type_id}}},
            }
        ],
        "dynamicOptionsSupport": 0,
    }
    desc = string_arg(wrapper_args, "description")
    if desc:
        param["parameterDescription"] = localized(desc)
    if has_default and default_value is not None:
        if isinstance(default_value, str):
            param["typeSpecificMetadata"] = ["LNValueTypeSpecificMetadataKeyDefaultValue", {"string": {"wrapper": default_value}}]
        elif isinstance(default_value, bool):
            param["typeSpecificMetadata"] = ["LNValueTypeSpecificMetadataKeyDefaultValue", {"int": {"wrapper": 1 if default_value else 0}}]
    return param


def generate(const_values_path, output_dir, tools_version="26A000"):
    entries = json.load(open(const_values_path, encoding="utf-8"))
    intents = {}
    shortcuts = []

    # 先收集所有 AppIntent 类型
    for entry in entries:
        conformances = set(entry.get("conformances") or [])
        if "AppIntents.AppIntent" not in conformances:
            continue
        fqtn = entry["typeName"]
        short_name = fqtn.split(".")[-1]
        mangled = entry.get("mangledTypeName", "")
        props = property_map(entry)

        title = "DeskGlow Action"
        if "title" in props and isinstance(props["title"].get("value"), str):
            title = props["title"]["value"]

        description = ""
        if "description" in props and isinstance(props["description"].get("value"), str):
            description = props["description"]["value"]

        open_app = False
        if "openAppWhenRun" in props and isinstance(props["openAppWhenRun"].get("value"), str):
            open_app = props["openAppWhenRun"]["value"] == "true"

        parameters = []
        for prop in entry.get("properties", []):
            wrappers = prop.get("propertyWrappers") or []
            is_param = any("IntentParameter" in (w.get("type") or "") for w in wrappers)
            if is_param and not prop["label"].startswith("_") and not prop["label"].startswith("$"):
                parameters.append(parameter_from_property(prop))

        # 按参数名在源码中的声明行排序（取非 _ 非 $ 的属性行号）
        line_by_label = {
            p["label"]: p.get("line", 0)
            for p in entry.get("properties", [])
            if not p["label"].startswith("_") and not p["label"].startswith("$")
        }
        parameters.sort(key=lambda p: line_by_label.get(p["name"], 0))

        action = {
            "identifier": short_name,
            "fullyQualifiedTypeName": fqtn,
            "typeName": fqtn,
            "mangledTypeName": mangled,
            "mangledTypeNameV2": mangled,
            "mangledTypeNameByBundleIdentifier": {},
            "mangledTypeNameByBundleIdentifierV2": {},
            "effectiveBundleIdentifiers": [],
            "title": localized(title),
            "descriptionMetadata": {
                "descriptionText": localized(description or title),
                "searchKeywords": [],
            },
            "parameters": parameters,
            "openAppWhenRun": open_app,
            "isDiscoverable": True,
            "isAuthPolExplicit": False,
            "authenticationPolicy": 0,
            "outputFlags": 0,
            "presentationStyle": 0,
            "supportedModes": 2 if open_app else 1,
            "typeSpecificMetadata": [],
            "requiredCapabilities": [],
            "systemProtocols": [],
            "systemProtocolMetadata": [],
            "systemProtocolMetadataV2": [],
            "assistantDefinedSchemas": [],
            "assistantDefinedSchemaTraits": [],
            "availabilityAnnotations": {"LNPlatformNameWildcard": {"introducedVersion": "13.0"}},
            "visibilityMetadata": {"isDiscoverable": True, "assistantOnly": False},
        }
        intents[short_name] = action

    # 再提取 AppShortcutsProvider 的自动快捷短语
    for entry in entries:
        conformances = set(entry.get("conformances") or [])
        if "AppIntents.AppShortcutsProvider" not in conformances:
            continue
        for prop in entry.get("properties", []):
            if prop.get("label") != "appShortcuts":
                continue
            val = prop.get("value") or {}
            for member in val.get("members", []):
                element = (member.get("element") or {}).get("value") or {}
                args = element.get("arguments") or []
                by_label = {a.get("label"): a for a in args if a.get("label")}
                intent_arg = by_label.get("intent", {}).get("value") or {}
                intent_type = intent_arg.get("type", "")
                intent_short = intent_type.split(".")[-1]
                if intent_short not in intents:
                    continue

                phrases = []
                phrases_arg = by_label.get("phrases", {}).get("value")
                if isinstance(phrases_arg, list):
                    for item in phrases_arg:
                        text = phrase_string(item)
                        if text:
                            phrases.append(localized(text))

                short_title = intent_short
                st_arg = by_label.get("shortTitle", {}).get("value")
                if isinstance(st_arg, str) and st_arg:
                    short_title = st_arg

                image_name = "star.fill"
                im_arg = by_label.get("systemImageName", {}).get("value")
                if isinstance(im_arg, str) and im_arg:
                    image_name = im_arg

                if phrases:
                    shortcuts.append(
                        {
                            "actionIdentifier": intent_short,
                            "availabilityAnnotations": {
                                "LNPlatformNameWildcard": {"introducedVersion": "13.0"}
                            },
                            "phraseTemplates": phrases,
                            "shortTitle": localized(short_title),
                            "systemImageName": image_name,
                        }
                    )

    bundle = {
        "actions": intents,
        "assistantEntities": [],
        "assistantIntentNegativePhrases": [],
        "assistantIntents": [],
        "autoShortcuts": shortcuts,
        "entities": [],
        "enums": [],
        "generator": {"name": "xcode-tools", "version": tools_version},
        "negativePhrases": [],
        "queries": {},
        "shortcutTileColor": 14,
        "version": 1,
    }

    metadata_dir = os.path.join(output_dir, "Metadata.appintents")
    os.makedirs(metadata_dir, exist_ok=True)
    with open(os.path.join(metadata_dir, "extract.actionsdata"), "w", encoding="utf-8") as f:
        json.dump(bundle, f, ensure_ascii=False, separators=(",", ":"))
    with open(os.path.join(metadata_dir, "version.json"), "w", encoding="utf-8") as f:
        json.dump({"toolsVersion": tools_version, "version": "3.0"}, f)
    print(f"AppIntents metadata: {len(intents)} actions, {len(shortcuts)} shortcuts -> {metadata_dir}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: generate-appintents-metadata.py <constvalues.json> <ResourcesDir> [toolsVersion]", file=sys.stderr)
        sys.exit(2)
    generate(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "26A000")
