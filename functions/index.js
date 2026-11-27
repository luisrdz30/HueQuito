// Cloud Functions de HueQuito: publicación de avisos con límite diario y envío push (FCM).
const { onDocumentCreated, onDocumentUpdated, onDocumentDeleted } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { setGlobalOptions, logger } = require('firebase-functions/v2');
const admin = require('firebase-admin');
const { getFirestore, FieldValue, FieldPath, Timestamp } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

admin.initializeApp();
const db = getFirestore();

// Misma región que la base de datos de Firestore
setGlobalOptions({ region: 'southamerica-east1', maxInstances: 5 });

const MAX_AVISOS_POR_DIA = 2;
const APP_URL = 'https://huequito-b091a.web.app';

// Día calendario en Quito (UTC-5, sin horario de verano), p. ej. "2026-11-02"
function diaQuito(date = new Date()) {
  return new Date(date.getTime() - 5 * 3600 * 1000).toISOString().slice(0, 10);
}

// El comensal ve de qué hueca es el aviso (igual que la vista previa de la app)
function tituloPush(aviso) {
  const titulo = aviso.title || '';
  const hueca = aviso.huecaName || '';
  if (!titulo) return hueca;
  return !hueca || titulo.includes(hueca) ? titulo : `${hueca}: ${titulo}`;
}

// Avisos ya contados por día ({ "2026-11-04": 1 }). Acepta el formato anterior { day, count }.
function usadosPorDia(cuota) {
  if (!cuota.exists) return {};
  const dias = { ...(cuota.get('days') || {}) };
  const viejoDia = cuota.get('day');
  if (viejoDia && dias[viejoDia] == null) dias[viejoDia] = cuota.get('count') || 0;
  return dias;
}

// Gracia vencida sin pago: misma lógica que subscriptionExpired() en firestore.rules
// y evaluateHuecaSubscription() en la app
async function suscripcionVencida(huecaId) {
  const [hueca, ajustes] = await Promise.all([
    db.collection('huecas').doc(huecaId).get(),
    db.collection('settings').doc('subscription').get(),
  ]);
  const sub = (hueca.exists && hueca.get('subscription')) || {};
  const diasGracia = ((ajustes.exists && ajustes.get('gracePeriodDays')) || 7) * 24 * 3600 * 1000;
  const ahora = Date.now();
  // Las fechas pueden venir como Timestamp o como texto ISO
  const ms = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : v ? Date.parse(v) : NaN);
  if (sub.status === 'suspended') return true;
  if (sub.status === 'active') return ahora > ms(sub.nextCutoffDate) + diasGracia;
  if (sub.status === 'under_review') return false;
  return ahora > ms(sub.gracePeriodStartDate) + diasGracia;
}

/**
 * Cuando una hueca crea un aviso ('pending'), se publica al instante si no pasó
 * del límite diario; si lo pasó, se rechaza. Los avisos del admin ya llegan aprobados.
 */
exports.publicarAviso = onDocumentCreated('notifications/{id}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const aviso = snap.data();

  if (aviso.status === 'approved') {
    await enviarSiCorresponde(snap.ref, aviso);
    return;
  }
  if (aviso.status !== 'pending' || !aviso.huecaId) return;

  // Una hueca suspendida por falta de pago sigue visible, pero no puede enviar avisos
  if (await suscripcionVencida(aviso.huecaId)) {
    await snap.ref.update({
      status: 'rejected',
      rejectedAt: FieldValue.serverTimestamp(),
      reviewedBy: 'auto_suspendida',
      rejectionReason: 'Tu hueca está suspendida por falta de pago. Sube tu comprobante desde el Panel para volver a enviar avisos.',
    });
    return;
  }

  // El aviso cuenta para el día en que les llega a los comensales: hoy si es inmediato,
  // o el día programado. Así nadie recibe más de 2 avisos de una hueca en un mismo día.
  const cuotaRef = db.collection('noticeQuota').doc(aviso.huecaId);
  const hoy = diaQuito();
  const programado = aviso.scheduledFor && aviso.scheduledFor.toMillis() > Date.now();
  const dia = programado ? diaQuito(aviso.scheduledFor.toDate()) : hoy;

  const aprobado = await db.runTransaction(async (tx) => {
    const cuota = await tx.get(cuotaRef);
    const dias = usadosPorDia(cuota);
    const usados = dias[dia] || 0;
    if (usados >= MAX_AVISOS_POR_DIA) {
      const [a, m, d] = dia.split('-');
      tx.update(snap.ref, {
        status: 'rejected',
        rejectedAt: FieldValue.serverTimestamp(),
        reviewedBy: 'auto_limite',
        rejectionReason: dia === hoy
          ? `Ya publicaste ${MAX_AVISOS_POR_DIA} avisos hoy. Podrás publicar otro mañana.`
          : `Ya tienes ${MAX_AVISOS_POR_DIA} avisos para el ${d}/${m}/${a}. Elige otro día.`,
      });
      return false;
    }
    // Solo se guardan los días de hoy en adelante
    const vigentes = Object.fromEntries(Object.entries(dias).filter(([k]) => k >= hoy));
    vigentes[dia] = usados + 1;
    tx.set(cuotaRef, { days: vigentes, updatedAt: FieldValue.serverTimestamp() });
    tx.update(snap.ref, {
      status: 'approved',
      approvedAt: Timestamp.now(),
      reviewedBy: 'auto_business',
      rejectionReason: null,
    });
    return true;
  });

  if (aprobado) {
    const actualizado = await snap.ref.get();
    await enviarSiCorresponde(snap.ref, actualizado.data());
  }
});

/**
 * El negocio confirmó la entrega de un premio: vuelve a validar el QR y, en una sola
 * transacción, descuenta los sellos del comensal, registra el canje e invalida el QR.
 * Los sellos y el premio se leen de la hueca, no de lo que envió la app.
 */
