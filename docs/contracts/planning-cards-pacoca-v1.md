# Contrato REST v1 — Planejamento, Cartões, Transferências, Paçoca, Reserva de Emergência e Dossiê IRPF

- **Status:** Ativo (`ORD-0002` — Ondas 1 a 3 do Backend Core)
- **Prefixo base:** `/api/v1`
- **Autenticação:** `Authorization: Bearer <access_token>` (token opaco de sessão — ADR-019). Todas as rotas abaixo retornam `401 Unauthorized` sem sessão válida.
- **Convenções obrigatórias:**
  - **Dinheiro em centavos inteiros (`ADR-013`):** todo valor monetário é inteiro de 64 bits (`long` no C#, `int` no JSON/Dart) com sufixo `Cents`. Jamais trafegam floats/decimais para valores em reais.
  - **Tempo e competência (`ADR-015`):** meses usam `"YYYY-MM"`, datas civis usam `"YYYY-MM-DD"` no fuso configurado da instância (`America/Sao_Paulo` por padrão) e instantes usam ISO-8601 UTC (`timestamptz`).
  - **Zero dupla contagem (`ADR-014`):** pagamentos de fatura (`card_payment`) e transferências entre contas próprias (`own_transfer`) nunca entram nos totais de receitas (`income`) nem de despesas (`expense` / `refund`).
  - **Erros padronizados (`ADR-018`):** erros de validação e domínio retornam `application/problem+json` (RFC 9457 `ProblemDetails`) com campo de extensão `code`.

---

## 1. Projeção de Faturas, Parcelamentos, Melhor Dia e Conciliação (`Banking`)

### `GET /api/v1/cards/projection`

Projeta de 1 a 12 meses de faturas e parcelamentos ativos dos cartões de crédito da família, calcula comprometimento de renda, identifica o melhor dia de compra de cada cartão e apresenta a conciliação de pagamentos de fatura sem duplicar despesas.

**Query Parameters:**
| Parâmetro | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `months` | `int` | Não | Horizonte em meses (`1` a `12`, padrão `12`). |
| `month` | `string` | Não | Mês inicial no formato `YYYY-MM` (padrão: mês atual no fuso da instância). |
| `accountId` | `uuid` | Não | Filtra um cartão específico (`kind = 'credit_card'`). |

**Respostas:**
- `200 OK` — `CardProjectionResponse`
- `400 Bad Request` — `ProblemDetails` (`code: "invalid_card_projection"`)
- `401 Unauthorized`
- `404 Not Found` — `ProblemDetails` (`code: "card_account_not_found"`) quando `accountId` é informado e não pertence a um cartão da família.

**Exemplo `200 OK`:**
```json
{
  "baseMonth": "2026-03",
  "monthsProjected": 6,
  "estimatedMonthlyIncomeCents": 648333,
  "cards": [
    {
      "accountId": "0195b000-0000-7000-8000-000000000001",
      "accountName": "Cartão Aurora",
      "institutionName": "Banco Aurora",
      "lastFourDigits": "4821",
      "openBillCents": 195800,
      "currentBalanceCents": -195800,
      "closingDay": 28,
      "dueDay": 10,
      "bestPurchaseDay": 29,
      "nextClosingOn": "2026-03-28",
      "nextDueOn": "2026-04-10",
      "daysUntilNextClosing": 10,
      "isBestPurchaseWindow": false,
      "purchaseWindowAdvice": "Melhor dia de compra: dia 29 (logo após o fechamento no dia 28), ganhando máximo prazo até o vencimento seguinte."
    }
  ],
  "activeInstallments": [
    {
      "accountId": "0195b000-0000-7000-8000-000000000001",
      "accountName": "Cartão Aurora",
      "institutionName": "Banco Aurora",
      "description": "Notebook Loja Byte",
      "merchantNormalized": "notebook loja byte",
      "purchaseOn": "2025-11-04",
      "installmentAmountCents": 42000,
      "currentInstallment": 5,
      "installmentTotal": 10,
      "remainingInstallments": 5,
      "remainingTotalCents": 210000,
      "nextInstallmentMonth": "2026-04",
      "lastInstallmentMonth": "2026-08"
    }
  ],
  "timeline": [
    {
      "month": "2026-03",
      "recordedBillCents": 195800,
      "futureInstallmentsCents": 0,
      "projectedTotalCents": 195800,
      "estimatedIncomeCents": 648333,
      "incomeCommitmentPercent": 30.20,
      "commitmentStatus": "attention"
    },
    {
      "month": "2026-04",
      "recordedBillCents": 0,
      "futureInstallmentsCents": 42000,
      "projectedTotalCents": 42000,
      "estimatedIncomeCents": 648333,
      "incomeCommitmentPercent": 6.48,
      "commitmentStatus": "healthy"
    }
  ],
  "reconciliation": {
    "excludedCardPaymentsCents": 389400,
    "pairedPaymentsCount": 2,
    "unpairedBankPaymentsCount": 0,
    "bills": [
      {
        "billId": "0195b000-0000-7000-8000-000000000010",
        "accountId": "0195b000-0000-7000-8000-000000000001",
        "accountName": "Cartão Aurora",
        "periodMonth": "2026-02-01",
        "dueOn": "2026-03-10",
        "totalCents": 194700,
        "paidCents": 194700,
        "remainingCents": 0,
        "isOpen": false,
        "status": "paid"
      }
    ]
  }
}
```

**Regras de cálculo:**
- Parcelas já incluídas em uma fatura gravada (`recordedBillCents > 0`) não são somadas novamente em `futureInstallmentsCents` naquele mesmo mês: meses com fatura gravada usam o valor da fatura, sem somar parcelas futuras do mesmo cartão.
- Parcelas com centavo residual (ex.: `33334` e `33333` em 3x) pertencem ao mesmo plano; compras distintas de valores diferentes no mesmo estabelecimento e mês são planos separados.
- Planos parcelados são deduplicados por compra (`accountId`, descrição normalizada, total de parcelas, valor da parcela e mês-âncora da compra) para que múltiplas parcelas históricas não multipliquem a projeção futura.
- `commitmentStatus`: `"healthy"` (`<= 30%`), `"attention"` (`> 30%` e `<= 50%`), `"high"` (`> 50%`) ou `"unknown"` quando não há renda registrada.

---

## 2. Detecção e Gestão de Transferências Internas (`Banking`)

### `GET /api/v1/transfers`

Lista os pares ativos de transferências entre contas próprias (`banking.transfer_link`), lançamentos avulsos marcados como `own_transfer` e candidatos sugeridos (pares de sinais opostos em contas distintas em até `+/- 3` dias ou lançamentos com indício textual de mesma titularidade).

**Query Parameters:** `from` (`YYYY-MM-DD`, opcional), `to` (`YYYY-MM-DD`, opcional).

**Respostas:**
- `200 OK` — `InternalTransfersOverviewResponse`
- `400 Bad Request` — `ProblemDetails` (`code: "invalid_transfer_query"`)
- `401 Unauthorized`

```json
{
  "linkedCount": 3,
  "markedSingleCount": 0,
  "candidatesCount": 1,
  "neutralizedOutflowCents": 310000,
  "neutralizedInflowCents": 310000,
  "linkedPairs": [
    {
      "linkId": "0195b000-0000-7000-8000-000000000100",
      "linkedAt": "2026-03-06T12:00:00Z",
      "amountCents": 260000,
      "outflow": {
        "transactionId": "0195b000-0000-7000-8000-000000000101",
        "accountId": "0195b000-0000-7000-8000-000000000002",
        "accountName": "Conta corrente",
        "institutionName": "Banco Aurora",
        "occurredOn": "2026-03-06",
        "description": "Pix para Banco Siriema",
        "amountCents": -260000
      },
      "inflow": {
        "transactionId": "0195b000-0000-7000-8000-000000000102",
        "accountId": "0195b000-0000-7000-8000-000000000003",
        "accountName": "Conta corrente",
        "institutionName": "Banco Siriema",
        "occurredOn": "2026-03-06",
        "description": "Pix de Banco Aurora",
        "amountCents": 260000
      }
    }
  ],
  "candidates": []
}
```

### `POST /api/v1/transfers/detect`
Reexecuta a detecção determinística de transferências internas e conciliação na família autenticada.
- `200 OK`: `{ "newlyLinkedCount": 1, "totalActiveLinks": 4, "remainingCandidatesCount": 0 }`

### `POST /api/v1/transfers/link`
Vincula manualmente duas transações de contas próprias distintas (`outflow.amountCents < 0` e `inflow.amountCents == -outflow.amountCents`).
- **Body:** `{ "outflowTransactionId": "uuid", "inflowTransactionId": "uuid" }`
- **Respostas:** `201 Created` (`LinkedTransferPairDto`), `400 Bad Request` (`code: "invalid_transfer_link"`), `404 Not Found` (`code: "transaction_not_found"`), `409 Conflict` (`code: "transfer_already_linked"`).

### `DELETE /api/v1/transfers/links/{linkId}`
Desativa um vínculo de transferência interna e reclassifica as duas pontas.
- **Respostas:** `204 No Content`, `404 Not Found`.

### `POST /api/v1/transfers/mark-own`
Marca (ou desmarca) uma transação individual como transferência própria (`own_transfer`) via camada append-only `banking.adjustment` (`field_name = 'kind'`), útil quando apenas um dos bancos foi importado.
- **Body:** `{ "transactionId": "uuid", "isOwnTransfer": true, "reason": "Transferencia para conta propria externa" }`
- **Respostas:** `200 OK` (`{ "transactionId": "uuid", "effectiveKind": "own_transfer", "adjustmentId": "uuid" }`), `400 Bad Request` (`code: "invalid_transfer_mark"`), `404 Not Found` (`code: "transaction_not_found"`).

---

## 3. Radar de Assinaturas, Recorrências e Aumentos Silenciosos (`Planning`)

### `GET /api/v1/planning/subscriptions`

Analisa até 6 meses de histórico para detectar cobranças recorrentes, aumentos silenciosos de preço (alta `>= R$ 1,00` e `>= 3%` sobre o patamar anterior) e montar o calendário cronológico dos próximos vencimentos.

**Query Parameter:** `month` (`YYYY-MM`, opcional).

**Respostas:**
- `200 OK` — `SubscriptionsRadarResponse`
- `400 Bad Request` — `ProblemDetails` (`code: "invalid_subscriptions_query"`)
- `401 Unauthorized`

```json
{
  "month": "2026-03",
  "monthlyTotalCents": 26011,
  "annualTotalCents": 312132,
  "activeCount": 3,
  "priceIncreaseCount": 1,
  "annualizedIncreaseImpactCents": 12000,
  "subscriptions": [
    {
      "merchantNormalized": "streaming cine",
      "displayName": "Streaming Cine+",
      "category": "services",
      "categoryLabel": "Serviços e assinaturas",
      "estimatedMonthlyCents": 4990,
      "estimatedAnnualCents": 59880,
      "occurrences": 3,
      "monthsDetected": 3,
      "lastChargedOn": "2026-03-19",
      "averageDayOfMonth": 19,
      "possiblyUnused": true,
      "unusedReason": "Cobrança recorrente automática; revise se ainda utiliza este serviço.",
      "previousAmountCents": 3990,
      "currentAmountCents": 4990,
      "priceChangeCents": 1000,
      "priceChangePercent": 25.06,
      "hasPriceIncrease": true,
      "nextExpectedOn": "2026-04-19",
      "daysUntilNextCharge": 22,
      "cadence": "monthly",
      "preferenceStatus": null
    }
  ],
  "priceIncreases": [
    {
      "merchantNormalized": "streaming cine",
      "displayName": "Streaming Cine+",
      "previousAmountCents": 3990,
      "currentAmountCents": 4990,
      "increaseCents": 1000,
      "increasePercent": 25.06,
      "annualImpactCents": 12000,
      "detectedOn": "2026-03-19"
    }
  ],
  "dueCalendar": [
    {
      "merchantNormalized": "streaming cine",
      "displayName": "Streaming Cine+",
      "expectedOn": "2026-04-19",
      "daysUntilDue": 22,
      "expectedAmountCents": 4990,
      "status": "upcoming"
    }
  ],
  "ignoredMerchants": []
}
```

> **Compatibilidade:** `GET /api/v1/planning/overview` preserva todos os campos existentes de `subscriptions` e passa a incluir os campos adicionais de variação de preço e próximo vencimento. Além disso, `POST /api/v1/planning/evaluate-alerts` emite alerta deduplicado (`kind: "subscription_price_increase"`) quando detecta aumento silencioso ativo no mês.

### `PUT /api/v1/planning/subscriptions/preferences`
Permite confirmar uma assinatura, ajustar seu dia esperado ou silenciar falsos positivos/cancelamentos.
- **Body:** `{ "merchantNormalized": "streaming cine", "status": "confirmed|ignored|canceled", "expectedDay": 19, "notes": "Plano anualizado" }`
- **Respostas:** `200 OK` (`SubscriptionPreferenceDto`), `400 Bad Request` (`code: "invalid_subscription_preference"`).

---

## 4. Reserva de Emergência Guiada (`Planning`)

### `GET /api/v1/planning/emergency-reserve`

Calcula a reserva de emergência recomendada em **3, 6 e 12 meses** exclusivamente sobre a média mensal de gastos **Essenciais** (`essential`), cruzando com saldos em poupança e/ou meta vinculada.

**Respostas:** `200 OK` (`EmergencyReserveResponse`), `401 Unauthorized`.

```json
{
  "monthlyEssentialBaselineCents": 235000,
  "monthsAnalyzed": 3,
  "selectedTargetMonths": 6,
  "targetCents": 1410000,
  "currentReserveCents": 1500000,
  "missingCents": 0,
  "progressPercent": 106.38,
  "coveredMonths": 6.38,
  "savingsAccountsBalanceCents": 1500000,
  "linkedGoalId": null,
  "linkedGoalName": null,
  "includeSavingsAccounts": true,
  "monthlyContributionCents": null,
  "suggestedMonthlyCents": 0,
  "estimatedMonthsToTarget": 0,
  "tiers": [
    {
      "months": 3,
      "label": "3 meses (colchão inicial)",
      "recommendedProfile": "Renda muito estável ou primeira etapa da reserva",
      "targetCents": 705000,
      "missingCents": 0,
      "progressPercent": 100.0,
      "isReached": true,
      "estimatedMonthsToReach": 0
    },
    {
      "months": 6,
      "label": "6 meses (recomendado)",
      "recommendedProfile": "CLT e famílias com custos fixos moderados",
      "targetCents": 1410000,
      "missingCents": 0,
      "progressPercent": 100.0,
      "isReached": true,
      "estimatedMonthsToReach": 0
    },
    {
      "months": 12,
      "label": "12 meses (proteção ampliada)",
      "recommendedProfile": "Autônomos, PJ ou renda variável",
      "targetCents": 2820000,
      "missingCents": 1320000,
      "progressPercent": 53.19,
      "isReached": false,
      "estimatedMonthsToReach": 6
    }
  ]
}
```

> `includeSavingsAccounts: true` soma os saldos das contas `savings` ao `currentCents` da meta vinculada; use `false` quando a meta já espelhar a mesma conta poupança, para não contar o dinheiro duas vezes.

### `PUT /api/v1/planning/emergency-reserve`
Salva a preferência de meses (`3`, `6` ou `12`), vínculo opcional com meta (`goalId` ou `createGoalIfMissing: true`), inclusão de contas poupança e aporte mensal planejado.
- **Body:** `{ "targetMonths": 6, "goalId": null, "createGoalIfMissing": false, "includeSavingsAccounts": true, "monthlyContributionCents": 40000 }`
- **Respostas:** `200 OK` (`EmergencyReserveResponse`), `400 Bad Request` (`code: "invalid_emergency_reserve"`), `404 Not Found` (`code: "goal_not_found"`).

---

## 5. Paçoca Determinística Offline/Backend e Sugestão de Regras (`Assistant` & `Categorization`)

### `GET /api/v1/assistant/monthly-closing` ("Resumo da Toca")

Gera o fechamento mensal determinístico comparando o mês consultado contra a **média dos 3 meses anteriores** e contra a **regra 50/30/20**, sem depender de LLM externo.

**Query Parameter:** `month` (`YYYY-MM`, opcional).

**Respostas:** `200 OK` (`MonthlyClosingResponse`), `400 Bad Request` (`code: "invalid_monthly_closing_query"`), `401 Unauthorized`.

```json
{
  "month": "2026-03",
  "spentCents": 348500,
  "receivedCents": 705000,
  "leftoverCents": 356500,
  "threeMonthAverageSpentCents": 339200,
  "threeMonthAverageReceivedCents": 620000,
  "threeMonthAverageLeftoverCents": 280800,
  "baselineMonthsCount": 2,
  "spentVsAverageDeltaCents": 9300,
  "spentVsAverageDeltaPercent": 2.74,
  "rule503020": {
    "needsCents": 252000,
    "wantsCents": 96500,
    "savingsCents": 356500,
    "needsPercent": 35.74,
    "wantsPercent": 13.69,
    "savingsPercent": 50.57,
    "needsDeviationPoints": -14.26,
    "wantsDeviationPoints": -16.31,
    "savingsDeviationPoints": 30.57
  },
  "categoryVariances": [
    {
      "category": "food",
      "categoryLabel": "Alimentação",
      "monthSpentCents": 102500,
      "threeMonthAverageCents": 98000,
      "deltaCents": 4500,
      "deltaPercent": 4.59
    }
  ],
  "summaryText": "Resumo da Toca (2026-03): você recebeu R$ 7.050,00 e gastou R$ 3.485,00, fechando com sobra de R$ 3.565,00...",
  "highlights": [
    "Gastos ficaram 2,7% acima da média recente.",
    "Poupança/sobra atingiu 50,6% da renda (acima da meta de 20%)."
  ],
  "numbersCited": [
    { "label": "Receitas (2026-03)", "amountCents": 705000, "formatted": "R$ 7.050,00" }
  ]
}
```

### `POST /api/v1/assistant/simulate-purchase` (Simulador "Cabe no bolso?")

Simula deterministicamente o impacto de uma compra à vista ou parcelada (`1..48` parcelas, divisão exata de centavos sem perda) sobre o fluxo de caixa mensal projetado, parcelas futuras já contratadas no cartão e aportes sugeridos das metas ativas.

- **Body:**
```json
{
  "description": "Geladeira Nova",
  "totalAmountCents": 360000,
  "installments": 10,
  "firstChargeMonth": "2026-04",
  "category": "shopping",
  "essentiality": "important"
}
```
- **Respostas:** `200 OK` (`PurchaseSimulationResponse`), `400 Bad Request` (`code: "invalid_purchase_simulation"`), `401 Unauthorized`.
- **Vereditos (`verdict`):**
  - `"fits"`: sobra projetada positiva em todos os meses mesmo após reservar o aporte mensal das metas ativas.
  - `"tight"`: cabe na receita menos despesas regulares/parcelas atuais, mas reduz a folga destinada às metas ativas ou estoura orçamento da categoria.
  - `"does_not_fit"`: gera saldo mensal projetado negativo em ao menos um mês; retorna `recommendedInstallments` (quando um prazo maior até 24x couber) e `monthsToSaveInCash`.

```json
{
  "description": "Geladeira Nova",
  "totalAmountCents": 360000,
  "installments": 10,
  "firstInstallmentCents": 36000,
  "standardInstallmentCents": 36000,
  "exactInstallmentsSumCents": 360000,
  "firstChargeMonth": "2026-04",
  "verdict": "fits",
  "verdictLabel": "Cabe no bolso com folga",
  "summaryText": "Simulação \"Geladeira Nova\" (em 10x de R$ 360,00 (total R$ 3.600,00)): Cabe no bolso com folga...",
  "estimatedMonthlyIncomeCents": 648333,
  "baselineMonthlyExpensesCents": 300000,
  "activeGoalsMonthlyCommitmentCents": 50000,
  "categoryBudgetLimitCents": null,
  "exceedsCategoryBudget": false,
  "recommendedInstallments": 10,
  "monthsToSaveInCash": 2,
  "monthlyTimeline": [
    {
      "month": "2026-04",
      "installmentNumber": 1,
      "simulatedInstallmentCents": 36000,
      "existingCardCommitmentsCents": 42000,
      "projectedLeftoverBeforePurchaseCents": 306333,
      "projectedLeftoverAfterPurchaseCents": 270333,
      "projectedFreeAfterGoalsCents": 220333,
      "exceedsCategoryBudget": false
    }
  ],
  "numbersCited": [
    { "label": "Valor total simulado", "amountCents": 360000, "formatted": "R$ 3.600,00" }
  ]
}
```

### `GET /api/v1/rules/suggestions` e `GET /api/v1/assistant/rule-suggestions`

Detecta estabelecimentos/CNPJs nos quais a pessoa aplicou **correções manuais repetidas** (`>= 2` transações distintas via `banking.adjustment` não desfeitas com mesma classificação) e que ainda não possuem regra ativa na camada `'user'` (`categorization.rule`).

- **Query Parameter:** `minOccurrences` (`int`, opcional, padrão `2`, `2..20`).
- **Resposta `200 OK`:** `RuleSuggestionsListResponse` (`items` contendo `suggestionKey`, `suggestedName`, `matchCnpj`, `merchantNormalized`, `category`, `categoryLabel`, `essentiality`, `brand`, `manualCorrectionsCount`, `matchingTransactionsCount`, `sampleTransactionIds`, `explanation`).

### `POST /api/v1/rules/suggestions/apply`

Confirma uma sugestão de regra por correções repetidas, criando a regra na camada `'user'` e reclassificando automaticamente as transações sem sobrescrever ajustes manuais.

- **Body:** `{ "matchCnpj": null, "merchantNormalized": "armarinho estrela", "category": "shopping", "essentiality": "flexible", "brand": null, "name": "Regra para armarinho estrela", "priority": 100 }`
- **Respostas:** `201 Created` (`RuleMutationResponse`), `400 Bad Request` (`code: "invalid_rule_suggestion"`), `409 Conflict` (`code: "rule_already_exists"`).

---

## 6. Dossiê IRPF — Despesas Dedutíveis e Exportação Estruturada (`Banking`)

### `GET /api/v1/irpf/dossier`

Consolida as despesas dedutíveis e candidatas de **Saúde** (`health`) e **Educação** (`education`) do ano-calendário (`year`, padrão ano atual), separando itens confirmados, sugestões prováveis (consultas, clínicas, hospitais, ensino formal), sugestões que exigem revisão de comprovante fiscal (farmácia, academia, livraria, cursos livres) e itens explicitamente descartados.

- **Query Parameter:** `year` (`int`, opcional, `1900..2100`).
- **Respostas:** `200 OK` (`IrpfDossierResponse`), `400 Bad Request` (`code: "invalid_irpf_year"`), `401 Unauthorized`.

### `PUT /api/v1/irpf/deductions/{transactionId}`

Marca ou atualiza a elegibilidade IRPF de uma despesa da família.
- **Body:**
```json
{
  "isDeductible": true,
  "deductionCategory": "health",
  "beneficiaryKind": "titular",
  "hasReceipt": true,
  "notes": "Nota fiscal médica conferida"
}
```
- **Respostas:** `200 OK` (`IrpfDossierItemDto`), `400 Bad Request` (`code: "invalid_irpf_deduction"`), `404 Not Found` (`code: "transaction_not_found"`).

### `DELETE /api/v1/irpf/deductions/{transactionId}`

Remove a marcação manual de IRPF da transação (retornando ao estado automático).
- **Respostas:** `204 No Content`, `404 Not Found`.

### Exportações estruturadas do Dossiê IRPF
- `GET /api/v1/export/irpf.json?year=YYYY` — arquivo `application/json; charset=utf-8` (`granapaca-dossie-irpf-YYYY.json`).
- `GET /api/v1/export/irpf.csv?year=YYYY` — arquivo `text/csv; charset=utf-8` com BOM UTF-8, separador `;`, neutralização contra *CSV formula injection* e valores monetários formatados em padrão brasileiro (`granapaca-dossie-irpf-YYYY.csv`).
- `GET /api/v1/export/irpf.html?year=YYYY` — relatório `text/html; charset=utf-8` pronto para impressão/PDF pelo navegador, com codificação HTML segura.
