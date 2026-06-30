#!/usr/bin/env python3
"""Convert OmniStudio blueprint JSON files into deployable SFDX metadata XML."""
import html
import json
import re
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC_DR = ROOT / "force-app/main/default/OmniDataTransform"
SRC_IP = ROOT / "force-app/main/default/OmniIntegrationProcedure"
SRC_FC = ROOT / "force-app/main/default/OmniUiCard"
OUT_DR = ROOT / "force-app/main/default/omniDataTransforms"
OUT_IP = ROOT / "force-app/main/default/omniIntegrationProcedures"
OUT_FC = ROOT / "force-app/main/default/omniUiCard"


def esc_json(obj):
    return html.escape(json.dumps(obj, separators=(",", ":")), quote=False)


def dr_bundle_name(raw_name: str) -> str:
    return re.sub(r"[^A-Za-z0-9]", "", raw_name)


def parse_where(where: str):
    match = re.match(r"(\w+)\s*=\s*:(\w+)", where.strip())
    if not match:
        raise ValueError(f"Unsupported where clause: {where}")
    return match.group(1), match.group(2)


def dr_item(name, global_key, body_lines):
    lines = [
        "    <omniDataTransformItem>",
        "        <disabled>false</disabled>",
        "        <filterGroup>0.0</filterGroup>",
        f"        <globalKey>{global_key}</globalKey>",
    ]
    lines.extend(body_lines)
    lines.extend(
        [
            f"        <name>{name}</name>",
            "        <requiredForUpsert>false</requiredForUpsert>",
            "        <upsertKey>false</upsertKey>",
            "    </omniDataTransformItem>",
        ]
    )
    return "\n".join(lines)


def build_extract_dr(blueprint):
    raw_name = blueprint["Name"]
    name = dr_bundle_name(raw_name)
    unique_name = f"{name}_1"
    items = []
    preview_params = {}

    for obj in blueprint["PropertySet"]["extract"]["objectList"]:
        field_name, param = parse_where(obj["where"])
        preview_params[param] = ""
        items.append(
            dr_item(
                name,
                str(uuid.uuid4()),
                [
                    "        <filterOperator>=</filterOperator>",
                    f"        <filterValue>{param}</filterValue>",
                    f"        <inputFieldName>{field_name}</inputFieldName>",
                    f"        <inputObjectName>{obj['name']}</inputObjectName>",
                    "        <inputObjectQuerySequence>1.0</inputObjectQuerySequence>",
                    "        <linkedObjectSequence>0.0</linkedObjectSequence>",
                    "        <outputCreationSequence>0.0</outputCreationSequence>",
                ],
            )
        )
        for field in obj["fields"]:
            alias = field.get("alias", field["name"])
            items.append(
                dr_item(
                    name,
                    str(uuid.uuid4()),
                    [
                        f"        <inputFieldName>{field['name']}</inputFieldName>",
                        "        <inputObjectQuerySequence>0.0</inputObjectQuerySequence>",
                        "        <linkedObjectSequence>0.0</linkedObjectSequence>",
                        "        <outputCreationSequence>1.0</outputCreationSequence>",
                        f"        <outputFieldName>{alias}</outputFieldName>",
                        "        <outputObjectName>json</outputObjectName>",
                    ],
                )
            )

    preview = esc_json(preview_params)
    items_xml = "\n".join(items)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<OmniDataTransform xmlns="http://soap.sforce.com/2006/04/metadata">
    <active>true</active>
    <assignmentRulesUsed>false</assignmentRulesUsed>
    <deletedOnSuccess>false</deletedOnSuccess>
    <errorIgnored>false</errorIgnored>
    <fieldLevelSecurityEnabled>true</fieldLevelSecurityEnabled>
    <inputType>JSON</inputType>
    <isManagedUsingStdDesigner>true</isManagedUsingStdDesigner>
    <name>{name}</name>
    <nullInputsIncludedInOutput>false</nullInputsIncludedInOutput>
{items_xml}
    <outputType>JSON</outputType>
    <previewJsonData>{preview}</previewJsonData>
    <processSuperBulk>false</processSuperBulk>
    <responseCacheTtlMinutes>0.0</responseCacheTtlMinutes>
    <rollbackOnError>false</rollbackOnError>
    <sourceObjectDefault>false</sourceObjectDefault>
    <synchronousProcessThreshold>0.0</synchronousProcessThreshold>
    <type>Extract</type>
    <uniqueName>{unique_name}</uniqueName>
    <versionNumber>1.0</versionNumber>
    <xmlDeclarationRemoved>false</xmlDeclarationRemoved>
