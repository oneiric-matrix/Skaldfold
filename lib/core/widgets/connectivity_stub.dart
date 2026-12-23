/// Native stub: defaults to online; connectivity changes never interrupt reading.
bool isBrowserOnline() => true;

void subscribeBrowserConnectivity(void Function(bool isOnline) onChange) {}
