import 'package:dsh_app/update/installer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shared workshop space check only requests read-only device info', () async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('dsh/update');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'versionName': '2.2.0', 'versionCode': 1, 'freeBytes': 4096};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final app = await const ChannelUpdateInstaller().installedApp();
    expect(app.freeBytes, 4096);
    expect(calls.map((call) => call.method), ['info']);
  });
}
