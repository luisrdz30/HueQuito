/// Consentimiento para el tratamiento de datos personales del formulario de solicitud de
/// una hueca, según la Ley Orgánica de Protección de Datos Personales del Ecuador (LOPDP):
/// el art. 8 pide que sea libre, específico, informado e inequívoco, y el art. 12 lista lo
/// que hay que informar al momento de recoger los datos.
library;

/// Cambia cuando cambie el texto, para saber qué versión aceptó cada solicitante.
const String dataConsentVersion = '2026-11-26';

const String privacyPolicyUrl = 'https://huequito-b091a.web.app/privacy_policy.html';

/// Texto exacto de la casilla. Se guarda con la solicitud como constancia.
String dataConsentText({required bool isEn}) => isEn
    ? 'I authorize HueQuito to store and use the data in this form (my name and email, and the name, address, '
        'phone number and photo of the hueca) to review my request, create my hueca\'s page and contact me about '
        'the registration. I understand that, if the request is approved, the name, address, phone number and '
        'photo of the hueca will be shown in the app.'
    : 'Autorizo a HueQuito a guardar y usar los datos de este formulario (mi nombre y mi correo, y el nombre, la '
        'dirección, el teléfono y la foto de la hueca) para revisar mi solicitud, crear la ficha de mi hueca y '
        'contactarme sobre el registro. Sé que, si se aprueba, el nombre, la dirección, el teléfono y la foto de la '
        'hueca se mostrarán en la aplicación.';

/// Lo que el art. 12 de la LOPDP pide informar, en corto. El detalle está en la política de privacidad.
List<(String, String)> dataConsentDetails({required bool isEn}) => isEn
    ? const [
        ('Who is responsible', 'HueQuito. The contact details are in the privacy policy.'),
        ('Legal basis', 'Your consent (art. 8 of Ecuador\'s Organic Law on Personal Data Protection).'),
        ('Where it is stored', 'In Google Firebase, on servers outside Ecuador.'),
        ('How long', 'While the hueca is on HueQuito. If the request is rejected, it is deleted automatically after 7 days.'),
        ('Who sees it', 'The HueQuito admin. Your name and email are not public. We do not sell your data.'),
        ('Your rights', 'Access, correction, update, deletion, objection and portability. You can withdraw this '
            'consent at any time without giving reasons. Write to the email in the privacy policy; we answer within 15 days.'),
        ('If you do not authorize', 'We cannot register your hueca, because we need this data to review it.'),
        ('Complaints', 'With HueQuito or with Ecuador\'s Superintendency of Personal Data Protection.'),
      ]
    : const [
        ('Quién es el responsable', 'HueQuito. Los datos de contacto están en la política de privacidad.'),
        ('Base legal', 'Tu consentimiento (art. 8 de la Ley Orgánica de Protección de Datos Personales).'),
        ('Dónde se guardan', 'En Firebase, de Google, en servidores fuera de Ecuador.'),
        ('Por cuánto tiempo', 'Mientras la hueca esté en HueQuito. Si la solicitud se rechaza, se borra sola a los 7 días.'),
        ('Quién los ve', 'El administrador de HueQuito. Tu nombre y tu correo no son públicos. No vendemos tus datos.'),
        ('Tus derechos', 'Acceso, rectificación, actualización, eliminación, oposición y portabilidad. Puedes retirar '
            'este consentimiento cuando quieras, sin dar razones. Escríbenos al correo de la política de privacidad; '
            'respondemos en 15 días.'),
        ('Si no lo autorizas', 'No podemos registrar tu hueca, porque necesitamos estos datos para revisarla.'),
        ('Reclamos', 'Ante HueQuito o ante la Superintendencia de Protección de Datos Personales.'),
      ];

// ---------------------------------------------------------------------------
// Consentimiento al crear la cuenta (correo o Google). Se pide una sola vez por
// cuenta; también a las cuentas que ya existían antes de esta pantalla.
// ---------------------------------------------------------------------------

const String accountConsentVersion = '2026-11-26';

/// Texto exacto de la casilla de la cuenta. Se guarda en el perfil como constancia.
String accountConsentText({required bool isEn}) => isEn
    ? 'I have read the privacy policy and I authorize HueQuito to store and use my account data (name, email '
        'and photo), my answers to the food quiz, my favorites, stamps, stickers and tours, and my device\'s '
        'notification token, to run my account, recommend huecas, manage my rewards and send me the alerts I '
        'turn on. My location is only used on the phone, while I use the app, to show nearby huecas and routes.'
    : 'Leí la política de privacidad y autorizo a HueQuito a guardar y usar los datos de mi cuenta (nombre, correo '
        'y foto), mis respuestas al cuestionario gastronómico, mis favoritos, sellos, cromos y tours, y el código '
        'de notificaciones de mi celular, para manejar mi cuenta, recomendarme huecas, gestionar mis premios y '
        'enviarme los avisos que active. Mi ubicación solo se usa en el celular, mientras uso la app, para mostrar '
        'huecas y rutas cercanas.';

/// Datos que se guardan en el perfil al aceptar.
Map<String, dynamic> accountConsentRecord({required bool isEn, required Object acceptedAt}) => {
      'accepted': true,
      'version': accountConsentVersion,
      'text': accountConsentText(isEn: isEn),
      'acceptedAt': acceptedAt,
    };

/// Lo que pide el art. 12 de la LOPDP, en corto, para la cuenta.
List<(String, String)> accountConsentDetails({required bool isEn}) => isEn
    ? const [
        ('Legal basis', 'Your consent (art. 8 of Ecuador\'s Organic Law on Personal Data Protection).'),
        ('Where it is stored', 'In Google Firebase, on servers outside Ecuador.'),
        ('How long', 'While your account exists. When you delete it from your profile, your data is deleted.'),
        ('Profiling', 'The food quiz builds a taste profile to recommend huecas. It has no legal effects on you.'),
        ('Your rights', 'Access, correction, deletion, objection and portability, and you can withdraw this consent '
            'at any time by deleting your account or writing to us. We answer within 15 days.'),
        ('If you do not accept', 'You cannot use an account, but you can keep exploring HueQuito without one.'),
        ('Complaints', 'With HueQuito or with Ecuador\'s Superintendency of Personal Data Protection.'),
      ]
    : const [
        ('Base legal', 'Tu consentimiento (art. 8 de la Ley Orgánica de Protección de Datos Personales).'),
        ('Dónde se guardan', 'En Firebase, de Google, en servidores fuera de Ecuador.'),
        ('Por cuánto tiempo', 'Mientras tu cuenta exista. Si la eliminas desde tu perfil, se borran tus datos.'),
        ('Perfil de gustos', 'El cuestionario arma un perfil de gustos para recomendarte huecas. No tiene efectos legales sobre ti.'),
        ('Tus derechos', 'Acceso, rectificación, eliminación, oposición y portabilidad. Puedes retirar este '
            'consentimiento cuando quieras eliminando tu cuenta o escribiéndonos. Respondemos en 15 días.'),
        ('Si no aceptas', 'No puedes usar una cuenta, pero puedes seguir explorando HueQuito sin ella.'),
        ('Reclamos', 'Ante HueQuito o ante la Superintendencia de Protección de Datos Personales.'),
      ];
