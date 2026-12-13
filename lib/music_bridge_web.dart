import 'dart:js_interop';

@JS('katikaMusicBtn')
external void _katikaMusicBtn(bool visible);

/// Montre ou cache le bouton musique (défini dans web/index.html).
void setMusicButtonVisible(bool visible) {
  try {
    _katikaMusicBtn(visible);
  } catch (_) {}
}
