// Etiquetas del quiz puestas por IA.
//
// Cuando una hueca sube o cambia su menú, Gemini lee el nombre, el menú y el horario y propone
// las etiquetas que usa "Para ti" (perfil, picante, ambiente, horario, presupuesto y platos
// estrella) con el mismo criterio con el que se etiquetaron a mano las primeras 18 huecas.
//
// Nunca pisa etiquetas puestas a mano: si la hueca ya tiene perfil y no lo puso la IA
// (etiquetasFuente distinto de 'ia'), no se toca. El precio y el horario se revisan con código
// para que la IA no invente un presupuesto o una hora en la que el local está cerrado.

const crypto = require('crypto');

const PERFILES = ['sopero', 'carnivoro', 'callejero', 'dulcero', 'picador', 'aventurero'];
const AMBIENTES = ['mercado', 'barrio', 'al_paso', 'cafeteria'];
const HORARIOS = ['desayuno', 'almuerzo', 'tarde', 'noche'];
const MIN_PLATOS = 2;
const MAX_PLATOS_PROMPT = 60;
const PLATO_POR_DEFECTO = /^(especialidad tradicional|traditional specialty)$/i;

/** Texto de un nombre que puede venir como mapa {es, en}, como texto o como el formato viejo "{es: x, en: y}". */
function texto(v) {
  if (v == null) return '';
  if (typeof v === 'object') return String(v.es || v.en || '').trim();
  const s = String(v).trim();
  const viejo = s.match(/^\{\s*es:\s*(.*?)(?:,\s*en:.*)?\}$/);
  return (viejo ? viejo[1] : s).trim();
}

/** Platos del menú (y el plato principal) sin repetidos, con precio y categoría si los hay. */
function platosDe(data) {
  const vistos = new Set();
  const platos = [];
  const agregar = (nombre, precio, categoria, descripcion) => {
    const n = texto(nombre);
    if (!n || PLATO_POR_DEFECTO.test(n)) return;
    const clave = n.toLowerCase();
    if (vistos.has(clave)) return;
    vistos.add(clave);
    const p = Number(precio);
    platos.push({
      nombre: n,
      precio: Number.isFinite(p) && p > 0 ? Math.round(p * 100) / 100 : null,
      categoria: categoria ? String(categoria) : '',
      descripcion: texto(descripcion).slice(0, 120),
    });
  };
  const main = data.mainDish || {};
  agregar(main.name, main.price, 'Plato principal', main.description);
  for (const item of Array.isArray(data.menuItems) ? data.menuItems : []) {
    if (item && typeof item === 'object' && item.isAvailable !== false) {
      agregar(item.name, item.price, item.category, item.description);
    }
  }
  return platos;
}

/** Huella del nombre y los platos: si no cambia, no se vuelve a llamar a la IA. */
function firmaDe(data) {
  const nombres = platosDe(data).map((p) => p.nombre.toLowerCase()).sort();
  return crypto
    .createHash('sha1')
    .update(JSON.stringify([String(data.name || '').trim().toLowerCase(), nombres]))
    .digest('hex')
    .slice(0, 16);
}

function tieneEtiquetasManuales(data) {
  const perfil = data.perfil;
  const tienePerfil = perfil && typeof perfil === 'object' && Object.values(perfil).some((v) => Number(v) > 0);
  return Boolean(tienePerfil) && data.etiquetasFuente !== 'ia';
}

/** Motivo por el que no se etiqueta, o null si hay que llamar a la IA. */
function motivoParaSaltar(data) {
  if (!data) return 'borrada';
  if (tieneEtiquetasManuales(data)) return 'etiquetas puestas a mano';
  if (platosDe(data).length < MIN_PLATOS) return 'menú con muy pocos platos';
  if (data.etiquetasIa && data.etiquetasIa.firma === firmaDe(data)) return 'menú sin cambios';
  return null;
}

// ---------------------------------------------------------------------------
// Horario y precio: datos duros que se revisan con código
// ---------------------------------------------------------------------------

function minutos(h, m) {
  return Number(h) * 60 + Number(m);
}

/** Tramos abiertos [inicio, fin] en minutos; fin puede pasar de 1440 si cierra de madrugada. */
function tramosAbiertos(schedule) {
  const tramos = [];
  if (!schedule || typeof schedule !== 'object') return tramos;
  for (const valor of Object.values(schedule)) {
    const re = /(\d{1,2})[:h.](\d{2})\s*(?:-|–|a)\s*(\d{1,2})[:h.](\d{2})/g;
    let m;
    while ((m = re.exec(String(valor || ''))) !== null) {
      const ini = minutos(m[1], m[2]);
      let fin = minutos(m[3], m[4]);
      if (fin <= ini) fin += 1440;
      tramos.push([ini, fin]);
    }
  }
  return tramos;
}

