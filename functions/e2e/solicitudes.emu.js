// Prueba contra el emulador de Firestore de la limpieza de solicitudes rechazadas.
// Uso: con los emuladores corriendo, `node e2e/solicitudes.emu.js` dentro de functions/.
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
process.env.GCLOUD_PROJECT = 'huequito-b091a';
const assert = require('node:assert/strict');
const { Timestamp } = require('firebase-admin/firestore');
const funciones = require('../index.js');
const admin = require('firebase-admin');
const db = admin.firestore();

async function main() {
  const dia = 24 * 60 * 60 * 1000;
  const ahora = Date.now();
  await db.doc('hueca_requests/vieja').set({ status: 'rejected', reviewedAt: Timestamp.fromMillis(ahora - 8 * dia) });
  await db.doc('hueca_requests/reciente').set({ status: 'rejected', reviewedAt: Timestamp.fromMillis(ahora - 2 * dia) });
  await db.doc('hueca_requests/aprobada').set({ status: 'approved', reviewedAt: Timestamp.fromMillis(ahora - 30 * dia) });
  await db.doc('hueca_requests/pendiente').set({ status: 'pending' });
  const borradas = await funciones._borrarSolicitudesRechazadas(ahora);
  assert.equal(borradas, 1);
  assert.equal((await db.doc('hueca_requests/vieja').get()).exists, false);
  for (const id of ['reciente', 'aprobada', 'pendiente']) {
    assert.equal((await db.doc(`hueca_requests/${id}`).get()).exists, true, id);
  }
  console.log('  ok 1 - solo se borra la solicitud rechazada hace más de 7 días');
  process.exit(0);
}

main().catch((e) => {
  console.error('FALLÓ:', e.message);
  process.exit(1);
});
