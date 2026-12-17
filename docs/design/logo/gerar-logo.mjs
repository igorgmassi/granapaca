// Gera logo, símbolo e ícones do GranaPaCá em SVG (Opção 1 — Monograma Geométrico "G" + Paca).
// Uso: node docs/design/logo/gerar-logo.mjs
import { readFileSync, writeFileSync } from "node:fs";

const T = JSON.parse(readFileSync(new URL("../tokens/tokens.json", import.meta.url), "utf8"));
const CL = T.cor.esquema.claro;
const ES = T.cor.esquema.escuro;
const SANS = `'Outfit', '${T.tipografia.familias.marca}', '${T.tipografia.familias.interface}', system-ui, -apple-system, sans-serif`;

const FLAME_TOPO = "#F25C19";
const TERRACOTA_BASE = CL.primary; // #A84C19
const CREME = CL.surface; // #FAF8F5
const OBSIDIANA_TEXTO = ES.surface; // #14110F

// ---------- Monograma Geométrico "G" + Paca em espaço negativo (quadro mestre 256x256) ----------
// Coordenadas sincronizadas 1:1 com GranaPacaMonogramPainter (app/lib/theme/pacoca_mascot.dart).
const MONOGRAMA_G =
  "M218.95 125 " +
  "A91 91 0 0 1 37 128 " +
  "A91 91 0 0 1 198.72 70.73 " +
  "L176.96 88.35 " +
  "A63 63 0 0 0 160.45 74.02 " +
  "C163.2 64.5 158.4 55.2 149.8 55 " +
  "C142 54.8 137.2 60 135.6 65.8 " +
  "C113.5 65.5 85 77.5 67.2 98.2 " +
  "C59.6 107.2 60 120.2 69.2 127 " +
  "C77.8 133 91.2 131.8 99.4 137.4 " +
  "C109.4 144.4 109 167.2 97.5 183.13 " +
  "A63 63 0 0 0 187.22 149.5 " +
  "L153 149.5 L153 125 Z";

// 1 olho + 3 pintas características da paca dentro da silhueta em espaço negativo.
const OLHO_E_PINTAS = [
  [103.5, 97.5, 6.6],
  [147.5, 108.5, 6.3],
  [132.5, 134.5, 6.3],
  [144.5, 159.0, 6.3],
];

const OLHO_E_PINTAS_FAVICON = [
  [103.5, 97.5, 7.2],
  [147.5, 108.5, 6.9],
  [132.5, 134.5, 6.9],
  [144.5, 159.0, 6.9],
];

function gradienteFlame(id, c1 = FLAME_TOPO, c2 = TERRACOTA_BASE) {
  return (
    `<linearGradient id="${id}" x1="1" y1="0" x2="0" y2="1">` +
    `<stop offset="0%" stop-color="${c1}"/>` +
    `<stop offset="100%" stop-color="${c2}"/>` +
    `</linearGradient>`
  );
}