exports.canjearPremio = onDocumentUpdated('reward_claims/{id}', async (event) => {
  const antes = event.data?.before.data();
  const despues = event.data?.after.data();
  if (!antes || !despues || antes.status !== 'pending' || despues.status !== 'confirming') return;

  const claimRef = event.data.after.ref;
  await db.runTransaction(async (tx) => {
    const claimSnap = await tx.get(claimRef);
    const claim = claimSnap.data();
    if (!claim || claim.status !== 'confirming') return;

    const rechazar = (motivo) => tx.update(claimRef, {
      status: 'rejected',
      rejectionReason: motivo,
      rejectedAt: FieldValue.serverTimestamp(),
    });

    const huecaRef = db.collection('huecas').doc(claim.huecaId);
    const userRef = db.collection('users').doc(claim.userId);
    const [huecaSnap, userSnap] = await Promise.all([tx.get(huecaRef), tx.get(userRef)]);
    if (!huecaSnap.exists || !userSnap.exists) return rechazar('No se encontró la hueca o el cliente.');

    const creado = claim.createdAt ? claim.createdAt.toMillis() : 0;
    if (Date.now() > creado + 10 * 60 * 1000) return rechazar('Este QR venció. Genera uno nuevo.');
    if (claim.confirmedBy === claim.userId) return rechazar('No puedes canjear tu propio premio.');

    const tarjeta = huecaSnap.get('loyaltyCard') || {};
    const requeridos = Number(tarjeta.maxStamps ?? tarjeta.targetStamps ?? 5);
    const gamification = { ...(userSnap.get('gamification') || {}) };
    const sellos = { ...(gamification.huecaStamps || {}) };
    const actuales = Number(sellos[claim.huecaId] || 0);
    // !(a >= b) en vez de a < b: un valor que no sea número (NaN) también se rechaza
    if (!Number.isFinite(requeridos) || requeridos <= 0 || !(actuales >= requeridos)) {
      return rechazar(`Faltan sellos: tiene ${actuales} de ${requeridos}.`);
    }

    const restantes = actuales - requeridos;
    sellos[claim.huecaId] = restantes;
    gamification.huecaStamps = sellos;
    gamification.rewardsCount = Number(gamification.rewardsCount || 0) + 1;
    tx.update(userRef, { gamification });
    tx.update(huecaRef, { 'metrics.rewardsRedeemed': FieldValue.increment(1) });
    tx.set(huecaRef.collection('redemptions').doc(claimRef.id), {
      userId: claim.userId,
      rewardText: claim.rewardText || '',
      stampsUsed: requeridos,
      stampsRemaining: restantes,
      confirmedBy: claim.confirmedBy || null,
      date: FieldValue.serverTimestamp(),
    });
    tx.update(claimRef, {
      status: 'redeemed',
      stampsRequired: requeridos,
      stampsRemaining: restantes,
      redeemedAt: FieldValue.serverTimestamp(),
    });
  });
});

// ---------------------------------------------------------------------------
// Sellos: solo el servidor los entrega. Las reglas no dejan que la app escriba
// huecaStamps, totalStamps, rewardsCount ni zonePrizes.
// ---------------------------------------------------------------------------

const QR_VIGENCIA_MS = 10 * 60 * 1000;
const SELLOS_PREMIO_ZONA = 5;
const META_GRATIS_POR_DEFECTO = 50;
const ZONAS_QUITO = ['Centro', 'Norte', 'Sur', 'Valles'];
const ID_SEGURO = /^[A-Za-z0-9_.:-]{1,200}$/;
const CLAVE_INVITADO = /^[A-Za-z0-9_-]{32,128}$/;

function exigirId(valor, campo) {
  const id = typeof valor === 'string' ? valor.trim() : '';
  if (!ID_SEGURO.test(id)) throw new HttpsError('invalid-argument', `${campo} no es válido.`);
  return id;
}

function exigirClaveInvitado(valor) {
  const clave = typeof valor === 'string' ? valor : '';
  if (!CLAVE_INVITADO.test(clave)) throw new HttpsError('invalid-argument', 'La clave de invitado no es válida.');
  return clave;
}

// Hueca publicada: misma lógica que Hueca.fromFirestore en la app
function huecaHabilitada(data) {
  const activa = data.isActive === true || data.isActive === 'true';
  const confirmada = data.isSectorConfirmed !== undefined ? data.isSectorConfirmed === true : activa;
  return activa && confirmada;
}

/**
 * Si la hueca sale en el álbum de cromos por zona. Las huecas nuevas nacen con
 * zoneRewardConsent.accepted = false; las que existían antes de la autorización no
 * tienen el campo y siguen participando.
 */
function participaEnAlbum(data) {
  return !(data.zoneRewardConsent && data.zoneRewardConsent.accepted === false);
}

function nombreSucursal(hueca, branchId) {
  const sucursales = Array.isArray(hueca.branches) ? hueca.branches : [];
  const sucursal = sucursales.find((b) => b && b.id === branchId);
  return (sucursal && typeof sucursal.name === 'string' && sucursal.name) || 'Matriz Principal';
}

/**
 * Canjea un QR de sellos. El servidor decide todo con lo que emitió el negocio:
 * hueca, sucursal y sellos no se leen de lo que manda la app. Sin sesión se guarda
 * a nombre de una clave de invitado y se pasa a la cuenta al iniciar sesión.
 */
exports.canjearQrSellos = onCall(async (request) => {
  const token = exigirId(request.data?.token, 'El código');
  const uid = request.auth?.uid || null;
  const claveInvitado = uid ? null : exigirClaveInvitado(request.data?.guestKey);

  const emitidoRef = db.collection('issued_qr_tokens').doc(token);
  const previo = await emitidoRef.get();
  if (!previo.exists) throw new HttpsError('not-found', 'Código QR no válido.');
  const huecaId = previo.get('huecaId');
  if (await suscripcionVencida(huecaId)) {
    throw new HttpsError('failed-precondition', 'suspendida');
  }

  return db.runTransaction(async (tx) => {
    const canjeRef = db.collection('redeemed_qr_tokens').doc(token);
    const huecaRef = db.collection('huecas').doc(huecaId);
    const ajustesRef = db.collection('settings').doc('subscription');
    const userRef = uid ? db.collection('users').doc(uid) : null;
    const lecturas = [tx.get(emitidoRef), tx.get(canjeRef), tx.get(huecaRef), tx.get(ajustesRef)];
    if (userRef) lecturas.push(tx.get(userRef));
    const [emitido, canje, huecaSnap, ajustes, userSnap] = await Promise.all(lecturas);

    if (!emitido.exists) throw new HttpsError('not-found', 'Código QR no válido.');
    if (canje.exists) throw new HttpsError('already-exists', 'Este código QR ya fue utilizado.');
    const creado = emitido.get('createdAt');
    if (!creado || Date.now() > creado.toMillis() + QR_VIGENCIA_MS) {
      throw new HttpsError('deadline-exceeded', 'Este código QR venció.');
    }
    if (!huecaSnap.exists || !huecaHabilitada(huecaSnap.data())) {
      throw new HttpsError('failed-precondition', 'sin-confirmar');
    }
    if (userRef && !userSnap.exists) throw new HttpsError('not-found', 'No se encontró tu perfil.');

    const sellos = emitido.get('points');
    if (!Number.isInteger(sellos) || sellos < 1 || sellos > 10) {
      throw new HttpsError('failed-precondition', 'Código QR no válido.');
    }
    const hueca = huecaSnap.data();
    const branchId = typeof emitido.get('branchId') === 'string' ? emitido.get('branchId') : 'matriz';
    const branchName = nombreSucursal(hueca, branchId);

    tx.set(canjeRef, {
      token,
      huecaId,
      branchId,
      branchName,
      points: sellos,
      redeemedBy: uid || 'guest_local',
      ...(claveInvitado ? { guestKey: claveInvitado, claimedBy: null } : {}),
      redeemedAt: FieldValue.serverTimestamp(),
    });

    aplicarSellos(tx, {
      huecaRef, hueca, ajustes, userRef, userId: uid || 'guest_local', sellos, branchId, branchName,
      customerName: userSnap ? primerNombre(userSnap.get('name')) : null,
    });
    return { huecaId, branchId, branchName, points: sellos };
  });
});

