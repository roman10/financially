import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Stands in for the person's browser, and keeps the addresses that it was asked to open.
class Browser extends UrlLauncherPlatform {
  final opened = <String>[];
  bool isThere = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (isThere) opened.add(url);
    return isThere;
  }
}
