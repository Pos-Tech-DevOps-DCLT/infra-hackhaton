# Rightsizing de Pods (requests/limits) via GitOps

O workflow lê quanto CPU e memória cada serviço usa de verdade no cluster, calcula novos `requests` e `limits` e abre um PR no Git com os valores. Quem aplica no cluster é o ArgoCD, depois que alguém revisa e faz o merge. Ninguém roda `kubectl apply`.

```
 ┌────────────┐   métricas   ┌──────────────────────┐   PR    ┌────────────┐  merge  ┌─────────┐  sync  ┌─────────┐
 │ Prometheus │ ───────────► │ rightsizing.yml      │ ──────► │ GitHub PR  │ ──────► │  main   │ ─────► │ ArgoCD  │ ──► Pods com novos
 │ (cluster)  │  (só leitura)│ + rightsizing.py     │         │ (revisão)  │         │ (Git)   │        │         │     requests/limits
 └────────────┘              └──────────────────────┘         └────────────┘         └─────────┘        └─────────┘
```

---

## 1. Por que fazer isso

No Kubernetes, cada container declara dois valores:

- **`requests`**: o que o scheduler **reserva** no nó. Se você pede 128Mi e usa 40Mi, os 88Mi restantes ficam bloqueados. Nenhum outro pod usa, mas o nó (e a fatura da EC2) continua pagando. **É aqui que está o desperdício.**
- **`limits`**: o teto. Se a memória passa do limite, o container é morto (**OOMKill**). Se a CPU passa, o container sofre **throttling** e fica mais lento.

Request alto demais desperdiça dinheiro. Request ou limit baixo demais gera instabilidade. O rightsizing procura o ponto certo **com base no uso real**, não em chute.

### Valores iniciais

Antes da primeira medição, os valores em `charts/*/values.yaml` foram calibrados pelo perfil de cada runtime:

| Serviço | Runtime | requests (cpu/mem) | limits (cpu/mem) | HPA |
|---|---|---|---|---|
| ong-service | Flask + gunicorn | 50m / 128Mi | 300m / 256Mi | 2–4 @70% CPU |
| donation-service | Go (hot path) | 100m / 64Mi | 500m / 192Mi | 2–10 @60% CPU |
| volunteer-service | Flask + boto3 | 50m / 128Mi | 300m / 256Mi | 2–4 @70% CPU |

### Primeiro ajuste aplicado (22/12/2026)

Com 24 horas de métricas, os requests foram ajustados em `charts/*/values.yaml`. Os limits não mudaram.

| Serviço | Uso P90 (cpu/mem) | requests antes | requests depois | Motivo |
|---|---|---|---|---|
| ong-service | 1m / 100Mi | 50m / 128Mi | 25m / 128Mi | CPU reservada sem uso; a memória já estava adequada |
| volunteer-service | 2m / 126Mi | 50m / 128Mi | 25m / 152Mi | CPU reservada sem uso; memória quase no limite da reserva |
| donation-service | <1m / 13Mi | 100m / 64Mi | sem mudança | Caminho crítico: aguarda medição com tráfego representativo |

---

## 2. As peças

| Peça | Arquivo | Papel |
|---|---|---|
| Workflow | [.github/workflows/rightsizing.yml](../.github/workflows/rightsizing.yml) | Orquestra: autentica na AWS, conecta no cluster, roda o script, abre o PR |
| Script | [scripts/rightsizing.py](../scripts/rightsizing.py) | Consulta o Prometheus, aplica a regra e reescreve o `values.yaml` |
| Role AWS | [terraform/modules/github_oidc/main.tf](../terraform/modules/github_oidc/main.tf) | `solidarytech-prod-github-rightsizing`: a identidade do workflow na AWS |
| RBAC K8s | [charts/observability-extras/templates/rightsizing-rbac.yaml](../charts/observability-extras/templates/rightsizing-rbac.yaml) | O que essa identidade pode fazer dentro do cluster |
| Alvo | `charts/<svc>/values.yaml` | Onde ficam os `resources` de cada serviço |
| Aplicação | ArgoCD ([argocd/applications-primary.yaml](../argocd/applications-primary.yaml)) | Sincroniza o Git para o cluster |

---

## 3. A execução, passo a passo

