// Dice si la app corre en el navegador de un iPhone/iPad y si ya está agregada a la pantalla de inicio.
// En Android y en las pruebas usa la versión vacía; en la web, la que lee el navegador.
export 'web_install_info_stub.dart' if (dart.library.js_interop) 'web_install_info_web.dart';
