# Prompt: fotos para el quiz de HueQuito

Copia todo lo que está debajo de la línea y pégalo en el chat que vaya a buscar o generar las imágenes.

## Dónde está cada cosa en el proyecto

Todo está dentro de `D:\TFI\HueQuito\hue_quito\`.

| Qué | Archivo | Línea |
|---|---|---|
| Las 15 preguntas con sus opciones y emojis | `lib/models/quiz_seed_bank.dart` | 43 a 151 |
| Cómo se arma cada opción (texto, emoji, `imageUrl`) | `lib/models/gastronomic_profile.dart` | clase `QuizOption`, desde la 54 |
| Dónde se pinta la foto de la opción (solo en cuadrícula) | `lib/widgets/quiz/quiz_answer_views.dart` | 179 |
| Pantalla del quiz completo | `lib/screens/preferences_screen.dart` | — |
| Carpeta de imágenes de la app | `assets/images/` | — |

En el archivo de preguntas cada opción es una línea así:

```dart
_o('a', 'Encebollado', 'Encebollado (fish soup)', '🐟', {'sopero': 2}),
```

La letra (`'a'`) es la opción y el número de `_q(2, ...)` es la pregunta. Con eso sale el id: pregunta 2, opción a = `seed_q02_a`. El emoji es el cuarto valor (`'🐟'`), que es lo que se cambia por foto.

Cuando tengas las fotos, ponlas en `assets/images/quiz/` con el nombre del id (`seed_q02_a.jpg`). Yo me encargo de registrar esa carpeta y conectarlas al quiz. Una vez publicada la Fase 4, también podrás cambiarlas desde el admin sin tocar código.

---

Necesito imágenes para un quiz de comida quiteña dentro de una app (HueQuito). Hoy cada opción se muestra con un emoji y quiero cambiarlos por fotos que de verdad muestren el plato o la escena. Abajo está la lista completa con el id de cada imagen.

## Qué necesito

- Una imagen por cada id de la lista.
- Cuadrada (1:1), mínimo 600 × 600 px. JPG o WebP de menos de 150 KB.
- El plato tiene que ser el de Ecuador, no una versión de otro país. Ojo con estos:
  - **Quesadilla quiteña:** es un pastelito dulce de masa con queso, con borde rizado y azúcar encima. No es la tortilla mexicana.
  - **Empanada de viento:** inflada, frita y con azúcar por encima.
  - **Mote:** maíz blanco pelado y cocido, con granos grandes.
  - **Hornado:** cerdo horneado con piel dorada. Se sirve con mote, llapingachos y agrio.
  - **Fritada:** trozos de cerdo fritos en su grasa, con mote y maduro.
  - **Encebollado:** sopa de albacora con yuca y cebolla curtida. Se acompaña con chifles.
  - **Guatita:** guiso de mondongo en salsa de maní, con papa.
  - **Caldo de 31:** sopa de vísceras de res.
  - **Tripa mishqui:** tripa asada al carbón en un puesto de calle.
  - **Yaguarlocro:** locro de papa con sangre frita encima, aguacate y cebolla.
  - **Helado de paila:** helado batido en paila de bronce sobre hielo.
  - **Espumilla:** merengue de guayaba en cono, típico de vendedor de calle.
  - **Colada morada:** bebida morada espesa, siempre con guagua de pan.
- Fotos reales antes que generadas. Si buscas en internet, que tengan licencia libre (Wikimedia Commons, Unsplash, Pexels o similar) y dame el link y el autor de cada una para dar el crédito.
- Si la generas con IA: estilo foto realista de comida, luz natural, plato centrado, fondo sencillo y sin texto ni marcas de agua.
- Nombra cada archivo con su id, por ejemplo `seed_q02_a.jpg`.

Las fotos de platos son las que más importan. Las de lugares y momentos (mercado, café, madrugada) pueden ser escenas de Quito. Las del final ("se quedan con emoji") no necesitan foto.

## Lista de imágenes

### Pregunta 2 · "¿Cuál de estos platos te comerías ya?" (cuadrícula con fotos, prioridad alta) · `lib/models/quiz_seed_bank.dart` línea 53
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q02_a | Encebollado | Plato de encebollado con chifles |
| seed_q02_b | Hornado | Hornado con mote y llapingachos |
| seed_q02_c | Guatita | Guatita con papa |
| seed_q02_d | Empanada de viento | Empanada de viento con azúcar |

### Pregunta 13 · "Tu dulce quiteño favorito" (cuadrícula con fotos, prioridad alta) · `lib/models/quiz_seed_bank.dart` línea 131
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q13_a | Helado de paila | Helado de paila en vaso o cono |
| seed_q13_b | Quesadillas | Quesadillas quiteñas (pastelitos) |
| seed_q13_c | Espumilla | Espumilla en cono |
| seed_q13_d | Higos con queso | Higos en almíbar con queso fresco |

### Pregunta 1 · "Domingo por la mañana, ¿qué te pide el estómago?" · `lib/models/quiz_seed_bank.dart` línea 43
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q01_a | Caldito levanta muertos | Caldo de pata o de gallina humeante |
| seed_q01_b | Hornado o fritada con mote | Fritada u hornado con mote |
| seed_q01_c | Quesadilla o pan con café | Quesadilla quiteña con taza de café |
| seed_q01_d | Lo más auténtico del mercado | Puesto de comida en un mercado de Quito |

### Pregunta 4 · "¿Qué ambiente prefieres para comer bien rico?" · `lib/models/quiz_seed_bank.dart` línea 66
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q04_a | Mercado popular | Patio de comidas de un mercado quiteño con gente |
| seed_q04_b | Hueca de barrio | Local pequeño de barrio con mesas sencillas |
| seed_q04_c | Al paso, rápido | Carrito o puesto de comida en la calle |
| seed_q04_d | Cafetería con pan | Vitrina de panadería o cafetería con pan recién hecho |

### Pregunta 5 · "¿Mote o papas fritas?" · `lib/models/quiz_seed_bank.dart` línea 75
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q05_a | Mote | Plato de mote blanco |
| seed_q05_b | Papas fritas | Papas fritas |

### Pregunta 6 · "Tienes $5 en el bolsillo, ¿qué haces?" · `lib/models/quiz_seed_bank.dart` línea 79
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q06_a | Almuerzo completo | Almuerzo ejecutivo: sopa, segundo y jugo |
| seed_q06_b | Tripleta de salchipapa | Salchipapa con gaseosa |
| seed_q06_c | Tres empanadas con morocho | Empanadas con un vaso de morocho |
| seed_q06_d | Junto para algo especial | Se puede quedar con emoji 💰 |

### Pregunta 7 · "¿A qué hora eres más feliz comiendo?" · `lib/models/quiz_seed_bank.dart` línea 89
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q07_a | Desayuno contundente | Desayuno criollo (bolón o tortillas, huevo, café) |
| seed_q07_b | Almuerzo | Mesa servida al mediodía |
| seed_q07_c | Media tarde con un dulce | Café con un dulce o pastel |
| seed_q07_d | Bien de noche | Puesto de comida nocturno en Quito |

### Pregunta 8 · "Para cerrar con broche de oro" · `lib/models/quiz_seed_bank.dart` línea 99
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q08_a | Helado de paila o postre | Helado de paila |
| seed_q08_b | Pollo broaster o alitas | Pollo broaster con papas |
| seed_q08_c | Fritada con cuero o asado | Fritada con cuero reventado |
| seed_q08_d | Empanadas de viento con morocho | Empanada de viento con morocho caliente |

### Pregunta 9 · "¿Cómo pides en un lugar nuevo?" · `lib/models/quiz_seed_bank.dart` línea 107
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q09_a | Lo que recomiende la casa | Se puede quedar con emoji 🎲 |
| seed_q09_b | Seco de pollo | Seco de pollo con arroz amarillo y maduro |
| seed_q09_c | Varias cositas | Mesa con varios piqueos pequeños |
| seed_q09_d | Lo más rápido | Se puede quedar con emoji ⚡ |

### Pregunta 10 · "¿Colada morada o café pasado?" (pregunta extra) · `lib/models/quiz_seed_bank.dart` línea 114
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q10_a | Colada morada | Colada morada con guagua de pan |
| seed_q10_b | Café pasado | Taza de café pasado (de chuspa o filtro de tela) |

### Pregunta 11 · "¿Fanesca en Semana Santa?" (pregunta extra) · `lib/models/quiz_seed_bank.dart` línea 118
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q11_a | Dos platos, mínimo | Plato de fanesca con huevo, maduro y empanadita |

### Pregunta 12 · "¿Te animas a...?" (solo sale si vas para Aventurero) · `lib/models/quiz_seed_bank.dart` línea 124
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q12_a | Tripa mishqui | Tripa mishqui en la parrilla |
| seed_q12_b | Caldo de 31 | Plato de caldo de 31 |
| seed_q12_c | Cuy asado | Cuy asado con papas |
| seed_q12_d | Yaguarlocro | Yaguarlocro con aguacate |

### Pregunta 14 · "¿Cuál es tu corte?" (solo sale si vas para Carnívoro) · `lib/models/quiz_seed_bank.dart` línea 138
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q14_a | Hornado | Hornado entero o en plato |
| seed_q14_b | Fritada | Fritada en paila |
| seed_q14_c | Chuzos | Chuzos de carne en la parrilla, de calle |
| seed_q14_d | Costilla BBQ | Costillas BBQ |

### Pregunta 15 · "La salchipapa ideal lleva..." (solo sale si vas para Callejero) · `lib/models/quiz_seed_bank.dart` línea 145
| id | Opción | Qué debe mostrar |
|---|---|---|
| seed_q15_a | Todas las salsas | Salchipapa bañada en varias salsas |
| seed_q15_b | Huevo frito encima | Salchipapa con huevo frito |
| seed_q15_c | Solo ají y mayonesa | Salchipapa con ají y mayonesa |
| seed_q15_d | Prefiero un hot dog | Hot dog de carrito |

### Se quedan con emoji (no hace falta foto)
- Pregunta 3 (`lib/models/quiz_seed_bank.dart` línea 59), el medidor de ají: 🙂 🌶️ 🔥 🌋. El emoji cambia mientras mueves la barra y con foto se pierde ese efecto.
- seed_q06_d 💰, seed_q09_a 🎲, seed_q09_d ⚡.
- seed_q11_b "Una y ya" 🙂, seed_q11_c "No me llama" 🙅 y seed_q11_d "Nunca la he probado" 🤔.

## Entrega

Una carpeta con los archivos nombrados por id, más una tabla con: id, archivo, link de origen, autor y licencia (o "generada con IA").