</OmniDataTransform>
"""


def ip_element_extract(step_name, seq, bundle, input_map):
    params = [
        {"inputParam": key, "element": key}
        for key in input_map.keys()
    ]
    prop = {
        "sendOnlyAdditionalInput": False,
        "dataRaptor Input Parameters": params,
        "returnOnlyAdditionalOutput": False,
        "elementValueMap": {},
        "failOnStepError": True,
        "isActive": True,
        "chainOnStep": False,
        "bundle": bundle,
    }
    return f"""    <omniProcessElements>
        <isActive>true</isActive>
        <isOmniScriptEmbeddable>false</isOmniScriptEmbeddable>
        <level>0.0</level>
        <name>{step_name}</name>
        <omniProcessVersionNumber>0.0</omniProcessVersionNumber>
        <propertySetConfig>{esc_json(prop)}</propertySetConfig>
        <sequenceNumber>{seq}</sequenceNumber>
        <type>DataRaptor Extract Action</type>
    </omniProcessElements>"""


def ip_element_response(seq, send_path):
    prop = {
        "sendJSONPath": send_path,
        "isActive": True,
        "returnFullDataJSON": False,
        "returnOnlyAdditionalOutput": False,
    }
    return f"""    <omniProcessElements>
        <isActive>true</isActive>
        <isOmniScriptEmbeddable>false</isOmniScriptEmbeddable>
        <level>0.0</level>
        <name>Response</name>
        <omniProcessVersionNumber>0.0</omniProcessVersionNumber>
        <propertySetConfig>{esc_json(prop)}</propertySetConfig>
        <sequenceNumber>{seq}</sequenceNumber>
        <type>Response Action</type>
    </omniProcessElements>"""


def build_ip(blueprint):
    raw_name = blueprint["Name"]
    parts = raw_name.split("_", 1)
    ip_type = parts[0]
    sub_type = parts[1] if len(parts) > 1 else raw_name
    unique_name = f"{raw_name}_English_1"
    elements = []
    seq = 1.0
    last_step = None
    preview = {}

    for element in blueprint["PropertySet"]["elements"]:
        if element["type"] == "DataRaptorExtractAction":
            bundle = dr_bundle_name(element["properties"]["dataRaptorBundleName"])
            input_map = element["properties"]["inputMap"]
            preview.update({k.replace("%", ""): "" for k in input_map.values()})
            step_name = element["name"]
            elements.append(ip_element_extract(step_name, seq, bundle, input_map))
            last_step = step_name
            seq += 1.0

    elements.append(ip_element_response(seq, last_step or "Response"))
    elements_xml = "\n".join(elements)
    preview_json = esc_json(preview)

    return f"""<?xml version="1.0" encoding="UTF-8"?>
<OmniIntegrationProcedure xmlns="http://soap.sforce.com/2006/04/metadata">
    <customJavaScript>{preview_json}</customJavaScript>
    <elementTypeComponentMapping>{{"ElementTypeToHTMLTemplateList":[]}}</elementTypeComponentMapping>
    <isActive>true</isActive>
    <isIntegProcdSignatureAvl>false</isIntegProcdSignatureAvl>
    <isIntegrationProcedure>true</isIntegrationProcedure>
    <isManagedUsingStdDesigner>true</isManagedUsingStdDesigner>
    <isMetadataCacheDisabled>false</isMetadataCacheDisabled>
    <isOmniScriptEmbeddable>false</isOmniScriptEmbeddable>
    <isTestProcedure>false</isTestProcedure>
    <isWebCompEnabled>false</isWebCompEnabled>
    <language>English</language>
    <name>{sub_type}</name>
{elements_xml}
    <omniProcessKey>{raw_name}</omniProcessKey>
    <omniProcessType>Integration Procedure</omniProcessType>
    <propertySetConfig>{{"description":"{blueprint.get("Description", "")}"}}</propertySetConfig>
    <subType>{sub_type}</subType>
    <type>{ip_type}</type>
    <uniqueName>{unique_name}</uniqueName>
    <versionNumber>1.0</versionNumber>
