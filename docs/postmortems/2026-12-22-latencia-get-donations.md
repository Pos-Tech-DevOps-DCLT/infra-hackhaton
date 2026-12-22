# Post-mortem — Latência do `GET /donations` acima do SLO (22/12/2026)

**Severidade:** SEV2 (`DonationLatencySLOBreach`) | **Duração observada:** 10:39 → 10:56 (BRT) | **Budget consumido:** ver nota abaixo
**Impacto:** a listagem de doações (`GET /donations`) passou a levar cerca de 950 ms no p99. O registro de doações (`POST /donations`) não foi afetado (p99 de 5 ms, 0 erros). O tráfego era sintético (gerador de carga do teste), sem doadores reais.

> Formato blameless ([ITSM.md](../ITSM.md#7-post-mortem-blameless)): o foco é o sistema e o processo, não quem causou.

## Linha do tempo (BRT)

| Hora | Evento |
|---|---|
| 09:20 | Início do gerador de tráfego para o baseline do AIOps: 1 doação nova e 1 `GET /donations` a cada 2 s |
| 09:20 → 10:39 | A tabela `donations` cresce para mais de 1.200 linhas. A degradação do `GET` é gradual e **invisível**: o ingress-nginx não exportava as métricas (ver "O que não funcionou") |
| 10:36 | Correção da coleta: `--metrics-per-undefined-host=true` no ingress-nginx ([PR #4](https://github.com/Pos-Tech-DevOps-DCLT/infra-hackhaton/pull/4)) |
| 10:39 | Primeiros dados do SLI: p99 do donation-service em ~950 ms, acima do limite de 500 ms. **Início observado** |
| 10:46 | `DonationLatencySLOBreach` entra em *pending* (`slow_ratio_1h` acima de 6%) |
| ~10:50 | **Detecção:** o dashboard SRE (Grafana) mostra o SLO 2 em 92,6%, contra a meta de 99% |
| ~10:52 | **Diagnóstico:** p99 por método no ingress: `GET` 979 ms × `POST` 5 ms. O `GET /donations` devolve 170 KB (todas as linhas, sem paginação) |
| 10:55 | **Mitigação:** `GET /donations` retirado do gerador de tráfego |
| 10:56 | p99 volta para ~60 ms, abaixo do limite. **Recuperação** |
| 10:56 | O alerta passa a *firing* (fim do `for: 10m`), depois da recuperação |

**MTTD:** ~11 min (início observado → dashboard) · **MTTR:** ~17 min (início observado → recuperação)

## Causa raiz

O handler do `GET /donations` faz `SELECT ... FROM donations ORDER BY id DESC` **sem `LIMIT`**
(`donation-service-hackhaton/main.go`). O tamanho da resposta cresce linearmente com a tabela.
Com cerca de 1.200 doações, cada chamada devolvia 170 KB e levava ~0,9 s no ingress.

Evidências:
- Prometheus (ingress-nginx): p99 do `GET` em 979 ms, p99 do `POST` em 5 ms, no mesmo intervalo.
- `curl` no endpoint: 170.795 bytes em 0,89 s.
- Dashboard SRE: SLO 2 em 92,6%. O painel de latência p99 mostra o pico e a queda após a mitigação.

## O que funcionou / o que não funcionou

**Funcionou**
- **SLI medido no ingress (borda).** Mediu o tempo que o cliente percebe, incluindo a transferência da resposta. Foi o único sinal que pegou o problema.
- **Golden Metrics por método** isolaram o endpoint em minutos.
- **SLO de disponibilidade (5xx) ficou em 100%**: o serviço estava lento, não fora do ar. A separação entre os dois SLOs deixou isso claro.

**Não funcionou**
- **Lacuna de observabilidade:** o ingress-nginx (≥ v1.10) descarta as métricas de hosts não declarados no Ingress. Até as 10:36, os SLIs estavam vazios e a degradação crescia sem ninguém ver.
- **APM não viu a lentidão:** no New Relic, o span `GET /donations` teve p99 de 10,9 ms. O span termina quando o handler retorna, antes de a resposta grande terminar de trafegar. Por isso a condição de anomalia de latência do AIOps não abriu Issue.
- **Alerta tardio:** `DonationLatencySLOBreach` tem `for: 10m` sobre uma janela de 1 h. Ele só passou a *firing* depois da mitigação. A detecção foi humana, pelo dashboard.

**Nota sobre o error budget:** o SLO de 30 dias só tinha cerca de 20 minutos de dados (a coleta começou às 10:36). Por isso o painel mostra o budget de latência negativo. A proporção real de requisições lentas na janela foi de ~7% (contra 1% permitido). O valor se normaliza à medida que a janela acumula tráfego bom.

## Ações corretivas

| Ação | Responsável | Prazo | Status |
|---|---|---|---|
| Coletar métricas de hosts não declarados no ingress-nginx | SRE | 22/12 | ✅ feito ([PR #4](https://github.com/Pos-Tech-DevOps-DCLT/infra-hackhaton/pull/4)) |
| Paginar o `GET /donations` (`LIMIT`/`OFFSET` ou cursor por `id`, padrão 50) | Dono do donation-service | antes do próximo release | aberto |
| Alerta de latência mais rápido: janela de 5 min com `for` curto, além do de 1 h (multijanela) | SRE | próxima sprint | aberto |
| Condição de AIOps sobre a latência do ingress, não só sobre os spans | SRE | próxima sprint | aberto |
| Gerador de carga sem endpoints de listagem ilimitada | SRE | 22/12 | ✅ feito |