/**
 * Lo común a cualquier entrega de sellos, dentro de la transacción: suma al usuario
 * (si tiene cuenta), deja el historial y cuenta los sellos de la hueca para la suscripción.
 */
function aplicarSellos(tx, {
  huecaRef, hueca, ajustes, userRef, userId, sellos, branchId, branchName, via, customerName, staffUid,
}) {
  if (userRef) {
    tx.update(
      userRef,
      new FieldPath('gamification', 'huecaStamps', huecaRef.id), FieldValue.increment(sellos),
      new FieldPath('gamification', 'totalStamps'), FieldValue.increment(sellos),
      new FieldPath('gamification', 'points'), FieldValue.increment(sellos * 10),
    );
  }

  tx.set(huecaRef.collection('stamp_history').doc(), {
    userId,
    stamps: sellos,
    branchId,
    branchName,
    via: via || 'qr_hueca',
    ...(customerName ? { customerName } : {}),
    ...(staffUid ? { staffUid } : {}),
    date: FieldValue.serverTimestamp(),
  });

  // Historial del comensal (lo lee con miHistorialSellos)
  if (userRef) {
    tx.set(userRef.collection('stamp_log').doc(), {
      huecaId: huecaRef.id,
      huecaName: hueca.name || '',
      stamps: sellos,
      branchName,
      via: via || 'qr_hueca',
      date: FieldValue.serverTimestamp(),
    });
  }

  // Sellos entregados por la hueca y, si llega a la meta gratis, inicio de la gracia
  const metrica = { 'metrics.stampsGiven': FieldValue.increment(sellos) };
  const entregados = Number(hueca.metrics?.stampsGiven) || 0;
  const meta = Number(ajustes.exists && ajustes.get('freeTierMaxStamps')) || META_GRATIS_POR_DEFECTO;
  const sub = hueca.subscription || {};
  if (entregados + sellos >= meta && !sub.gracePeriodStartDate &&
      sub.status !== 'active' && sub.status !== 'under_review') {
    metrica['subscription.gracePeriodStartDate'] = FieldValue.serverTimestamp();
  }
  tx.update(huecaRef, metrica);
}

/**
 * Al iniciar sesión, pasa a la cuenta los sellos que el servidor registró con la
 * clave de invitado de ese teléfono. Lo guardado en el celular no cuenta como prueba.
 */
exports.migrarSellosInvitado = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const clave = exigirClaveInvitado(request.data?.guestKey);
  const userRef = db.collection('users').doc(uid);
  const consulta = db.collection('redeemed_qr_tokens').where('guestKey', '==', clave).limit(200);

  return db.runTransaction(async (tx) => {
    const [userSnap, canjes] = await Promise.all([tx.get(userRef), tx.get(consulta)]);
    if (!userSnap.exists) throw new HttpsError('not-found', 'No se encontró tu perfil.');

    const porHueca = new Map();
    let total = 0;
    for (const canje of canjes.docs) {
      if (canje.get('claimedBy')) continue;
      const sellos = canje.get('points');
      if (!Number.isInteger(sellos) || sellos < 1) continue;
      porHueca.set(canje.get('huecaId'), (porHueca.get(canje.get('huecaId')) || 0) + sellos);
      total += sellos;
      tx.update(canje.ref, { claimedBy: uid, claimedAt: FieldValue.serverTimestamp() });
      tx.set(userRef.collection('stamp_log').doc(), {
        huecaId: canje.get('huecaId'),
        huecaName: '',
        stamps: sellos,
        branchName: canje.get('branchName') || '',
        via: 'invitado',
        date: canje.get('redeemedAt') || FieldValue.serverTimestamp(),
      });
    }
    if (total === 0) return { stamps: 0 };

    const cambios = [
      new FieldPath('gamification', 'totalStamps'), FieldValue.increment(total),
      new FieldPath('gamification', 'points'), FieldValue.increment(total * 10),
    ];
    for (const [huecaId, sellos] of porHueca) {
      cambios.push(new FieldPath('gamification', 'huecaStamps', huecaId), FieldValue.increment(sellos));
    }
    tx.update(userRef, ...cambios);
    return { stamps: total };
  });
});

// Misma lógica que normalizeQuitoZone() en lib/models/quito_zones.dart
function normalizarZona(texto) {
  const s = String(texto || '').toLowerCase().trim()
    .replace(/á/g, 'a').replace(/é/g, 'e').replace(/í/g, 'i')
    .replace(/ó/g, 'o').replace(/ú/g, 'u').replace(/ñ/g, 'n');
  if (!s || ['todo quito', 'all quito', 'todos', 'all'].includes(s)) return null;
  const tiene = (palabras) => palabras.some((p) => s.includes(p));
  if (tiene(['valle', 'cumbaya', 'tumbaco', 'chillos', 'conocoto', 'sangolqui', 'san rafael',
    'puembo', 'pifo', 'alangasi', 'amaguana', 'capelo', 'armenia', 'playa chica'])) return 'Valles';
  if (tiene(['sur', 'villaflora', 'magdalena', 'chimbacalle', 'solanda', 'quitumbe', 'chillogallo',
    'guamani', 'recreo', 'pintado', 'cinco esquinas', '5 esquinas', 'barrio nuevo', 'ferroviaria',
    'la mena', 'san bartolo', 'santa rita'])) return 'Sur';
  if (tiene(['centro', 'la ronda', 'san roque', 'san blas', 'san juan', 'la tola', 'san marcos',
    'panecillo', 'santo domingo', 'plaza grande', 'el tejar', 'mercado central'])) return 'Centro';
  if (tiene(['norte', 'mariscal', 'floresta', 'guapulo', 'carolina', 'inaquito', 'bellavista', 'batan',
    'cotocollao', 'carcelen', 'calderon', 'ponceano', 'kennedy', 'pomasqui', 'rumipamba',
    'granda centeno', 'galo plaza', 'monteserrin', 'comite', 'el inca', 'san carlos', 'mitad del mundo'])) return 'Norte';
  return null;
}

