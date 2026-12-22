# ITSM — Ciclo de vida de um incidente na SolidaryTech

Todo incidente segue o mesmo caminho: **detecção → registro → triagem →
resposta → resolução → post-mortem**, com comunicação aos stakeholders do início ao
fim. A detecção é preditiva sempre que possível: o AIOps e os alertas de burn
rate disparam antes de o SLO ser quebrado ([SRE.md](SRE.md)).

## 1. Fluxo

```mermaid
flowchart TD
    subgraph D["1 · Detecção"]
        A1["AIOps — New Relic<br/>anomalia de latência/throughput"]
        A2["Alertas de SLO — Prometheus<br/>burn rate, ServiceDown"]
        A3["Relato externo<br/>ONG, doador, suporte"]
    end
    A1 --> I["2 · Registro<br/>Issue no New Relic<br/>(correlaciona e deduplica alertas)"]
    A2 --> I
    A3 --> I
    I --> W["Workflow notifica<br/>canal #incidentes + plantão"]
    W --> T{"3 · Triagem<br/>impacto nas doações?"}
    T -->|"doações paradas ou<br/>budget queimando rápido"| S1["SEV1 — declarar incidente<br/>Incident Commander assume"]
    T -->|"degradação parcial"| S2["SEV2 — incidente<br/>responsável técnico"]
    T -->|"sem impacto ao doador"| S3["SEV3 — chamado<br/>fila normal"]
    S1 --> R["4 · Resposta<br/>diagnóstico: dashboard SRE, traces, logs"]
    S2 --> R
    R --> M{"Mitigação"}
    M -->|"deploy com defeito"| M1["Rollback<br/>git revert → ArgoCD"]
    M -->|"pico de carga"| M2["HPA / escalar<br/>node group"]
    M -->|"região indisponível"| M3["Failover DR<br/>dr-failover.sh"]
    M1 --> V["5 · Resolução<br/>SLIs normalizados por 30 min"]
    M2 --> V
    M3 --> V
    V --> P["6 · Post-mortem<br/>blameless, em até 5 dias úteis"]
    P --> AC["Ações corretivas no backlog<br/>+ revisão do error budget"]
    S3 --> AC

    C["Comunicação aos stakeholders<br/>(início, atualizações, resolução, post-mortem)"]
    S1 -.-> C
    S2 -.-> C
    V -.-> C
    P -.-> C
```

Versão em imagem (para o relatório em PDF): [`img/itsm-ciclo-incidente.png`](img/itsm-ciclo-incidente.png).

## 2. Detecção

| Fonte | O que detecta | Exemplo |
|---|---|---|
| **AIOps (New Relic Applied Intelligence)** | Desvio do comportamento normal aprendido: latência, throughput e erro fora do padrão | latência do `POST /donations` 3× acima do normal para aquele horário |
| **Alertas de SLO (Prometheus)** | Consumo acelerado do error budget | `DonationErrorBudgetFastBurn`, `DonationServiceDown` |
| **Relato externo** | O que a telemetria não vê | ONG informa que doações não aparecem no painel dela |

## 3. Severidade

| Severidade | Critério | Exemplos | Resposta |
|---|---|---|---|
| **SEV1** | Doações paradas ou error budget queimando rápido | `DonationServiceDown`, `FastBurn`, região fora | Imediata, 24×7; Incident Commander; aviso às ONGs em até 30 min |
| **SEV2** | Degradação parcial do caminho crítico | `SlowBurn`, `LatencySLOBreach`, anomalia de latência | Em até 30 min no horário comercial; responsável técnico |
| **SEV3** | Sem impacto direto no doador | falha no ngo/volunteer-service, alerta de capacidade | Próximo dia útil, fila normal |

Na dúvida, classifique para cima. Rebaixar depois é mais barato do que perder tempo.

## 4. Papéis (SEV1 e SEV2)

| Papel | Responsabilidade |
|---|---|
| **Incident Commander (IC)** | Coordena, decide a mitigação, declara início e fim do incidente |
| **Responsável técnico** | Diagnóstico e execução da mitigação (rollback, escala, failover) |
| **Comunicação** | Mantém stakeholders informados no ritmo da tabela abaixo |
| **Escriba** | Registra a linha do tempo no canal (base do post-mortem) |

Em equipe pequena, a mesma pessoa pode acumular papéis, exceto IC e responsável
técnico num SEV1.

## 5. Comunicação aos stakeholders

| Stakeholder | Canal | Quando |
|---|---|---|
| **Equipe técnica** | Canal `#incidentes` | Contínuo durante o incidente |
| **Diretoria da SolidaryTech** | Mensagem direta do IC | SEV1: no início, a cada 1 h e na resolução |
| **ONGs parceiras** | E-mail + página de status | SEV1: até 30 min do início, a cada 1 h e na resolução; post-mortem resumido em até 5 dias úteis (SLA) |
| **Doadores** | Página de status / aviso no site | SEV1 que afete a doação: aviso enquanto durar e na resolução |

Modelo de atualização:

> **[SEV1] Doações indisponíveis — atualização HH:MM**
> **Impacto:** o que o doador/ONG percebe. **Status:** investigando / mitigando / resolvido.
> **Próximo passo:** o que está sendo feito. **Próxima atualização:** HH:MM.

## 6. Resolução

O incidente só é encerrado quando os SLIs voltam ao normal e **se mantêm assim
por 30 min** (dashboard SRE). O IC registra o horário de início, detecção,
mitigação e fim, que alimentam o cálculo do MTTR ([SRE.md](SRE.md#5-como-a-stack-reduz-o-mttr)).

## 7. Post-mortem (blameless)

Obrigatório para SEV1, SEV2 e todo incidente que consuma mais de 10% do error
budget. Foca no **processo e no sistema**, nunca em culpados. Prazo: 5 dias úteis.

Os post-mortems ficam em [`docs/postmortems/`](postmortems/). Exemplos:
[22/12 — latência do `GET /donations`](postmortems/2026-12-22-latencia-get-donations.md) e [22/12 — teste: donation-service fora](postmortems/2026-12-22-teste-donation-service-fora.md).

```markdown
# Post-mortem — <título> (<data>)

**Severidade:** SEV1 | **Duração:** <início> → <fim> | **Budget consumido:** <x%>
**Impacto:** <doações afetadas, ONGs afetadas, tempo>

## Linha do tempo
| Hora | Evento |
|---|---|
| hh:mm | início da falha |
| hh:mm | detecção (fonte: AIOps / alerta / relato) |
| hh:mm | incidente declarado |
| hh:mm | mitigação aplicada |
| hh:mm | resolução confirmada |

**MTTD:** x min · **MTTR:** y min

## Causa raiz
<o que falhou e por quê — com o trace/log de evidência>

## O que funcionou / o que não funcionou

## Ações corretivas
| Ação | Responsável | Prazo |
|---|---|---|
```
