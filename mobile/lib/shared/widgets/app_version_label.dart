import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Displays the installed package version and build number.
///
/// The values come from the running application package, so every About or
/// version surface stays synchronized with the actual build.
class AppVersionLabel extends StatelessWidget {
  const AppVersionLabel({super.key, this.builder});

  /// Optional formatter for localized text; receives `version (build)`.
  final Widget Function(BuildContext context, String value)? builder;

  static String format(PackageInfo info) =>
      '${info.version} (${info.buildNumber})';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final info = snapshot.data;

        if (info == null) {
          return const SizedBox.shrink();
        }

        final value = format(info);

        return builder?.call(context, value) ?? Text(value);
      },
    );
  }
}
