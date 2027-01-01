import 'package:flutter/foundation.dart';

/// What the app calls the device that it runs on, and where that keeps secrets. A sentence that says one
/// of them asks here. What a phone is paired with is always “your computer”, because it can't tell a Mac
/// from another one.
abstract final class ThisDevice {
  /// As in “this Mac”.
  static String get name => switch (defaultTargetPlatform) {
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.iOS || TargetPlatform.android => 'phone',
    _ => 'computer',
  };

  /// As in “Your key is in the Keychain of this Mac”. Only a desktop says so.
  static String get secrets => switch (defaultTargetPlatform) {
    TargetPlatform.linux => 'the keyring of this computer',
    _ => 'the Keychain of this $name',
  };

  /// The start of a sentence about them, as in “The Keychain didn’t keep it”.
  static String get theSecrets => switch (defaultTargetPlatform) {
    TargetPlatform.macOS => 'The Keychain',
    TargetPlatform.linux => 'Your keyring',
    _ => 'Your phone',
  };

  /// What can keep phones from it though it is on their network, as in “Check that …”.
  static String get letsPhonesIn => switch (defaultTargetPlatform) {
    TargetPlatform.linux => 'its firewall lets Pursefolk through',
    _ => 'Pursefolk may use the local network in System Settings',
  };

  /// Whether a firewall can keep phones out without a word. The Mac asks the person when the app opens
  /// its port, and Linux doesn't.
  static bool get hasSilentFirewall => defaultTargetPlatform == TargetPlatform.linux;

  /// What helps if they can't be reached though they are there.
  static String get howToOpenSecrets => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.linux => 'Unlock it and try again.',
    _ => 'Restart it and try again.',
  };
}