### Passo 0: o gatilho
```yaml
on:
  schedule: [cron: "0 12 * * 1"]   # toda segunda, 12:00 UTC = 09:00 BRT
  workflow_dispatch: ...            # ou manualmente, pela aba Actions
```
Quando o disparo é manual, você escolhe:
- `window`: o período analisado. O padrão é `7d`; para avaliar só um teste de carga, use `24h`.
- `min-hours`: o mínimo de horas de dado exigido.
- `open-pr`: se abre PR ou só gera o relatório.

### Passo 1: autenticar na AWS sem senha (OIDC)
```yaml
- uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: ${{ secrets.RIGHTSIZING_ROLE_ARN }}
```
O GitHub emite um token JWT assinado que diz "sou o workflow do repo `infra-hackhaton`, branch `main`". A AWS confere esse token contra a trust policy da role:

```hcl
"repo:Pos-Tech-DevOps-DCLT/infra-hackhaton:ref:refs/heads/main",
"repo:Pos-Tech-DevOps-DCLT@*/infra-hackhaton@*:ref:refs/heads/main",   # formato com IDs que esta org usa
```
Se bater, a AWS devolve credenciais temporárias de cerca de 1h. **Não existe access key guardada em lugar nenhum.** Um fork, outra branch ou outro repo não conseguem assumir essa role.

### Passo 2: entrar no cluster com o mínimo de permissão
```bash
aws eks update-kubeconfig --name solidarytech-prod-eks
kubectl proxy --port=8001 &
```
1. `update-kubeconfig` precisa de `eks:DescribeCluster`, a **única** permissão AWS da role.
2. No cluster, o **EKS access entry** mapeia a role para o grupo Kubernetes `rightsizing-readers`.
3. O RBAC desse grupo libera **só** isto:
   ```yaml
   resources: ["services/proxy"]
   verbs: ["get"]
   namespace: monitoring
   ```
4. O `kubectl proxy` abre um túnel local. O Prometheus fica acessível em:
   ```
   http://127.0.0.1:8001/api/v1/namespaces/monitoring/services/http:kube-prometheus-stack-prometheus:9090/proxy
   ```
   A API do Kubernetes repassa a requisição ao Service do Prometheus. Ele não precisa ser exposto na internet.

O loop com `curl .../-/ready` espera o Prometheus responder, por até 60s. Se não responder, o workflow falha com uma mensagem clara.

O que essa identidade **não** consegue fazer: ler Secrets, listar ou editar pods, fazer `exec`, criar recursos, nem tocar em outros namespaces.

### Passo 3: coletar as métricas
O script consulta duas métricas que o **cAdvisor** (embutido no kubelet) expõe para todo container. O kube-prometheus-stack já coleta as duas:

| Métrica | O que mede |
|---|---|
| `container_cpu_usage_seconds_total` | CPU consumida, como contador. Com `rate(...[5m])` vira **cores em uso** (0.05 = 50m) |
| `container_memory_working_set_bytes` | Memória "viva", que o kernel não consegue liberar. **É a que o OOMKiller olha** |

Para cada serviço, a query é montada assim (exemplo do `ngo-service`, janela `7d`):

```promql
# 1) a cada instante, o pod MAIS carregado do serviço
max(rate(container_cpu_usage_seconds_total{namespace="ngo-service",container="ngo-service"}[5m]))

# 2) ao longo da janela, amostrado a cada 5 min → percentis
quantile_over_time(0.90, ( <expr 1> )[7d:5m])   # P90
quantile_over_time(0.99, ( <expr 1> )[7d:5m])   # P99
max_over_time(( <expr 1> )[7d:5m])              # pico
```
O mesmo vale para memória. São 6 números por serviço: CPU P90/P99/pico e memória P90/P99/pico.

Duas decisões de projeto:
- **`max` entre os pods, não a média.** O `request` vale para *cada* pod. Se um pod recebe mais tráfego que os outros, ele é quem precisa caber.
- **Percentis em vez de média.** A média esconde picos. O P90 diz "90% do tempo o uso ficou abaixo disso".

O script também conta as amostras (`count_over_time`) para saber **quantas horas de dado** existem. Isso cobre, por exemplo, um serviço que foi criado ontem.

