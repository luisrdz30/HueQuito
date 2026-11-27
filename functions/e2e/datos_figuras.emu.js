// Cuentas y datos de demostración para las capturas del documento (solo emuladores).
// Antes se copian las huecas públicas de producción al emulador.
// Uso: `node e2e/datos_figuras.emu.js` dentro de functions/.
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const admin = require('firebase-admin');
admin.initializeApp({ projectId: 'huequito-b091a' });
const db = admin.firestore();
const { Timestamp, FieldValue } = admin.firestore;

async function cuenta(email, name, role, extra = {}) {
  let u;
  try { u = await admin.auth().getUserByEmail(email); } catch { u = await admin.auth().createUser({ email, password: 'prueba123', displayName: name }); }
  await db.doc(`users/${u.uid}`).set({ name, email, role, createdAt: Timestamp.now(), gamification: { totalStamps: 0, points: 0 }, ...extra }, { merge: true });
  return u.uid;
}

async function main() {
  const HUECA = 'hueca_real_blanquita';
  await db.doc('settings/subscription').set({ freeTierMaxStamps: 50, gracePeriodDays: 7, monthlyPrice: 4.99, currency: 'USD' }, { merge: true });
  const adminUid = await cuenta('admin@huequito.com', 'Administrador HueQuito', 'admin');
  const duenoUid = await cuenta('dueno.demo@huequito.test', 'Rosa Elena Morales', 'business', { managedHuecaId: HUECA });
  await db.doc(`huecas/${HUECA}`).set({ ownerId: duenoUid, subscription: { status: 'free' }, metrics: { stampsGiven: 6, views: 14 } }, { merge: true });
  const huecas = ['hueca_real_blanquita', 'hueca_real_motes_san_juan', 'hueca_real_menudos_ligia'];
  await cuenta('comensal.demo@huequito.test', 'Carla Méndez', 'user', {
    gamification: { totalStamps: 9, points: 90, huecaStamps: { [huecas[0]]: 4, [huecas[1]]: 3, [huecas[2]]: 2 } },
    favorites: [huecas[0], huecas[1]],
  });
  await db.collection('hueca_requests').doc('solicitud_demo').set({
    huecaName: 'Secos de Chivo Don Pepe', address: 'Av. Maldonado y Pujilí, Villaflora', sector: 'Sur', phone: '0991234567',
    description: 'Seco de chivo preparado con chicha de jora desde 1985, receta de la abuela Carmen.',
    mainDish: 'Seco de chivo con arroz amarillo', ownerName: 'José Pérez', ownerEmail: 'donpepe@huequito.test',
    requestedBy: 'demo', status: 'pending', createdAt: Timestamp.now(),
  });
  console.log(JSON.stringify({ adminUid, duenoUid, hueca: HUECA }));
}
main().then(() => process.exit(0)).catch((e) => { console.error(e); process.exit(1); });
