# Deploy gratuito ou de baixo custo do backend (.NET 10 + PostgreSQL 18)

Guia passo a passo para hospedar a sua própria instância do **GranaPaCá** fora de casa com custo zero (ou poucos reais por mês), mantendo a rede fechada por padrão e backup cifrado fora do servidor.

> **Principais recomendações de segurança:**
> 1. **Nunca exponha o PostgreSQL (`5432`) nem a API (`8080`) diretamente na internet.** Use o acesso privado via **Tailscale** (`127.0.0.1:8080` -> `*.ts.net`).
> 2. **Guarde `infra/secrets/master_key.txt` e a senha do `restic` fora da VM** (em um gerenciador de senhas). Sem eles, dados cifrados e backups não podem ser restaurados.
> 3. **Mantenha o 2FA (TOTP) ativo** na conta da instância ([ADR-024](../docs/adr/0024-2fa-com-totp.md)).

---

## 1. Escolha da infraestrutura

O `infra/compose.yaml` já é multi-arquitetura (`linux/amd64` e `linux/arm64`) e consome pouca memória (a API e o PostgreSQL 18 juntos ficam confortáveis em **1 GB a 2 GB de RAM**, com limites de `512m` por contêiner).

| Opção | Arquitetura | Custo típico | Observações |
|---|---|---|---|
| **Oracle Cloud Always Free (Ampere A1)** | `arm64` | R$ 0/mês | Até 4 OCPUs e 24 GB RAM gratuitos; recomenda-se usar 1–2 OCPUs e 6–12 GB RAM. **Atenção:** instâncias ociosas podem ser reclamadas pela Oracle (veja alerta abaixo). |
| **Oracle Cloud Always Free (AMD Micro)** | `amd64` | R$ 0/mês | 1 GB de RAM; exige **swap de 1–2 GB** para evitar OOM no sistema. |
| **VPS de entrada (ex.: Hetzner CAX11 / CX22)** | `arm64` ou `amd64` | ~€ 3,79–4,50/mês | Sem risco de reclamação por ociosidade e ótima previsibilidade. |
| **Mini-PC / Raspberry Pi em casa** | `arm64` ou `amd64` | Energia elétrica | Roda a mesma pilha sem abrir portas no roteador graças ao Tailscale. |

> **Alerta importante sobre a Oracle Cloud Always Free:** a Oracle pode encerrar instâncias *Always Free* consideradas ociosas (quando CPU, memória e rede ficam abaixo de 20% por 7 dias consecutivos). Nunca trate a VM como único lugar dos seus dados: configure o backup externo com `restic` antes de importar dados reais.

---

## 2. Criar e endurecer a VM (exemplo: Oracle Cloud Always Free)

1. **Crie a instância** no Oracle Cloud Console:
   - **Imagem:** Ubuntu 24.04 LTS (`aarch64` para Ampere A1, ou `x86_64` para Micro/VPS padrão).
   - **Chave SSH:** envie sua chave pública (`Ed25519`); desative login por senha.
   - **Disco de boot:** padrão (47 GB no Always Free é mais do que suficiente).
2. **Mantenha o firewall da nuvem fechado (Security List / NSG):**
   - Deixe apenas `22/tcp` (SSH) liberada temporariamente para o seu IP enquanto configura.
   - **Não abra** `8080/tcp` nem `5432/tcp`.
   - Se for usar apenas **Tailscale**, você também **não precisa abrir** `80/tcp` nem `443/tcp` — e depois pode restringir até a porta `22/tcp` apenas para a sua rede Tailscale.
3. **Conecte por SSH e ative atualizações automáticas + firewall no host:**

```bash
sudo apt-get update && sudo apt-get upgrade -y
sudo apt-get install -y curl git ufw unattended-upgrades fail2ban

sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22/tcp
sudo ufw --force enable
```

4. *(Somente se a VM tiver apenas 1 GB de RAM)* crie um arquivo de swap de 2 GB:

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
sudo swapon -a
```

---

## 3. Instalar Docker Engine (Compose v2) e Tailscale

### Docker Engine + Compose v2

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"
newgrp docker
docker compose version
```

### Tailscale

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

Siga o link exibido no terminal para autenticar a VM na sua *tailnet*. No painel administrativo do Tailscale (**DNS**), habilite **MagicDNS** e **HTTPS Certificates** (detalhes completos em [TAILSCALE.md](TAILSCALE.md)).

---

## 4. Subir API (.NET 10) + PostgreSQL 18 usando a imagem do `ghcr.io`

Em uma VM pequena, evite compilar a imagem `.NET` localmente: use a imagem multi-arch oficial publicada em `ghcr.io/igorgmassi/granapaca-api` (assinada via Sigstore/Cosign — [ADR-028](../docs/adr/0028-releases-multi-arch-sbom-e-assinatura.md)).

1. **Clone o repositório e gere os segredos:**

```bash
git clone https://github.com/igorgmassi/granapaca.git
cd granapaca/infra
./init-secrets.sh
cp .env.example .env
chmod 600 .env
```

2. **Edite `infra/.env`** conforme necessário (`TZ=America/Sao_Paulo`, e `PLUGGY_CLIENT_ID` / `PLUGGY_CLIENT_SECRET` se já tiver credenciais Pluggy; vazios sobem em modo Sintético).
3. **Crie um `infra/compose.override.yaml`** (ignorado pelo Git, sem alterar o `compose.yaml` versionado) apontando o serviço `api` para a imagem pré-construída do `ghcr.io` (uma release Git `v1.0.0` publica as tags OCI `1.0.0` e `1.0`, sem o prefixo `v`, ou `sha-...`):

```yaml
services:
  api:
    image: ghcr.io/igorgmassi/granapaca-api:1.0.0
    build: !reset null
```

