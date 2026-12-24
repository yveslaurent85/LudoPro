// Plateformes autres que le web : pas d'événements réseau du navigateur ; la détection repose
// alors sur l'échec des appels au serveur (voir ConnState dans connection_watch.dart).
bool netIsOnline() => true;

void Function() netListen(void Function(bool online) cb) => () {};
