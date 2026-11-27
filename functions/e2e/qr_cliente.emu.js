// Prueba de punta a punta del QR del comensal contra los emuladores (auth, firestore, functions).
// Uso: con los emuladores corriendo, `node e2e/qr_cliente.emu.js` dentro de functions/.
// Está fuera de test/ para que `node --test` no lo corra: necesita los emuladores.
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const assert = require('node:assert/strict');
const admin = require('firebase-admin');

const PROJECT = 'huequito-b091a';
const AUTH = 'http://127.0.0.1:9099';
const FUNCTIONS = `http://127.0.0.1:5001/${PROJECT}/southamerica-east1`;
const FIRESTORE_REST = `http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/(default)/documents`;

admin.initializeApp({ projectId: PROJECT });
const db = admin.firestore();
let pasos = 0;

async function borrarTodo() {
  await fetch(`http://127.0.0.1:8080/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await fetch(`${AUTH}/emulator/v1/projects/${PROJECT}/accounts`, { method: 'DELETE' });
}

async function crearCuenta(email) {
  const r = await fetch(`${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'prueba123', returnSecureToken: true }),
  });
  const j = await r.json();
  return { uid: j.localId, token: j.idToken, email };
}

async function llamar(nombre, data, token) {
  const r = await fetch(`${FUNCTIONS}/${nombre}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify({ data }),
  });
  const j = await r.json();
  if (j.error) return { error: j.error.status, message: j.error.message };
  return j.result;
}

function paso(texto) {
  pasos++;
  console.log(`  ok ${pasos} - ${texto}`);
}

const espera = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
  await borrarTodo();
  const dueno = await crearCuenta('dueno@prueba.test');
  const encargado = await crearCuenta('encargado@prueba.test');
  const cliente = await crearCuenta('cliente@prueba.test');
  const cliente2 = await crearCuenta('cliente2@prueba.test');
  const extrano = await crearCuenta('extrano@prueba.test');

  await db.doc('settings/subscription').set({ freeTierMaxStamps: 50, gracePeriodDays: 7 });
  const huecaBase = {
    name: 'Tacomex de prueba', ownerId: dueno.uid, isActive: true, isSectorConfirmed: true,
    loyaltyCard: { maxStamps: 5, rewardText: 'Un taco gratis' },
    branches: [{ id: 'sur', name: 'Sucursal Sur' }],
    metrics: { stampsGiven: 0 }, subscription: { status: 'free' },
  };
  await db.doc('huecas/h1').set(huecaBase);
  await db.doc('huecas/h2').set({ ...huecaBase, name: 'Otra hueca', ownerId: extrano.uid });
  await db.doc(`branch_invitations/${encargado.email}`).set({ huecaId: 'h1', branchId: 'sur', email: encargado.email });

  // Código del comensal
  let r = await llamar('miCodigoSocio', {}, cliente.token);
  assert.equal(r.error, 'FAILED_PRECONDITION');
  paso('sin perfil no hay código');

  r = await llamar('miCodigoSocio', {}, null);
  assert.equal(r.error, 'UNAUTHENTICATED');
  paso('sin sesión no hay código');

  for (const u of [cliente, cliente2, dueno, encargado, extrano]) {
    await db.doc(`users/${u.uid}`).set({ name: `Nombre ${u.email.split('@')[0]} Apellido`, gamification: { totalStamps: 0 } });
  }
  const c1 = await llamar('miCodigoSocio', {}, cliente.token);
  assert.match(c1.code, /^[A-HJ-NP-Z2-9]{10}$/);
  assert.equal(c1.qr, `HQM:${c1.code}`);
  assert.equal((await llamar('miCodigoSocio', {}, cliente.token)).code, c1.code);
  assert.equal((await db.doc(`member_codes/${c1.code}`).get()).get('uid'), cliente.uid);
  paso(`el código se crea una vez y se mantiene (${c1.display})`);
  const c2 = await llamar('miCodigoSocio', {}, cliente2.token);
  assert.notEqual(c2.code, c1.code);
  const cDueno = await llamar('miCodigoSocio', {}, dueno.token);

  // Las reglas no dejan que la app lea ni escriba estas colecciones
  for (const ruta of [`member_codes/${c1.code}`, `member_cards/${cliente.uid}`]) {
    const g = await fetch(`${FIRESTORE_REST}/${ruta}`, { headers: { Authorization: `Bearer ${cliente.token}` } });
    assert.equal(g.status, 403, ruta);
  }
  const w = await fetch(`${FIRESTORE_REST}/member_codes/AAAAA22222`, {
    method: 'PATCH', headers: { Authorization: `Bearer ${cliente.token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields: { uid: { stringValue: cliente.uid } } }),
  });
  assert.equal(w.status, 403);
  paso('las reglas bloquean member_codes y member_cards a la app');

  // El dueño escanea al cliente
  r = await llamar('sellarCliente', { huecaId: 'h1', code: c1.qr, stamps: 2 }, dueno.token);
  assert.equal(r.customerName, 'Nombre');
  assert.equal(r.stamps, 2);
  assert.equal(r.huecaStamps, 2);
  assert.equal(r.target, 5);
  assert.equal(r.branchName, 'Matriz Principal');
  let u = (await db.doc(`users/${cliente.uid}`).get()).data().gamification;
  assert.equal(u.huecaStamps.h1, 2);
  assert.equal(u.totalStamps, 2);
  assert.equal(u.points, 20);
  const h = (await db.doc('huecas/h1').get()).data();
  assert.equal(h.metrics.stampsGiven, 2);
  const hist = await db.collection('huecas/h1/stamp_history').get();
  assert.equal(hist.size, 1);
  assert.equal(hist.docs[0].get('via'), 'qr_cliente');
  assert.equal(hist.docs[0].get('userId'), cliente.uid);
  assert.equal(hist.docs[0].get('customerName'), 'Nombre');
  assert.equal(hist.docs[0].get('staffUid'), dueno.uid);
  paso('el dueño da 2 sellos: suben usuario, historial (con nombre y quién los dio) y métrica de la hueca');

  r = await llamar('miHistorialSellos', {}, cliente.token);
  assert.equal(r.items.length, 1);
  assert.equal(r.items[0].huecaId, 'h1');
  assert.equal(r.items[0].stamps, 2);
  assert.equal(r.items[0].via, 'qr_cliente');
  assert.ok(r.items[0].date > Date.now() - 60000);
  r = await llamar('miHistorialSellos', {}, null);
  assert.equal(r.error, 'UNAUTHENTICATED');
  paso('el comensal ve ese sello en su historial (y sin sesión no hay historial)');

  r = await llamar('sellarCliente', { huecaId: 'h1', code: c1.code, stamps: 1 }, dueno.token);
  assert.equal(r.error, 'RESOURCE_EXHAUSTED');
  assert.match(r.message, /Espera \d+ min/);
  paso('el mismo cliente no recibe sellos otra vez antes de 10 minutos');

  r = await llamar('sellarCliente', { huecaId: 'h1', code: `${c2.code.slice(0, 5)}-${c2.code.slice(5)}`.toLowerCase(), stamps: 3 }, encargado.token);
  assert.equal(r.branchName, 'Sucursal Sur');
  assert.equal(r.huecaStamps, 3);
  paso('el encargado da sellos con el código escrito a mano y sale su sucursal');

  r = await llamar('sellarCliente', { huecaId: 'h1', code: c2.qr, stamps: 1 }, extrano.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  paso('alguien que no es de la hueca no puede dar sellos');

  r = await llamar('sellarCliente', { huecaId: 'h1', code: cDueno.qr, stamps: 1 }, dueno.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  assert.match(r.message, /a ti mismo/);
  paso('el dueño no puede darse sellos a sí mismo');

  r = await llamar('sellarCliente', { huecaId: 'h1', code: '{"type":"points"}', stamps: 1 }, dueno.token);
  assert.equal(r.error, 'INVALID_ARGUMENT');
  r = await llamar('sellarCliente', { huecaId: 'h1', code: 'HQM:ZZZZZ99999', stamps: 1 }, dueno.token);
  assert.equal(r.error, 'NOT_FOUND');
  r = await llamar('sellarCliente', { huecaId: 'h1', code: c2.qr, stamps: 11 }, dueno.token);
  assert.equal(r.error, 'INVALID_ARGUMENT');
  r = await llamar('sellarCliente', { huecaId: 'h1', code: c2.qr, stamps: 1 }, null);
  assert.equal(r.error, 'UNAUTHENTICATED');
  paso('rechaza QR ajenos, códigos inexistentes, más de 10 sellos y llamadas sin sesión');

  // Otra hueca, otra tarjeta: los sellos no se mezclan
  r = await llamar('sellarCliente', { huecaId: 'h2', code: c1.qr, stamps: 1 }, extrano.token);
  assert.equal(r.huecaStamps, 1);
  u = (await db.doc(`users/${cliente.uid}`).get()).data().gamification;
  assert.deepEqual(u.huecaStamps, { h1: 2, h2: 1 });
  paso('los sellos de cada hueca van por separado');

  // Hueca suspendida o sin confirmar
  await db.doc('huecas/h2').update({ subscription: { status: 'suspended' } });
  r = await llamar('sellarCliente', { huecaId: 'h2', code: c2.qr, stamps: 1 }, extrano.token);
  assert.equal(r.error, 'FAILED_PRECONDITION');
  assert.equal(r.message, 'suspendida');
  await db.doc('huecas/h2').update({ subscription: { status: 'free' }, isSectorConfirmed: false });
  r = await llamar('sellarCliente', { huecaId: 'h2', code: c2.qr, stamps: 1 }, extrano.token);
  assert.equal(r.error, 'FAILED_PRECONDITION');
  assert.equal(r.message, 'sin-confirmar');
  paso('una hueca suspendida o sin confirmar no entrega sellos');

  // Al pasar la meta gratis empieza la gracia
  await db.doc('huecas/h1').update({ 'metrics.stampsGiven': 49 });
  const c3user = await crearCuenta('cliente3@prueba.test');
  await db.doc(`users/${c3user.uid}`).set({ name: 'Tercero', gamification: {} });
  const c3 = await llamar('miCodigoSocio', {}, c3user.token);
  await llamar('sellarCliente', { huecaId: 'h1', code: c3.qr, stamps: 1 }, dueno.token);
  assert.ok((await db.doc('huecas/h1').get()).get('subscription.gracePeriodStartDate'));
  paso('al llegar a 50 sellos arranca el periodo de gracia, igual que con el QR de la hueca');

  // El QR dinámico de la hueca sigue funcionando
  await db.doc('issued_qr_tokens/tok-1').set({
    huecaId: 'h1', branchId: 'matriz', points: 2, createdBy: dueno.uid,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  r = await llamar('canjearQrSellos', { token: 'tok-1' }, cliente2.token);
  assert.equal(r.points, 2);
  u = (await db.doc(`users/${cliente2.uid}`).get()).data().gamification;
  assert.equal(u.huecaStamps.h1, 5);
  r = await llamar('canjearQrSellos', { token: 'tok-1' }, cliente2.token);
  assert.equal(r.error, 'ALREADY_EXISTS');
  r = await llamar('miHistorialSellos', {}, cliente2.token);
  assert.equal(r.items[0].via, 'qr_hueca');
  assert.equal(r.items[0].stamps, 2);
  paso('el QR dinámico de la hueca sigue igual (sumó 2, no se reusa y queda en el historial)');

  // Wallet sin configurar en el emulador: responde claro y no rompe nada
  // Según el emulador, el secreto puede venir vacío (avisa) o ser el real (devuelve el enlace)
  r = await llamar('paseWallet', { huecaId: 'h1' }, cliente.token);
  if (r.error) {
    assert.equal(r.error, 'FAILED_PRECONDITION');
    assert.equal(r.message, 'wallet-no-configurado');
    await db.doc(`member_cards/${cliente.uid}`).set({ walletHuecas: { h1: true } }, { merge: true });
  } else {
    assert.match(r.url, /^https:\/\/pay\.google\.com\/gp\/v\/save\//);
    assert.equal((await db.doc(`member_cards/${cliente.uid}`).get()).get('walletHuecas.h1'), true);
  }
  r = await llamar('paseWallet', { huecaId: 'h2' }, cliente.token);
  assert.equal(r.error, 'NOT_FOUND');
  await db.doc(`users/${cliente.uid}`).update({ 'gamification.huecaStamps.h1': 3 });
  await espera(4000);
  paso(`paseWallet ${r && 'responde'} y actualizarTarjetasWallet corre sin romper nada`);

  // Canje del premio escaneando el QR del cliente (sirve para quien solo usa el Wallet)
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: c1.qr }, dueno.token);
  assert.equal(r.error, 'OUT_OF_RANGE');
  assert.match(r.message, /tiene 3 de 5 sellos/);
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: c1.qr }, extrano.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: cDueno.qr }, dueno.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  paso('sin la cartilla completa, una persona ajena o el propio dueño no pueden canjear');

  await db.doc(`users/${cliente.uid}`).update({ 'gamification.huecaStamps.h1': 6 });
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: c1.qr }, dueno.token);
  assert.equal(r.reward, 'Un taco gratis');
  assert.equal(r.remaining, 1);
  const tras = (await db.doc(`users/${cliente.uid}`).get()).data().gamification;
  assert.equal(tras.huecaStamps.h1, 1);
  assert.equal(tras.rewardsCount, 1);
  assert.equal((await db.collection('huecas/h1/redemptions').where('via', '==', 'qr_cliente').get()).size, 1);
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: c1.qr }, dueno.token);
  assert.equal(r.error, 'OUT_OF_RANGE');
  r = await llamar('miHistorialSellos', {}, cliente.token);
  assert.equal(r.items[0].via, 'canje');
  assert.equal(r.items[0].reward, 'Un taco gratis');
  paso('la hueca canjea el premio: descuenta los sellos una sola vez y queda en ambos historiales');

  // Cartilla llena en h1 y vacía en h2: el mismo QR no sirve para cobrar el premio en h2
  await db.doc('huecas/h2').update({ isSectorConfirmed: true, subscription: { status: 'free' } });
  await db.doc(`users/${cliente.uid}`).update({ 'gamification.huecaStamps.h1': 6, 'gamification.huecaStamps.h2': 0 });
  r = await llamar('canjearPremioCliente', { huecaId: 'h2', code: c1.qr }, extrano.token);
  assert.equal(r.error, 'OUT_OF_RANGE');
  assert.match(r.message, /tiene 0 de/);
  r = await llamar('canjearPremioCliente', { huecaId: 'h1', code: c1.qr }, extrano.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  r = await llamar('canjearPremioCliente', { huecaId: 'h2', code: c1.qr }, encargado.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  const intacto = (await db.doc(`users/${cliente.uid}`).get()).data().gamification;
  assert.equal(intacto.huecaStamps.h1, 6);
  assert.equal(intacto.rewardsCount, 1);
  assert.equal((await db.collection('huecas/h2/redemptions').get()).size, 0);
  paso('con la cartilla llena en una hueca, otra hueca no puede canjearle el premio');

  await db.doc(`users/${cliente.uid}`).delete();
  for (let i = 0; i < 30; i++) {
    if ((await db.collection(`users/${cliente.uid}/stamp_log`).get()).size === 0) break;
    await espera(1000);
  }
  assert.equal((await db.collection(`users/${cliente.uid}/stamp_log`).get()).size, 0);
  assert.equal((await db.doc(`member_cards/${cliente.uid}`).get()).exists, false);
  assert.equal((await db.doc(`member_codes/${c1.code}`).get()).exists, false);
  paso('al borrar la cuenta se van su historial y su código');

  console.log(`\n${pasos} pasos, todo bien`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error('\nFALLÓ:', e.message);
  process.exit(1);
});
