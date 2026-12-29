# Fluxo Git e Release (Android e API)

Este documento descreve o fluxo de branches `feature/*` → `dev` → `release` → `main`, os gatilhos de CI/CD, o manifesto `latest.json` e a configuração dos 4 secrets `ANDROID_KEYSTORE_*` necessários para assinar o APK e permitir atualização por cima no Android sem desinstalar o app.

## 1. Fluxo de branches

```text
feature/* (ou fix/*)
        │  Pull Request (checks verdes + squash)
        ▼
       dev            ← integração contínua de funcionalidades
        │  Pull Request
        ▼
     release          ← estabilização e homologação (artifact + pré-release `homolog`)
        │  Pull Request (checks verdes + squash)
        ▼
       main           ← versão estável (APK assinado + `latest.json` na Release `latest` + imagem Docker)
        │
     vX.Y.Z           ← tag opcional de corte formal (Release versionada + Docker semver + Release `latest`)
```

### Regras de convivência
- Nunca faça push direto nem `force-push` na `main`.
- Toda alteração entra por Pull Request com checks verdes (`app-test`, `build-test`, `gitleaks`).
- Branches curtas seguem Conventional Commits (`feat/*`, `fix/*`, `ci/*`, `docs/*`).

## 2. O que cada workflow executa

| Workflow | Gatilhos | O que faz |
|---|---|---|
| `.github/workflows/app.yml` | `push` em `dev`, `release`, `main`; `pull_request` | Design tokens, `Color(0x...)`, `flutter analyze --fatal-infos`, `flutter test` e builds de plataforma quando `app/` muda |
| `.github/workflows/backend.yml` | `push` em `dev`, `release`, `main`; `pull_request` | `dotnet restore --locked-mode`, `dotnet build --no-restore`, `dotnet test --no-build` e auditoria de vulnerabilidades NuGet |
| `.github/workflows/secret-scan.yml` | `push` em `dev`, `release`, `main` e tags `v*.*.*`; `pull_request`; agendamento semanal | Varredura Gitleaks com regras customizadas do repositório |
| `.github/workflows/release.yml` | `push` em `release`, `main` e tags `v*.*.*`; `workflow_dispatch` (apenas API) | Em `push`, publica APK assinado + `.sha256` + `latest.json`; em `main` e tags `v*.*.*` também publica e assina (Cosign) a imagem multi-arch da API no GHCR. Em `workflow_dispatch`, executa apenas o job da API (`dry-run` por padrão ou publicação com `push: true` na `main`/tag) |

### Comportamento por destino no `release.yml`

| Referência | Release GitHub | Artifact do run | Publica Docker GHCR? | Sobrescreve `latest`? |
|---|---|---|---|---|
| `release` | Pré-release `homolog` (`--prerelease --latest=false`) | `granapaca-android-homolog-apk` (14 dias) | Não | Não |
| `main` | Release estável `latest` (`--latest`) | `granapaca-android-release-apk` (30 dias) | Sim | Sim |
| Tag `vX.Y.Z` | Release `vX.Y.Z` e atualização da Release `latest` | `granapaca-android-release-apk` (30 dias) | Sim | Sim |

## 3. Artefatos e formato de `latest.json`

Em cada publicação na `main` (ou tag `vX.Y.Z`), a Release `latest` recebe:
- `granapaca-v<version>.apk`
- `granapaca-v<version>.apk.sha256`
- `latest.json`

Exemplo ilustrativo do `latest.json`:

```json
{
  "version": "1.0.0",
  "buildNumber": 42,
  "commitSha": "0123456789abcdef0123456789abcdef01234567",
  "publishedAt": "2026-12-29T16:45:00Z",
  "apkUrl": "https://github.com/igorgmassi/granapaca/releases/download/latest/granapaca-v1.0.0.apk",
  "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "releaseNotes": "feat(app): resumo da entrega"
}
```

### Versionamento e `buildNumber`
- A versão base (`versionName`) vem de `version:` em `app/pubspec.yaml` (ou da tag `vX.Y.Z` em cortes formais).
- O `buildNumber` (`versionCode` no Android) é calculado como `max(build_do_pubspec, GITHUB_RUN_NUMBER)` e passado via `--build-number` no `flutter build apk --release`, garantindo crescimento contínuo em cada execução na `main`.
- Na branch `release`, tanto o nome do arquivo quanto o `versionName` usam `<base>-rc.<buildNumber>` (ex.: `granapaca-v1.0.0-rc.42.apk`) e a Release `latest` não é alterada.
- As Releases móveis `latest` e `homolog` têm a ref Git atualizada para o commit publicado e mantêm apenas o APK/checksum/manifesto vigentes; o histórico imutável de versões fica preservado nas Releases de tag `vX.Y.Z`.

## 4. Cadastro dos 4 secrets `ANDROID_KEYSTORE_*`

O job `release-android` exige os 4 secrets abaixo em **Settings → Secrets and variables → Actions** (nunca commitar keystore nem senhas no repositório). Se qualquer um estiver ausente ou contiver apenas espaços em branco, o workflow falha fechado e ainda valida pós-build via `apksigner` que o APK não foi assinado com `CN=Android Debug`. (A remoção definitiva do fallback local para keystore `debug` em `app/android/app/build.gradle.kts` é acompanhada na Issue `#235`.)

| Secret | Descrição |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Conteúdo do arquivo `.jks` codificado em Base64 (sem quebras de linha) |
| `ANDROID_KEYSTORE_PASSWORD` | Senha do arquivo keystore (`.jks`) |
| `ANDROID_KEY_ALIAS` | Alias da chave de assinatura dentro do keystore |
| `ANDROID_KEY_PASSWORD` | Senha da chave privada identificada pelo alias |

### Geração local da keystore (executar fora do repositório)

```bash
keytool -genkeypair -v \
  -keystore "$HOME/granapaca-release.jks" \
  -keyalg RSA \
  -keysize 4096 \
  -validity 10000 \
  -alias granapaca-release
```

Guarde o arquivo `.jks` e as senhas em um gerenciador de senhas com backup seguro. Para gerar o conteúdo Base64 a colar no secret `ANDROID_KEYSTORE_BASE64`:

- **macOS:** `base64 -i "$HOME/granapaca-release.jks" | tr -d '\n'`
- **Linux:** `base64 -w 0 "$HOME/granapaca-release.jks"`

Depois de cadastrar os 4 secrets no GitHub, apague qualquer arquivo temporário usado para transferência.

## 5. Como funciona a atualização Android por cima sem desinstalar

Para que o Android permita instalar uma nova versão por cima da instalação existente preservando os dados locais do usuário (cofre SQLCipher e preferências), três condições precisam se manter verdadeiras entre builds:

1. **Mesmo `applicationId`:** `io.github.igorgmassi.granapaca` (definido em `app/android/app/build.gradle.kts`).
2. **Mesma chave de assinatura:** perder ou trocar o arquivo `.jks` obriga a desinstalar o app antes de instalar uma versão assinada com outra chave.
3. **`versionCode` (`buildNumber`) crescente:** garantido pelo uso de `max(build_do_pubspec, GITHUB_RUN_NUMBER)` no workflow.

Antes de instalar, valide a integridade comparando o hash SHA-256 do APK baixado com o arquivo `.sha256` ou o campo `sha256` de `latest.json`.
