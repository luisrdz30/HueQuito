// Código personal del comensal y tarjetas de Google Wallet (una por hueca).
// La fuente de verdad siempre es Firestore: la tarjeta del Wallet solo muestra
// los sellos que tiene el usuario y el mismo QR que ve en la app.
const crypto = require('node:crypto');

// Sin letras ni números que se confundan al dictarlos (0/O, 1/I/L)
const ALFABETO = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const LARGO_CODIGO = 10;
const PREFIJO_QR = 'HQM:';
const CODIGO_VALIDO = new RegExp(`^[${ALFABETO}]{${LARGO_CODIGO}}$`);

const COLOR_HUEQUITO = '#D35436';
const LOGO_HUEQUITO = 'https://huequito-b091a.web.app/icons/Icon-512.png';
const WALLET_API = 'https://walletobjects.googleapis.com/walletobjects/v1';
const WALLET_SCOPE = 'https://www.googleapis.com/auth/wallet_object.issuer';

function nuevoCodigo(aleatorio = crypto.randomInt) {
  let codigo = '';
  for (let i = 0; i < LARGO_CODIGO; i++) codigo += ALFABETO[aleatorio(ALFABETO.length)];
  return codigo;
}

/** "HQM:ABCDE23456" o el código solo (escrito a mano) -> "ABCDE23456"; null si no es válido. */
function leerCodigo(texto) {
  if (typeof texto !== 'string') return null;
  let limpio = texto.trim().toUpperCase();
  if (limpio.startsWith(PREFIJO_QR)) limpio = limpio.slice(PREFIJO_QR.length);
  limpio = limpio.replace(/[\s-]/g, '');
  return CODIGO_VALIDO.test(limpio) ? limpio : null;
}

const valorQr = (codigo) => `${PREFIJO_QR}${codigo}`;

/** "ABCDE23456" -> "ABCDE-23456", más fácil de leer en voz alta. */
const codigoLegible = (codigo) => `${codigo.slice(0, 5)}-${codigo.slice(5)}`;

// Los IDs de Wallet solo aceptan letras, números, punto, guion y guion bajo
const idSeguro = (texto) => String(texto).replace(/[^A-Za-z0-9._-]/g, '_');
const idClase = (issuerId, huecaId) => `${issuerId}.hueca_${idSeguro(huecaId)}`;
const idObjeto = (issuerId, uid, huecaId) => `${issuerId}.u_${idSeguro(uid)}_${idSeguro(huecaId)}`;

function metaSellos(hueca) {
  const tarjeta = (hueca && hueca.loyaltyCard) || {};
  const meta = Number(tarjeta.maxStamps ?? tarjeta.targetStamps ?? 5);
  return Number.isFinite(meta) && meta > 0 ? Math.round(meta) : 5;
}

function textoPremio(hueca) {
  const tarjeta = (hueca && hueca.loyaltyCard) || {};
  const premio = tarjeta.rewardText ?? tarjeta.reward ?? '';
  if (premio && typeof premio === 'object') return String(premio.es || Object.values(premio)[0] || '');
  return String(premio || '');
}

function logoHueca(hueca) {
  const imagenes = Array.isArray(hueca && hueca.images) ? hueca.images : [];
  const primera = imagenes.find((u) => typeof u === 'string' && u.startsWith('https://'));
  return primera || LOGO_HUEQUITO;
}

/** Clase de tarjeta de una hueca: nombre, logo y color. */
function claseHueca(issuerId, huecaId, hueca) {
  return {
    id: idClase(issuerId, huecaId),
    issuerName: 'HueQuito',
    programName: String((hueca && hueca.name) || 'Hueca de Quito').slice(0, 60),
    programLogo: {
      sourceUri: { uri: logoHueca(hueca) },
      contentDescription: { defaultValue: { language: 'es', value: `Logo de ${hueca && hueca.name || 'la hueca'}` } },
    },
    hexBackgroundColor: COLOR_HUEQUITO,
    countryCode: 'EC',
    reviewStatus: 'UNDER_REVIEW',
    multipleDevicesAndHoldersAllowedStatus: 'ONE_USER_ALL_DEVICES',
  };
}

function puntosObjeto(sellos, meta) {
  return { label: 'Sellos', balance: { string: `${Math.max(0, sellos)}/${meta}` } };
}

