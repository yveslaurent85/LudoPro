import 'dart:async';
import 'dart:html' as html;

/// État du réseau annoncé par le navigateur (instantané quand le Wi-Fi ou les données se coupent).
bool netIsOnline() => html.window.navigator.onLine ?? true;

void Function() netListen(void Function(bool online) cb) {
  final StreamSubscription<dynamic> a = html.window.onOnline.listen((_) => cb(true));
  final StreamSubscription<dynamic> b = html.window.onOffline.listen((_) => cb(false));
  return () {
    a.cancel();
    b.cancel();
  };
}
