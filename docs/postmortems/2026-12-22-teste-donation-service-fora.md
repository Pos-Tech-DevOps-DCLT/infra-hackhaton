# Post-mortem — Teste de incidente: donation-service fora do ar (22/12/2026)

**Severidade:** SEV1 (`DonationErrorBudgetFastBurn`, `DonationServiceDown`) | **Duração:** 11:48:18 → 13:10:37 (BRT), 1h22m | **Tipo:** teste de incidente planejado (game day)
**Impacto:** o `POST /donations` respondeu 503 durante todo o período, ou seja, nenhuma doação foi registrada. O tráfego era sintético (gerador de carga), sem doadores reais.

> Formato blameless ([ITSM.md](../ITSM.md#7-post-mortem-blameless)). O objetivo do teste era medir o MTTR real da stack e achar falhas de processo antes de um incidente de verdade.

## Cenário

O donation-service foi escalado para 0 réplicas, simulando o serviço inteiro fora do ar.
O auto-sync do ArgoCD foi pausado só nesse Application, para a falha não ser desfeita
durante o teste. O gerador de carga continuou enviando doações a cada 2 s.

## Linha do tempo (BRT)

| Hora | Evento | Desde o início |
|---|---|---|
| 11:48:18 | **Início da falha:** donation-service com 0 réplicas, ingress responde 503 | — |
| 11:50:05 | `DonationServiceDown` em *firing* (Prometheus) | **1m47s** |
| 11:52:04 | `DonationErrorBudgetFastBurn` em *firing* (Prometheus): SEV1 | 3m46s |
| 12:00:32 | **Issue CRITICAL no New Relic:** *Signal lost for 10 minutes on '[Anomalia] donation-service — throughput'* | 12m14s |
| 12:00 | E-mail do workflow "donation-service → plantão" recebido | 12m |
| 13:04:59 | **Plantão reconhece o Issue** e inicia a resposta | 1h16m |
| 13:05:02 | 1ª mitigação: auto-sync do ArgoCD reativado, esperando o `selfHeal` restaurar as réplicas. **Não funcionou** | — |
| 13:10:21 | Diagnóstico: o Application aparece *Synced*. Com HPA, `replicas` não fica no Git, e o HPA não escala a partir de 0 | — |
| 13:10:22 | 2ª mitigação: `kubectl scale deploy/donation-service --replicas=2` | — |
| 13:10:37 | **Recuperação:** 2 réplicas disponíveis, `POST /donations` volta a responder 201. O HPA assume de novo | **1h22m19s** |

**MTTD:** 1m47s (Prometheus) / 12m14s (New Relic) · **MTTA:** ~64 min · **Investigar + recuperar:** ~5,5 min · **MTTR:** 1h22m

## Causa raiz

A falha foi induzida (escala para 0). A causa da recuperação lenta foi de **processo**:

1. **Os alertas do Prometheus não notificam ninguém.** O Alertmanager está com `receiver: "null"`. O `DonationServiceDown` e o `FastBurn` dispararam em menos de 4 min, mas só apareciam no Grafana.
2. **A única notificação foi um e-mail.** O workflow do New Relic avisou na hora (12:00), mas e-mail não é canal de plantão, e levou ~64 min até alguém agir.
3. **O runbook implícito estava errado.** A expectativa era que o `selfHeal` do ArgoCD restaurasse as réplicas. Como o HPA gerencia o `replicas`, o ArgoCD considerou o app sincronizado, e um HPA com 0 réplicas não escala sozinho.

## O que funcionou / o que não funcionou

**Funcionou**
- **Detecção rápida e em camadas:** Prometheus em 1m47s (serviço fora) e 3m46s (burn rate). O AIOps do New Relic abriu Issue CRITICAL em 12 min, com e-mail imediato.
- **O SLI medido no ingress** captou a falha total. Os 503 vêm do ingress, sem depender do serviço estar vivo para reportar.
- **A recuperação foi rápida depois do diagnóstico certo:** 15 s entre o `kubectl scale` e o serviço respondendo.
- **Nenhum dado perdido:** banco e fila intactos. Bastou subir os pods de novo.

**Não funcionou**
- **MTTA de ~64 min**, por falta de notificação ativa (receiver nulo no Alertmanager, só e-mail no New Relic).
- **A 1ª mitigação falhou** e custou ~5 min, por causa da premissa errada sobre o ArgoCD com HPA.
- **A condição de erro do AIOps não disparou:** sem pods, não há spans de erro. Quem detectou foi a perda de sinal. Era o esperado para "serviço fora", e mostra por que a perda de sinal precisa ficar ligada.

## Ações corretivas

| Ação | Responsável | Prazo | Status |
|---|---|---|---|
| Configurar receiver no Alertmanager (canal de incidentes no Discord/Slack) para os alertas `Donation*` | SRE | próxima sprint | aberto |
| Workflow do New Relic também para o canal de incidentes, não só e-mail | SRE | próxima sprint | aberto |
| Runbook "serviço com 0 réplicas": `kubectl scale --replicas=<minReplicas>`, sem depender do ArgoCD | SRE | próxima sprint | aberto |
| Escala de plantão com responsável definido (ver papéis no [ITSM.md](../ITSM.md#4-papéis-sev1-e-sev2)) | Time | próxima sprint | aberto |
| Repetir o teste depois das ações acima e comparar o MTTR | SRE | após as ações | aberto |
