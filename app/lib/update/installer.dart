import 'package:flutter/services.dart';

/// Storage information used before downloading workshop resources.
class InstalledApp {
  const InstalledApp({this.freeBytes});

  factory InstalledApp.fromMap(Map<Object?, Object?> map) =>
      InstalledApp(freeBytes: (map['freeBytes'] as num?)?.toInt());

  final int? freeBytes;
}

/// Read-only device information; does not expose app installation methods.
class ChannelUpdateInstaller {
  const ChannelUpdateInstaller();

  static const _channel = MethodChannel('dsh/update');

  Future<InstalledApp> installedApp() async => InstalledApp.fromMap(
    await _channel.invokeMethod<Map<Object?, Object?>>('info') ?? const {},
  );
}
