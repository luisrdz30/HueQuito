// Datos de demostración para las capturas del QR del comensal (solo emuladores).
// Uso: con los emuladores corriendo, `node e2e/datos_capturas.emu.js` dentro de functions/.
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const admin = require('firebase-admin');

const PROJECT = 'huequito-b091a';
const AUTH = 'http://127.0.0.1:9099';
const FUNCTIONS = `http://127.0.0.1:5001/${PROJECT}/southamerica-east1`;
admin.initializeApp({ projectId: PROJECT });
const db = admin.firestore();

async function crearCuenta(email) {
  const r = await fetch(`${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'prueba123', returnSecureToken: true }),
  });
  const j = await r.json();
  return { uid: j.localId, token: j.idToken, email };
}

async function llamar(nombre, data, token) {
  const r = await fetch(`${FUNCTIONS}/${nombre}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ data }),
  });
  return (await r.json()).result;
}

async function main() {
  await fetch(`http://127.0.0.1:8080/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
  await fetch(`${AUTH}/emulator/v1/projects/${PROJECT}/accounts`, { method: 'DELETE' });
  const dueno = await crearCuenta('dueno@prueba.test');
  const cliente = await crearCuenta('cliente@prueba.test');
  await db.doc('settings/subscription').set({ freeTierMaxStamps: 50, gracePeriodDays: 7, monthlyPrice: 4.99 });
  await db.doc(`users/${dueno.uid}`).set({ name: 'Rosa Andrade', email: dueno.email, role: 'business', gamification: {} });
  await db.doc(`users/${cliente.uid}`).set({ name: 'Carla Méndez', email: cliente.email, role: 'user', gamification: { totalStamps: 0 } });
  const base = {
    ownerId: dueno.uid, isActive: true, isSectorConfirmed: true, sector: 'Centro', address: 'Quito',
    location: new admin.firestore.GeoPoint(-0.2201, -78.5123), metrics: { stampsGiven: 0 }, subscription: { status: 'free' },
  };
  await db.doc('huecas/h1').set({
    ...base, name: 'Hueca de demostración', loyaltyCard: { maxStamps: 6, rewardText: 'Una fritada gratis' },
    branches: [{ id: 'norte', name: 'Sucursal Norte' }],
  });
  await db.doc('huecas/h2').set({
    ...base, ownerId: 'otro', name: 'Caldos de demostración', loyaltyCard: { maxStamps: 5, rewardText: 'Un caldo de gallina gratis' },
  });
  const codigo = await llamar('miCodigoSocio', {}, cliente.token);
  // Un sello anterior en otra hueca, con el QR dinámico, para que el historial tenga dos entradas
  await db.doc('issued_qr_tokens/demo-1').set({
    huecaId: 'h2', branchId: 'matriz', points: 1, createdBy: 'otro', createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await llamar('canjearQrSellos', { token: 'demo-1' }, cliente.token);
  await db.doc(`users/${cliente.uid}`).update({ 'gamification.huecaStamps.h1': 2, 'gamification.totalStamps': 3 });
  console.log(JSON.stringify({ codigo: codigo.display }));
}

main().then(() => process.exit(0)).catch((e) => { console.error(e); process.exit(1); });