### Passo 4: a regra de cálculo
```
requests.cpu    = P90_cpu × 1,15                         (mín. 25m,  múltiplo de 5m)
requests.memory = P90_mem × 1,15                         (mín. 32Mi, múltiplo de 8Mi)
limits.cpu      = max(3 × requests.cpu,  2 × pico_cpu)   (múltiplo de 50m)
limits.memory   = max(2 × P99_mem, 1,3 × pico_mem, 1,5 × requests.memory)  (múltiplo de 16Mi)
```

O raciocínio de cada linha:
- **Requests no P90 + 15%.** Reserva o suficiente para o uso normal, com margem, sem reservar para o pior caso. O pior caso é tratado pelo limit e pelo HPA.
- **Pisos de 25m e 32Mi.** Um serviço quase ocioso daria request ≈ 0. Isso confunde o scheduler e faz o HPA (que calcula % sobre o request) oscilar.
- **Limit de CPU folgado (3× request).** Bater no limit de CPU não mata o pod, só o deixa lento. Uma folga grande evita latência em picos.
- **Limit de memória ≥ 2× P99 e ≥ 1,3× o maior pico já visto.** Aqui o erro é fatal (OOMKill), então o critério é conservador. Nunca fica abaixo do que o serviço já usou de fato.

**Exemplo ilustrativo** para o `ngo-service`:

| | P90 | P99 | pico |
|---|---|---|---|
| CPU | 4m | 20m | 50m |
| Memória | 67Mi | 76Mi | 86Mi |

- `requests.cpu`: 4 × 1,15 = 4,6m, abaixo do piso → **25m**
- `requests.memory`: 67 × 1,15 = 77 → arredonda para múltiplo de 8 → **80Mi**
- `limits.cpu`: max(3 × 25, 2 × 50) = 100 → **100m**
- `limits.memory`: max(2 × 76, 1,3 × 86, 1,5 × 80) = max(152, 112, 120) = 152 → **160Mi**

O resultado sai de `50m/128Mi → 300m/256Mi` para `25m/80Mi → 100m/160Mi`. É metade da CPU reservada e 38% menos memória reservada por pod.

### Passo 5: as travas de segurança
Antes de mexer em qualquer arquivo, o script confere:

| Trava | Comportamento |
|---|---|
| **Dados insuficientes** (< `min-hours`, padrão 24h) | `⏭️ pula`: não recomenda com base em poucas horas |
| **Mudança pequena** (nenhum valor varia > 15%) | `✅ ok`: evita PRs de ruído toda semana |
| **Erro no Prometheus** | `⚠️` naquele serviço; os outros seguem |
| **`values.yaml` em formato inesperado** | `⚠️`: não tenta adivinhar onde escrever |

### Passo 6: reescrever o `values.yaml`
O script usa uma regex que acha **exatamente** este bloco:
```yaml
resources:        # comentário preservado
  requests: { cpu: 50m, memory: 128Mi }
  limits: { cpu: 300m, memory: 256Mi }
```
Ele troca só os números. O resto do arquivo (comentários, imagem, IRSA...) fica intacto, então o diff do PR mostra apenas as duas linhas.

O `values-dr.yaml` não sobrescreve `resources`. Assim, a mudança vale também para o cluster de DR quando ele estiver ligado.

### Passo 7: abrir o PR
```bash
git checkout -B rightsizing/auto
git commit -m "chore(rightsizing): ajusta requests/limits pelo uso real (janela 7d)"
git push --force origin rightsizing/auto
gh pr create ...   # ou gh pr edit, se o PR já estiver aberto
```
- Usa sempre **a mesma branch**. Se o PR da semana anterior não foi mergeado, ele é **atualizado** em vez de virar um segundo PR.
- O corpo do PR é a tabela do relatório:
  ```
  | Serviço | Dados | CPU P90/P99/pico | Mem P90/P99/pico | Atual | Recomendado | Ação |
  | ngo-service | 168h | 4m / 20m / 50m | 67 / 76 / 86 Mi | 50m/128Mi → 300m/256Mi | 25m (-50%) / 80Mi (-38%) → 100m / 160Mi | ✏️ ajustar |
  ```
- O mesmo relatório vai para o **Job Summary** do run e fica como **artifact** por 90 dias.
- Para o push usa o `GITHUB_TOKEN` do próprio run, sem PAT. Por isso a opção *Allow GitHub Actions to create pull requests* precisa estar ligada.

