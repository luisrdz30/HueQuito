import 'dart:js_interop';

@JS('navigator.userAgent')
external String get _userAgent;

@JS('navigator.maxTouchPoints')
external int? get _maxTouchPoints;

@JS('navigator.standalone')
external bool? get _iosStandalone;

@JS('window.matchMedia')
external _MediaQueryList _matchMedia(String query);

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
}

bool _isIos() {
  final ua = _userAgent;
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua)) return true;
  // El iPad moderno se presenta como Mac, pero tiene pantalla táctil
  return ua.contains('Macintosh') && (_maxTouchPoints ?? 0) > 1;
}

bool _isInstalled() {
  try {
    if (_iosStandalone == true) return true;
    return _matchMedia('(display-mode: standalone)').matches;
  } catch (_) {
    return false;
  }
}

/// true si es un iPhone/iPad usando la página en el navegador, sin haberla agregado al inicio.
bool isIosBrowserNotInstalled() {
  try {
    return _isIos() && !_isInstalled();
  } catch (_) {
    return false;
  }
}

/// true en Safari; false en Chrome (CriOS), Firefox (FxiOS), Edge (EdgiOS) u otro navegador del iPhone.
bool isIosSafari() {
  try {
    return !RegExp('CriOS|FxiOS|EdgiOS|OPiOS|GSA').hasMatch(_userAgent);
  } catch (_) {
    return true;
  }
}
