// Prueba contra los emuladores de la autorización del premio de zona y del álbum por zona.
// Uso: con los emuladores corriendo, `node e2e/premio_zona.emu.js` dentro de functions/.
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
  const dueno2 = await crearCuenta('dueno2@prueba.test');
  const encargado = await crearCuenta('encargado@prueba.test');
  const cliente = await crearCuenta('cliente@prueba.test');

  const base = { isActive: true, isSectorConfirmed: true, sector: 'Centro', loyaltyCard: { maxStamps: 6 } };
  // h1 ya existía (sin el campo), h2 es nueva y todavía no autoriza
  await db.doc('huecas/h1').set({ ...base, name: 'Hueca antigua', ownerId: dueno.uid, secretSticker: { id: 'c1' } });
  await db.doc('huecas/h2').set({
    ...base, name: 'Hueca nueva', ownerId: dueno2.uid, secretSticker: { id: 'c2' }, zoneRewardConsent: { accepted: false },
  });
  await db.doc(`branch_invitations/${encargado.email}`).set({ huecaId: 'h2', branchId: 'matriz', email: encargado.email });
  await db.doc(`users/${cliente.uid}`).set({ name: 'Carla', gamification: { collectedStickers: ['c1'] } });

  let r = await llamar('reclamarPremioZona', { sector: 'Centro', huecaId: 'h2' }, cliente.token);
  assert.equal(r.error, 'FAILED_PRECONDITION');
  assert.match(r.message, /no participa/);
  paso('no se puede pedir el premio en una hueca que no autorizó');

  r = await llamar('reclamarPremioZona', { sector: 'Centro', huecaId: 'h1' }, cliente.token);
  assert.equal(r.stamps, 5);
  let u = (await db.doc(`users/${cliente.uid}`).get()).data().gamification;
  assert.equal(u.huecaStamps.h1, 5);
  paso('la zona se completa sin el cromo de la hueca que no autorizó, y el premio son 5 sellos');

  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: true }, encargado.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: true }, dueno.token);
  assert.equal(r.error, 'PERMISSION_DENIED');
  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: true });
  assert.equal(r.error, 'UNAUTHENTICATED');
  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: 'si' }, dueno2.token);
  assert.equal(r.error, 'INVALID_ARGUMENT');
  paso('solo el dueño puede autorizar (ni el encargado ni otro dueño)');

  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: true }, dueno2.token);
  assert.equal(r.accepted, true);
  assert.equal(r.zone, 'Centro');
  const h2 = (await db.doc('huecas/h2').get()).data().zoneRewardConsent;
  assert.equal(h2.accepted, true);
  assert.equal(h2.by, dueno2.uid);
  assert.ok(h2.at);
  assert.match(h2.text, /Yo, como responsable de Hueca nueva/);
  assert.match(h2.text, /5 sellos/);
  paso('el dueño autoriza y queda la constancia con texto, fecha y quién lo hizo');

  const cliente2 = await crearCuenta('cliente2@prueba.test');
  await db.doc(`users/${cliente2.uid}`).set({ name: 'Ana', gamification: { collectedStickers: ['c1'] } });
  r = await llamar('reclamarPremioZona', { sector: 'Centro', huecaId: 'h2' }, cliente2.token);
  assert.equal(r.error, 'FAILED_PRECONDITION');
  assert.match(r.message, /faltan cromos/);
  await db.doc(`users/${cliente2.uid}`).update({ 'gamification.collectedStickers': ['c1', 'c2'] });
  r = await llamar('reclamarPremioZona', { sector: 'Centro', huecaId: 'h2' }, cliente2.token);
  assert.equal(r.stamps, 5);
  paso('ya autorizada, su cromo cuenta para la zona y se puede elegir para el premio');

  r = await llamar('autorizarPremioZona', { huecaId: 'h2', accepted: false }, dueno2.token);
  assert.equal(r.accepted, false);
  const log = await db.collection('huecas/h2/consent_log').get();
  assert.equal(log.size, 2);
  paso('el dueño puede retirar la autorización y queda el historial de cambios');

  const reglas = await fetch(`${FIRESTORE_REST}/huecas/h2?updateMask.fieldPaths=zoneRewardConsent`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${dueno2.token}` },
    body: JSON.stringify({ fields: { zoneRewardConsent: { mapValue: { fields: { accepted: { booleanValue: true } } } } } }),
  });
  assert.equal(reglas.status, 403);
  paso('las reglas no dejan que la app escriba la autorización directamente');

  console.log(`\n${pasos} pasos, todo bien`);
  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
