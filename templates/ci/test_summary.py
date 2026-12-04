#!/usr/bin/env python3
"""Write a Markdown summary of unit tests + coverage to $GITHUB_STEP_SUMMARY.

usage: test_summary.py --status passed|failed|none [--junit test-results.xml]
                       [--cobertura coverage.xml | --percent 73.4%]

--cobertura: Python (pytest-cov XML). --percent: Go (`go tool cover -func` total).
"""
import argparse
import os
import sys
import xml.etree.ElementTree as ET


def emit(lines):
    text = "\n".join(lines) + "\n"
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(text)


def junit(path):
    root = ET.parse(path).getroot()
    suites = [root] if root.tag == "testsuite" else root.findall("testsuite")
    tot = {"tests": 0, "failures": 0, "errors": 0, "skipped": 0, "time": 0.0}
    failed = []
    for s in suites:
        for k in ("tests", "failures", "errors", "skipped"):
            tot[k] += int(s.get(k) or 0)
        tot["time"] += float(s.get("time") or 0)
        for case in s.iter("testcase"):
            if case.find("failure") is not None or case.find("error") is not None:
                failed.append(f"{case.get('classname', '')}::{case.get('name', '')}")
    return tot, failed


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--status", required=True)
    p.add_argument("--junit")
    p.add_argument("--cobertura")
    p.add_argument("--percent")
    a = p.parse_args()

    out = ["## 🧪 Testes unitários", ""]
    if a.status == "none":
        out.append("⚠️ Nenhum teste encontrado no repositório. Adicione testes "
                   "(`tests/test_*.py` ou `*_test.go`) para cumprir o gate de qualidade.")
        emit(out)
        return 0

    if a.junit and os.path.exists(a.junit):
        tot, failed = junit(a.junit)
        passed = tot["tests"] - tot["failures"] - tot["errors"] - tot["skipped"]
        out += ["| ✅ Passaram | ❌ Falharam | 💥 Erros | ⏭️ Pulados | ⏱️ Tempo |",
                "|---:|---:|---:|---:|---:|",
                f"| {passed} | {tot['failures']} | {tot['errors']} | {tot['skipped']} | {tot['time']:.1f}s |",
                ""]
        if failed:
            out += ["<details><summary>Testes com falha</summary>", ""]
            out += [f"- `{name}`" for name in failed[:50]]
            out += ["", "</details>", ""]
    else:
        out += ["⚠️ Relatório JUnit não encontrado.", ""]

    pct = None
    if a.cobertura and os.path.exists(a.cobertura):
        pct = float(ET.parse(a.cobertura).getroot().get("line-rate") or 0) * 100
    elif a.percent:
        pct = float(a.percent.rstrip("%") or 0)
    if pct is not None:
        icon = "🟢" if pct >= 80 else ("🟡" if pct >= 50 else "🔴")
        out += ["## 📈 Cobertura de código", "", f"{icon} **{pct:.1f}%** das linhas cobertas", ""]

    out.append("✅ Testes passaram." if a.status == "passed" else "❌ **Testes falharam.**")
    emit(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
