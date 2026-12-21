import 'dart:io';

// Starts PowerShell four ways; each writes a marker file if it ran.
Future<void> main(List<String> a) async {
  final dir = Directory.current.path;
  final ps1 = '$dir\\mark.ps1';
  File(ps1).writeAsStringSync("param([string]\$Out)\n[IO.File]::WriteAllText(\$Out, 'ran')\n");
  Future<void> go(String name, ProcessStartMode mode, List<String> extra, {String exe = 'powershell.exe', bool viaCmd = false}) async {
    final out = '$dir\\$name.txt';
    final args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', ...extra, '-File', ps1, '-Out', out];
    try {
      if (viaCmd) {
        await Process.start('cmd.exe', ['/c', 'start', '""', '/min', exe, ...args], mode: mode);
      } else {
        await Process.start(exe, args, mode: mode);
      }
      print('$name started');
    } catch (e) {
      print('$name failed to start: $e');
    }
  }
  await go('A-detached-hidden', ProcessStartMode.detached, ['-WindowStyle', 'Hidden']);
  await go('B-detached-plain', ProcessStartMode.detached, []);
  await go('C-normal-hidden', ProcessStartMode.normal, ['-WindowStyle', 'Hidden']);
  await go('D-cmd-start-hidden', ProcessStartMode.detached, ['-WindowStyle', 'Hidden'], viaCmd: true);
  exit(0); // like Docket: quit straight away
}
