#!/usr/bin/env python3
"""Summarise `govulncheck -format json` output as Markdown and apply the gate.

usage: govulncheck_report.py govulncheck.json [--no-gate]

Writes the summary to $GITHUB_STEP_SUMMARY (and to stdout).
Gate (exit 1): vulnerabilities REACHABLE from the code (a called function is
in the trace) that already have a fixed version. Reachable vulns without a fix
and vulns in imported-but-not-called code are only reported.
"""
import argparse
import json
import os
import sys


def cell(value):
    return str(value or "—").replace("|", "\\|").replace("\n", " ")


def emit(lines):
    text = "\n".join(lines) + "\n"
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(text)


def messages(text):
    """govulncheck emits a stream of JSON objects, not a JSON array."""
    decoder, pos = json.JSONDecoder(), 0
    while True:
        while pos < len(text) and text[pos].isspace():
            pos += 1
        if pos >= len(text):
            return
        obj, pos = decoder.raw_decode(text, pos)
        yield obj


def main():
    p = argparse.ArgumentParser()
    p.add_argument("report")
    p.add_argument("--no-gate", action="store_true")
    a = p.parse_args()
    gate = not a.no_gate

    out = ["## 🧬 govulncheck — vulnerabilidades no código Go", ""]
    if not os.path.exists(a.report) or os.path.getsize(a.report) == 0:
        out.append("❌ Relatório não encontrado ou vazio: o govulncheck falhou (veja o log).")
        emit(out)
        return 1

    with open(a.report, encoding="utf-8") as f:
        text = f.read()

    summaries, vulns = {}, {}
    for msg in messages(text):
        if "osv" in msg:
            osv = msg["osv"]
            summaries[osv["id"]] = osv.get("summary") or (osv.get("details") or "")[:120]
        elif "finding" in msg:
            fnd = msg["finding"]
            trace = fnd.get("trace") or [{}]
            v = vulns.setdefault(fnd["osv"], {
                "module": trace[0].get("module"), "version": trace[0].get("version"),
                "fixed": fnd.get("fixed_version"), "reachable": False, "symbol": None})
            if trace[0].get("function"):
                v["reachable"] = True
                recv = trace[0].get("receiver")
                v["symbol"] = f"{trace[0].get('package')}.{recv + '.' if recv else ''}{trace[0]['function']}"

    reachable = {k: v for k, v in vulns.items() if v["reachable"]}
    blocking = {k: v for k, v in reachable.items() if v["fixed"]}
    out += ["| Situação | Quantidade |", "|:---|---:|",
            f"| 🔴 Alcançáveis com correção (bloqueiam) | {len(blocking)} |",
            f"| 🟠 Alcançáveis sem correção publicada | {len(reachable) - len(blocking)} |",
            f"| ⚪ Em dependências, mas não chamadas pelo código | {len(vulns) - len(reachable)} |", ""]

    if vulns:
        out += ["<details><summary>📄 Ver vulnerabilidades</summary>", "",
                "| ID | Módulo | Versão | Corrigida em | Alcançável | Resumo |",
                "|:---|:---|:---|:---|:---:|:---|"]
        order = sorted(vulns.items(), key=lambda kv: (not kv[1]["reachable"], not kv[1]["fixed"], kv[0]))
        for vid, v in order:
            reach = f"✅ `{cell(v['symbol'])}`" if v["reachable"] else "—"
            out.append(f"| [{vid}](https://pkg.go.dev/vuln/{vid}) | `{cell(v['module'])}` | "
                       f"{cell(v['version'])} | {cell(v['fixed'])} | {reach} | {cell(summaries.get(vid))} |")
        out += ["", "</details>", ""]

    if blocking and gate:
        out.append(f"❌ **Pipeline bloqueada**: {len(blocking)} vulnerabilidade(s) alcançável(is) "
                   "com correção disponível. Atualize os módulos (`go get <módulo>@<versão> && go mod tidy`).")
    elif blocking:
        out.append(f"⚠️ {len(blocking)} vulnerabilidade(s) alcançável(is) com correção, mas o gate está desligado.")
    else:
        out.append("✅ Nenhuma vulnerabilidade alcançável com correção disponível.")
    emit(out)
    return 1 if blocking and gate else 0


if __name__ == "__main__":
    sys.exit(main())
