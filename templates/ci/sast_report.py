#!/usr/bin/env python3
"""Summarise a SAST JSON report (Bandit or gosec) as Markdown and apply the gate.

usage: sast_report.py REPORT.json --tool bandit|gosec
                      [--fail-on HIGH] [--min-confidence MEDIUM] [--no-gate]

Writes the summary to $GITHUB_STEP_SUMMARY (and to stdout).
Gate (exit 1): findings with severity >= --fail-on AND confidence >= --min-confidence.
"""
import argparse
import json
import os
import sys

LEVELS = ["LOW", "MEDIUM", "HIGH"]
ICON = {"HIGH": "🔴", "MEDIUM": "🟡", "LOW": "🔵"}
TOOL_NAME = {"bandit": "Bandit", "gosec": "gosec"}


def cell(value):
    return str(value or "—").replace("|", "\\|").replace("\n", " ")


def emit(lines):
    text = "\n".join(lines) + "\n"
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(text)


def rank(level):
    level = (level or "LOW").upper()
    return LEVELS.index(level) if level in LEVELS else 0


def parse_bandit(data):
    findings = [{
        "severity": (r.get("issue_severity") or "LOW").upper(),
        "confidence": (r.get("issue_confidence") or "LOW").upper(),
        "rule": f"{r.get('test_id')} {r.get('test_name')}",
        "url": r.get("more_info"),
        "cwe": (r.get("issue_cwe") or {}).get("id"),
        "file": r.get("filename"),
        "line": r.get("line_number"),
        "text": r.get("issue_text"),
    } for r in data.get("results") or []]
    loc = (data.get("metrics") or {}).get("_totals", {}).get("loc", 0)
    return findings, loc, len(data.get("errors") or [])


def parse_gosec(data):
    workspace = os.environ.get("GITHUB_WORKSPACE", "")
    findings = []
    for r in data.get("Issues") or []:
        path = r.get("file") or ""
        if workspace and path.startswith(workspace):
            path = os.path.relpath(path, workspace)
        cwe = r.get("cwe") or {}
        findings.append({
            "severity": (r.get("severity") or "LOW").upper(),
            "confidence": (r.get("confidence") or "LOW").upper(),
            "rule": r.get("rule_id"),
            "url": cwe.get("url"),
            "cwe": cwe.get("id"),
            "file": path,
            "line": r.get("line"),
            "text": r.get("details"),
        })
    loc = (data.get("Stats") or {}).get("lines", 0)
    return findings, loc, len(data.get("Golang errors") or {})


def main():
    p = argparse.ArgumentParser()
    p.add_argument("report")
    p.add_argument("--tool", choices=TOOL_NAME, required=True)
    p.add_argument("--fail-on", default="HIGH")
    p.add_argument("--min-confidence", default="MEDIUM")
    p.add_argument("--no-gate", action="store_true")
    a = p.parse_args()
    gate = not a.no_gate
    fail_on, min_conf = a.fail_on.upper(), a.min_confidence.upper()

    out = [f"## 🔐 SAST — {TOOL_NAME[a.tool]}", ""]
    if not os.path.exists(a.report):
        out.append("❌ Relatório não encontrado: o scan não rodou.")
        emit(out)
        return 1 if gate else 0

    with open(a.report, encoding="utf-8") as f:
        data = json.load(f)
    findings, loc, errors = (parse_bandit if a.tool == "bandit" else parse_gosec)(data)

    out += [f"📁 {loc} linhas de código analisadas · **{len(findings)} achado(s)**", "",
            "| Severidade | Ocorrências |", "|:---|---:|"]
    for lvl in reversed(LEVELS):
        out.append(f"| {ICON[lvl]} {lvl} | {sum(1 for x in findings if x['severity'] == lvl)} |")
    out.append("")

    if findings:
        out += ["<details><summary>📄 Ver achados</summary>", "",
                "| Severidade | Confiança | Regra | CWE | Arquivo | Descrição |",
                "|:---:|:---:|:---|:---|:---|:---|"]
        for x in sorted(findings, key=lambda x: (-rank(x["severity"]), -rank(x["confidence"]))):
            rule = cell(x["rule"])
            if x["url"]:
                rule = f"[{rule}]({x['url']})"
            cwe = f"CWE-{x['cwe']}" if x["cwe"] else "—"
            out.append(f"| {ICON.get(x['severity'], '⚪')} {x['severity']} | {x['confidence']} | "
                       f"{rule} | {cwe} | `{cell(x['file'])}:{x['line']}` | {cell(x['text'])} |")
        out += ["", "</details>", ""]

    if errors:
        out += [f"⚠️ {errors} arquivo(s)/pacote(s) não puderam ser analisados.", ""]

    blocking = [x for x in findings
                if rank(x["severity"]) >= rank(fail_on) and rank(x["confidence"]) >= rank(min_conf)]
    criteria = f"severidade ≥ {fail_on} e confiança ≥ {min_conf}"
    if blocking and gate:
        out.append(f"❌ **Pipeline bloqueada**: {len(blocking)} achado(s) com {criteria}.")
    elif blocking:
        out.append(f"⚠️ {len(blocking)} achado(s) com {criteria}, mas o gate está desligado.")
    else:
        out.append(f"✅ Nenhum achado com {criteria}.")
    emit(out)
    return 1 if blocking and gate else 0


if __name__ == "__main__":
    sys.exit(main())