const VENTANAS = {
  desayuno: [6 * 60, 10 * 60 + 30],
  almuerzo: [12 * 60, 15 * 60],
  tarde: [15 * 60 + 30, 18 * 60 + 30],
  noche: [19 * 60, 26 * 60],
};

/** Momentos del día en que la hueca está abierta al menos una hora. Null si no hay horario legible. */
function momentosAbiertos(schedule) {
  const tramos = tramosAbiertos(schedule);
  if (tramos.length === 0) return null;
  return HORARIOS.filter((h) => {
    const [a, b] = VENTANAS[h];
    return tramos.some(([ini, fin]) => Math.min(fin, b) - Math.max(ini, a) >= 60);
  });
}

/** Presupuesto según la mediana de los platos de comida: 1 hasta $5, 2 hasta $10, 3 más. */
function presupuestoPorPrecios(platos) {
  const precios = platos
    .filter((p) => p.precio != null && !/bebida|postre/i.test(p.categoria))
    .map((p) => p.precio)
    .sort((a, b) => a - b);
  // En cafeterías casi todo es bebida: ahí cuentan las bebidas
  if (precios.length < 2) {
    const todos = platos.filter((p) => p.precio != null).map((p) => p.precio).sort((a, b) => a - b);
    if (todos.length < 2) return null;
    precios.splice(0, precios.length, ...todos);
  }
  const mitad = Math.floor(precios.length / 2);
  const mediana = precios.length % 2 ? precios[mitad] : (precios[mitad - 1] + precios[mitad]) / 2;
  if (mediana <= 5) return 1;
  if (mediana <= 10) return 2;
  return 3;
}

/**
 * Presupuesto del quiz y nivel de precio ($, $$, $$$) según los precios del menú, o null si el
 * menú no tiene precios suficientes. Es un dato duro: se actualiza aunque las demás etiquetas
 * las haya puesto el admin.
 */
function precioDesdeMenu(data) {
  const presupuesto = presupuestoPorPrecios(platosDe(data));
  if (presupuesto == null) return null;
  return { presupuesto, priceLevel: '$'.repeat(presupuesto) };
}

/** Lo que hay que escribir para que el precio coincida con el menú, o null si ya coincide. */
function cambiosDePrecio(data) {
  const p = precioDesdeMenu(data);
  if (!p) return null;
  return Number(data.presupuesto) === p.presupuesto && data.priceLevel === p.priceLevel ? null : p;
}

// ---------------------------------------------------------------------------
// Prompt
// ---------------------------------------------------------------------------

