import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pursefolk/src/files/take_files.dart';
import 'package:pursefolk/src/phone/phone_device.dart';

/// What the app and the code of each phone say to each other.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pursefolk/phone');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, Object?> made;
  final asked = <String>[];
  setUp(() {
    asked.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      final now = made;
      made = {'paths': <String>[], 'failed': 0};
      return now;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> tell() => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(const MethodCall('shared')),
    null,
  );

  test('files that opened the app come first, and others when the phone says so', () async {
    made = {
      'paths': ['/copies/1/july.pdf'],
      'failed': 0,
    };
    final got = <TakenFiles>[];
    final listening = PhoneDevice.shared().listen(got.add);
    await pumpEventQueue();
    expect(got.single.paths, ['/copies/1/july.pdf']);
    expect(got.single.areApart, isTrue);

    await tell();
    await pumpEventQueue();
    expect(got, hasLength(1), reason: 'There is nothing new.');

    made = {'paths': <String>[], 'failed': 2};
    await tell();
    await pumpEventQueue();
    expect(got.last.failed, 2);
    await listening.cancel();
  });

  test('Android makes the copies of what was chosen itself', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    made = {
      'paths': ['/copies/1/july.pdf', '/copies/2/july.pdf'],
      'failed': 1,
    };
    final TakenFiles(:paths, :copies, :failed) = await PhoneDevice.chooseFiles();
    expect(asked, ['chooseFiles']);
    expect((paths.length, failed), (2, 1));
    expect(copies, paths);
  });
}
