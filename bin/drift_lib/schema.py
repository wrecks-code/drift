"""The JSON Schemas in schemas/ (part.json, widget.json, deps.json), checked without a
library: the part of JSON Schema they use. type, enum, const, required, properties,
additionalProperties, propertyNames, minProperties, maxProperties, items, minItems, uniqueItems,
minLength, pattern, minimum, $ref to "#/$defs/<name>". Other keywords ("title", "description",
"$schema", ...) say nothing."""
import json
import re

from .paths import REPO

SCHEMAS = REPO / "schemas"

TYPES = {
    "string": lambda v: isinstance(v, str),
    "boolean": lambda v: isinstance(v, bool),
    "integer": lambda v: isinstance(v, int) and not isinstance(v, bool),
    "number": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "object": lambda v: isinstance(v, dict),
    "array": lambda v: isinstance(v, list),
    "null": lambda v: v is None,
}


def load(name):
    """schemas/<name>.schema.json, read."""
    return json.loads((SCHEMAS / f"{name}.schema.json").read_text())


def problems(value, schema, root=None, at=""):
    """What in `value` breaks `schema`: ["<where>: <what>"], [] when nothing does. `where` is a
    path like `shortcuts[1]`."""
    root = schema if root is None else root
    where = at or "the file"
    if "$ref" in schema:
        name = schema["$ref"].removeprefix("#/$defs/")
        return problems(value, root["$defs"][name], root, at)
    want = schema.get("type")
    if want is not None:
        kinds = want if isinstance(want, list) else [want]
        if not any(TYPES[k](value) for k in kinds):
            return [f"{where}: should be {' or '.join(kinds)}, is {json.dumps(value)[:60]}"]
    out = []
    if "enum" in schema and value not in schema["enum"]:
        out.append(f"{where}: one of {', '.join(json.dumps(v) for v in schema['enum'])}, not {json.dumps(value)}")
    if "const" in schema and value != schema["const"]:
        out.append(f"{where}: should be {json.dumps(schema['const'])}")
    if isinstance(value, str):
        if len(value) < schema.get("minLength", 0):
            out.append(f"{where}: empty")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            out.append(f"{where}: {json.dumps(value)} does not match {schema['pattern']}")
    if TYPES["number"](value) and "minimum" in schema and value < schema["minimum"]:
        out.append(f"{where}: at least {schema['minimum']}")
    if isinstance(value, list):
        if len(value) < schema.get("minItems", 0):
            out.append(f"{where}: at least {schema['minItems']} entries")
        if schema.get("uniqueItems") and len({json.dumps(v, sort_keys=True) for v in value}) != len(value):
            out.append(f"{where}: an entry twice")
        if "items" in schema:
            for i, v in enumerate(value):
                out += problems(v, schema["items"], root, f"{at}[{i}]")
    if isinstance(value, dict):
        if len(value) < schema.get("minProperties", 0):
            out.append(f"{where}: at least {schema['minProperties']} keys")
        if len(value) > schema.get("maxProperties", len(value)):
            out.append(f"{where}: at most {schema['maxProperties']} keys")
        for k in schema.get("required", []):
            if k not in value:
                out.append(f"{where}: no {k}")
        props = schema.get("properties", {})
        extra = schema.get("additionalProperties", True)
        for k, v in value.items():
            inner = f"{at}.{k}" if at else k
            if "propertyNames" in schema:
                out += [p.replace(f"{inner}:", f"{inner} (a key):", 1) for p in problems(k, schema["propertyNames"], root, inner)]
            if k in props:
                out += problems(v, props[k], root, inner)
            elif extra is False:
                out.append(f"{inner}: unknown key")
            elif isinstance(extra, dict):
                out += problems(v, extra, root, inner)
    return out
