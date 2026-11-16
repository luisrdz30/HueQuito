// Pruebas de las etiquetas con IA. Se corren con: node --test (dentro de functions/)
const test = require('node:test');
const assert = require('node:assert/strict');
const e = require('../etiquetas_ia');

const FieldValue = { delete: () => '__delete__', serverTimestamp: () => '__ts__' };

function hueca(extra = {}) {
  return {
    name: 'Caldos de Doña Rosa',
    sector: 'Sur',
    mainDish: { name: { es: 'Caldo de patas', en: 'Cow foot soup' }, price: 3.5 },
    menuItems: [
      { name: { es: 'Caldo de gallina', en: 'Hen soup' }, price: 3, category: 'Sopas y Caldos' },
      { name: 'Yaguarlocro', price: 4, category: 'Sopas y Caldos' },
      { name: '{es: Jugo de mora, en: Blackberry juice}', price: 1, category: 'Bebidas' },
    ],
    schedule: { Lunes: '07:00 - 13:00', Martes: '07:00 - 13:00', Domingo: 'Cerrado' },
    ...extra,
  };
}

test('lee nombres en mapa, texto y formato viejo, sin repetir ni el plato por defecto', () => {
  const platos = e.platosDe(hueca({
    menuItems: [
      { name: 'Caldo de patas' },
      { name: '{es: Jugo de mora, en: Blackberry juice}', price: 1 },
      { name: 'Especialidad Tradicional' },
      { name: 'Agotado', isAvailable: false },
    ],
  }));
  assert.deepEqual(platos.map((p) => p.nombre), ['Caldo de patas', 'Jugo de mora']);
});

test('la firma no cambia con el orden ni con mayúsculas, pero sí con un plato nuevo', () => {
  const a = hueca();
  const b = hueca({ menuItems: [...a.menuItems].reverse() });
  assert.equal(e.firmaDe(a), e.firmaDe(b));
  const c = hueca({ menuItems: [...a.menuItems, { name: 'Tripa mishqui' }] });
  assert.notEqual(e.firmaDe(a), e.firmaDe(c));
});

test('no toca etiquetas puestas a mano y sí rehace las de la IA cuando cambia el menú', () => {
  const manual = hueca({ perfil: { sopero: 1 } });
  assert.equal(e.motivoParaSaltar(manual), 'etiquetas puestas a mano');
  const importada = hueca({ perfil: { sopero: 1 }, etiquetasFuente: 'admin' });
  assert.equal(e.motivoParaSaltar(importada), 'etiquetas puestas a mano');

  const nueva = hueca();
  assert.equal(e.motivoParaSaltar(nueva), null);
  const yaHecha = hueca({ perfil: { sopero: 1 }, etiquetasFuente: 'ia', etiquetasIa: { firma: e.firmaDe(nueva) } });
  assert.equal(e.motivoParaSaltar(yaHecha), 'menú sin cambios');
  const menuNuevo = hueca({ perfil: { sopero: 1 }, etiquetasFuente: 'ia', etiquetasIa: { firma: 'vieja' } });
  assert.equal(e.motivoParaSaltar(menuNuevo), null);
  // El admin pidió recalcular: fuente ia y sin firma
  assert.equal(e.motivoParaSaltar(hueca({ perfil: { sopero: 1 }, etiquetasFuente: 'ia' })), null);

  assert.equal(e.motivoParaSaltar(hueca({ mainDish: {}, menuItems: [{ name: 'Caldo' }] })), 'menú con muy pocos platos');
});

test('momentos abiertos según el horario, incluso pasada la medianoche', () => {
  assert.deepEqual(e.momentosAbiertos({ Lunes: '07:00 - 13:00' }), ['desayuno', 'almuerzo']);
  assert.deepEqual(e.momentosAbiertos({ Viernes: '17:00 - 02:00', Sábado: 'Cerrado' }), ['tarde', 'noche']);
  assert.equal(e.momentosAbiertos({ Lunes: 'Cerrado' }), null);
  assert.equal(e.momentosAbiertos(undefined), null);
});

test('presupuesto por la mediana de los platos de comida (sin bebidas)', () => {
  assert.equal(e.presupuestoPorPrecios(e.platosDe(hueca())), 1);
  const caro = e.platosDe({ menuItems: [{ name: 'A', price: 12 }, { name: 'B', price: 14 }, { name: 'Jugo', price: 1, category: 'Bebidas' }] });
  assert.equal(e.presupuestoPorPrecios(caro), 3);
  assert.equal(e.presupuestoPorPrecios(e.platosDe({ menuItems: [{ name: 'A' }, { name: 'B' }] })), null);
});