/** Tarjeta de un usuario en una hueca. El QR es el mismo en todas sus tarjetas y en la app. */
function objetoUsuario({ issuerId, uid, huecaId, hueca, codigo, nombre, sellos }) {
  const meta = metaSellos(hueca);
  const premio = textoPremio(hueca);
  return {
    id: idObjeto(issuerId, uid, huecaId),
    classId: idClase(issuerId, huecaId),
    state: 'ACTIVE',
    accountId: codigoLegible(codigo),
    accountName: String(nombre || 'Comensal HueQuito').slice(0, 40),
    loyaltyPoints: puntosObjeto(sellos, meta),
    barcode: { type: 'QR_CODE', value: valorQr(codigo), alternateText: codigoLegible(codigo) },
    textModulesData: premio
      ? [{ id: 'premio', header: `Premio al juntar ${meta} sellos`, body: premio.slice(0, 200) }]
      : [],
    linksModuleData: {
      uris: [{ id: 'app', uri: 'https://huequito-b091a.web.app', description: 'Abrir HueQuito' }],
    },
  };
}

const base64url = (buffer) => Buffer.from(buffer).toString('base64url');

function firmarJwt(payload, clavePrivada) {
  const encabezado = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const cuerpo = base64url(JSON.stringify(payload));
  const firma = crypto.createSign('RSA-SHA256').update(`${encabezado}.${cuerpo}`).sign(clavePrivada);
  return `${encabezado}.${cuerpo}.${base64url(firma)}`;
}

/** Enlace "Agregar a Google Wallet": crea la clase y la tarjeta si todavía no existen. */
function enlaceGuardar({ cuenta, clase, objeto, origenes, ahora = Date.now() }) {
  const jwt = firmarJwt({
    iss: cuenta.client_email,
    aud: 'google',
    typ: 'savetowallet',
    iat: Math.floor(ahora / 1000),
    origins: origenes,
    payload: { loyaltyClasses: [clase], loyaltyObjects: [objeto] },
  }, cuenta.private_key);
  return `https://pay.google.com/gp/v/save/${jwt}`;
}

/** Token de acceso a la API de Wallet con la cuenta de servicio (sin librerías extra). */
async function tokenAcceso(cuenta, { fetchFn = fetch, ahora = Date.now() } = {}) {
  const iat = Math.floor(ahora / 1000);
  const asercion = firmarJwt({
    iss: cuenta.client_email,
    scope: WALLET_SCOPE,
    aud: 'https://oauth2.googleapis.com/token',
    iat,
    exp: iat + 3600,
  }, cuenta.private_key);
  const res = await fetchFn('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: asercion }),
  });
  if (!res.ok) throw new Error(`Token de Wallet: ${res.status}`);
  return (await res.json()).access_token;
}

/**
 * Cambia los sellos de una tarjeta ya guardada y manda un aviso al celular: si sumó sellos,
 * si completó la cartilla o si canjeó el premio.
 * Devuelve false si el usuario nunca guardó esa tarjeta (404).
 */
async function actualizarSellos({ token, objetoId, sellos, meta, sumados, nombreHueca, fetchFn = fetch }) {
  const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  const url = `${WALLET_API}/loyaltyObject/${encodeURIComponent(objetoId)}`;
  const res = await fetchFn(url, {
    method: 'PATCH',
    headers,
    body: JSON.stringify({ loyaltyPoints: puntosObjeto(sellos, meta) }),
  });
  if (res.status === 404) return false;
  if (!res.ok) throw new Error(`Actualizar tarjeta ${objetoId}: ${res.status}`);
  if (sumados !== 0) {
    let texto;
    if (sumados < 0) {
      texto = `Canjeaste tu premio en ${nombreHueca}. Ahora llevas ${sellos} de ${meta} sellos.`;
    } else if (sellos >= meta) {
      texto = `Completaste tu cartilla en ${nombreHueca}. Muestra esta tarjeta en el local para reclamar tu premio.`;
    } else {
      texto = `Sumaste ${sumados} ${sumados === 1 ? 'sello' : 'sellos'} en ${nombreHueca}. Llevas ${sellos} de ${meta}.`;
    }
    // El aviso es opcional: Google limita cuántos manda al día
    await fetchFn(`${url}/addMessage`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        message: { header: nombreHueca.slice(0, 60), body: texto, messageType: 'TEXT_AND_NOTIFY' },
      }),
    }).catch(() => {});
  }
  return true;
}

module.exports = {
  ALFABETO,
  PREFIJO_QR,
  nuevoCodigo,
  leerCodigo,
  valorQr,
  codigoLegible,
  idClase,
  idObjeto,
  metaSellos,
  textoPremio,
  claseHueca,
  objetoUsuario,
  firmarJwt,
  enlaceGuardar,
  tokenAcceso,
  actualizarSellos,
};
