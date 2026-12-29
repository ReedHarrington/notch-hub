#!/usr/bin/env python3
"""Makes "Resources/Notch Health.plist", the shortcut an iPhone runs to send a few Health numbers to the Mac.

It is a pattern: the app puts in the Mac's address and a secret key, and has it signed. The shortcut only reads Health
data, and sends it only to that Mac."""
import pathlib, plistlib, uuid

actions = []

def add(name, **values):
    values["UUID"] = str(uuid.uuid5(uuid.NAMESPACE_URL, f"notch-health-{len(actions)}")).upper()
    actions.append({"WFWorkflowActionIdentifier": "is.workflow.actions." + name, "WFWorkflowActionParameters": values})
    return values["UUID"]

def output(of, name): return {"Type": "ActionOutput", "OutputUUID": of, "OutputName": name}
def attached(value): return {"Value": value, "WFSerializationType": "WFTextTokenAttachment"}

def text(*parts):
    """Text with results of other steps in it. Places are counted in UTF-16, as Shortcuts does."""
    words, places = "", {}
    for part in parts:
        if isinstance(part, dict):
            places[f"{{{len(words)}, 1}}"] = part
            words += "\ufffc"
        else: words += part
    return {"Value": {"string": words, "attachmentsByRange": places}, "WFSerializationType": "WFTextTokenString"}

def samples(kind, latest=False, by_day=True, back=90):
    """The values of a kind of Health data, and their days. It looks back far, since Shortcuts stops with a message when it finds nothing."""
    rows = [
        {"Bounded": True, "Operator": 4, "Property": "Type", "Removable": False,
         "Values": {"Enumeration": {"Value": kind, "WFSerializationType": "WFStringSubstitutableState"}}},
        {"Bounded": True, "Operator": 1001, "Property": "Start Date", "Removable": False, "Values": {"Number": str(back), "Unit": 16}},
    ]
    values = {"WFContentItemFilter": {"WFSerializationType": "WFContentPredicateTableTemplate", "Value": {
        "WFActionParameterFilterPrefix": 1, "WFContentPredicateBoundedDate": False, "WFActionParameterFilterTemplates": rows}}}
    if latest: values |= {"WFContentItemSortProperty": "Start Date", "WFContentItemSortOrder": "Latest First", "WFContentItemLimitEnabled": True, "WFContentItemLimitNumber": 1}
    # Health then adds up the day itself, and counts steps seen by both iPhone and Watch once.
    elif by_day: values["WFHKSampleFilteringGroupBy"] = "Day"
    found = attached(output(add("filter.health.quantity", **values), "Health Samples"))
    def part(name): return output(add("properties.health.quantity", WFContentItemPropertyName=name, WFInput=found), name)
    return part("Start Date") | day_form, part("Value")

def form(form): return {"Aggrandizements": [{"Type": "WFDateFormatVariableAggrandizement", "WFDateFormatStyle": "Custom", "WFDateFormat": form}]}
day_form = form("yyyy-MM-dd")
now = {"Type": "CurrentDate"} | form("yyyy-MM-dd HH:mm")

def words(**values):
    """A dictionary of texts."""
    rows = [{"WFItemType": 0, "WFKey": text(name), "WFValue": text(value) if isinstance(value, str) else value} for name, value in values.items()]
    return {"Value": {"WFDictionaryFieldValueItems": rows}, "WFSerializationType": "WFDictionaryFieldValue"}

def send(kind, found):
    days, values = found
    # The app puts its own address and secret key in these two places.
    add("downloadurl", WFURL="http://NOTCH_HOST:8733/health", WFHTTPMethod="POST", ShowHeaders=True,
        WFHTTPHeaders=words(**{"X-Notch-Key": "NOTCH_KEY"}), WFHTTPBodyType="JSON",
        WFJSONValues=words(kind=kind, now=text(now), days=text(days), values=text(values)))

def condition(mode, **values):
    actions.append({"WFWorkflowActionIdentifier": "is.workflow.actions.conditional", "WFWorkflowActionParameters": {
        "GroupingIdentifier": str(uuid.uuid5(uuid.NAMESPACE_URL, "notch-health-home")).upper(), "WFControlFlowMode": mode, **values}})

# Only on the Mac's network, by the start of the address. Wi-Fi names do not help: a repeater often has another name on the same network.
address = output(add("getipaddress", WFIPAddressSourceOption="Local", WFIPAddressTypeOption="IPv4"), "Current IP Address")
starts_with = 8
condition(0, WFConditions={"WFSerializationType": "WFContentPredicateTableTemplate", "Value": {"WFActionParameterFilterPrefix": 1, "WFActionParameterFilterTemplates": [
    {"WFCondition": starts_with, "WFInput": {"Type": "Variable", "Variable": attached(address)}, "WFConditionalActionString": "NOTCH_NETWORK"}]}})

# The iPhone's own battery needs no Health data, so it also comes while the iPhone is locked.
send("battery", ({"Type": "CurrentDate"} | day_form, output(add("getbatterylevel"), "Battery Level")))
# One by one, the surest first: whatever stops the shortcut, the ones before have arrived.
send("steps", samples("Steps"))
send("move", samples("Active Calories"))
send("heart", samples("Heart Rate", latest=True))
send("exercise", samples("Exercise Minutes"))
send("stand", samples("Stand Hours", by_day=False, back=30))
condition(2)

shortcut = {
    "WFWorkflowActions": actions, "WFWorkflowClientVersion": "2605.0.5", "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
    "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4282601983, "WFWorkflowIconGlyphNumber": 59412},
    "WFWorkflowImportQuestions": [], "WFWorkflowTypes": [], "WFWorkflowInputContentItemClasses": [], "WFWorkflowOutputContentItemClasses": [],
    "WFWorkflowHasShortcutInputVariables": False, "WFWorkflowHasOutputFallback": False,
}
target = pathlib.Path(__file__).resolve().parent.parent / "Resources/Notch Health.plist"
target.write_bytes(plistlib.dumps(shortcut))
print("Made", target)