// Ejemplos tomados de las huecas etiquetadas a mano (docs/huecas_etiquetas.csv)
const EJEMPLOS = [
  {
    hueca: 'Los Caldos de Edelmira Morales (Centro). Menú: Caldo de gallina con dos presas o huevera, Caldo con una presa y huevo duro, Morocho, Tamal',
    etiquetas: { perfil: { sopero: 1, carnivoro: 0, callejero: 0, dulcero: 0, picador: 0.25, aventurero: 0.5 }, picante: 1, ambiente: 'barrio', horario: ['desayuno'], presupuesto: 1, platosEstrella: ['Caldo de gallina con huevera'], nota: 'Caldos en la mañana; la huevera es lo aventurero y el tamal suma algo de picada' },
  },
  {
    hueca: 'Las Tradicionales Fritadas de la Corea (Norte). Menú: Fritada con mote, choclo, maduro y aguacate, Fritada completa con mapahuira',
    etiquetas: { perfil: { sopero: 0, carnivoro: 1, callejero: 0, dulcero: 0, picador: 0, aventurero: 0.25 }, picante: 2, ambiente: 'al_paso', horario: ['almuerzo'], presupuesto: 1, platosEstrella: ['Fritada con mote y mapahuira'], nota: 'Plato fuerte de cerdo; la mapahuira le da un toque aventurero y se sirve con ají de maní y de tomate de árbol' },
  },
  {
    hueca: 'Salchipapas San Juan (Centro). Menú: Empanada, Salchi-papa, Salchi-huevo, Gaseosas',
    etiquetas: { perfil: { sopero: 0, carnivoro: 0, callejero: 1, dulcero: 0, picador: 0.5, aventurero: 0 }, picante: 2, ambiente: 'al_paso', horario: ['noche'], presupuesto: 1, platosEstrella: ['Salchipapa', 'Salchi-huevo'], nota: 'Comida rápida de carrito para la noche' },
  },
  {
    hueca: 'El Pretil (Centro). Menú: Café de esencia con humita, Chocolate, Caja de mistelas, Dulces tradicionales, Sánduche de pernil, Tamal, Quimbolito',
    etiquetas: { perfil: { sopero: 0, carnivoro: 0, callejero: 0, dulcero: 1, picador: 0.75, aventurero: 0 }, picante: 0, ambiente: 'cafeteria', horario: ['desayuno', 'tarde'], presupuesto: 1, platosEstrella: ['Café de esencia con humita', 'Mistelas'], nota: 'Cafetería tradicional de dulces con humitas y tamales' },
  },
  {
    hueca: 'Los Originales Morochos de Las 5 Esquinas (Sur). Menú: Seco de chivo, Morocho con empanadas de viento, Papas con cuero',
    etiquetas: { perfil: { sopero: 0, carnivoro: 0.5, callejero: 0, dulcero: 0.25, picador: 1, aventurero: 0.25 }, picante: 1, ambiente: 'barrio', horario: ['tarde', 'noche'], presupuesto: 1, platosEstrella: ['Morocho con empanadas de viento', 'Seco de chivo'], nota: 'Morocho con empanada es la picada clásica; el morocho es dulce y las papas con cuero suman algo de aventura' },
  },
  {
    hueca: 'El Andino de Don Policarpo (Sur). Abre de 17:00 a 02:00. Menú: Guata con huevo duro, Seco de chivo, Seco de gallina, Papas con cuero, Bajativo de avena',
    etiquetas: { perfil: { sopero: 0.25, carnivoro: 0.75, callejero: 0.5, dulcero: 0, picador: 0, aventurero: 1 }, picante: 1, ambiente: 'al_paso', horario: ['noche'], presupuesto: 1, platosEstrella: ['Guata con huevo duro', 'Seco de chivo'], nota: 'Guatita, chivo y cuero hasta la madrugada' },
  },
];

function construirPrompt(data) {
  const platos = platosDe(data).slice(0, MAX_PLATOS_PROMPT);
  const lineas = platos.map((p) => {
    const extra = [p.categoria, p.precio != null ? `$${p.precio.toFixed(2)}` : '', p.descripcion]
      .filter(Boolean)
      .join(' · ');
    return `- ${p.nombre}${extra ? ` (${extra})` : ''}`;
  });
  const horario = data.schedule && typeof data.schedule === 'object'
    ? Object.entries(data.schedule).map(([d, v]) => `${d}: ${v}`).join(', ')
    : 'sin dato';
  const desc = texto(data.description).slice(0, 300);

  return `Eres un cronista gastronómico de Quito que conoce a fondo las huecas (locales populares de comida tradicional) y la cocina ecuatoriana.
Tu trabajo es etiquetar una hueca para el quiz "¿Qué tipo de comensal eres?" de la app HueQuito. Las etiquetas sirven para recomendarla a las personas que encajan con ella.

PERFILES (cada uno de 0 a 1):
- sopero: caldos, locros, sopas, encebollado, fanesca. El caldo es el centro de la comida.
- carnivoro: platos fuertes donde la carne manda: hornado, fritada, churrasco, secos, parrilladas, costillas.
- callejero: comida rápida y contundente para un antojo o para rematar la noche: salchipapas, alitas, hamburguesas, tacos, chaulafán, papipollo.
- dulcero: dulces, postres, café, chocolate, pristiños, buñuelos, higos con queso, helados.
- picador: antojitos tradicionales para picar sin comprometerse con un plato grande: empanadas, humitas, tamales, quimbolitos, morocho con empanada, tortillas.
- aventurero: sabores intensos, mercado y platos que otros evitan: guatita, tripa mishqui, cuy, menudencias, caldo de 31, huevera, mariscos de mercado.

CÓMO PONER LOS PESOS:
- El recomendador compara la FORMA del perfil, así que el perfil que define a la hueca va en 1 y los demás en proporción.
- Usa solo 0, 0.25, 0.5, 0.75 o 1. 1 = lo central; 0.75 = muy presente; 0.5 = algo presente; 0.25 = apenas un toque; 0 = no tiene nada que ver.
- Sé selectivo: una hueca normalmente tiene 2 o 3 perfiles con peso, nunca más de 4. Lo que aparece en un solo plato suelto, en un acompañamiento o en una bebida queda en 0. Si una hueca le da un poquito a todos, no le sirve a nadie.
- Juzga por lo que la hueca vende de verdad y por su plato estrella, no por un plato suelto del final de la carta. Las bebidas solas no definen el perfil (salvo en cafeterías).
- Un plato completo y grande no es "picador". El morocho es una bebida dulce de maíz, no una sopa.

OTRAS ETIQUETAS:
- picante (0 a 3): cuánto ají es parte de la experiencia. 0 = nada (dulces, café); 1 = ají aparte, como en casi toda hueca; 2 = el ají es parte del plato o la salsa es fuerte; 3 = picante de verdad.
- ambiente: "mercado" (puesto dentro de un mercado), "barrio" (local de barrio con mesas), "al_paso" (carrito, ventana o se come de pie o rápido), "cafeteria" (café, dulcería, panadería). Escoge el más cercano.
- horario: momentos en que su comida tiene sentido Y el local está abierto: "desayuno", "almuerzo", "tarde" (media tarde), "noche". De 1 a 3 valores.
- presupuesto: 1 = se come con $5 o menos; 2 = entre $5 y $10; 3 = más de $10.
- platosEstrella: de 1 a 3 platos por los que la gente va, con el nombre como aparece en el menú.
- nota: una frase corta en español que explique los pesos.

EJEMPLOS DE HUECAS YA ETIQUETADAS:
${EJEMPLOS.map((e) => `Hueca: ${e.hueca}\nEtiquetas: ${JSON.stringify(e.etiquetas)}`).join('\n\n')}

HUECA A ETIQUETAR:
Nombre: ${texto(data.name)}
Sector: ${data.sector || 'sin dato'}
${desc ? `Descripción: ${desc}\n` : ''}Horario: ${horario}
Menú:
${lineas.join('\n')}

Responde ÚNICAMENTE con JSON con esta forma exacta:
{"perfil": {"sopero": 0, "carnivoro": 0, "callejero": 0, "dulcero": 0, "picador": 0, "aventurero": 0}, "picante": 1, "ambiente": "barrio", "horario": ["almuerzo"], "presupuesto": 1, "platosEstrella": ["..."], "nota": "..."}`;
}