### Passo 8: revisão humana e aplicação pelo ArgoCD
1. Alguém do time revisa o PR. Por exemplo: "o donation-service é hot path, quero mais folga aqui" → ajusta no próprio PR.
2. Depois do merge na `main`, o ArgoCD detecta a mudança em `charts/<svc>` (sync automático com `selfHeal`).
3. O Helm renderiza o Deployment com os novos `resources`. Como os resources mudaram, o pod template muda e acontece um **rolling update** (`maxUnavailable: 0, maxSurge: 1`): sobe um pod novo, ele passa no readiness, e só então um antigo sai. **Não há downtime.**
4. Na semana seguinte, o workflow mede de novo, agora com os valores novos, e o ciclo se fecha.

---

## 4. Interação com o HPA

O HPA dos serviços escala por **% do request de CPU**:
```yaml
autoscaling: { minReplicas: 2, maxReplicas: 4, targetCPU: 70 }   # 70% do request
```
Se o request cai de 50m para 25m, o HPA passa a escalar quando o pod usa 17,5m em vez de 35m. Ou seja, **escala mais cedo**. Às vezes isso é desejado e às vezes gera réplicas demais. O PR avisa isso no rodapé para o revisor conferir `minReplicas`/`maxReplicas` junto.

---

## 5. Setup (uma vez)

1. **Terraform:** `terraform apply` cria a role `solidarytech-prod-github-rightsizing` e o EKS access entry. O ARN sai em:
   ```bash
   terraform -chdir=terraform output -json data | jq -r .rightsizing_role_arn
   ```
2. **Secret:** cadastrar o ARN como secret `RIGHTSIZING_ROLE_ARN`, na org (como o `AWS_ROLE_ARN`) ou no repo `infra-hackhaton`, em *Settings → Secrets and variables → Actions*.
3. **PRs pelo Actions:** no repo, em *Settings → Actions → General*, marcar **Allow GitHub Actions to create and approve pull requests**.
4. **RBAC:** chega ao cluster pelo ArgoCD (Application `observability-extras`) depois do push na `main`. Para conferir:
   ```bash
   kubectl -n monitoring get role,rolebinding rightsizing-prometheus-reader
   ```

---

## 6. Como usar no dia a dia

**Na prática, para gerar evidência para o relatório:**
1. Rode o teste de carga.
2. *Actions → Rightsizing (FinOps) → Run workflow* com `window: 24h` (ou o tempo que cobre o teste) e `min-hours: 1` se o teste for curto.
3. Revise e faça o merge do PR. Ele já tem a tabela antes/depois.
4. Depois do sync, capture o `kubectl top pods -A` e o painel do Grafana mostrando o uso dentro dos novos requests.

**Localmente, sem abrir PR:**
```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090 &
make rightsizing                                                        # só imprime o relatório
scripts/rightsizing.py --prometheus-url http://127.0.0.1:9090 --write   # altera os values.yaml
```

---

## 7. Limitações

- **Reage ao passado.** Se a janela não tiver um pico real, como uma campanha de doações, a recomendação pode subdimensionar. Por isso a janela padrão é de 7 dias, há a margem de 15% e o limit de memória é conservador.
- **Um container por pod.** O script olha o container com o nome do serviço. Sidecars não são dimensionados.
- **Não muda HPA nem número de nós.** Só `requests` e `limits`. O nó ser liberado de fato depende do Cluster Autoscaler perceber que sobrou espaço e remover um nó.
- **Depende do nome do Service do Prometheus** (`kube-prometheus-stack-prometheus`). Se o release mudar de nome, é preciso ajustar o `PROM_URL` no workflow.

---

## 8. Troubleshooting

| Erro no workflow | Causa | Correção |
|---|---|---|
| `RIGHTSIZING_ROLE_ARN não definida` / `Could not load credentials from any providers` | Secret ausente, ou cadastrado como *variable* | Criar o **secret** `RIGHTSIZING_ROLE_ARN` (setup, passo 2) |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` | Role não criada, ARN errado ou run fora da `main` | `terraform apply`; conferir o ARN; disparar a partir da `main` |
| `Prometheus não respondeu pelo proxy da API` | RBAC ainda não sincronizado, ou nome do Service diferente | Conferir o sync do `observability-extras` no ArgoCD e `kubectl -n monitoring get svc` |
| Falha no `gh pr create` | Actions sem permissão para criar PR | Setup, passo 3 |
