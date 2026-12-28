#!/usr/bin/env python3
"""Does this Ansible bring the collections the playbooks need?

The lab does not download collections from Ansible Galaxy. They come inside the
"ansible" package pinned in ansible/requirements.txt. This reads the list in
ansible/requirements.yml and checks, for each collection, that the package brought
it and that its version is one the list accepts.

Run it with the Python that has Ansible installed:

    python3 tools/controller-collections.py ansible/requirements.yml

tools/controller-setup.sh runs it inside GW01, and the CI runs it too.
"""
import json
import re
import sys
from importlib import metadata
from pathlib import Path

import yaml

COMPARE = {
    ">=": lambda have, want: have >= want,
    "<=": lambda have, want: have <= want,
    "==": lambda have, want: have == want,
    "!=": lambda have, want: have != want,
    ">": lambda have, want: have > want,
    "<": lambda have, want: have < want,
}


def number(version):
    """'3.6.1' -> (3, 6, 1), so versions compare as numbers and not as text."""
    return tuple(int(part) for part in re.match(r"\d+(?:\.\d+)*", version.strip()).group().split("."))


def accepts(spec, version):
    """True when a requirements.yml version, such as '>=3.0.0,<4.0.0', accepts a version."""
    for part in str(spec or "*").split(","):
        part = part.strip()
        if part in ("", "*"):
            continue
        operator = next((op for op in COMPARE if part.startswith(op)), None)
        wanted = part[len(operator):] if operator else part
        if not COMPARE[operator or "=="](number(version), number(wanted)):
            return False
    return True


def main(requirements):
    try:
        package = metadata.distribution("ansible")
    except metadata.PackageNotFoundError:
        print('The "ansible" package is not installed in this Python. '
              "Install it with: pip install -r ansible/requirements.txt", file=sys.stderr)
        return 1
    bundled = Path(package.locate_file("ansible_collections"))

    with open(requirements, encoding="utf-8") as handle:
        wanted = yaml.safe_load(handle)["collections"]

    failures = []
    for entry in wanted:
        name, spec = entry["name"], entry.get("version", "*")
        manifest = bundled.joinpath(*name.split("."), "MANIFEST.json")
        if not manifest.is_file():
            failures.append(f"{name}: not in the ansible {package.version} package")
            continue
        version = json.loads(manifest.read_text(encoding="utf-8"))["collection_info"]["version"]
        if accepts(spec, version):
            print(f"{name} {version}")
        else:
            failures.append(f"{name}: the ansible {package.version} package brings {version}, "
                            f"and {requirements} asks for {spec}")

    for line in failures:
        print(line, file=sys.stderr)
    if failures:
        print("Pin a release of the ansible package that brings them in ansible/requirements.txt.",
              file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "ansible/requirements.yml"))
