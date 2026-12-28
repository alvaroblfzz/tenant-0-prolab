#!/usr/bin/env python3
"""Do the collections of the pinned Ansible know everything the playbooks ask of them?

The lab runs with the collections that come inside the "ansible" package pinned in
ansible/requirements.txt, not with the newest ones. A playbook that uses a module or
an option newer than that release would pass every other check and fail inside the
VMs, hours into a build. This reads every playbook, role and task file and checks
each collection module, each of its options and each collection lookup against the
documentation of the installed collections.

Needs the same Ansible as GW01:  pip install -r ansible/requirements.txt
Run from the repository root:    python3 tools/tests/test-collections.py
"""
import json
import os
import re
import shutil
import subprocess
import sys

import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
FQCN = re.compile(r"^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*$")
LOOKUP = re.compile(r"""\b(?:lookup|query|q)\(\s*['"]([a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*)['"]""")
BUILTIN = ("ansible.builtin.", "ansible.legacy.")


class Loader(yaml.SafeLoader):
    """Reads Ansible YAML: tags such as !vault or !unsafe are taken as plain values."""


def plain(loader, _suffix, node):
    if isinstance(node, yaml.ScalarNode):
        return loader.construct_scalar(node)
    if isinstance(node, yaml.SequenceNode):
        return loader.construct_sequence(node)
    return loader.construct_mapping(node)


Loader.add_multi_constructor("!", plain)

calls = {}       # module -> [(file, task name, arguments)]
defaults = {}    # module_defaults target -> [(file, arguments)]
lookups = {}     # lookup -> file


def walk(node, path):
    if isinstance(node, list):
        for item in node:
            walk(item, path)
    elif isinstance(node, dict):
        for key, value in node.items():
            if isinstance(key, str) and FQCN.match(key) and not key.startswith(BUILTIN):
                calls.setdefault(key, []).append((path, node.get("name", "unnamed task"), value))
            if key == "module_defaults" and isinstance(value, dict):
                for target, arguments in value.items():
                    defaults.setdefault(target, []).append((path, arguments))
            walk(value, path)


files = []
for top in ("ansible", "packer"):
    for folder, _dirs, names in os.walk(os.path.join(ROOT, top)):
        files += [os.path.join(folder, name) for name in names if name.endswith((".yml", ".yaml", ".j2"))]
for path in sorted(files):
    rel = os.path.relpath(path, ROOT)
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    for name in LOOKUP.findall(text):
        if not name.startswith(BUILTIN):
            lookups.setdefault(name, rel)
    if not path.endswith(".j2"):
        for document in yaml.load_all(text, Loader=Loader):
            walk(document, rel)

ansible_doc = shutil.which("ansible-doc") or os.path.join(os.path.dirname(sys.executable), "ansible-doc")


def documentation(kind, names):
    """What the installed collections document for these plugins: {name: doc or None}."""
    if not names:
        return {}
    env = dict(os.environ, ANSIBLE_DEPRECATION_WARNINGS="False", PYTHONWARNINGS="ignore")
    found = {}
    for name in sorted(names):      # one at a time: a missing plugin must not hide the rest
        out = subprocess.run([ansible_doc, "-j", "-t", kind, name], capture_output=True, text=True, env=env)
        try:
            found[name] = json.loads(out.stdout)[name]["doc"]
        except (ValueError, KeyError):
            found[name] = None
    return found


def names_of(options):
    """Option names and their aliases -> the option's description."""
    known = {}
    for name, spec in (options or {}).items():
        known[name] = spec
        for alias in spec.get("aliases") or []:
            known[alias] = spec
    return known


problems = []
tasks = options_checked = 0


def check(module, arguments, options, where, trail=""):
    global options_checked
    if not isinstance(arguments, dict):
        return      # free-form or no arguments: nothing to compare
    known = names_of(options)
    for key, value in arguments.items():
        options_checked += 1
        if key not in known:
            problems.append(f"{module}: no option '{trail}{key}'  ({where})")
        elif known[key].get("suboptions"):
            for item in value if isinstance(value, list) else [value]:
                check(module, item, known[key]["suboptions"], where, f"{trail}{key}.")


modules = documentation("module", set(calls) | {t for t in defaults if FQCN.match(t)})
for module, uses in sorted(calls.items()):
    if modules[module] is None:
        problems.append(f"{module}: no such module  ({uses[0][0]})")
        continue
    for path, name, arguments in uses:
        tasks += 1
        check(module, arguments, modules[module].get("options"), f"{path}: {name}")

for target, entries in sorted(defaults.items()):
    if target.startswith("group/"):
        # Defaults for a whole group reach every module of that collection the lab uses.
        collection = target.split("/", 1)[1].rsplit(".", 1)[0]
        members = [m for m in calls if m.startswith(collection + ".") and modules[m]]
        for path, arguments in entries:
            for key in arguments or {}:
                if not any(key in names_of(modules[m].get("options")) for m in members):
                    problems.append(f"{target}: '{key}' is an option of none of its modules  ({path})")
    elif FQCN.match(target) and not target.startswith(BUILTIN) and modules.get(target):
        for path, arguments in entries:
            check(target, arguments, modules[target].get("options"), f"{path}: module_defaults")

for lookup, doc in documentation("lookup", set(lookups)).items():
    if doc is None:
        problems.append(f"{lookup}: no such lookup  ({lookups[lookup]})")

by_collection = {}
for name in list(calls) + list(lookups):
    by_collection.setdefault(name.rsplit(".", 1)[0], set()).add(name)
version = subprocess.run([ansible_doc, "--version"], capture_output=True, text=True).stdout.splitlines()[0]
print(f"{version}: {len(files)} files, {tasks} tasks that call a collection module, "
      f"{options_checked} options, {len(lookups)} collection lookup(s)")
for collection, names in sorted(by_collection.items()):
    print(f"  {collection}: {len(names)} module(s) and lookup(s)")
if problems:
    print(f"\n{len(problems)} thing(s) the installed collections do not have:")
    for line in problems:
        print("  " + line)
    sys.exit(1)
print("  ok   every module, option and lookup exists in the installed collections")
