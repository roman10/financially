import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:views/views.dart' show LedgerTrouble;

import '../shell/toasts.dart' show logDetails;

/// What came of asking the device who is using it.
enum Checked {
  /// It is the person whose device it is.
  yes,

  /// They cancelled, or it was somebody else.
  no,

  /// The device can't tell, because it has no passcode or this system has no way to ask.
  cantTell,
}

/// Lets the device itself find out whether it is the person: by face, by fingerprint, or with what they
/// unlock it with. The app has no password of its own, and learns nothing but the answer.
abstract interface class DeviceCheck {
  /// Whether it could tell now.
  Future<bool> get isPossible;

  /// Asks for [reason], which goes on after “to”, as in “show a code for a phone”.
  Future<Checked> ask(String reason);
}

/// The one of the system. Linux has none that an app can use without installing something first.
class SystemCheck implements DeviceCheck {
  SystemCheck([LocalAuthentication? system]) : _system = system ?? LocalAuthentication();
  final LocalAuthentication _system;

  static bool get _hasOne => defaultTargetPlatform != TargetPlatform.linux;

  @override
  Future<bool> get isPossible async {
    try {
      return _hasOne && await _system.isDeviceSupported();
    } catch (e, stack) {
      logDetails(LedgerTrouble.bug(e, stack));
      return false;
    }
  }

  @override
  Future<Checked> ask(String reason) async {
    if (!await isPossible) return Checked.cantTell;
    try {
      // A Mac puts its own “Pursefolk is trying to” before it.
      final said = defaultTargetPlatform == TargetPlatform.macOS
          ? reason
          : 'Check that it’s you, to $reason';
      return await _system.authenticate(localizedReason: said) ? Checked.yes : Checked.no;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet => Checked.cantTell,
        // Whatever else goes wrong, nobody has shown who they are.
        _ => Checked.no,
      };
    } catch (e, stack) {
      logDetails(LedgerTrouble.bug(e, stack));
      return Checked.no;
    }
  }
}

/// Always says the same, for tests and for ledgers to try things with.
class PretendedCheck implements DeviceCheck {
  PretendedCheck([this.answer = Checked.yes]);
  Checked answer;

  /// What it was asked for.
  final reasons = <String>[];

  @override
  Future<bool> get isPossible async => answer != Checked.cantTell;

  @override
  Future<Checked> ask(String reason) async {
    reasons.add(reason);
    return answer;
  }
}

/// What the device asks for, as in “Open it with Touch ID or your password”.
String get whatItAsksFor => switch (defaultTargetPlatform) {
  TargetPlatform.macOS => 'Touch ID or your password',
  TargetPlatform.iOS => 'Face ID, Touch ID or your passcode',
  _ => 'your fingerprint, face or PIN',
};
