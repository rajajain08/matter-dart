/// What the benchmark app needs from the platform, on the web.
library;

import 'dart:js_interop';

@JS('navigator.userAgent')
external String get _userAgent;

/// The browser, for the report header.
String describePlatform() => _userAgent;

/// A page cannot end its process; the script that drives the browser waits for the `BENCH-DONE` line instead.
void exitProcess() {}