test('valida la respuesta: escala el perfil, quita horas cerradas y usa el precio real', () => {
  const { campos, nota } = e.validarEtiquetas(JSON.stringify({
    perfil: { sopero: 0.8, carnivoro: 0.2, aventurero: 0.4, inventado: 1 },
    picante: 7,
    ambiente: 'restaurante',
    horario: ['noche', 'desayuno', 'almuerzo'],
    presupuesto: 3,
    platosEstrella: ['Caldo de patas', 'caldo de patas', 'Yaguarlocro', 'Otro', 'Uno más'],
    nota: 'Caldos de mañana',
  }), hueca());
  assert.deepEqual(campos.perfil, { sopero: 1, carnivoro: 0.25, callejero: 0, dulcero: 0, picador: 0, aventurero: 0.5 });
  assert.equal(campos.picante, 3);
  assert.equal(campos.ambiente, undefined);
  assert.deepEqual(campos.horario, ['desayuno', 'almuerzo']);
  assert.equal(campos.presupuesto, 1);
  assert.deepEqual(campos.platosEstrella, ['Caldo de patas', 'Yaguarlocro', 'Otro']);
  assert.equal(nota, 'Caldos de mañana');
});

test('rechaza un perfil vacío o una respuesta que no es JSON', () => {
  assert.throws(() => e.validarEtiquetas('{"perfil": {}}', hueca()));
  assert.throws(() => e.validarEtiquetas('no es json', hueca()));
});

test('el prompt lleva el criterio, ejemplos y el menú de la hueca', () => {
  const p = e.construirPrompt(hueca());
  for (const t of ['sopero', 'El morocho es una bebida dulce', 'Los Caldos de Edelmira', 'Yaguarlocro (Sopas y Caldos · $4.00)', 'Lunes: 07:00 - 13:00']) {
    assert.ok(p.includes(t), `falta "${t}"`);
  }
});

function dbFalsa(doc) {
  const escrito = {};
  return {
    escrito,
    ref: { id: 'h1' },
    db: {
      runTransaction: async (fn) => fn({
        get: async () => ({ exists: true, data: () => doc }),
        update: (_ref, campos) => Object.assign(escrito, campos),
      }),
    },
  };
}

test('etiqueta una hueca nueva y marca que lo hizo la IA', async () => {
  const data = hueca();
  const { db, ref, escrito } = dbFalsa(data);
  const r = await e.etiquetarHueca({
    db, ref, data, FieldValue,
    preguntar: async () => ({ modelo: 'falso', respuesta: '{"perfil":{"sopero":1,"aventurero":0.5},"picante":1,"ambiente":"barrio","horario":["desayuno"],"presupuesto":1,"platosEstrella":["Caldo de patas"],"nota":"ok"}' }),
  });
  assert.equal(r.hecho, true);
  assert.equal(escrito.etiquetasFuente, 'ia');
  assert.equal(escrito.etiquetasIa.firma, e.firmaDe(data));
  assert.equal(escrito.perfil.sopero, 1);
  assert.equal(escrito.ambiente, 'barrio');
});

test('no pisa si el admin puso etiquetas mientras la IA pensaba', async () => {
  const data = hueca();
  const { db, ref, escrito } = dbFalsa({ ...data, perfil: { carnivoro: 1 }, etiquetasFuente: 'admin' });
  const r = await e.etiquetarHueca({
    db, ref, data, FieldValue,
    preguntar: async () => ({ modelo: 'falso', respuesta: '{"perfil":{"sopero":1}}' }),
  });
  assert.equal(r.hecho, false);
  assert.deepEqual(escrito, {});
});

test('el precio sale del menú y en cafeterías cuentan las bebidas', () => {
  assert.deepEqual(e.precioDesdeMenu(hueca()), { presupuesto: 1, priceLevel: '$' });
  const cafe = { menuItems: [{ name: 'Latte', price: 3.5, category: 'Bebidas' }, { name: 'Mocca', price: 4, category: 'Bebidas' }] };
  assert.deepEqual(e.precioDesdeMenu(cafe), { presupuesto: 1, priceLevel: '$' });
  const medio = { menuItems: [{ name: 'Corvina', price: 7.5 }, { name: 'Corvina grande', price: 9 }] };
  assert.deepEqual(e.precioDesdeMenu(medio), { presupuesto: 2, priceLevel: '$$' });
  assert.equal(e.precioDesdeMenu({ menuItems: [{ name: 'Sin precio' }, { name: 'Otro' }] }), null);
});

test('solo hay cambios de precio si no coincide con lo guardado (sin bucles)', () => {
  const h = hueca({ perfil: { sopero: 1 }, etiquetasFuente: 'admin', presupuesto: 2, priceLevel: '$$' });
  assert.deepEqual(e.cambiosDePrecio(h), { presupuesto: 1, priceLevel: '$' });
  assert.equal(e.cambiosDePrecio({ ...h, presupuesto: 1, priceLevel: '$' }), null);
});

test('nunca deja más de 4 perfiles con peso', () => {
  const { campos } = e.validarEtiquetas(JSON.stringify({
    perfil: { sopero: 0.5, carnivoro: 1, callejero: 0.25, dulcero: 0.25, picador: 0.75, aventurero: 0.5 },
  }), hueca());
  assert.equal(Object.values(campos.perfil).filter((v) => v > 0).length, 4);
  assert.equal(campos.perfil.carnivoro, 1);
  assert.equal(campos.perfil.picador, 0.75);
});