// Misma lógica que _isHuecaStickerUnlocked() en lib/screens/album_screen.dart
function cromoDesbloqueado(id, hueca, coleccion) {
  if (coleccion.has(id) || coleccion.has(`${id}_matriz`)) return true;
  if (hueca.secretSticker?.id && coleccion.has(String(hueca.secretSticker.id))) return true;
  const sucursales = Array.isArray(hueca.branches) ? hueca.branches : [];
  return sucursales.some((b) => b && (coleccion.has(`${id}_${b.id}`) ||
    (b.secretSticker?.id && coleccion.has(String(b.secretSticker.id)))));
}

/**
 * Premio de zona: una sola vez por zona, en una hueca de esa zona y con todos sus
 * cromos completos. La lista de cromos la sigue escribiendo la app, así que este
 * control no prueba la visita; el tope real son 4 sellos por cada una de las 4 zonas.
 */
exports.reclamarPremioZona = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const zona = request.data?.sector;
  if (!ZONAS_QUITO.includes(zona)) throw new HttpsError('invalid-argument', 'La zona no es válida.');
  const huecaId = exigirId(request.data?.huecaId, 'La hueca');

  const huecas = await db.collection('huecas').get();
  const deLaZona = huecas.docs.filter((d) => {
    const data = d.data();
    return huecaHabilitada(data) && participaEnAlbum(data) &&
      (normalizarZona(data.sector) || normalizarZona(data.address) || 'Centro') === zona;
  });
  if (!deLaZona.some((d) => d.id === huecaId)) {
    throw new HttpsError('failed-precondition', 'Esa hueca no participa en el álbum de esta zona.');
  }

  const userRef = db.collection('users').doc(uid);
  await db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) throw new HttpsError('not-found', 'No se encontró tu perfil.');
    const gamification = userSnap.get('gamification') || {};
    if (gamification.zonePrizes && gamification.zonePrizes[zona]) {
      throw new HttpsError('already-exists', 'Ya reclamaste el premio de esta zona.');
    }
    const coleccion = new Set(Array.isArray(gamification.collectedStickers) ? gamification.collectedStickers.map(String) : []);
    if (!deLaZona.every((d) => cromoDesbloqueado(d.id, d.data(), coleccion))) {
      throw new HttpsError('failed-precondition', 'Aún faltan cromos de esta zona.');
    }
    tx.update(
      userRef,
      new FieldPath('gamification', 'huecaStamps', huecaId), FieldValue.increment(SELLOS_PREMIO_ZONA),
      new FieldPath('gamification', 'zonePrizes', zona), { huecaId, claimedAt: Timestamp.now() },
    );
  });
  return { stamps: SELLOS_PREMIO_ZONA };
});

/** Texto que acepta el dueño; se guarda tal cual junto con la fecha para dejar constancia. */
function textoAutorizacionZona(nombre, zona) {
  return `Yo, como responsable de ${nombre}, autorizo que mi hueca participe en el álbum de cromos de la zona ${zona}. ` +
    `Si un comensal completa todos los cromos de esa zona, puede elegir cualquiera de las huecas participantes para ` +
    `recibir ${SELLOS_PREMIO_ZONA} sellos de premio; si elige mi hueca, los sellos se suman a su tarjeta de mi local ` +
    `y le entregaré el premio de la tarjeta cuando la complete.`;
}

/**
 * El dueño autoriza (o retira) la participación de su hueca en el álbum por zona.
 * Solo el dueño: un encargado no puede comprometer a la hueca.
 */
exports.autorizarPremioZona = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const huecaId = exigirId(request.data?.huecaId, 'La hueca');
  const acepta = request.data?.accepted;
  if (typeof acepta !== 'boolean') throw new HttpsError('invalid-argument', 'Falta la respuesta.');

  const huecaRef = db.collection('huecas').doc(huecaId);
  const snap = await huecaRef.get();
  if (!snap.exists) throw new HttpsError('not-found', 'No se encontró la hueca.');
  if (snap.get('ownerId') !== uid) {
    throw new HttpsError('permission-denied', 'Solo el dueño de la hueca puede dar esta autorización.');
  }
  const data = snap.data();
  const zona = normalizarZona(data.sector) || normalizarZona(data.address) || 'Centro';
  const texto = textoAutorizacionZona(data.name || 'mi hueca', zona);
  const registro = {
    accepted: acepta,
    at: FieldValue.serverTimestamp(),
    by: uid,
    email: String(request.auth.token?.email || ''),
    zone: zona,
    stamps: SELLOS_PREMIO_ZONA,
    text: texto,
  };
  const batch = db.batch();
  batch.update(huecaRef, { zoneRewardConsent: registro });
  batch.set(huecaRef.collection('consent_log').doc(), registro);
  await batch.commit();
  return { accepted: acepta, zone: zona, stamps: SELLOS_PREMIO_ZONA, text: texto };
});

const DIAS_SOLICITUD_RECHAZADA = 7;

/** Ruta dentro del bucket a partir de la URL de descarga de Firebase Storage. */
function rutaStorage(url) {
  const m = /\/o\/([^?]+)/.exec(String(url || ''));
  return m ? decodeURIComponent(m[1]) : null;
}

/**
 * Borra las solicitudes de huecas rechazadas hace más de 7 días, con su foto. Así los datos
 * de quien la envió no se guardan más de lo necesario (LOPDP, principio de conservación).
 */
