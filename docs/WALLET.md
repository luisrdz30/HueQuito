# QR del comensal y tarjetas de Google Wallet

## Cómo funciona

- Cada comensal con cuenta tiene un código personal, por ejemplo `ABCDE-23456`. El QR guarda `HQM:ABCDE23456`.
- Ese QR es el mismo en la pestaña **Mi QR** de la app y en todas sus tarjetas de Google Wallet.
- La hueca lo escanea desde **Mi QR → Escanear QR del cliente**, elige cuántos sellos dar y el servidor los entrega. La función es `sellarCliente`.
- Las validaciones son las mismas que en el QR dinámico: suscripción al día, hueca confirmada y de 1 a 10 sellos. Además, un mismo cliente no puede recibir sellos de la misma hueca dos veces en menos de 10 minutos.
- El QR dinámico de la hueca sigue funcionando. El comensal lo escanea desde la pestaña **Escanear**.
- Cada hueca tiene su propia tarjeta en el Wallet, con sus sellos (por ejemplo `3/8`) y su premio. La tarjeta se crea cuando el comensal toca **Agregar a Wallet** en Mi QR. Solo aparece en Android y en la web; en iPhone no hay Google Wallet.
- Firestore es la fuente de verdad. Cuando cambian los sellos del usuario, `actualizarTarjetasWallet` actualiza la tarjeta y Google le manda un aviso al celular.

### Solo con el Wallet (sin instalar HueQuito)

- En **Mi QR** el negocio tiene tres acciones: **Dar sellos** (escanea el QR del cliente y elige cuántos), **Canjear premio** y **QR de Wallet**.
- **QR de Wallet** muestra un QR fijo de la hueca que abre `https://huequito-b091a.web.app/#/unirse?h=<huecaId>`. El cliente lo escanea con la cámara, entra con Google (o con correo, y vuelve solo a la página) y toca **Agregar a la Billetera de Google**. La tarjeta se puede guardar con 0 sellos.
- **Canjear premio** escanea el QR del cliente (app o Wallet) y llama a `canjearPremioCliente`: comprueba que sea personal de la hueca, que el cliente no sea el mismo dueño y que tenga la cartilla completa; en una transacción descuenta los sellos del premio, suma `rewardsCount`, guarda el canje en `huecas/{id}/redemptions` y en el historial del comensal (`via: 'canje'`). Si no le alcanzan, responde `out-of-range` con cuántos le faltan.
- Al dar sellos, si la cartilla queda completa, la pantalla ofrece **Canjear premio ahora** con el mismo código.
- Cuando cambian los sellos, la tarjeta avisa al celular: al sumar, al completar la cartilla ("Muestra esta tarjeta en el local…") y al canjear ("Canjeaste tu premio en …").

Colecciones nuevas, que solo escriben las funciones (las reglas no las abren a la app):

| Colección | Qué guarda |
|---|---|
| `member_codes/{codigo}` | `uid` del dueño del código |
| `member_cards/{uid}` | `code` y las huecas con tarjeta en el Wallet (`walletHuecas`) |
| `stamp_cooldowns/{huecaId}_{uid}` | Último sellado, para la espera de 10 minutos |

## Configuración (una sola vez)

> Estado al 2026-11-23:
> - Google aprobó la publicación el 2026-11-23: cualquier cuenta puede guardar las tarjetas (ya no hace falta estar en la lista de usuarios de prueba).
> - Están listos el emisor (`3388000000023233056`), la API activada, la cuenta de servicio `wallet-huequito` como Desarrollador, el secreto, `functions/.env.huequito-b091a`, el perfil del negocio y el perfil de pagos.
> - La cuenta de Wallet es la del Gmail del dueño. El proyecto de Firebase está en la otra cuenta (la de Firebase CLI).
> - Las clases se crean con `reviewStatus: UNDER_REVIEW` y Google las aprueba solas; la clase de prueba `hueca_demo` figura como `approved`.

1. Entra a la [consola de Google Pay y Wallet](https://pay.google.com/business/console) con la cuenta del proyecto y crea la cuenta de emisor. Es gratis. Anota el **Issuer ID**.
2. En Google Cloud (proyecto `huequito-b091a`):
   1. Activa la **Google Wallet API**.
   2. Crea una cuenta de servicio, por ejemplo `wallet-huequito`, y descarga su clave en JSON.
   3. En la consola de Wallet, en **Usuarios**, agrega el correo de esa cuenta de servicio con permiso de **Desarrollador**.
3. Guarda la clave como secreto. No la subas al repositorio y borra el JSON descargado cuando termines.

   ```powershell
   firebase functions:secrets:set WALLET_SERVICE_ACCOUNT --data-file ruta\a\la\clave.json --project huequito-b091a
   ```

4. Crea `functions/.env.huequito-b091a` con el Issuer ID:

   ```
   WALLET_ISSUER_ID=3388000000000000000
   ```

> Mientras no exista el secreto `WALLET_SERVICE_ACCOUNT`, `firebase deploy --only functions` falla, porque `paseWallet` y `actualizarTarjetasWallet` lo piden. Para subir antes solo el QR del comensal:
>
> ```powershell
> firebase deploy --only "functions:miCodigoSocio,functions:sellarCliente,functions:canjearQrSellos" --project huequito-b091a
> ```

## Orden de despliegue

1. Funciones.
2. App (Android y web).
3. Reglas, solo cuando los testers tengan la nueva versión. Esta función no cambia `firestore.rules`.

## Publicación en Google Wallet

Hecho: el acceso de publicación se pidió el 2026-11-21 y Google lo aprobó el 2026-11-23. La app ya usa el botón oficial de la guía de marca ("Agregar a la Billetera de Google"), en `assets/icons/google_wallet_es.png` y `google_wallet_en.png`, generados en alta resolución desde los SVG oficiales.

## Apple Wallet (futuro)

Necesita la cuenta de Apple Developer (99 USD al año), un certificado para firmar los `.pkpass` y un servicio web que Apple consulta para actualizar las tarjetas. Mientras tanto, en iPhone se usa Mi QR desde la web.

## Pruebas

- `flutter test test/member_qr_test.dart`: el QR del comensal, la tarjeta en vivo y la pantalla del negocio.
- `node --test` dentro de `functions/`: arma las tarjetas, firma el enlace y actualiza los sellos en el Wallet.
- De punta a punta contra emuladores (auth, firestore y functions):

  ```powershell
  firebase emulators:start --only auth,firestore,functions --project huequito-b091a
  ```

  En otra terminal, dentro de `functions/`:

  ```powershell
  node e2e/qr_cliente.emu.js
  ```

  El emulador de Firestore necesita Java 11 o más nuevo.
