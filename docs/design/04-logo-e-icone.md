# Parte 4: Logo e ícone

O logo oficial do **GranaPaCá** é a **Opção 1 — Monograma Geométrico "G" + Paca**: um selo *squircle* em degradê diagonal Flame Orange (`#F25C19` no canto superior direito → `#A84C19` Terracota na base esquerda) onde a letra geométrica **G** em creme alabastro (`#FAF8F5`) abraça, em espaço negativo, o perfil da paca com seu olho e o motivo das **3 pintas** limpas, 100% sem contorno preto. Ao lado do selo, o wordmark horizontal contínuo **GranaPaCá** (`Outfit ExtraBold`, sem mascote sobreposto ao texto) combina `Grana` em alto contraste e `PaCá` em Flame Orange. Todos os vetores mestres estão na pasta [`logo`](logo/).

- **Data:** 2026-11-10; atualizado para o Monograma Geométrico "G" + Paca (Opção 1 — Issue #97) em 2026-12-14
- **Para regenerar os SVGs:** `node docs/design/logo/gerar-logo.mjs` (sincronizado 1:1 no quadro mestre `256 × 256` com `GranaPacaMonogramPainter` em `app/lib/theme/pacoca_mascot.dart`)
- **Tipografia do wordmark:** `Outfit ExtraBold` (`w800`, com fallback para a família de marca de [`tokens.json`](tokens/tokens.json)) em composição contínua `GranaPaCá`, mantendo o rótulo semântico falado `'Grana PaCá'` para leitores de tela.

## Logo (Lockup Horizontal)

| Versão | Arquivo | Onde usar |
|---|---|---|
| <img src="logo/logo-cor.svg" width="380" alt="Logo colorido"> | `logo-cor.svg` | Fundo claro (`#FAF8F5`, `#F6F6F8` ou `#FFFFFF`): README, telas claras e materiais institucionais |
| <img src="logo/logo-escuro.svg" width="380" alt="Logo sobre fundo escuro"> | `logo-escuro.svg` | Fundo escuro (`#14110F` / `#09090B`) e tema escuro do app |
| <img src="logo/logo-mono.svg" width="380" alt="Logo monocromático"> | `logo-mono.svg` | Uma cor só (`currentColor`) com monograma vazado: impressão, carimbo e marca d'água |

**Destaques da evolução para a Opção 1 (Monograma G + Paca):**
- **Síntese geométrica imediata:** a parede interna da letra **G** desenha organicamente a orelha arredondada, o focinho suave e o pescoço da paca em espaço negativo, acompanhados de 1 olho + 3 pintas circulares positivas em `#FAF8F5`.
- **Wordmark horizontal contínuo (`GranaPaCá`):** separa o símbolo da tipografia, eliminando interferência sobre ascendentes/acentos e garantindo leitura nítida tanto na `AppBar` compacta (`compact: true`) quanto na abertura e no onboarding.
- **Consistência entre claro e escuro:** o selo *squircle* mantém exatamente o mesmo degradê Flame Orange (`#F25C19` → `#A84C19`) nos dois temas, variando apenas `Grana` (`#14110F` / `onSurface` no claro; `#FAF8F5` / `onSurface` no escuro) e `PaCá` (`#F25C19` / `scheme.primary`).

### Área de respiro

![Área de respiro do logo](logo/logo-respiro.svg)

A margem mínima livre ao redor do lockup equivale a 1/3 da altura do selo *squircle* (ou à altura da letra minúscula `a` do wordmark). Nenhum texto, divisor ou ícone vizinho deve invadir essa zona.

### Tamanhos mínimos

| Uso | Tela | Impressão |
|---|---|---|
| Lockup horizontal completo (`GranaPacaLogo`) | 120 px de largura (`compact: true` a partir de 30 px de selo) | 30 mm de largura |
| Abaixo disso | Usar apenas o símbolo/ícone (`RestingPacaMark` / `simbolo.svg`) | 8 mm × 8 mm |

## Símbolo e ícones multiplataforma

<img src="logo/simbolo.svg" width="140" alt="Símbolo do GranaPaCá">

O monograma **G + Paca** opera como símbolo autônomo em todas as plataformas (Flutter UI, Web/PWA, Android, iOS, macOS e Windows) a partir da mesma geometria vetorial `256 × 256`:

| iOS claro | iOS escuro | iOS tingido | Android (frente) | Android temático |
|---|---|---|---|---|
| <img src="logo/icone-ios-claro.svg" width="120" alt="Ícone iOS claro"> | <img src="logo/icone-ios-escuro.svg" width="120" alt="Ícone iOS escuro"> | <img src="logo/icone-ios-tingido.svg" width="120" alt="Ícone iOS tingido"> | <img src="logo/icone-android-frente.svg" width="120" alt="Frente do ícone Android"> | <img src="logo/icone-android-mono.svg" width="120" alt="Ícone Android monocromático"> |

| Arquivo / Destino | Plataforma | Especificação |
|---|---|---|
| `icone-ios-claro.svg` e `AppIcon.appiconset/*.png` (15 PNGs até `1024×1024`) | iOS | Quadrado *full-bleed* 100% opaco (`alpha = 255`, sem cantos transparentes) em degradê `#F25C19` → `#A84C19` + monograma `#FAF8F5`. |
| `icone-ios-escuro.svg` | iOS 18+ | Fundo Obsidiana `#1E1A17` + monograma em degradê Flame `#FF6B2B` → `#F25C19`. |
| `icone-ios-tingido.svg` | iOS 18+ | Monograma positivo claro (`#E4DFD9`) sobre fundo transparente para tingimento do sistema. |
| `icone-android-fundo.svg` + `icone-android-frente.svg` e `mipmap-*/ic_launcher.png` | Android | Camadas adaptativas (monograma na zona segura de `66/108 dp`) e *squircle* com respiro de 6% nos `mipmap-mdpi` (`48 px`) a `xxxhdpi` (`192 px`). |
| `icone-android-mono.svg` | Android 13+ | Camada monocromática para ícones temáticos do sistema. |
| `macos/.../app_icon_*.png` (`16` a `1024 px`) | macOS | *Squircle* compatível com o grid Apple HIG (margem externa de 9,5%). |
| `windows/runner/resources/app_icon.ico` | Windows | Arquivo `.ico` multi-resolução empacotando quadros `16`, `32`, `48`, `64` (DIB 32-bit) e `256 px` (PNG). |
| `favicon.svg`, `web/favicon.png` e `web/icons/Icon-*.png` | Web / PWA | `favicon.png` (`32×32`), `Icon-192.png` / `Icon-512.png` (*squircle*) e `Icon-maskable-192.png` / `Icon-maskable-512.png` (*full-bleed* opaco com monograma na zona segura de 80%). |

### Tamanhos pequenos

| 48 px | 24 px | Favicon 32 px | Favicon 16 px |
|---|---|---|---|
| <img src="logo/simbolo.svg" width="48" alt="Símbolo em 48 px"> | <img src="logo/simbolo.svg" width="24" alt="Símbolo em 24 px"> | <img src="logo/favicon.svg" width="32" alt="Favicon em 32 px"> | <img src="logo/favicon.svg" width="16" alt="Favicon em 16 px"> |

## Cores e contraste

| Par | Contraste WCAG 2.x |
|---|---|
| Logo claro: `"Grana"` (`#14110F` / `#111114`) sobre fundo claro (`#FAF8F5` / `#F6F6F8`) | 17,74:1 / 17,46:1 (AAA) |
| Logo claro: `"PaCá"` display (`#E84E10` no app / `#F25C19` no SVG) sobre fundo claro | 3,52:1 / 3,13:1 (AA texto grande `w800`) |
| Logo escuro: `"Grana"` (`#FAF8F5`) sobre Toca Noturna (`#14110F`) | 17,74:1 (AAA) |
| Logo escuro: `"PaCá"` (`#F25C19` no SVG / `#FF6B2B` no app) sobre fundo escuro (`#14110F` / `#09090B`) | 5,66:1 / 7,00:1 (AA / AAA) |
| Selo / Ícone claro: monograma creme (`#FAF8F5`) sobre base Terracota (`#A84C19`) | 5,34:1 (AA) |
| Ícone escuro: monograma Flame (`#FF6B2B`) sobre Obsidiana (`#1E1A17`) | 6,08:1 (AA) |

## Usos proibidos

- Separar `Grana` e `PaCá` com espaço em branco no wordmark visual ou sobrepor ilustrações sobre as letras.
- Adicionar contorno preto ao redor da paca, das 3 pintas ou da letra **G**.
- Exportar ícones iOS (`AppIcon.appiconset`) ou PWA `maskable` com cantos transparentes (devem ser 100% opacos).
- Distorcer a proporção `1:1` do selo, inverter a direção do degradê diagonal ou alterar a quantidade/posição das 3 pintas + olho.
- Exibir o lockup completo abaixo de 120 px de largura (nessa faixa, usar apenas o símbolo *squircle*).

## Próximo

[Parte 5](05-componentes.md): biblioteca de componentes.