async function borrarSolicitudesRechazadas(ahora = Date.now()) {
  const limite = Timestamp.fromMillis(ahora - DIAS_SOLICITUD_RECHAZADA * 24 * 60 * 60 * 1000);
  // Se filtra la fecha aquí para no necesitar un índice compuesto (son pocas solicitudes)
  const rechazadas = await db.collection('hueca_requests').where('status', '==', 'rejected').get();
  const viejas = rechazadas.docs.filter((d) => {
    const fecha = d.get('reviewedAt');
    return fecha && typeof fecha.toMillis === 'function' && fecha.toMillis() <= limite.toMillis();
  });
  let borradas = 0;
  for (const doc of viejas) {
    const ruta = rutaStorage(doc.get('photoUrl'));
    if (ruta && ruta.startsWith('hueca_requests/')) {
      try {
        await admin.storage().bucket().file(ruta).delete({ ignoreNotFound: true });
      } catch (err) {
        logger.warn(`No se pudo borrar la foto de la solicitud ${doc.id}: ${err.message}`);
      }
    }
    await doc.ref.delete();
    borradas++;
  }
  if (borradas) logger.info(`Se borraron ${borradas} solicitudes rechazadas`);
  return borradas;
}
exports._borrarSolicitudesRechazadas = borrarSolicitudesRechazadas;

exports.limpiarSolicitudesRechazadas = onSchedule(
  { schedule: 'every day 03:00', timeZone: 'America/Guayaquil' },
  async () => { await borrarSolicitudesRechazadas(); },
);

/** Avisa por push al dueño cuando el admin aprueba la solicitud de su hueca. */
exports.avisarHuecaAprobada = onDocumentUpdated('hueca_requests/{id}', async (event) => {
  const antes = event.data?.before.data();
  const despues = event.data?.after.data();
  if (!antes || !despues || antes.status === 'approved' || despues.status !== 'approved') return;
  if (!despues.createdHuecaId) return;

  // Le llega solo a quien hizo la solicitud. Si la envió sin cuenta (anon_...), al dueño asignado.
  let destinatario = despues.requestedBy;
  if (!destinatario || destinatario.startsWith('anon_')) {
    const hueca = await db.collection('huecas').doc(despues.createdHuecaId).get();
    destinatario = hueca.exists ? hueca.get('ownerId') : null;
  }
  if (!destinatario) return;
  const usuario = await db.collection('users').doc(destinatario).get();
  const tokens = (usuario.exists && usuario.get('fcmTokens')) || [];
  if (tokens.length === 0) {
    logger.info(`Solicitud ${event.params.id}: el solicitante no tiene dispositivos registrados para push`);
    return;
  }

  const res = await getMessaging().sendEachForMulticast({
    tokens,
    notification: {
      title: '¡Tu hueca fue aprobada! 🎉',
      body: `${despues.huecaName || 'Tu hueca'} ya está en HueQuito. Entra y configúrala.`,
    },
    data: { type: 'hueca_aprobada', huecaId: despues.createdHuecaId },
    android: { priority: 'high', notification: { channelId: 'huequito_promotions' } },
    webpush: { fcmOptions: { link: `${APP_URL}/#/business/dashboard` } },
  });
  logger.info(`Solicitud ${event.params.id}: push enviado a ${res.successCount}/${tokens.length} dispositivos`);
});

/** Respaldo: si el admin aprueba a mano un aviso pendiente, también se envía. */
exports.enviarAvisoAprobado = onDocumentUpdated('notifications/{id}', async (event) => {
  const antes = event.data?.before.data();
  const despues = event.data?.after.data();
  if (!antes || !despues) return;
  if (antes.status !== 'approved' && despues.status === 'approved' && despues.reviewedBy !== 'auto_business') {
    await enviarSiCorresponde(event.data.after.ref, despues);
  }
});

/** Cada 5 minutos envía los avisos programados cuya hora ya llegó. */
exports.enviarAvisosProgramados = onSchedule({ schedule: 'every 5 minutes', timeZone: 'America/Guayaquil' }, async () => {
  const ahora = Timestamp.now();
  const desde = Timestamp.fromMillis(ahora.toMillis() - 6 * 3600 * 1000);
  const programados = await db.collection('notifications')
    .where('scheduledFor', '<=', ahora)
    .where('scheduledFor', '>=', desde)
    .get();
  for (const doc of programados.docs) {
    const aviso = doc.data();
    if (aviso.status === 'approved' && !aviso.pushSentAt) {
      await enviarSiCorresponde(doc.ref, aviso);
    }
  }
});

async function enviarSiCorresponde(ref, aviso) {
  if (!aviso || aviso.pushSentAt) return;
  const programado = aviso.scheduledFor && aviso.scheduledFor.toMillis() > Date.now();
  if (programado) return; // lo enviará enviarAvisosProgramados

  // Marca primero para no enviar dos veces si se cruzan dos funciones
  const reservado = await db.runTransaction(async (tx) => {
    const actual = await tx.get(ref);
    if (!actual.exists || actual.get('pushSentAt')) return false;
    tx.update(ref, { pushSentAt: FieldValue.serverTimestamp() });
    return true;
  });
  if (!reservado) return;

  // Comensales suscritos a la hueca y sus dispositivos
  const usuarios = await db.collection('users').where('subscribedHuecas', 'array-contains', aviso.huecaId).get();
  const duenosDeToken = new Map();
  usuarios.forEach((u) => {
    for (const token of u.get('fcmTokens') || []) duenosDeToken.set(token, u.ref);
  });
  const tokens = [...duenosDeToken.keys()];

  let enviados = 0;
  for (let i = 0; i < tokens.length; i += 500) {
    const lote = tokens.slice(i, i + 500);
    const res = await getMessaging().sendEachForMulticast({
      tokens: lote,
      notification: { title: tituloPush(aviso), body: aviso.message || '' },
      data: { huecaId: aviso.huecaId, notificationId: ref.id },
      android: { priority: 'high', notification: { channelId: 'huequito_promotions' } },
      webpush: { fcmOptions: { link: `${APP_URL}/#/hueca_detail?id=${aviso.huecaId}` } },
    });
    enviados += res.successCount;

    // Borra los tokens de dispositivos que ya no existen
    const limpieza = [];
    res.responses.forEach((r, idx) => {
      const code = r.error?.code || '';
      if (code.includes('registration-token-not-registered') || code.includes('invalid-registration-token')) {
        const token = lote[idx];
        limpieza.push(duenosDeToken.get(token).update({ fcmTokens: FieldValue.arrayRemove(token) }));
      }
    });
    await Promise.all(limpieza);
  }

  await ref.update({ pushCount: enviados });
  logger.info(`Aviso ${ref.id}: push enviado a ${enviados}/${tokens.length} dispositivos`);
}

