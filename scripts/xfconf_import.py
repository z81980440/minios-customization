#!/usr/bin/env python3
"""Import an xfconf per-channel XML file into the running xfconf daemon.

xfconf-query has no native "import XML" switch, and copying the XML file
directly does not update the live daemon. This helper walks an XML file and
replays every property through xfconf-query, resetting the channel first so
the result matches the saved file exactly.

Only XFCE settings are touched. No credentials or user data are read or copied.
"""

from __future__ import annotations

import argparse
import shlex
import subprocess
import sys
import xml.etree.ElementTree as ET


def command_for_property(channel: str, path: str, prop: ET.Element) -> list[str] | None:
    ptype = prop.attrib.get("type")
    values = prop.findall("value")

    if ptype == "array":
        if not values:
            return None
        cmd = ["xfconf-query", "-c", channel, "-p", path, "-n", "-a"]
        for value in values:
            value_type = value.attrib.get("type", "string")
            value_text = value.attrib.get("value", value.text or "")
            cmd += ["-t", value_type, "-s", value_text]
        return cmd

    if ptype == "empty":
        return None

    if "value" in prop.attrib:
        return [
            "xfconf-query",
            "-c",
            channel,
            "-p",
            path,
            "-n",
            "-t",
            ptype or "string",
            "-s",
            prop.attrib["value"],
        ]

    return None


def run(cmd: list[str], dry_run: bool) -> None:
    if dry_run:
        print("+", " ".join(shlex.quote(part) for part in cmd))
        return
    subprocess.run(cmd, check=True)


def import_xml(xml_path: str, dry_run: bool = False) -> int:
    tree = ET.parse(xml_path)
    root = tree.getroot()
    channel = root.attrib.get("name")
    if not channel:
        print(f"error: {xml_path}: missing channel name", file=sys.stderr)
        return 1

    # Reset the channel so removed properties do not linger from earlier runs.
    run(["xfconf-query", "-c", channel, "-p", "/", "-r", "-R"], dry_run)

    def walk(node: ET.Element, parent: str) -> None:
        for prop in node.findall("property"):
            name = prop.attrib.get("name")
            if not name:
                continue
            path = f"{parent.rstrip('/')}/{name}"
            cmd = command_for_property(channel, path, prop)
            if cmd is not None:
                run(cmd, dry_run)
            # "empty" properties and arrays can also have child properties.
            if prop.attrib.get("type") == "empty" or prop.attrib.get("type") == "array" or prop.findall("property"):
                if prop.findall("property"):
                    walk(prop, path)

    walk(root, "")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xml", help="xfconf per-channel XML file to import")
    parser.add_argument("--dry-run", action="store_true", help="print xfconf-query commands without running them")
    args = parser.parse_args()
    return import_xml(args.xml, args.dry_run)


if __name__ == "__main__":
    raise SystemExit(main())
