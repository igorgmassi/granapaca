# infra

Tudo para rodar a sua instância com um único `docker compose up`: API em .NET 10 + PostgreSQL 18, com segredos em Docker secrets e volume para anexos cifrados.

## Subir

Precisa só do Docker com o Compose v2, em amd64 ou arm64.

```bash
cd infra
./init-secrets.sh
cp .env.example .env
chmod 600 .env
docker compose up --build --detach --wait
```

Conferir se subiu:

```bash
curl http://127.0.0.1:8080/health
curl http://127.0.0.1:8080/api/v1/server-info
```

A API valida os segredos e aplica as migrações pendentes antes de atender. O `/health` responde `Healthy` quando ela e o banco estão no ar.

Se `PLUGGY_CLIENT_ID` e `PLUGGY_CLIENT_SECRET` ficarem vazios no `.env`, a instância sobe automaticamente em modo **Sintético** (`"providerMode": "synthetic"` em `/api/v1/server-info`), útil para testar sem conectar bancos reais. O `compose.yaml` também já expõe `PLUGGY_CLIENT_SECRET_FILE` para montar o segredo como Docker secret via `infra/secrets/pluggy_client_secret.txt` e `infra/compose.override.yaml` assim que habilitado no backend.

## Segurança na subida

- **Docker secrets:** `postgres_password` e `master_key` são gerados por `./init-secrets.sh` em `infra/secrets/` (pasta `0700`, ignorada pelo Git) e montados em `/run/secrets/`. Nenhuma senha entra em variáveis de ambiente nem vaza no `docker inspect`.
- **Recusa de configuração fraca:** a API recusa subir sem a chave mestra (`GRANAPACA_MASTER_KEY_FILE`) ou com senha fraca do banco.
- **Redes isoladas e portas:** o banco fica na rede `internal_db` (`internal: true`, sem acesso à internet e sem porta publicada), alcançável apenas pela API; a API escuta só em `127.0.0.1:8080` e compartilha a rede `proxy` apenas com o proxy reverso opcional (Caddy). Para acessar de outro aparelho, prefira rede privada (Tailscale).
- **Cabeçalhos de segurança e CORS com Caddy:** o `infra/caddy/Caddyfile` usa `?` (fallback adiado) em `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy` e `Cache-Control` (em `/api`) para não duplicar nem sobrescrever cabeçalhos emitidos pela API. O cabeçalho `Cross-Origin-Resource-Policy` usa `same-origin` por padrão; se habilitar `Cors:AllowedOrigins` na API atrás do Caddy, defina `GRANAPACA_CORP_POLICY=cross-origin` no `infra/.env` (caso contrário o navegador bloqueia respostas cross-origin mesmo após um preflight CORS válido).
- **Imagem e endurecimento:** `backend/Dockerfile` gera a API numa imagem chiseled, sem shell e sem root ([ADR-010](../docs/adr/0010-runtime-em-imagem-chiseled.md)), e os contêineres sobem com `no-new-privileges:true`, `cap_drop: [ALL]`, sistema de arquivos raiz somente leitura (`read_only: true`), limites de PIDs/memória e rotação de logs.

## O que fica onde

- **Banco:** volume `granapaca_pgdata` (`/var/lib/postgresql`).
- **Arquivos/anexos cifrados:** volume `granapaca_appdata` (`/var/lib/granapaca/files`).
- **Segredos locais:** `infra/secrets/postgres_password.txt` e `infra/secrets/master_key.txt`. Guarde uma cópia de `master_key.txt` fora da máquina; sem ela, segredos TOTP e payloads brutos cifrados não podem ser decifrados ([ADR-016](../docs/adr/0016-criptografia-de-campo-com-envelope.md)).
- `docker compose down` mantém os volumes; `docker compose down --volumes` apaga tudo.

## Atualizar

```bash
git pull
docker compose up --build --detach --wait
```

As migrações novas rodam na subida, e os volumes e segredos continuam os mesmos.

## Backup cifrado

Para configurar cópias diárias cifradas fora da máquina com `restic` e testar a restauração em máquina nova, siga [BACKUP.md](BACKUP.md).

## Guias de implantação e acesso

- [DEPLOY-GRATUITO.md](DEPLOY-GRATUITO.md) — passo a passo para hospedar a API `.NET 10` + `PostgreSQL 18` com custo gratuito ou baixo (Oracle Cloud Always Free, imagem no `ghcr.io`, Tailscale, atualizações e backup).
- [TAILSCALE.md](TAILSCALE.md) — acesso privado pela *tailnet* (`tailscale serve`) e proxy reverso opcional com Caddy.
- [BACKUP.md](BACKUP.md) — backup diário cifrado com `restic` e teste de restauração.
