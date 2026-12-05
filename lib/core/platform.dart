import 'dart:io';

/// The phone app (Android). `DOCKET_PHONE=1` runs the phone app on a computer, for tests.
final bool isPhone = Platform.isAndroid || Platform.environment['DOCKET_PHONE'] == '1';

/// The PC app, with its own window (Windows, or Linux for tests).
final bool isDesktop = !isPhone && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