// ---------------------------------------------------------------------------
// Validación de la respuesta
// ---------------------------------------------------------------------------

function redondearCuarto(v) {
  return Math.round(Math.min(1, Math.max(0, v)) * 4) / 4;
}

/**
 * Convierte la respuesta de la IA en los campos que se guardan. Corrige lo que se pueda
 * (escala del perfil, rangos) y revisa horario y presupuesto contra los datos de la hueca.
 * Lanza error si la respuesta no sirve.
 */
function validarEtiquetas(respuesta, data) {
  const r = typeof respuesta === 'string' ? JSON.parse(respuesta) : respuesta;
  if (!r || typeof r !== 'object') throw new Error('respuesta vacía');

  // Perfil: el más alto queda en 1 y el resto en cuartos
  const crudo = {};
  for (const p of PERFILES) {
    const v = Number(r.perfil && r.perfil[p]);
    crudo[p] = Number.isFinite(v) && v > 0 ? v : 0;
  }
  const max = Math.max(...Object.values(crudo));
  if (!(max > 0)) throw new Error('perfil vacío');
  const perfil = {};
  for (const p of PERFILES) perfil[p] = redondearCuarto(crudo[p] / max);
  // Máximo 4 perfiles con peso: los más bajos sobrantes quedan en 0
  const conPeso = PERFILES.filter((p) => perfil[p] > 0).sort((a, b) => perfil[b] - perfil[a]);
  for (const p of conPeso.slice(4)) perfil[p] = 0;

  const picanteIa = Math.round(Number(r.picante));
  const picante = Number.isFinite(picanteIa) ? Math.min(3, Math.max(0, picanteIa)) : 1;

  const ambiente = AMBIENTES.includes(r.ambiente) ? r.ambiente : null;

  const platos = platosDe(data);

  // Horario: se quitan los momentos en que el local está cerrado
  let horario = (Array.isArray(r.horario) ? r.horario : []).filter((h) => HORARIOS.includes(h));
  horario = HORARIOS.filter((h) => horario.includes(h));
  const abiertos = momentosAbiertos(data.schedule);
  if (abiertos && abiertos.length) {
    const posibles = horario.filter((h) => abiertos.includes(h));
    horario = posibles.length ? posibles : horario;
  }

  // Presupuesto: manda el precio real del menú; la IA solo si no hay precios
  const presupuestoIa = Math.round(Number(r.presupuesto));
  const presupuesto = presupuestoPorPrecios(platos) ??
    (Number.isFinite(presupuestoIa) ? Math.min(3, Math.max(1, presupuestoIa)) : null);

  // Platos estrella: máximo 3, sin repetidos; si no hay, el primero del menú
  const vistos = new Set();
  let platosEstrella = (Array.isArray(r.platosEstrella) ? r.platosEstrella : [])
    .map((p) => String(p || '').trim().slice(0, 80))
    .filter((p) => p && !vistos.has(p.toLowerCase()) && vistos.add(p.toLowerCase()))
    .slice(0, 3);
  if (!platosEstrella.length && platos.length) platosEstrella = [platos[0].nombre];

  const campos = { perfil, picante, platosEstrella };
  if (ambiente) campos.ambiente = ambiente;
  if (horario.length) campos.horario = horario;
  if (presupuesto != null) campos.presupuesto = presupuesto;
  const nota = String(r.nota || '').trim().slice(0, 300);
  return { campos, nota };
}