function monogramaPositivo(cor, pontos = OLHO_E_PINTAS) {
  const circulos = pontos
    .map(([cx, cy, r]) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${cor}"/>`)
    .join("");
  return `<path d="${MONOGRAMA_G}" fill="${cor}"/>${circulos}`;
}

function escalaCentro(k, conteudo) {
  if (k === 1) return conteudo;
  return `<g transform="translate(128 128) scale(${k}) translate(-128 -128)">${conteudo}</g>`;
}

// Squircle monocromático com monograma vazado (preserva polaridade em carimbo e impressão).
function squircleMonoVazado(maskId, cor = "currentColor") {
  const furos = OLHO_E_PINTAS
    .map(([cx, cy, r]) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="#000"/>`)
    .join("");
  const mask =
    `<mask id="${maskId}">` +
    `<rect width="256" height="256" rx="60" fill="#fff"/>` +
    `<path d="${MONOGRAMA_G}" fill="#000"/>` +
    furos +
    `</mask>`;
  return {
    defs: mask,
    body: `<rect width="256" height="256" rx="60" fill="${cor}" mask="url(#${maskId})"/>`,
  };
}

// ---------- Lockup horizontal (Squircle G+Paca + Wordmark contínuo "GranaPaCá") ----------
const LOGO = {
  cor: { grana: OBSIDIANA_TEXTO, paca: FLAME_TOPO, fundo: null },
  escuro: { grana: CREME, paca: FLAME_TOPO, fundo: ES.surface },
  mono: { grana: "currentColor", paca: "currentColor", fundo: null },
};

function logo(nome, { respiro = false } = {}) {
  const c = LOGO[nome];
  const m = respiro ? 44 : 20;
  const W = 604;
  const H = 144;
  const vb = [-m, -m, W + 2 * m, H + 2 * m];
  const fundoCor = respiro ? CREME : c.fundo;
  const guia = respiro
    ? `<rect x="0" y="0" width="${W}" height="${H}" fill="none" stroke="${CL.outline}" stroke-width="1.5" stroke-dasharray="8 6"/>` +
      `<rect x="${-m + 2}" y="${-m + 2}" width="${W + 2 * m - 4}" height="${H + 2 * m - 4}" fill="none" stroke="${CL.error}" stroke-width="2" stroke-dasharray="10 6"/>`
    : "";

  let defs = "";
  let selo = "";
  const tx = "translate(8 8) scale(0.5)";
  if (nome === "mono") {
    const v = squircleMonoVazado("seloLogoMono", "currentColor");
    defs = `<defs>${v.defs}</defs>`;
    selo = `<g transform="${tx}">${v.body}</g>`;
  } else {
    const gid = respiro ? "flameRespiro" : `flame_${nome}`;
    defs = `<defs>${gradienteFlame(gid)}</defs>`;
    selo =
      `<g transform="${tx}">` +
      `<rect width="256" height="256" rx="60" fill="url(#${gid})"/>` +
      monogramaPositivo(CREME) +
      `</g>`;
  }

  return (
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vb.join(" ")}" role="img" aria-labelledby="t">` +
    `<title id="t">GranaPaCá</title>${defs}` +
    (fundoCor ? `<rect x="${vb[0]}" y="${vb[1]}" width="${vb[2]}" height="${vb[3]}" fill="${fundoCor}"/>` : "") +
    guia +
    selo +
    `<text x="166" y="100" font-family="${SANS}" font-size="80" font-weight="800" letter-spacing="-2.2">` +
    `<tspan fill="${c.grana}">Grana</tspan><tspan fill="${c.paca}">PaCá</tspan></text>` +
    `</svg>\n`
  );
}

// ---------- Símbolo e ícones multiplataforma (quadro 256x256) ----------
const svg256 = (titulo, corpo, defs = "") =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" role="img" aria-labelledby="t"><title id="t">${titulo}</title>${defs}${corpo}</svg>\n`;

const simboloSvg = () =>
  svg256(
    "Símbolo do GranaPaCá",
    `<rect width="256" height="256" rx="60" fill="url(#gSimbolo)"/>` + monogramaPositivo(CREME),
    `<defs>${gradienteFlame("gSimbolo")}</defs>`
  );

const iconeIosClaro = () =>
  svg256(
    "Ícone do GranaPaCá",
    `<rect width="256" height="256" fill="url(#gIosClaro)"/>` + monogramaPositivo(CREME),
    `<defs>${gradienteFlame("gIosClaro")}</defs>`
  );

const iconeIosEscuro = () =>
  svg256(
    "Ícone do GranaPaCá, aparência escura",
    `<rect width="256" height="256" fill="${ES.surfaceContainerLow}"/>` + monogramaPositivo("url(#gIosEscuro)"),
    `<defs>${gradienteFlame("gIosEscuro", "#FF6B2B", FLAME_TOPO)}</defs>`
  );

const iconeIosTingido = () =>
  svg256(
    "Ícone do GranaPaCá, aparência tingida",
    monogramaPositivo("#E4DFD9")
  );

// Android adaptativo: círculo seguro de 66 dp dentro de 108 dp (~61% do quadro -> escala 0.66).
const iconeAndroidFundo = () =>
  svg256(
    "Fundo do ícone adaptativo",
    `<rect width="256" height="256" fill="url(#gAndroidFundo)"/>`,
    `<defs>${gradienteFlame("gAndroidFundo")}</defs>`
  );

const iconeAndroidFrente = () =>
  svg256(
    "Frente do ícone adaptativo",
    escalaCentro(0.66, monogramaPositivo(CREME))
  );

const iconeAndroidMono = () =>
  svg256(
    "Ícone monocromático",
    escalaCentro(0.66, monogramaPositivo(CL.shadow))
  );

const faviconSvg = () =>
  svg256(
    "GranaPaCá",
    `<rect width="256" height="256" rx="60" fill="url(#gFavicon)"/>` +
      escalaCentro(1.03, monogramaPositivo(CREME, OLHO_E_PINTAS_FAVICON)),
    `<defs>${gradienteFlame("gFavicon")}</defs>`
  );

const ARQUIVOS = {
  "logo-cor.svg": logo("cor"),
  "logo-escuro.svg": logo("escuro"),
  "logo-mono.svg": logo("mono"),
  "logo-respiro.svg": logo("cor", { respiro: true }),
  "simbolo.svg": simboloSvg(),
  "icone-ios-claro.svg": iconeIosClaro(),
  "icone-ios-escuro.svg": iconeIosEscuro(),
  "icone-ios-tingido.svg": iconeIosTingido(),
  "icone-android-fundo.svg": iconeAndroidFundo(),
  "icone-android-frente.svg": iconeAndroidFrente(),
  "icone-android-mono.svg": iconeAndroidMono(),
  "favicon.svg": faviconSvg(),
};

const pasta = new URL("./", import.meta.url);
for (const [nome, conteudo] of Object.entries(ARQUIVOS)) writeFileSync(new URL(nome, pasta), conteudo);
console.log(`${Object.keys(ARQUIVOS).length} SVGs gravados em docs/design/logo`);
