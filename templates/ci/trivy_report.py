#!/usr/bin/env python3
"""Summarise a Trivy JSON report as Markdown and apply the severity gate.

usage: trivy_report.py REPORT.json --title "SCA" [--fail-on CRITICAL,HIGH] [--no-gate]

Writes the summary to $GITHUB_STEP_SUMMARY (and to stdout).
Gate (exit 1): vulnerabilities WITH a fix available, and any exposed secret,
at a --fail-on severity. Unfixed CVEs and misconfigurations are only reported.
"""
import argparse
import json
import os
import sys

SEVS = ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"]
ICON = {"CRITICAL": "🔴", "HIGH": "🟠", "MEDIUM": "🟡", "LOW": "🔵", "UNKNOWN": "⚪"}


def cell(value):
    return str(value or "—").replace("|", "\\|").replace("\n", " ")


def emit(lines):
    text = "\n".join(lines) + "\n"
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(text)


def sev(item):
    s = (item.get("Severity") or "UNKNOWN").upper()
    return s if s in SEVS else "UNKNOWN"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("report")
    p.add_argument("--title", required=True)
    p.add_argument("--fail-on", default="CRITICAL")
    p.add_argument("--no-gate", action="store_true")
    a = p.parse_args()
    fail_on = {s.strip().upper() for s in a.fail_on.split(",") if s.strip()}
    gate = not a.no_gate

    out = [f"## 🛡️ {a.title} — Trivy", ""]
    if not os.path.exists(a.report):
        out.append("❌ Relatório não encontrado: o scan não rodou.")
        emit(out)
        return 1 if gate else 0

    with open(a.report, encoding="utf-8") as f:
        data = json.load(f)

    vulns, secrets, misconfs = [], [], []
    for r in data.get("Results") or []:
        target = r.get("Target", "")
        vulns += [(target, v) for v in r.get("Vulnerabilities") or []]
        secrets += [(target, s) for s in r.get("Secrets") or []]
        misconfs += [(target, m) for m in r.get("Misconfigurations") or []
                     if m.get("Status", "FAIL") == "FAIL"]

    def count(items):
        return {s: sum(1 for _, i in items if sev(i) == s) for s in SEVS}

    cv, cs, cm = count(vulns), count(secrets), count(misconfs)
    out += ["| Severidade | Vulnerabilidades | Secrets | Misconfig |",
            "|:---|---:|---:|---:|"]
    out += [f"| {ICON[s]} {s} | {cv[s]} | {cs[s]} | {cm[s]} |" for s in SEVS]
    out.append("")

    blocking_v = [(t, v) for t, v in vulns if sev(v) in fail_on and v.get("FixedVersion")]
    unfixed_v = [(t, v) for t, v in vulns if sev(v) in fail_on and not v.get("FixedVersion")]
    blocking_s = [(t, s) for t, s in secrets if sev(s) in fail_on]

    if blocking_v:
        out += ["<details><summary>📄 Vulnerabilidades com correção disponível "
                f"({', '.join(sorted(fail_on))})</summary>", "",
                "| Severidade | Pacote | Instalada | Corrigida | CVE | Alvo |",
                "|:---:|:---|:---|:---|:---|:---|"]
        for t, v in sorted(blocking_v, key=lambda x: SEVS.index(sev(x[1]))):
            vid = cell(v.get("VulnerabilityID"))
            url = v.get("PrimaryURL")
            out.append(f"| {ICON[sev(v)]} {sev(v)} | `{cell(v.get('PkgName'))}` | "
                       f"{cell(v.get('InstalledVersion'))} | {cell(v.get('FixedVersion'))} | "
                       f"{f'[{vid}]({url})' if url else vid} | `{cell(t)}` |")
        out += ["", "</details>", ""]

    if blocking_s:
        # Never print the "Match" field: it contains the secret itself.
        out += ["<details><summary>🔑 Secrets expostos no código</summary>", "",
                "| Severidade | Regra | Arquivo |", "|:---:|:---|:---|"]
        out += [f"| {ICON[sev(s)]} {sev(s)} | {cell(s.get('Title') or s.get('RuleID'))} | "
                f"`{cell(t)}:{s.get('StartLine', '?')}` |" for t, s in blocking_s]
        out += ["", "</details>", ""]

    if misconfs:
        out += ["<details><summary>⚙️ Misconfigurações (informativo)</summary>", "",
                "| Severidade | ID | Descrição | Arquivo |", "|:---:|:---|:---|:---|"]
        out += [f"| {ICON[sev(m)]} {sev(m)} | {cell(m.get('ID'))} | {cell(m.get('Title'))} | "
                f"`{cell(t)}` |" for t, m in misconfs]
        out += ["", "</details>", ""]

    if unfixed_v:
        out.append(f"ℹ️ {len(unfixed_v)} vulnerabilidade(s) {'/'.join(sorted(fail_on))} "
                   "ainda sem correção publicada: aparecem no relatório, mas não bloqueiam.")
        out.append("")

    failed = bool(blocking_v or blocking_s)
    if failed and gate:
        out.append(f"❌ **Pipeline bloqueada**: {len(blocking_v)} vulnerabilidade(s) com correção "
                   f"e {len(blocking_s)} secret(s) em {', '.join(sorted(fail_on))}.")
    elif failed:
        out.append("⚠️ Achados acima do limite, mas o gate está desligado (fail-on-vulnerabilities=false).")
    else:
        out.append(f"✅ Nenhum achado bloqueante em {', '.join(sorted(fail_on))}.")
    emit(out)
    return 1 if failed and gate else 0


if __name__ == "__main__":
    sys.exit(main())