*(Opcional, recomendado antes de atualizar para uma nova versão)* valide a assinatura da imagem com `cosign verify`:

```bash
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github\.com/igorgmassi/granapaca/\.github/workflows/release\.yml@" \
  ghcr.io/igorgmassi/granapaca-api:1.0.0
```

4. **Suba os contêineres e confira a saúde:**

```bash
docker compose up --detach --wait
curl --fail http://127.0.0.1:8080/health
curl --fail http://127.0.0.1:8080/api/v1/server-info
```

---

## 5. Expor a API apenas na sua rede privada (Tailscale)

Na VM, publique a porta local `127.0.0.1:8080` com HTTPS automático dentro da sua *tailnet*:

```bash
tailscale serve --bg http://127.0.0.1:8080
tailscale serve status
```

> **Nunca use `tailscale funnel`**, pois ele expõe o serviço na internet pública.

No celular ou desktop (conectado à mesma *tailnet*):

1. Teste `https://<nome-da-vm>.<sua-tailnet>.ts.net/health` no navegador ou terminal.
2. No app GranaPaCá (**Configurações -> Instância** ou tela inicial de conexão), informe `https://<nome-da-vm>.<sua-tailnet>.ts.net` (sem barra final) e conclua o setup com senha forte e **2FA TOTP**.
3. Opcionalmente, após confirmar acesso via Tailscale, remova a regra pública da porta `22/tcp` no firewall e use SSH apenas pelo IP da tailnet (`sudo ufw allow in on tailscale0 to any port 22 proto tcp && sudo ufw delete allow 22/tcp`).

Se precisar acessar a instância a partir de um dispositivo onde não seja possível instalar o Tailscale, consulte a opção avançada com **Caddy** e domínio próprio em [TAILSCALE.md](TAILSCALE.md#3-opção-avançada-domínio-público-com-caddy-composecaddyyaml).

---

## 6. Atualizações via `ghcr.io` (manual ou Watchtower restrito)

### Opção A: atualização controlada (recomendada)

Em dados financeiros, revisar a release notes e validar a assinatura antes de atualizar evita surpresas:

```bash
cd ~/granapaca/infra
# Atualize a tag em compose.override.yaml (ou faça pull de uma tag minor fixa)
docker compose pull api
docker compose up --detach --wait
```

### Opção B: Watchtower apenas para o serviço `api`

Se quiser atualização automática para uma tag acompanhada (ex.: `1.0` ou `latest`) usando **Watchtower**, **nunca** dê acesso irrestrito a todos os contêineres nem atualize o PostgreSQL (`db`) automaticamente sem testar migrações de versão principal.

1. Adicione a label no serviço `api` em `infra/compose.override.yaml`:

```yaml
services:
  api:
    image: ghcr.io/igorgmassi/granapaca-api:1.0
    build: !reset null
    labels:
      - "com.centurylinklabs.watchtower.enable=true"
```

2. Suba o Watchtower isolado em `compose.override.yaml` com `--label-enable` (só atualiza contêineres marcados) e checagem diária de madrugada:

```yaml
  watchtower:
    image: containrrr/watchtower:1.7.1
    restart: unless-stopped
    security_opt:
      - no-new-privileges:true
    environment:
      TZ: America/Sao_Paulo
      WATCHTOWER_LABEL_ENABLE: "true"
      WATCHTOWER_CLEANUP: "true"
      WATCHTOWER_SCHEDULE: "0 0 4 * * *"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
```

> **Cuidado com o `docker.sock`:** qualquer processo com acesso ao socket do Docker tem privilégios equivalentes a `root` no host. Prefira a **Opção A** (ou um `systemd timer` semanal com `docker compose pull` após `cosign verify`) se quiser reduzir a superfície de ataque.

---

## 7. Backup cifrado: servidor (`restic`) e portátil (`.gpaca`)

O GranaPaCá possui duas camadas complementares de backup — use ambas se rodar o servidor próprio:

### 7.1 Backup diário do servidor com `restic` (ADR-029)

1. Crie um bucket gratuito ou de baixo custo fora da VM — por exemplo **Cloudflare R2** (10 GB gratuitos/mês sem custo de egress) ou **Backblaze B2** (10 GB gratuitos).
2. Siga o passo a passo completo de [BACKUP.md](BACKUP.md) para inicializar o repositório, agendar o `systemd timer` (`./infra/backup/backup.sh`) e testar a restauração em outra máquina.
3. **Salve fora do bucket** (`Bitwarden`, `KeePassXC` ou cofre físico):
   - `infra/secrets/master_key.txt`
   - a senha `RESTIC_PASSWORD_FILE`

### 7.2 Backup portátil `.gpaca` no app (ADR-032)

Para ter uma segunda cópia portátil ou migrar entre modos (**Só neste aparelho** <-> **Instância própria**), exporte periodicamente um arquivo `.gpaca` diretamente pelo aplicativo. O `.gpaca` já sai comprimido e cifrado com **Argon2id + AES-256-GCM** usando a frase-senha escolhida por você, podendo ser guardado com segurança no celular, nuvem pessoal ou pendrive.

---

## Checklist final antes de usar com dados reais

- [ ] `infra/secrets/master_key.txt` e `RESTIC_PASSWORD_FILE` salvos em cofre externo à VM.
- [ ] Portas `5432` (PostgreSQL) e `8080` (API) **fechadas** no firewall da nuvem e no `ufw`.
- [ ] Acesso remoto funcionando via `https://*.ts.net` (`tailscale serve`, nunca `funnel`).
- [ ] **2FA TOTP** habilitado no usuário dono da instância.
- [ ] Primeiro backup `restic` executado e **restauração testada** conforme [BACKUP.md](BACKUP.md).
