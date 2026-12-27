import 'package:ridex/app/config/env_config.dart';

/// Matching, searching and live Rider tracking are enabled automatically when
/// backend configuration is present, and can be overridden explicitly via
/// `--dart-define=RIDEX_ENABLE_CASH_MATCHING_INTEGRATION=true|false`.
const bool riderCashMatchingIntegrationEnabled =
    bool.hasEnvironment('RIDEX_ENABLE_CASH_MATCHING_INTEGRATION')
        ? bool.fromEnvironment('RIDEX_ENABLE_CASH_MATCHING_INTEGRATION')
        : EnvConfig.supabaseUrl != '' && EnvConfig.supabasePublishableKey != '';