// =====================================================================
// Etiquetas del quiz con IA: cuando una hueca sube o cambia su menú
// =====================================================================
const etiquetasIa = require('./etiquetas_ia');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');

exports.etiquetarHuecaConIa = onDocumentWritten(
  { document: 'huecas/{id}', timeoutSeconds: 120, memory: '512MiB', maxInstances: 3 },
  async (event) => {
    const after = event.data && event.data.after;
    if (!after || !after.exists) return;
    const data = after.data();
    // Filtro barato antes de llamar a la IA (las propias escrituras de esta función caen aquí)
    const motivo = etiquetasIa.motivoParaSaltar(data);
    if (motivo) {
      // El precio sigue al menú aunque las etiquetas las haya puesto el admin
      const precio = etiquetasIa.cambiosDePrecio(data);
      if (precio) {
        await after.ref.update(precio);
        logger.info(`Precio ${event.params.id} según el menú`, precio);
      }
      return;
    }
    try {
      const r = await etiquetasIa.etiquetarHueca({ db, ref: after.ref, data, FieldValue, logger });
      logger.info(`Etiquetas IA ${event.params.id}`, r);
    } catch (err) {
      logger.error(`Etiquetas IA ${event.params.id}: no se pudo etiquetar`, String(err && err.stack || err));
    }
  },
);

/**
 * Prueba sin guardar: el admin ve qué etiquetas pondría la IA a cada hueca y las compara con
 * las que tiene. Sirve para revisar el criterio antes de confiar en la función automática.
 */
exports.probarEtiquetasIa = onCall({ timeoutSeconds: 300, memory: '512MiB' }, async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión como admin.');
  const email = request.auth.token && request.auth.token.email;
  let esAdmin = email === 'admin@huequito.com';
  if (!esAdmin) {
    const u = await db.collection('users').doc(uid).get();
    esAdmin = u.exists && u.get('role') === 'admin';
  }
  if (!esAdmin) throw new HttpsError('permission-denied', 'Solo el admin puede probar las etiquetas.');

  const ids = Array.isArray(request.data && request.data.huecaIds) ? request.data.huecaIds.slice(0, 30).map(String) : null;
  const docs = ids
    ? (await Promise.all(ids.map((id) => db.collection('huecas').doc(id).get()))).filter((d) => d.exists)
    : (await db.collection('huecas').get()).docs.slice(0, 30);

  const resultados = [];
  // De a 4 para no saturar el modelo
  for (let i = 0; i < docs.length; i += 4) {
    const lote = docs.slice(i, i + 4);
    resultados.push(...await Promise.all(lote.map(async (d) => {
      const data = d.data();
      const base = { id: d.id, nombre: String(data.name || ''), platos: etiquetasIa.platosDe(data).length };
      if (base.platos < 2) return { ...base, error: 'El menú tiene muy pocos platos' };
      try {
        const { respuesta, modelo } = await etiquetasIa.preguntarIa(etiquetasIa.construirPrompt(data), logger);
        const { campos, nota } = etiquetasIa.validarEtiquetas(respuesta, data);
        return { ...base, modelo, campos, nota };
      } catch (err) {
        return { ...base, error: String(err && err.message || err).slice(0, 300) };
      }
    })));
  }
  return { resultados };
});

// ---------------------------------------------------------------------------
// QR del comensal y tarjetas de Google Wallet. El comensal tiene un solo código
// (el mismo en la app y en todas sus tarjetas del Wallet); la hueca lo escanea y
// el servidor le entrega los sellos. Lo de Wallet necesita el secreto
// WALLET_SERVICE_ACCOUNT y el parámetro WALLET_ISSUER_ID (ver docs/WALLET.md).
// ---------------------------------------------------------------------------
const wallet = require('./wallet');
const { defineSecret, defineString } = require('firebase-functions/params');

const WALLET_CUENTA = defineSecret('WALLET_SERVICE_ACCOUNT');
const WALLET_ISSUER = defineString('WALLET_ISSUER_ID', { default: '' });
const ESPERA_ENTRE_SELLOS_MS = 10 * 60 * 1000;

function configWallet() {
  const issuerId = (WALLET_ISSUER.value() || '').trim();
  let cuenta = null;
  try {
    cuenta = JSON.parse(WALLET_CUENTA.value() || 'null');
  } catch (_) {
    cuenta = null;
  }
  if (!issuerId || !cuenta || !cuenta.client_email || !cuenta.private_key) return null;
  return { issuerId, cuenta };
}

/** Código del usuario: lo crea la primera vez. Solo el servidor escribe member_cards y member_codes. */
async function obtenerCodigoSocio(uid) {
  const tarjetaRef = db.collection('member_cards').doc(uid);
  const existente = await tarjetaRef.get();
  if (existente.exists && existente.get('code')) return existente.get('code');

  for (let intento = 0; intento < 5; intento++) {
    const codigo = wallet.nuevoCodigo();
    const codigoRef = db.collection('member_codes').doc(codigo);
    const creado = await db.runTransaction(async (tx) => {
      const [tarjeta, ocupado] = await Promise.all([tx.get(tarjetaRef), tx.get(codigoRef)]);
      if (tarjeta.exists && tarjeta.get('code')) return tarjeta.get('code');
      if (ocupado.exists) return null;
      tx.set(codigoRef, { uid, createdAt: FieldValue.serverTimestamp() });
      tx.set(tarjetaRef, { code: codigo, createdAt: FieldValue.serverTimestamp() }, { merge: true });
      return codigo;
    });
    if (creado) return creado;
  }
  throw new HttpsError('internal', 'No se pudo crear tu código. Intenta de nuevo.');
}

async function exigirPerfil(uid) {
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión para tener tu QR.');
  const user = await db.collection('users').doc(uid).get();
  if (!user.exists) throw new HttpsError('failed-precondition', 'Crea tu cuenta para tener tu QR.');
  return user;
}

const primerNombre = (nombre) => String(nombre || '').trim().split(/\s+/)[0] || 'Cliente';

/** El comensal pide su código para mostrarlo en la app. */
exports.miCodigoSocio = onCall(async (request) => {
  const uid = request.auth?.uid;
  await exigirPerfil(uid);
  const codigo = await obtenerCodigoSocio(uid);
  return { code: codigo, qr: wallet.valorQr(codigo), display: wallet.codigoLegible(codigo) };
});