// ---------------------------------------------------------------------------
// Llamada al modelo (Vertex AI con la cuenta de servicio de las funciones, sin API key)
// ---------------------------------------------------------------------------

const MODELOS = ['gemini-3.5-flash', 'gemini-3.6-flash', 'gemini-3.1-flash-lite'];

let clienteGenAi = null;
function cliente() {
  if (!clienteGenAi) {
    const { GoogleGenAI } = require('@google/genai');
    const project = process.env.GCLOUD_PROJECT || process.env.GOOGLE_CLOUD_PROJECT || 'huequito-b091a';
    clienteGenAi = new GoogleGenAI({ vertexai: true, project, location: 'global' });
  }
  return clienteGenAi;
}

/** Devuelve { respuesta, modelo }. Prueba los modelos en orden y lanza el primer error si todos fallan. */
async function preguntarIa(prompt, logger) {
  let primerError = null;
  for (const modelo of MODELOS) {
    try {
      const res = await cliente().models.generateContent({
        model: modelo,
        contents: prompt,
        config: { responseMimeType: 'application/json', temperature: 0.2 },
      });
      const texto = (res.text || '').trim();
      if (texto) return { respuesta: texto, modelo };
    } catch (err) {
      primerError = primerError || err;
      if (logger) logger.warn(`Etiquetas IA: el modelo ${modelo} falló`, String(err && err.message || err));
    }
  }
  throw primerError || new Error('La IA no respondió');
}

/**
 * Etiqueta una hueca si hace falta. `ref` es el DocumentReference, `db` el Firestore y
 * `preguntar` la función que llama al modelo (se reemplaza en las pruebas).
 */
async function etiquetarHueca({ db, ref, data, FieldValue, preguntar = preguntarIa, logger }) {
  const motivo = motivoParaSaltar(data);
  if (motivo) return { hecho: false, motivo };

  const firma = firmaDe(data);
  const { respuesta, modelo } = await preguntar(construirPrompt(data), logger);
  const { campos, nota } = validarEtiquetas(respuesta, data);

  // Se vuelve a leer: si mientras tanto alguien puso etiquetas a mano o cambió el menú, no se pisa
  return db.runTransaction(async (tx) => {
    const actual = await tx.get(ref);
    if (!actual.exists) return { hecho: false, motivo: 'borrada' };
    const d = actual.data();
    if (tieneEtiquetasManuales(d)) return { hecho: false, motivo: 'etiquetas puestas a mano' };
    if (firmaDe(d) !== firma) return { hecho: false, motivo: 'el menú cambió mientras tanto' };
    const precio = precioDesdeMenu(d);
    tx.update(ref, {
      ...campos,
      ...(precio ? { priceLevel: precio.priceLevel } : {}),
      ...(campos.ambiente ? {} : { ambiente: FieldValue.delete() }),
      ...(campos.horario ? {} : { horario: FieldValue.delete() }),
      ...(campos.presupuesto != null ? {} : { presupuesto: FieldValue.delete() }),
      etiquetasFuente: 'ia',
      etiquetasIa: { firma, modelo, nota, fecha: FieldValue.serverTimestamp() },
    });
    return { hecho: true, campos, nota, modelo };
  });
}

module.exports = {
  PERFILES,
  texto,
  platosDe,
  firmaDe,
  motivoParaSaltar,
  momentosAbiertos,
  presupuestoPorPrecios,
  precioDesdeMenu,
  cambiosDePrecio,
  construirPrompt,
  validarEtiquetas,
  etiquetarHueca,
  preguntarIa,
};
