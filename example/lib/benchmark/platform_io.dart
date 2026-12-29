/// What the benchmark app needs from the platform, on everything but the web.
library;

import 'dart:io';

/// The operating system and CPU count, for the report header.
String describePlatform() =>
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}, ${Platform.numberOfProcessors} logical cores';

/// Ends the process. Used when the app is run by a script that waits for it.
void exitProcess() => exit(0);
