#!/usr/bin/env python3 -I
"""Builds Glide's vendor-name lookup tables.

Usage: scripts/build-vendor-lists.py <usb.ids> <company_identifiers.yaml>

Inputs (download fresh copies; never commit them):
  usb.ids                  http://www.linux-usb.org/usb.ids  (used under BSD-3-Clause, see THIRD_PARTY_NOTICES.md)
  company_identifiers.yaml https://bitbucket.org/bluetooth-SIG/public/raw/main/assigned_numbers/company_identifiers/company_identifiers.yaml

Outputs only vendor ID -> name pairs, nothing else from the source files.
"""
import json, re, sys, pathlib

out_dir = pathlib.Path(__file__).resolve().parent.parent / "Packages/GlideKit/Sources/DeviceDatabase/Resources/vendors"

def usb_vendors(path):
    vendors, version = {}, None
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("# Version:"):
            version = line.split(":", 1)[1].strip()
        if line.startswith("# List of known device classes"):
            break  # vendor section ends here
        m = re.match(r"^([0-9a-f]{4})  (.+)$", line.rstrip("\n"))
        if m:
            vendors[m.group(1)] = m.group(2).strip()
    return vendors, version

def bluetooth_companies(path):
    companies, value = {}, None
    for line in open(path, encoding="utf-8"):
        m = re.match(r"^\s*- value: 0x([0-9A-Fa-f]{4})", line)
        if m:
            value = m.group(1).lower()
            continue
        m = re.match(r"^\s*name: '(.*)'\s*$", line) or re.match(r'^\s*name: "(.*)"\s*$', line)
        if m and value:
            companies[value] = m.group(1).replace("''", "'")
            value = None
    return companies

usb, usb_version = usb_vendors(sys.argv[1])
bt = bluetooth_companies(sys.argv[2])
assert usb.get("046d", "").startswith("Logitech"), "usb.ids parse failed"
assert len(bt) > 1000, "Bluetooth list parse failed"
(out_dir / "usb-vendors.json").write_text(json.dumps(
    {"source": f"USB ID Repository (linux-usb.org), version {usb_version}, BSD-3-Clause option", "vendors": usb},
    ensure_ascii=False, sort_keys=True, indent=0) + "\n")
(out_dir / "bluetooth-companies.json").write_text(json.dumps(
    {"source": "Bluetooth SIG Assigned Numbers, company_identifiers.yaml", "companies": bt},
    ensure_ascii=False, sort_keys=True, indent=0) + "\n")
print(f"usb vendors: {len(usb)} (version {usb_version}); bluetooth companies: {len(bt)}")
