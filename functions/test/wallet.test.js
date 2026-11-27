// Pruebas del QR del comensal y de las tarjetas de Google Wallet. Se corren con: node --test
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const w = require('../wallet');

const { privateKey, publicKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const cuenta = {
  client_email: 'wallet@proyecto.iam.gserviceaccount.com',
  private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
};

const hueca = {
  name: 'Tacomex',
  images: ['https://ejemplo.com/foto.jpg'],
  loyaltyCard: { maxStamps: 8, rewardText: 'Un taco gratis' },
};

function decodificar(jwt) {
  const [encabezado, cuerpo, firma] = jwt.split('.');
  const valida = crypto.createVerify('RSA-SHA256')
    .update(`${encabezado}.${cuerpo}`)
    .verify(publicKey, Buffer.from(firma, 'base64url'));
  return { valida, payload: JSON.parse(Buffer.from(cuerpo, 'base64url').toString()) };
}

test('el código nuevo tiene 10 caracteres del alfabeto sin letras confusas', () => {
  for (let i = 0; i < 50; i++) {
    const codigo = w.nuevoCodigo();
    assert.equal(codigo.length, 10);
    assert.ok([...codigo].every((c) => w.ALFABETO.includes(c)));
    assert.ok(!/[01OIL]/.test(codigo));
  }
});

test('leerCodigo acepta el QR, el código escrito a mano y con guion', () => {
  assert.equal(w.leerCodigo('HQM:ABCDE23456'), 'ABCDE23456');
  assert.equal(w.leerCodigo('  abcde-23456 '), 'ABCDE23456');
  assert.equal(w.leerCodigo('hqm:ABCDE 23456'), 'ABCDE23456');
});

test('leerCodigo rechaza otros QR de HueQuito y códigos con letras confusas', () => {
  assert.equal(w.leerCodigo('{"type":"points","token":"x"}'), null);
  assert.equal(w.leerCodigo('HQM:ABCDE2345'), null);
  assert.equal(w.leerCodigo('HQM:ABCDE2345O'), null);
  assert.equal(w.leerCodigo(null), null);
});

test('el QR de la app y el de la tarjeta del Wallet son el mismo', () => {
  const objeto = w.objetoUsuario({
    issuerId: '3388', uid: 'u1', huecaId: 'h1', hueca, codigo: 'ABCDE23456', nombre: 'Luis', sellos: 3,
  });
  assert.equal(objeto.barcode.value, w.valorQr('ABCDE23456'));
  assert.equal(objeto.barcode.alternateText, 'ABCDE-23456');
  assert.equal(w.leerCodigo(objeto.barcode.value), 'ABCDE23456');
});

test('cada hueca tiene su propia tarjeta con sus sellos y su premio', () => {
  const a = w.objetoUsuario({ issuerId: '3388', uid: 'u1', huecaId: 'tacomex', hueca, codigo: 'ABCDE23456', sellos: 3 });
  const b = w.objetoUsuario({ issuerId: '3388', uid: 'u1', huecaId: 'brianita', hueca: { name: 'Brianita' }, codigo: 'ABCDE23456', sellos: 1 });
  assert.notEqual(a.id, b.id);
  assert.notEqual(a.classId, b.classId);
  assert.equal(a.loyaltyPoints.balance.string, '3/8');
  assert.equal(b.loyaltyPoints.balance.string, '1/5');
  assert.equal(a.textModulesData[0].body, 'Un taco gratis');
  assert.deepEqual(b.textModulesData, []);
});

test('los IDs de Wallet no llevan caracteres que la API rechaza', () => {
  assert.equal(w.idObjeto('3388', 'a b/c', 'h#1'), '3388.u_a_b_c_h_1');
  assert.equal(w.idClase('3388', 'h#1'), '3388.hueca_h_1');
});

test('la clase usa el nombre y la foto de la hueca, o el logo de HueQuito', () => {
  const clase = w.claseHueca('3388', 'h1', hueca);
  assert.equal(clase.programName, 'Tacomex');
  assert.equal(clase.programLogo.sourceUri.uri, 'https://ejemplo.com/foto.jpg');
  assert.equal(clase.hexBackgroundColor, '#D35436');
  assert.match(w.claseHueca('3388', 'h2', { name: 'X' }).programLogo.sourceUri.uri, /Icon-512\.png$/);
});

test('el enlace de guardar va firmado y trae la clase y la tarjeta', () => {
  const clase = w.claseHueca('3388', 'h1', hueca);
  const objeto = w.objetoUsuario({ issuerId: '3388', uid: 'u1', huecaId: 'h1', hueca, codigo: 'ABCDE23456', sellos: 0 });
  const url = w.enlaceGuardar({ cuenta, clase, objeto, origenes: ['https://huequito-b091a.web.app'], ahora: 1_700_000_000_000 });
  assert.ok(url.startsWith('https://pay.google.com/gp/v/save/'));
  const { valida, payload } = decodificar(url.split('/save/')[1]);
  assert.ok(valida);
  assert.equal(payload.iss, cuenta.client_email);
  assert.equal(payload.typ, 'savetowallet');
  assert.equal(payload.iat, 1_700_000_000);
  assert.equal(payload.payload.loyaltyClasses[0].id, clase.id);
  assert.equal(payload.payload.loyaltyObjects[0].id, objeto.id);
});

test('tokenAcceso pide el token con una aserción firmada', async () => {
  let enviado;
  const fetchFn = async (url, opciones) => {
    enviado = { url, cuerpo: new URLSearchParams(opciones.body.toString()) };
    return { ok: true, json: async () => ({ access_token: 'tok' }) };
  };
  assert.equal(await w.tokenAcceso(cuenta, { fetchFn }), 'tok');
  assert.equal(enviado.url, 'https://oauth2.googleapis.com/token');
  const { valida, payload } = decodificar(enviado.cuerpo.get('assertion'));
  assert.ok(valida);
  assert.match(payload.scope, /wallet_object\.issuer/);
});

test('actualizarSellos cambia el saldo y avisa cuántos sellos sumó', async () => {
  const llamadas = [];
  const fetchFn = async (url, opciones) => {
    llamadas.push({ url, metodo: opciones.method, cuerpo: JSON.parse(opciones.body) });
    return { ok: true, status: 200 };
  };
  const ok = await w.actualizarSellos({ token: 't', objetoId: '3388.u_u1_h1', sellos: 4, meta: 8, sumados: 2, nombreHueca: 'Tacomex', fetchFn });
  assert.equal(ok, true);
  assert.equal(llamadas[0].metodo, 'PATCH');
  assert.equal(llamadas[0].cuerpo.loyaltyPoints.balance.string, '4/8');
  assert.match(llamadas[1].url, /addMessage$/);
  assert.match(llamadas[1].cuerpo.message.body, /Sumaste 2 sellos en Tacomex\. Llevas 4 de 8/);
});

test('al completar la cartilla el aviso invita a reclamar el premio', async () => {
  const llamadas = [];
  const fetchFn = async (url, opciones) => { llamadas.push(JSON.parse(opciones.body)); return { ok: true, status: 200 }; };
  await w.actualizarSellos({ token: 't', objetoId: 'x', sellos: 8, meta: 8, sumados: 1, nombreHueca: 'Tacomex', fetchFn });
  assert.match(llamadas[1].message.body, /Completaste tu cartilla.*Muestra esta tarjeta en el local/);
});

test('si los sellos bajan porque canjeó el premio, el aviso lo confirma', async () => {
  const llamadas = [];
  const fetchFn = async (url, opciones) => { llamadas.push(JSON.parse(opciones.body)); return { ok: true, status: 200 }; };
  await w.actualizarSellos({ token: 't', objetoId: 'x', sellos: 1, meta: 8, sumados: -8, nombreHueca: 'Tacomex', fetchFn });
  assert.equal(llamadas.length, 2);
  assert.match(llamadas[1].message.body, /Canjeaste tu premio en Tacomex\. Ahora llevas 1 de 8 sellos/);
});

test('si los sellos no cambian no se manda aviso', async () => {
  const llamadas = [];
  const fetchFn = async (url) => { llamadas.push(url); return { ok: true, status: 200 }; };
  await w.actualizarSellos({ token: 't', objetoId: 'x', sellos: 3, meta: 8, sumados: 0, nombreHueca: 'Tacomex', fetchFn });
  assert.equal(llamadas.length, 1);
});

test('si la tarjeta nunca se guardó devuelve false', async () => {
  const fetchFn = async () => ({ ok: false, status: 404 });
  assert.equal(await w.actualizarSellos({ token: 't', objetoId: 'x', sellos: 1, meta: 5, sumados: 1, nombreHueca: 'X', fetchFn }), false);
});