/**
 * La hueca escanea el QR del comensal y le da sellos. Solo el dueño o un encargado
 * de esa hueca; la sucursal sale de la invitación del encargado, no de la app.
 */
exports.sellarCliente = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const huecaId = exigirId(request.data?.huecaId, 'La hueca');
  const codigo = wallet.leerCodigo(request.data?.code);
  if (!codigo) throw new HttpsError('invalid-argument', 'Este no es un QR de cliente de HueQuito.');
  const sellos = request.data?.stamps;
  if (!Number.isInteger(sellos) || sellos < 1 || sellos > 10) {
    throw new HttpsError('invalid-argument', 'Puedes dar de 1 a 10 sellos.');
  }

  const huecaRef = db.collection('huecas').doc(huecaId);
  const huecaPrevia = await huecaRef.get();
  if (!huecaPrevia.exists) throw new HttpsError('not-found', 'No se encontró la hueca.');
  let branchId = 'matriz';
  if (huecaPrevia.get('ownerId') !== uid) {
    const correo = String(request.auth.token?.email || '').toLowerCase();
    const invitacion = correo ? await db.collection('branch_invitations').doc(correo).get() : null;
    if (!invitacion || !invitacion.exists || invitacion.get('huecaId') !== huecaId) {
      throw new HttpsError('permission-denied', 'Solo el personal de la hueca puede dar sellos.');
    }
    branchId = typeof invitacion.get('branchId') === 'string' && invitacion.get('branchId') ? invitacion.get('branchId') : 'matriz';
  }

  const socio = await db.collection('member_codes').doc(codigo).get();
  if (!socio.exists) throw new HttpsError('not-found', 'No encontramos a este cliente. Pídele que abra su QR en HueQuito.');
  const clienteUid = socio.get('uid');
  if (clienteUid === uid) throw new HttpsError('permission-denied', 'No puedes darte sellos a ti mismo.');
  if (await suscripcionVencida(huecaId)) throw new HttpsError('failed-precondition', 'suspendida');

  return db.runTransaction(async (tx) => {
    const userRef = db.collection('users').doc(clienteUid);
    const esperaRef = db.collection('stamp_cooldowns').doc(`${huecaId}_${clienteUid}`);
    const ajustesRef = db.collection('settings').doc('subscription');
    const [huecaSnap, userSnap, espera, ajustes] = await Promise.all([
      tx.get(huecaRef), tx.get(userRef), tx.get(esperaRef), tx.get(ajustesRef),
    ]);
    if (!huecaSnap.exists || !huecaHabilitada(huecaSnap.data())) {
      throw new HttpsError('failed-precondition', 'sin-confirmar');
    }
    if (!userSnap.exists) throw new HttpsError('not-found', 'No encontramos a este cliente.');
    const ultimo = espera.exists && espera.get('at') ? espera.get('at').toMillis() : 0;
    if (Date.now() < ultimo + ESPERA_ENTRE_SELLOS_MS) {
      const minutos = Math.ceil((ultimo + ESPERA_ENTRE_SELLOS_MS - Date.now()) / 60000);
      throw new HttpsError('resource-exhausted', `Este cliente ya recibió sellos hace poco. Espera ${minutos} min.`);
    }

    const hueca = huecaSnap.data();
    const branchName = nombreSucursal(hueca, branchId);
    tx.set(esperaRef, { at: FieldValue.serverTimestamp(), huecaId, userId: clienteUid });
    aplicarSellos(tx, {
      huecaRef, hueca, ajustes, userRef, userId: clienteUid, sellos, branchId, branchName, via: 'qr_cliente',
      customerName: primerNombre(userSnap.get('name')), staffUid: uid,
    });
    const previos = Number(userSnap.get(new FieldPath('gamification', 'huecaStamps', huecaId))) || 0;
    return {
      customerName: primerNombre(userSnap.get('name')),
      stamps: sellos,
      huecaStamps: previos + sellos,
      target: wallet.metaSellos(hueca),
      branchName,
    };
  });
});

/**
 * La hueca canjea el premio escaneando el QR del comensal (el de la app o el de su tarjeta
 * de Google Wallet). Así funciona aunque el comensal no tenga HueQuito instalado.
 * Todo pasa en una transacción: si no le alcanzan los sellos, no se descuenta nada.
 */
exports.canjearPremioCliente = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const huecaId = exigirId(request.data?.huecaId, 'La hueca');
  const codigo = wallet.leerCodigo(request.data?.code);
  if (!codigo) throw new HttpsError('invalid-argument', 'Este no es un QR de cliente de HueQuito.');

  const huecaRef = db.collection('huecas').doc(huecaId);
  const huecaPrevia = await huecaRef.get();
  if (!huecaPrevia.exists) throw new HttpsError('not-found', 'No se encontró la hueca.');
  let branchId = 'matriz';
  if (huecaPrevia.get('ownerId') !== uid) {
    const correo = String(request.auth.token?.email || '').toLowerCase();
    const invitacion = correo ? await db.collection('branch_invitations').doc(correo).get() : null;
    if (!invitacion || !invitacion.exists || invitacion.get('huecaId') !== huecaId) {
      throw new HttpsError('permission-denied', 'Solo el personal de la hueca puede canjear premios.');
    }
    branchId = typeof invitacion.get('branchId') === 'string' && invitacion.get('branchId') ? invitacion.get('branchId') : 'matriz';
  }

  const socio = await db.collection('member_codes').doc(codigo).get();
  if (!socio.exists) throw new HttpsError('not-found', 'No encontramos a este cliente. Pídele que abra su QR en HueQuito.');
  const clienteUid = socio.get('uid');
  if (clienteUid === uid) throw new HttpsError('permission-denied', 'No puedes canjear tu propio premio.');

  return db.runTransaction(async (tx) => {
    const userRef = db.collection('users').doc(clienteUid);
    const [huecaSnap, userSnap] = await Promise.all([tx.get(huecaRef), tx.get(userRef)]);
    if (!huecaSnap.exists || !huecaHabilitada(huecaSnap.data())) {
      throw new HttpsError('failed-precondition', 'sin-confirmar');
    }
    if (!userSnap.exists) throw new HttpsError('not-found', 'No encontramos a este cliente.');

    const hueca = huecaSnap.data();
    const requeridos = wallet.metaSellos(hueca);
    const actuales = Number(userSnap.get(new FieldPath('gamification', 'huecaStamps', huecaId))) || 0;
    if (!(actuales >= requeridos)) {
      const faltan = requeridos - actuales;
      throw new HttpsError('out-of-range',
        `Todavía no completa su cartilla: tiene ${actuales} de ${requeridos} sellos (le ${faltan === 1 ? 'falta 1' : `faltan ${faltan}`}).`);
    }

    const restantes = actuales - requeridos;
    const premio = wallet.textoPremio(hueca);
    const branchName = nombreSucursal(hueca, branchId);
    tx.update(userRef,
      new FieldPath('gamification', 'huecaStamps', huecaId), restantes,
      new FieldPath('gamification', 'rewardsCount'), FieldValue.increment(1),
    );
    tx.update(huecaRef, { 'metrics.rewardsRedeemed': FieldValue.increment(1) });
    tx.set(huecaRef.collection('redemptions').doc(), {
      userId: clienteUid,
      customerName: primerNombre(userSnap.get('name')),
      rewardText: premio,
      stampsUsed: requeridos,
      stampsRemaining: restantes,
      confirmedBy: uid,
      branchId,
      branchName,
      via: 'qr_cliente',
      date: FieldValue.serverTimestamp(),
    });
    tx.set(userRef.collection('stamp_log').doc(), {
      huecaId,
      huecaName: hueca.name || '',
      stamps: -requeridos,
      branchName,
      via: 'canje',
      reward: premio,
      date: FieldValue.serverTimestamp(),
    });
    return {
      customerName: primerNombre(userSnap.get('name')),
      reward: premio,
      stampsUsed: requeridos,
      remaining: restantes,
      target: requeridos,
    };
  });
});

