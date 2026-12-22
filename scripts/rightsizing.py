#!/usr/bin/env python3
"""Rightsizing de Pods a partir das métricas do Prometheus (FinOps via GitOps).

Para cada serviço lê o uso real de CPU/memória do container na janela pedida,
calcula requests/limits pela regra de docs/RIGHTSIZING.md e (com --write)
reescreve o bloco `resources:` de charts/<svc>/values.yaml. Quem aplica no
cluster é o ArgoCD, depois do merge do PR aberto pelo workflow.

Uso local (com port-forward para o Prometheus):
  kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090 &
  scripts/rightsizing.py --prometheus-url http://127.0.0.1:9090            # só relatório
  scripts/rightsizing.py --prometheus-url http://127.0.0.1:9090 --write    # altera values.yaml

Só a biblioteca padrão: roda no runner sem pip install.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path

DEFAULT_SERVICES = ["ngo-service", "donation-service", "volunteer-service"]
MI = 1024 * 1024

# ── Regra de dimensionamento (docs/RIGHTSIZING.md) ──────────────────────────
HEADROOM = 1.15          # margem sobre o P90 nos requests
CPU_REQ_MIN_M = 25       # pisos: evita request ~0 em serviço ocioso
MEM_REQ_MIN_MI = 32
CPU_LIMIT_X_REQ = 3      # CPU: limit folgado para absorver picos (throttling)
CPU_LIMIT_X_MAX = 2
MEM_LIMIT_X_P99 = 2      # memória: limit ≈ 2× P99 (proteção contra OOMKill)
MEM_LIMIT_X_MAX = 1.3
MEM_LIMIT_X_REQ = 1.5
CHANGE_THRESHOLD = 0.15  # só propõe mudança se algum valor variar > 15%


@dataclass
class Usage:
    cpu_p90: float  # cores
    cpu_p99: float
    cpu_max: float
    mem_p90: float  # bytes
    mem_p99: float
    mem_max: float
    hours: float    # horas de dados na janela


@dataclass
class Resources:
    cpu_req_m: int
    mem_req_mi: int
    cpu_lim_m: int
    mem_lim_mi: int

    def fmt(self) -> tuple[str, str]:
        return (f"requests: {{ cpu: {self.cpu_req_m}m, memory: {self.mem_req_mi}Mi }}",
                f"limits: {{ cpu: {self.cpu_lim_m}m, memory: {self.mem_lim_mi}Mi }}")


# ── Prometheus ───────────────────────────────────────────────────────────────
def prom_scalar(base_url: str, query: str) -> float | None:
    url = f"{base_url.rstrip('/')}/api/v1/query?" + urllib.parse.urlencode({"query": query})
    with urllib.request.urlopen(url, timeout=60) as resp:
        body = json.load(resp)
    if body.get("status") != "success":
        raise RuntimeError(f"Prometheus: {body.get('error', body)}")
    result = body["data"]["result"]
    if not result:
        return None
    value = float(result[0]["value"][1])
    return None if math.isnan(value) else value


def collect(base_url: str, svc: str, namespace: str, window: str) -> Usage | None:
    sel = f'namespace="{namespace}",container="{svc}"'
    # Pior pod a cada instante (max), e percentis ao longo da janela.
    cpu = f"max(rate(container_cpu_usage_seconds_total{{{sel}}}[5m]))"
    mem = f"max(container_memory_working_set_bytes{{{sel}}})"

    def q(fn: str, expr: str) -> float | None:
        return prom_scalar(base_url, f"{fn}({expr})[{window}:5m])")

    samples = prom_scalar(base_url, f"count_over_time(({mem})[{window}:5m])")
    if not samples:
        return None
    vals = {
        "cpu_p90": q("quantile_over_time(0.90, ", cpu),
        "cpu_p99": q("quantile_over_time(0.99, ", cpu),
        "cpu_max": q("max_over_time(", cpu),
        "mem_p90": q("quantile_over_time(0.90, ", mem),
        "mem_p99": q("quantile_over_time(0.99, ", mem),
        "mem_max": q("max_over_time(", mem),
    }
    if any(v is None for v in vals.values()):
        return None
    return Usage(**vals, hours=samples * 5 / 60)


# ── Regra ────────────────────────────────────────────────────────────────────
def ceil_to(x: float, step: int) -> int:
    return int(math.ceil(x / step) * step)


def recommend(u: Usage) -> Resources:
    cpu_req = max(ceil_to(u.cpu_p90 * 1000 * HEADROOM, 5), CPU_REQ_MIN_M)
    mem_req = max(ceil_to(u.mem_p90 / MI * HEADROOM, 8), MEM_REQ_MIN_MI)
    cpu_lim = ceil_to(max(cpu_req * CPU_LIMIT_X_REQ, u.cpu_max * 1000 * CPU_LIMIT_X_MAX), 50)
    mem_lim = ceil_to(max(u.mem_p99 / MI * MEM_LIMIT_X_P99,
                          u.mem_max / MI * MEM_LIMIT_X_MAX,
                          mem_req * MEM_LIMIT_X_REQ), 16)
    return Resources(cpu_req, mem_req, cpu_lim, mem_lim)


# ── values.yaml ──────────────────────────────────────────────────────────────
# Formato usado nos charts:  resources: ...\n  requests: { cpu: 50m, memory: 128Mi }\n  limits: { ... }
BLOCK_RE = re.compile(
    r"(?m)^(resources:[^\n]*\n)"
    r"(\s+)requests: \{ cpu: (\d+)m, memory: (\d+)Mi \}\n"
    r"\s+limits: \{ cpu: (\d+)m, memory: (\d+)Mi \}\n"
)


def read_current(text: str) -> Resources | None:
    m = BLOCK_RE.search(text)
    if not m:
        return None
    return Resources(*(int(m.group(i)) for i in range(3, 7)))


def write_resources(text: str, r: Resources) -> str:
    def repl(m: re.Match) -> str:
        ind = m.group(2)
        req, lim = r.fmt()
        return f"{m.group(1)}{ind}{req}\n{ind}{lim}\n"
    return BLOCK_RE.sub(repl, text, count=1)


def changed(cur: Resources, new: Resources) -> bool:
    pairs = [(cur.cpu_req_m, new.cpu_req_m), (cur.mem_req_mi, new.mem_req_mi),
             (cur.cpu_lim_m, new.cpu_lim_m), (cur.mem_lim_mi, new.mem_lim_mi)]
    return any(abs(n - c) / c > CHANGE_THRESHOLD for c, n in pairs if c)


def delta(cur: int, new: int) -> str:
    if cur == new:
        return "="
    pct = (new - cur) / cur * 100 if cur else 0
    return f"{pct:+.0f}%"


# ── Main ─────────────────────────────────────────────────────────────────────
def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--prometheus-url", required=True)
    ap.add_argument("--window", default="7d", help="janela de análise (PromQL), ex: 7d, 24h")
    ap.add_argument("--min-hours", type=float, default=24, help="mínimo de horas de dados para recomendar")
    ap.add_argument("--charts-dir", default="charts")
    ap.add_argument("--services", nargs="+", default=DEFAULT_SERVICES)
    ap.add_argument("--write", action="store_true", help="altera charts/<svc>/values.yaml")
    ap.add_argument("--report", help="grava o relatório Markdown neste arquivo")
    args = ap.parse_args()

    lines = [
        f"## 📐 Rightsizing — janela `{args.window}`",
        "",
        "Regra: requests ≈ P90 × 1,15 · limit de memória ≈ max(2× P99, 1,3× pico) · "
        "limit de CPU ≈ max(3× request, 2× pico). Só propõe mudança se algum valor variar > 15%.",
        "",
        "| Serviço | Dados | CPU P90 / P99 / pico | Mem P90 / P99 / pico | Atual | Recomendado | Ação |",
        "|---|---|---|---|---|---|---|",
    ]
    n_changed = 0
    for svc in args.services:
        values = Path(args.charts_dir) / svc / "values.yaml"
        text = values.read_text()
        cur = read_current(text)
        ns_m = re.search(r"(?m)^namespace:\s*(\S+)", text)
        namespace = ns_m.group(1) if ns_m else svc
        if cur is None:
            lines.append(f"| {svc} | – | – | – | – | – | ⚠️ bloco `resources` não reconhecido em {values} |")
            continue
        try:
            u = collect(args.prometheus_url, svc, namespace, args.window)
        except Exception as e:  # noqa: BLE001 — reporta e segue para o próximo serviço
            lines.append(f"| {svc} | – | – | – | – | – | ⚠️ erro no Prometheus: {e} |")
            continue
        cur_s = f"{cur.cpu_req_m}m/{cur.mem_req_mi}Mi → {cur.cpu_lim_m}m/{cur.mem_lim_mi}Mi"
        if u is None or u.hours < args.min_hours:
            got = "sem dados" if u is None else f"{u.hours:.0f}h"
            lines.append(f"| {svc} | {got} | – | – | {cur_s} | – | ⏭️ dados insuficientes (< {args.min_hours:.0f}h) |")
            continue
        new = recommend(u)
        new_s = (f"{new.cpu_req_m}m ({delta(cur.cpu_req_m, new.cpu_req_m)}) / "
                 f"{new.mem_req_mi}Mi ({delta(cur.mem_req_mi, new.mem_req_mi)}) → "
                 f"{new.cpu_lim_m}m / {new.mem_lim_mi}Mi")
        usage = (f"{u.cpu_p90*1000:.0f}m / {u.cpu_p99*1000:.0f}m / {u.cpu_max*1000:.0f}m",
                 f"{u.mem_p90/MI:.0f} / {u.mem_p99/MI:.0f} / {u.mem_max/MI:.0f} Mi")
        if changed(cur, new):
            n_changed += 1
            action = "✏️ ajustar"
            if args.write:
                values.write_text(write_resources(text, new))
        else:
            action = "✅ ok"
        lines.append(f"| {svc} | {u.hours:.0f}h | {usage[0]} | {usage[1]} | {cur_s} | {new_s} | {action} |")

    lines += [
        "",
        f"**{n_changed} serviço(s) com ajuste proposto.**",
        "",
        "> O HPA escala por % do *request* de CPU: request menor ⇒ escala mais cedo. "
        "Confira `minReplicas`/`maxReplicas` junto com este PR.",
    ]
    report = "\n".join(lines) + "\n"
    print(report)
    if args.report:
        Path(args.report).write_text(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
