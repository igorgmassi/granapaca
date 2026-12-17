# ADR-032: Backup cifrado portátil (`.gpaca`) e despesas compartilhadas local-first

- **Status:** Aceito
- **Data:** 2026-12-10

## Contexto

O GranaPaCá já conta com backup diário cifrado de servidor via `restic` (ADR-029), voltado exclusivamente para quem opera a instância própria com PostgreSQL 18 e volume `appdata`. No entanto, quem utiliza o modo **"Só neste aparelho"** (ADR-030) sobre o cofre local (ADR-031) precisa de um meio simples, seguro e portátil para:

1. **Guardar cópias de segurança fora do aparelho** (Google Drive, iCloud, pendrive, computador pessoal) ou migrar de celular sem expor um arquivo JSON em texto claro.
2. **Compartilhar despesas da casa ou do casal e fechar o acerto mensal** sem exigir a criação de um servidor central, conta em nuvem do projeto ou infraestrutura Docker.

## Decisão

Definir dois mecanismos complementares, ambos 100% **local-first**, auditáveis e independentes de servidor central:

### 1. Formato de backup portátil cifrado `.gpaca`

Diferente do `restic` (ADR-029, voltado a snapshots incrementais de servidor), o arquivo `.gpaca` é um artefato autocontido gerado e restaurado diretamente no aplicativo com 1 toque, protegido por frase-senha (*passphrase*) escolhida pela pessoa usuária:

- **Cabeçalho autenticado (AAD):** envelope versionado contendo identificador mágico (`GPACA`), versão do formato (`v1`), versão do esquema de dados, algoritmo de KDF (`argon2id`), parâmetros do KDF, salt aleatório de 16 bytes, nonce aleatório de 12 bytes e indicador de compressão (`gzip`). Todo o cabeçalho é autenticado como *Associated Authenticated Data* (AAD), impedindo adulteração de parâmetros ou downgrade.
- **Derivação de chave (`Argon2id`):** deriva uma chave de 256 bits a partir da frase-senha com parâmetros calibrados para dispositivos móveis (memória de 64 MiB, 3 iterações, paralelismo 1, salt único por exportação). Não existe chave mestra de recuperação: perder a frase-senha torna o arquivo irrecuperável por projeto.
- **Compressão e cifra (`gzip` + `AES-256-GCM`):** o payload JSON canônico (contas, lançamentos em centavos, ajustes, divisões, regras, orçamentos, metas e preferências — sem credenciais de terceiros) é compactado com `gzip` e cifrado com `AES-256-GCM` (tag de autenticação de 16 bytes).
- **Restauração atômica e validada:** ao importar um `.gpaca`, o app verifica magia, versão, tag GCM e integridade estrutural em memória/área temporária antes de iniciar a substituição transacional no cofre local (ADR-031), preservando o estado anterior em caso de senha incorreta ou arquivo corrompido.

### 2. Despesas compartilhadas e acerto mensal local-first (casal/casa)

Para organizar gastos divididos entre duas ou mais pessoas sem criar servidor central:

- **Modelo de rateio em centavos exatos (ADR-013):** qualquer despesa pode receber marcação de compartilhamento com lista de participantes e regra de divisão (igualitária 50/50, percentual ou valores fixos em centavos). Qualquer centavo residual de arredondamento é alocado de forma determinística no participante pagador ou na maior parcela, garantindo soma exata igual ao lançamento original.
- **Troca assíncrona de deltas cifrados via share sheet:** cada participante exporta um pacote delta compacto (mesmo envelope criptográfico `.gpaca` com frase-senha compartilhada do casal/casa ou chave pareada) e envia pelo canal que preferir (WhatsApp, AirDrop, e-mail, arquivo local). Cada item compartilhado carrega **UUIDv7** e chave determinística de deduplicação, tornando reimportações idempotentes e imunes a duplicidade.
- **Acerto mensal sem contaminar gastos (ADR-014):** o app calcula automaticamente o saldo líquido do mês ("quem deve quanto para quem") consolidando os lançamentos próprios e os deltas recebidos. O registro da quitação entra como movimento de acerto/transferência entre participantes, excluído dos totais de gasto por categoria para evitar dupla contagem.

## Alternativas consideradas

- **Usar JSON em texto claro para backup local:** simples de implementar, mas expõe todo o histórico financeiro se o arquivo for salvo em nuvem pessoal ou enviado por mensageiro.
- **Reaproveitar `restic` no celular:** exige binário de CLI, repositório remoto S3/SFTP configurado e conhecimento operacional incompatível com o público do modo "Só neste aparelho".
- **Criar um servidor de sincronização multiusuário hospedado pelo projeto (ou relay CRDT em nuvem):** viola o princípio de zero servidor central do GranaPaCá, introduz custo fixo de infraestrutura e concentra metadados financeiros de terceiros.
- **Usar apenas PBKDF2 com poucas iterações no `.gpaca`:** oferece menor resistência contra ataques offline por GPU/ASIC em comparação ao `Argon2id` quando o arquivo trafega em nuvens pessoais ou mensageiros.

## Consequências

- **O que fica mais fácil:** backup portátil com 1 toque em qualquer mídia, migração segura entre aparelhos (inclusive do modo local para instância própria) e divisão mensal de despesas entre casal ou moradores da casa com privacidade total.
- **O que fica mais difícil:** a sincronização de despesas compartilhadas não é em tempo real no modo sem servidor — depende do envio periódico do arquivo delta (ex.: semanal ou no fechamento do mês); conflitos de edição sobre o mesmo lançamento exigem resolução determinística por timestamp/versão ou escolha manual.
- **O que precisa ser feito:** implementar os codecs `.gpaca` (exportação/importação com `Argon2id` + `AES-256-GCM` + `gzip`) e o fluxo de acerto mensal no `app/` com testes de compatibilidade de formato, vetores de erro de senha/adulteração e verificação de soma exata em centavos.