/** Últimos sellos que recibió el comensal, del más nuevo al más viejo. */
exports.miHistorialSellos = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Inicia sesión.');
  const consulta = await db.collection('users').doc(uid).collection('stamp_log')
    .orderBy('date', 'desc').limit(50).get();
  return {
    items: consulta.docs.map((d) => ({
      huecaId: d.get('huecaId') || '',
      huecaName: d.get('huecaName') || '',
      stamps: Number(d.get('stamps')) || 0,
      branchName: d.get('branchName') || '',
      via: d.get('via') || '',
      reward: d.get('reward') || '',
      date: d.get('date') ? d.get('date').toMillis() : null,
    })),
  };
});

/** Enlace "Agregar a Google Wallet" con la tarjeta del comensal en una hueca. */
exports.paseWallet = onCall({ secrets: [WALLET_CUENTA] }, async (request) => {
  const uid = request.auth?.uid;
  const user = await exigirPerfil(uid);
  const huecaId = exigirId(request.data?.huecaId, 'La hueca');
  const config = configWallet();
  if (!config) throw new HttpsError('failed-precondition', 'wallet-no-configurado');

  const huecaSnap = await db.collection('huecas').doc(huecaId).get();
  if (!huecaSnap.exists || !huecaHabilitada(huecaSnap.data())) {
    throw new HttpsError('not-found', 'Esta hueca no está disponible.');
  }
  const hueca = huecaSnap.data();
  const codigo = await obtenerCodigoSocio(uid);
  const sellos = Number(user.get(new FieldPath('gamification', 'huecaStamps', huecaId))) || 0;

  const url = wallet.enlaceGuardar({
    cuenta: config.cuenta,
    clase: wallet.claseHueca(config.issuerId, huecaId, hueca),
    objeto: wallet.objetoUsuario({
      issuerId: config.issuerId, uid, huecaId, hueca, codigo, nombre: user.get('name'), sellos,
    }),
    origenes: [APP_URL],
  });
  // Para saber a qué tarjetas mandarles los sellos nuevos
  await db.collection('member_cards').doc(uid).set(
    { walletHuecas: { [huecaId]: true } }, { merge: true },
  );
  return { url };
});

/** Cuando cambian los sellos de un usuario, se actualizan sus tarjetas del Wallet. */
exports.actualizarTarjetasWallet = onDocumentUpdated(
  { document: 'users/{uid}', secrets: [WALLET_CUENTA] },
  async (event) => {
    const antes = event.data?.before.get('gamification.huecaStamps') || {};
    const despues = event.data?.after.get('gamification.huecaStamps') || {};
    const cambiadas = [...new Set([...Object.keys(antes), ...Object.keys(despues)])]
      .filter((id) => Number(antes[id] || 0) !== Number(despues[id] || 0));
    if (cambiadas.length === 0) return;

    const uid = event.params.uid;
    const tarjetaRef = db.collection('member_cards').doc(uid);
    const tarjeta = await tarjetaRef.get();
    const conWallet = cambiadas.filter((id) => tarjeta.get(new FieldPath('walletHuecas', id)) === true);
    if (conWallet.length === 0) return;
    const config = configWallet();
    if (!config) return;

    try {
      const token = await wallet.tokenAcceso(config.cuenta);
      for (const huecaId of conWallet) {
        const hueca = (await db.collection('huecas').doc(huecaId).get()).data() || {};
        const sellos = Number(despues[huecaId] || 0);
        const guardada = await wallet.actualizarSellos({
          token,
          objetoId: wallet.idObjeto(config.issuerId, uid, huecaId),
          sellos,
          meta: wallet.metaSellos(hueca),
          sumados: sellos - Number(antes[huecaId] || 0),
          nombreHueca: String(hueca.name || 'tu hueca'),
        });
        // Pidió el enlace pero nunca guardó la tarjeta: se deja de intentar
        if (!guardada) await tarjetaRef.update(new FieldPath('walletHuecas', huecaId), FieldValue.delete());
      }
    } catch (err) {
      logger.warn(`Tarjetas Wallet de ${uid}: no se pudieron actualizar`, String(err && err.message || err));
    }
  },
);

/** Si el comensal borra su cuenta, se van también su historial y su código QR. */
exports.limpiarCuentaBorrada = onDocumentDeleted('users/{uid}', async (event) => {
  const uid = event.params.uid;
  const userRef = db.collection('users').doc(uid);
  await db.recursiveDelete(userRef.collection('stamp_log'));
  const tarjetaRef = db.collection('member_cards').doc(uid);
  const tarjeta = await tarjetaRef.get();
  const codigo = tarjeta.exists ? tarjeta.get('code') : null;
  if (codigo) await db.collection('member_codes').doc(codigo).delete();
  await tarjetaRef.delete();
});