</OmniIntegrationProcedure>
"""


def build_flexcard(blueprint):
    raw_name = blueprint["Name"]
    card_name = raw_name.replace("FC_", "") if raw_name.startswith("FC_") else raw_name
    ds = blueprint["PropertySet"]["datasource"]
    ip_method = ds["value"]
    input_map = ds.get("inputMap", {})
    data_path = blueprint["PropertySet"].get("cardLayout", {}).get("dataPath", "")

    data_source = {
        "dataSource": {
            "type": "IntegrationProcedures",
            "value": {
                "ipMethod": ip_method,
                "vlocityAsync": False,
                "inputMap": input_map,
                "resultVar": data_path,
            },
            "orderBy": {"name": "", "isReverse": ""},
            "contextVariables": [
                {"name": key.strip("{}"), "val": "", "id": idx + 1}
                for idx, key in enumerate(input_map.values())
            ],
        }
    }

    children = []
    key_idx = 1
    for field in blueprint["PropertySet"].get("fields", []):
        label = field.get("label", "")
        value = field.get("value", "")
        token = re.findall(r"\{([^}]+)\}", value)
        field_name = token[0] if token else label.replace(" ", "")
        if not field_name:
            continue
        children.append(
            {
                "name": label or field_name,
                "element": "outputField",
                "size": {"isResponsive": False, "default": "6"},
                "property": {
                    "placeholder": "output",
                    "record": "{record}",
                    "fieldName": field_name,
                    "label": label or field_name,
                    "card": "{card}",
                    "type": field.get("type", "text"),
                },
                "type": "element",
                "styleObject": {"sizeClass": "slds-size_6-of-12 "},
                "elementLabel": label or field_name,
                "key": f"fld{key_idx}",
            }
        )
        key_idx += 1

    property_set = {
        "states": [
            {
                "fields": [],
                "conditions": {"id": "state-condition-object", "isParent": True, "group": []},
                "definedActions": {"actions": []},
                "name": "Active",
                "components": {
                    "layer-0": {
                        "children": [
                            {
                                "name": "Summary",
                                "element": "block",
                                "size": {"isResponsive": False, "default": "12"},
                                "property": {
                                    "label": "Summary",
                                    "collapsible": False,
                                    "record": "{record}",
                                    "card": "{card}",
                                },
                                "type": "block",
                                "styleObject": {"sizeClass": "slds-size_12-of-12 "},
                                "children": children,
                            }
                        ]
                    }
                },
                "childCards": [],
                "actions": [],
            }
        ],
        "title": card_name,
        "enableLwc": True,
        "isFlex": True,
        "theme": "slds",
        "selectableMode": "Multi",
        "isRepeatable": blueprint["PropertySet"].get("cardLayout", {}).get("type") == "repeat",
    }

    card_type = "Child" if property_set["isRepeatable"] else "Parent"
    unique_name = f"{card_name}_Admin_1"

    return f"""<?xml version="1.0" encoding="UTF-8"?>
<OmniUiCard xmlns="http://soap.sforce.com/2006/04/metadata">
    <authorName>Admin</authorName>
    <dataSourceConfig>{esc_json(data_source)}</dataSourceConfig>
    <description>{blueprint.get("Description", card_name)}</description>
    <isActive>true</isActive>
    <isManagedUsingStdDesigner>true</isManagedUsingStdDesigner>
    <name>{card_name}</name>
    <omniUiCardType>{card_type}</omniUiCardType>
    <propertySetConfig>{esc_json(property_set)}</propertySetConfig>
    <stylingConfiguration>{{}}</stylingConfiguration>
    <versionNumber>1</versionNumber>
</OmniUiCard>
"""


def write_outputs():
    OUT_DR.mkdir(parents=True, exist_ok=True)
    OUT_IP.mkdir(parents=True, exist_ok=True)
    OUT_FC.mkdir(parents=True, exist_ok=True)

    for path in SRC_DR.glob("*.json"):
        blueprint = json.loads(path.read_text(encoding="utf-8"))
        if blueprint.get("Type") != "Extract":
            continue
        name = dr_bundle_name(blueprint["Name"])
        out = OUT_DR / f"{name}_1.rpt-meta.xml"
        out.write_text(build_extract_dr(blueprint), encoding="utf-8")
        print(f"DR  -> {out.name}")

    for path in SRC_IP.glob("*.json"):
        blueprint = json.loads(path.read_text(encoding="utf-8"))
        out = OUT_IP / f"{blueprint['Name']}_English_1.oip-meta.xml"
        out.write_text(build_ip(blueprint), encoding="utf-8")
        print(f"IP  -> {out.name}")

    for path in SRC_FC.glob("*.json"):
        blueprint = json.loads(path.read_text(encoding="utf-8"))
        card_name = blueprint["Name"].replace("FC_", "")
        out = OUT_FC / f"{card_name}_Admin_1.ouc-meta.xml"
        out.write_text(build_flexcard(blueprint), encoding="utf-8")
        print(f"FC  -> {out.name}")


if __name__ == "__main__":
    write_outputs()
