import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';

String cloudCapabilities(
  AppLocalizations strings,
  DavCapabilities capabilities,
) {
  String status(bool supported) =>
      supported ? strings.cloudSupported : strings.cloudUnavailable;
  return '${strings.cloudProbePassed}\n'
      'ETag · ${status(capabilities.etag)} · '
      'If-None-Match · ${status(capabilities.conditional)} · '
      'MOVE · ${status(capabilities.move)}';
}

String cloudProblem(AppLocalizations strings, DavProblem error) =>
    switch (error) {
      DavProblem.authorization => strings.cloudAuthorization,
      DavProblem.permission => strings.cloudPermission,
      DavProblem.limit => strings.cloudLimit,
      DavProblem.offline => strings.cloudOffline,
      DavProblem.dns => strings.cloudDns,
      DavProblem.timeout => strings.cloudTimeout,
      DavProblem.tls => strings.cloudTls,
      DavProblem.cleanup => strings.cloudProbeCleanup,
      DavProblem.protocol => strings.cloudProtocol,
      DavProblem.damaged => strings.cloudDamaged,
      DavProblem.wifi => strings.cloudWifiOnly,
      DavProblem.busy => strings.cloudBusy,
    };
