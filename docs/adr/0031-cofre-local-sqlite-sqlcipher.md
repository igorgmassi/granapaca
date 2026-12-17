# ADR-031: Cofre local em SQLite (drift) com SQLCipher

- **Status:** Aceito
- **Data:** 2026-12-10

## Contexto

No modo local ("Só neste aparelho", ADR-030) e no cache offline da instância própria (ADR-007), o aplicativo Flutter persiste atualmente o estado inteiro em arquivos JSON monolíticos cifrados via `EncryptedCacheStore` (`app/lib/storage/encrypted_cache.dart`): `local_vault.enc` (para o namespace `local://device`) e `offline_snapshot.enc` (para o cache de servidor). A cifra atual usa `PureCrypto.seal` (HMAC-SHA256-CTR + Encrypt-then-MAC) com uma DEK de 32 bytes guardada em `keyStorage` isolado (`device_cache.key`) ou protegida por PIN em `wrapped_dek.enc` com PBKDF2-HMAC-SHA256 e AAD `granapaca.cache.dek.v1`.

Esse modelo atendeu bem à entrega inicial com zero dependências nativas, mas impõe limitações à medida que o histórico do usuário cresce (anos de lançamentos, notas NFC-e com itens, regras, orçamentos, metas e fila de mutações offline):

- **Reescrita integral a cada alteração:** qualquer lançamento manual, ajuste de categoria ou regra obriga serializar, cifrar e regravar todo o snapshot JSON em disco.
- **Consultas e filtros em memória:** paginação, busca por estabelecimento, agrupamentos por competência e relatórios mensais exigem carregar todo o conjunto na RAM ao abrir o app.
- **Evolução de esquema e integridade referencial:** migrações estruturais em JSON monolítico dependem de fallbacks defensivos no `fromJson`, sem índices, chaves estrangeiras nem transações ACID por registro.

## Decisão

Evoluir o armazenamento persistente local do aplicativo Flutter nas plataformas nativas (Android, iOS, Windows, macOS e Linux) de snapshots JSON cifrados monolíticos para **SQLite tipado com `drift` sobre SQLCipher**, preservando compatibilidade retroativa, isolamento de namespace e o fallback leve para Web:

1. **Motor relacional cifrado (`drift` + SQLCipher):**
   - Utilizar `drift` para definição de tabelas, índices por data/conta/categoria, migrações versionadas (`schemaVersion`) e consultas reativas no app.
   - Cifrar o banco em repouso página a página com **SQLCipher** (AES-256 + HMAC-SHA512, modo WAL), aplicando na abertura da conexão `PRAGMA temp_store = MEMORY;` e `PRAGMA cipher_memory_security = ON;` para garantir que nenhum dado financeiro, índice ou tabela temporária em texto claro toque o disco e que páginas liberadas em memória sejam zeradas.
   - Manter todos os valores monetários em inteiros `INTEGER` de centavos (ADR-013) e datas em ISO-8601 (ADR-015).

2. **Gestão de chaves e bloqueio por PIN/biometria:**
   - A chave de 256 bits do banco SQLCipher é armazenada no cofre seguro nativo do sistema operacional (Android Keystore, iOS/macOS Keychain, Windows DPAPI, Linux Secret Service/libsecret).
   - Quando o bloqueio local por PIN ou biometria estiver ativo, a chave do banco permanece envelopada por uma KEK derivada do PIN (mesmo princípio de `wrapped_dek.enc` com AAD versionado), sendo mantida apenas em memória enquanto a sessão estiver desbloqueada e zerada ao bloquear o app (`lockInMemory`).

3. **Isolamento estrito de namespace (RF-01):**
   - O modo local ("Só neste aparelho") usa um arquivo de banco dedicado (`local_vault.db`), completamente isolado do cache offline de instância própria (`offline_cache_<hash_servidor>.db`).
   - Ao trocar de servidor ou encerrar sessão em modo self-hosted, apenas o banco do namespace do servidor é limpo, sem risco de vazamento entre instâncias nem impacto sobre o cofre local.

4. **Migração atômica, idempotente e com rollback seguro:**
   - Na primeira inicialização após a atualização, o app detecta a presença de `local_vault.enc` e/ou `offline_snapshot.enc`, decifra o snapshot com o `EncryptedCacheStore` legado e importa todas as entidades (`banks`, `accounts`, `transactions`, `bills`, `rules`, `adjustments`, `splits`, `budgets`, `goals`, `pendingOutbox`, preferências) dentro de **uma única transação SQLite**.
   - Antes de concluir, valida contagens de registros e integridade (`PRAGMA integrity_check`) e grava o marcador de migração concluída.
   - Em caso de falha ou interrupção no meio do processo, a transação é revertida e os arquivos `.enc` originais permanecem intactos para nova tentativa; os arquivos legados só são removidos após confirmação da migração bem-sucedida.

5. **Fallback Web preservado (ADR-008):**
   - No modo demo Web (GitHub Pages), o app continua usando armazenamento exclusivamente em memória (`InMemoryCacheStorage` / banco em memória), sem exigir binários nativos do SQLCipher nem gravar dados persistentes no navegador.

## Alternativas consideradas

- **Manter apenas `EncryptedCacheStore` com JSON cifrado:** evita dependências FFI nativas, mas degrada tempo de abertura, consumo de RAM e risco de contenção de escrita conforme o volume de transações e itens de NFC-e aumenta.
- **SQLite sem SQLCipher, cifrando apenas colunas sensíveis em Dart:** simplifica o empacotamento nativo, porém expõe metadados, datas, valores e índices em texto claro no arquivo `.db`, enfraquecendo a proteção em backups do sistema operacional (ADR-007 e ADR-030).
- **Isar / ObjectBox / Hive:** oferecem persistência local rápida, mas apresentam histórico instável de manutenção multiplataforma em Flutter ou ausência de criptografia auditada equivalente ao SQLCipher e de SQL padrão para agregações financeiras.

## Consequências

- **O que fica mais fácil:** consultas mensais, filtros combinados, busca instantânea por estabelecimento, gravações incrementais ACID e evolução segura do esquema local sem reescrever o cofre inteiro.
- **O que fica mais difícil:** o build nativo das 5 plataformas desktop/mobile passa a empacotar a biblioteca nativa do SQLCipher (via `sqlcipher_flutter_libs` / `sqlite3`), exigindo validação na matriz de CI (`.github/workflows/app.yml`).
- **O que precisa ser feito:** manter o leitor legado de `EncryptedCacheStore` durante a janela de transição para garantir migração sem perda de dados, cobrir o processo de migração e rollback com testes automatizados no `app/` e integrar o novo cofre ao formato portátil `.gpaca` definido no ADR-032.
