// RadioGroup is not yet available in the project's supported Flutter SDK;
// the current RadioListTile API remains compatible with Android, Linux, Windows.
// ignore_for_file: curly_braces_in_flow_control_structures, deprecated_member_use, use_build_context_synchronously

import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/material.dart' as material;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import 'core/appearance.dart';
import 'core/app_metadata.dart';
import 'core/controller.dart';
import 'core/language.dart';
import 'core/models.dart';
import 'l10n/app_strings.dart';
import 'l10n/generated/app_localizations.dart';

// This file intentionally contains presentation and interaction orchestration
// only. Network I/O, SSH commands, secure storage, validation, and polling
// live in core/; widgets invoke controller methods and render immutable state.

/// Keeps existing UI text localizable while migration to generated ARB
/// accessors happens incrementally. It deliberately forwards Flutter's full
/// text configuration so layout, semantics, and accessibility stay unchanged.
class Text extends StatelessWidget {
  const Text(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  });

  final String data;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) => material.Text(
    context.tr(data),
    style: style,
    strutStyle: strutStyle,
    textAlign: textAlign,
    textDirection: textDirection,
    locale: locale,
    softWrap: softWrap,
    overflow: overflow,
    textScaler: textScaler,
    maxLines: maxLines,
    semanticsLabel: semanticsLabel == null ? null : context.tr(semanticsLabel!),
    textWidthBasis: textWidthBasis,
    textHeightBehavior: textHeightBehavior,
    selectionColor: selectionColor,
  );
}

/// A password input that keeps secrets hidden until the user explicitly
/// chooses to reveal them for the current interaction.
class SecretTextField extends StatefulWidget {
  const SecretTextField({
    required this.controller,
    required this.decoration,
    super.key,
    this.autofocus = false,
    this.textInputAction,
    this.onSubmitted,
    this.visibilityToggleKey,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Key? visibilityToggleKey;

  @override
  State<SecretTextField> createState() => _SecretTextFieldState();
}

class _SecretTextFieldState extends State<SecretTextField> {
  var _obscured = true;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    autofocus: widget.autofocus,
    obscureText: _obscured,
    enableSuggestions: false,
    autocorrect: false,
    textInputAction: widget.textInputAction,
    onSubmitted: widget.onSubmitted,
    decoration: widget.decoration.copyWith(
      suffixIcon: _PasswordVisibilityButton(
        obscured: _obscured,
        toggleKey: widget.visibilityToggleKey,
        onPressed: () => setState(() => _obscured = !_obscured),
      ),
    ),
  );
}

/// Accessible reveal/hide control owned by [SecretTextField], so password
/// inputs have identical privacy behaviour across setup and dialogs.
class _PasswordVisibilityButton extends StatelessWidget {
  const _PasswordVisibilityButton({
    required this.obscured,
    required this.onPressed,
    this.toggleKey,
  });

  final bool obscured;
  final VoidCallback onPressed;
  final Key? toggleKey;

  @override
  Widget build(BuildContext context) {
    final label = context.tr(
      obscured ? 'Passwort anzeigen' : 'Passwort verbergen',
    );
    return Semantics(
      button: true,
      label: label,
      child: IconButton(
        key: toggleKey,
        tooltip: label,
        onPressed: onPressed,
        icon: Icon(
          obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    );
  }
}

/// Root widget: assembles localization, persisted appearance, and the single
/// dashboard route. It deliberately does not load a server profile itself;
/// [HomeScreen] observes the controller provider when it is first built.
class ServergyApp extends ConsumerWidget {
  const ServergyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final language = ref.watch(languageProvider);
    return MaterialApp(
      title: 'Servergy',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _themeMode(appearance.preference),
      locale: language.preference.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeResolutionCallback: resolveServergyLocale,
      home: const HomeScreen(),
    );
  }
}

/// Product policy for system mode: German system locales use German; every
/// other locale falls back to the fully supported English translation.
Locale resolveServergyLocale(Locale? locale, Iterable<Locale> supported) =>
    locale?.languageCode.toLowerCase() == 'de'
    ? const Locale('de')
    : const Locale('en');

/// Maps the persisted domain preference to Flutter's platform-aware mode.
ThemeMode _themeMode(AppearancePreference preference) => switch (preference) {
  AppearancePreference.system => ThemeMode.system,
  AppearancePreference.light => ThemeMode.light,
  AppearancePreference.dark => ThemeMode.dark,
};

/// Builds both Material 3 themes from the same brand palette. UI components use
/// semantic ColorScheme colors rather than hard-coded colors after this point.
ThemeData _theme(Brightness brightness) {
  const navy = Color(0xff092a3d);
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: navy, brightness: brightness)
      .copyWith(
        primary: dark ? const Color(0xff4ee29a) : const Color(0xff007a43),
        onPrimary: dark ? navy : Colors.white,
        secondary: dark ? const Color(0xff75d6f4) : const Color(0xff006782),
        onSecondary: dark ? navy : Colors.white,
        tertiary: dark ? const Color(0xff8ec8ff) : const Color(0xff185c81),
        surface: dark ? const Color(0xff101d27) : const Color(0xfff6f8fb),
        surfaceContainerLow: dark
            ? const Color(0xff172934)
            : const Color(0xffffffff),
        surfaceContainerHighest: dark
            ? const Color(0xff263a46)
            : const Color(0xffeaf0f5),
      );
  const cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(24)),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: Typography.material2021().black.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      shape: cardShape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: .52),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide.none,
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: cardShape,
    ),
  );
}

/// Dashboard and stable navigation root.
///
/// It listens for transient controller feedback only while its own route is
/// current; dialogs or settings therefore cannot receive a Snackbar from an
/// inactive route during a transition.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AppState>(controllerProvider, (_, next) {
      final notice = next.error ?? next.message;
      // Home remains mounted below Settings. Do not show a Snackbar from that
      // inactive route while a modal dialog belongs to the foreground route:
      // Flutter would deactivate inherited dialog dependencies mid-transition.
      if (notice != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(notice)));
        ref.read(controllerProvider.notifier).clearNotice();
      }
    });
    final state = ref.watch(controllerProvider);
    final profile = state.profile;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [ServergyMark(), SizedBox(width: 12), Text('Servergy')],
        ),
        actions: [
          IconButton(
            tooltip: context.tr('Ereignisse'),
            onPressed: () => _open(context, const EventsScreen()),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          IconButton(
            tooltip: context.tr('Einstellungen'),
            onPressed: () => _open(context, const SettingsScreen()),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                Text(
                  profile == null ? 'Dein Homeserver.' : 'Guten Tag.',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  profile == null
                      ? 'Lokal steuern – im Heimnetz oder über dein VPN.'
                      : 'Deine Verbindung auf einen Blick.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 28),
                _StatusCard(state: state),
                const SizedBox(height: 28),
                if (profile == null)
                  _SetupCallout(busy: state.busy)
                else
                  _Actions(profile: profile, state: state),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a full-screen flow while keeping the dashboard mounted underneath.
void _open(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

/// Converts the controller's technical [ServerStatus] into one calm dashboard
/// status summary. Details remain collapsed to avoid presenting a TCP probe as
/// an overconfident health verdict.
class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, title, detail) = switch (state.status) {
      ServerStatus.online => (
        Icons.check_circle_rounded,
        scheme.primary,
        'Server ist erreichbar',
        'Bereit für deine Dienste',
      ),
      ServerStatus.offline => (
        Icons.power_settings_new_rounded,
        scheme.outline,
        'Server ist ausgeschaltet',
        'Start jederzeit per Wake-on-LAN',
      ),
      ServerStatus.waking => (
        Icons.wifi_tethering_rounded,
        scheme.tertiary,
        state.dispatched
            ? 'Startsignal wurde gesendet'
            : 'Serverstatus wird geprüft',
        state.dispatched
            ? 'Warte, bis der Server erreichbar ist'
            : 'Einen Moment bitte',
      ),
      ServerStatus.shuttingDown => (
        Icons.keyboard_double_arrow_down_rounded,
        scheme.tertiary,
        state.dispatched
            ? 'Server wird heruntergefahren'
            : 'Serverstatus wird geprüft',
        state.dispatched
            ? 'Die Verbindung wird gleich getrennt'
            : 'Einen Moment bitte',
      ),
      ServerStatus.checking => (
        Icons.sync_rounded,
        scheme.tertiary,
        'Serverstatus wird geprüft',
        'Einen Moment bitte',
      ),
      ServerStatus.unknown => (
        Icons.help_outline_rounded,
        scheme.outline,
        'Status noch nicht geprüft',
        'Aktualisiere, um den Status zu sehen',
      ),
    };
    final lastCheck = _lastRelevantEvent(state.diagnostics);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: color.withValues(alpha: .28)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(icon, color: color),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.profile?.name ?? 'Homeserver einrichten',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          title,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: context.tr('Status aktualisieren'),
                    onPressed: state.busy
                        ? null
                        : ref.read(controllerProvider.notifier).refresh,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(detail, style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              Text(
                lastCheck == null
                    ? 'Noch nicht geprüft'
                    : 'Zuletzt geprüft: ${_formatMoment(context, lastCheck.at)}',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (state.profile != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 2),
                    leading: const Icon(Icons.dns_outlined),
                    title: const Text('Verbindungsdetails'),
                    subtitle: const Text('Adresse und SSH-Port'),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SelectableText(
                          '${state.profile!.host}:${state.profile!.sshPort}',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              if (state.busy) ...[
                const SizedBox(height: 18),
                const LinearProgressIndicator(
                  borderRadius: BorderRadius.all(Radius.circular(99)),
                ),
                if (!state.locked) ...[
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: ref
                        .read(controllerProvider.notifier)
                        .cancelOperation,
                    icon: const Icon(Icons.close_rounded),
                    label: Text(
                      state.dispatched
                          ? 'Statusprüfung beenden'
                          : 'Aktion abbrechen',
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// First-run card that starts setup only after an explicit tap.
class _SetupCallout extends StatelessWidget {
  const _SetupCallout({required this.busy});
  final bool busy;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Icons.rocket_launch_outlined,
            color: Theme.of(context).colorScheme.secondary,
            size: 28,
          ),
          const SizedBox(height: 16),
          Text(
            'Einmal einrichten',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Der Assistent prüft deine Verbindungsdaten und erklärt die sichere Einrichtung.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: busy ? null : () => _open(context, const SetupScreen()),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Homeserver einrichten'),
          ),
        ],
      ),
    ),
  );
}

/// Contextual dashboard actions for a configured server.
///
/// Buttons delegate to [ServerController]; this widget never stores or prompts
/// for a credential itself except through the shared safe dialog callbacks.
class _Actions extends ConsumerWidget {
  const _Actions({required this.profile, required this.state});
  final ServerProfile profile;
  final AppState state;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(controllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeading(
          title: 'Schnellaktionen',
          subtitle: 'Steuere deinen Server sicher von diesem Gerät.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: state.busy
              ? null
              : profile.canWake
              ? controller.wake
              : () => _open(context, const SetupScreen(initialStep: 4)),
          icon: Icon(
            profile.canWake
                ? Icons.keyboard_double_arrow_up_rounded
                : Icons.add_link_rounded,
          ),
          label: Text(
            profile.canWake ? 'Server starten' : 'Wake-on-LAN noch einrichten',
          ),
        ),
        if (!profile.canWake) ...[
          const SizedBox(height: 8),
          Text(
            'Hinterlege MAC-Adresse und Broadcast-Adresse in den Einstellungen, um den ausgeschalteten Server starten zu können.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: Icon(
              Icons.verified_user_outlined,
              color: scheme.secondary,
            ),
            title: const Text('SSH-Verbindung testen'),
            subtitle: const Text('Zugang und Serveridentität prüfen'),
            trailing: const Icon(Icons.chevron_right_rounded),
            enabled: !state.busy,
            onTap: () => controller.testSsh(
              (request) => _askCredentials(context, request),
              (fingerprint) => _confirmTrust(context, fingerprint),
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.error,
            side: BorderSide(color: scheme.error.withValues(alpha: .6)),
          ),
          onPressed: state.busy
              ? null
              : () => _confirmShutdown(context, controller),
          icon: const Icon(Icons.keyboard_double_arrow_down_rounded),
          label: const Text('Server herunterfahren'),
        ),
      ],
    );
  }
}

/// Consistent visual label for a dashboard/settings section.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(
        subtitle,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

/// Selects a status-related event, excluding configuration/provisioning noise
/// from the dashboard's "last checked" label.
DiagnosticEvent? _lastRelevantEvent(List<DiagnosticEvent> events) {
  final matching = events.where(
    (event) =>
        event.action == DiagnosticAction.refresh ||
        event.action == DiagnosticAction.sshTest ||
        event.action == DiagnosticAction.load,
  );
  return matching.isEmpty ? null : matching.last;
}

/// Formats a local diagnostic timestamp compactly, preserving the app locale.
String _formatMoment(BuildContext context, DateTime time) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final now = DateTime.now();
  final sameDay =
      now.year == time.year && now.month == time.month && now.day == time.day;
  final clock = DateFormat.Hm(locale).format(time);
  return sameDay
      ? '${context.tr('Heute').toLowerCase()}, $clock'
      : '${DateFormat.MMMd(locale).format(time)}, $clock';
}

/// Requires a visible confirmation before delegating the irreversible request
/// to the controller. A failed shutdown may offer, but never auto-run, setup.
Future<void> _confirmShutdown(
  BuildContext context,
  ServerController controller,
) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: Icon(
        Icons.warning_amber_rounded,
        color: Theme.of(dialog).colorScheme.error,
      ),
      title: const Text('Server herunterfahren?'),
      content: const Text(
        'Aktive Dienste können unterbrochen werden. Der Server wird über den eingeschränkten Servergy-Helper ausgeschaltet.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Herunterfahren'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  final errorCode = await controller.shutdown(
    (request) => _askCredentials(context, request),
    (fingerprint) => _confirmTrust(context, fingerprint),
  );
  if (context.mounted && _canPrepareServer(errorCode)) {
    await _offerServerPreparation(context, controller);
  }
}

/// Only known fixed-helper failures qualify for an optional setup offer.
bool _canPrepareServer(String? code) => switch (code) {
  'poweroff_sudo_password_required' ||
  'poweroff_helper_missing' ||
  'poweroff_invalid_acknowledgement' ||
  'poweroff_not_acknowledged' => true,
  _ => false,
};

/// This is deliberately an explicit second confirmation. The normal shutdown
/// action must never be able to change files or sudoers rules as a side effect.
Future<void> _offerServerPreparation(
  BuildContext context,
  ServerController controller,
) async {
  final choice = await showDialog<_PreparationChoice>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text('Server für sicheres Herunterfahren vorbereiten?'),
      content: const Text(
        'Servergy installiert einmalig einen root-eigenen Ausschalt-Helper, eine systemd-Unit und eine eng begrenzte sudoers-Regel für deinen SSH-Benutzer. Dafür wird jetzt einmalig dein sudo-Passwort benötigt. Es wird nicht gespeichert. Der Server wird dabei nicht heruntergefahren.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, _PreparationChoice.manual),
          child: const Text('Manuell einrichten'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, _PreparationChoice.install),
          child: const Text('Server vorbereiten'),
        ),
      ],
    ),
  );
  if (choice == _PreparationChoice.manual && context.mounted) {
    await _showManualPoweroffSetup(context);
    return;
  }
  if (choice == _PreparationChoice.install) {
    await controller.provisionPoweroffHelper(
      (request) => _askCredentials(context, request),
      () => _askSudoPassword(context),
      (fingerprint) => _confirmTrust(context, fingerprint),
    );
    if (!context.mounted) return;
    // This Settings route started the operation, so it owns the final notice.
    // Keeping it here avoids a background HomeScreen Snackbar competing with
    // the just-dismissed password dialog.
    final notice = controller.lastNotice;
    final showManualSetup = _needsManualPoweroffSetup(controller.lastErrorCode);
    if (notice != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(notice)));
      controller.clearNotice();
    }
    if (showManualSetup && context.mounted) {
      await _showManualPoweroffSetup(context);
    }
  }
}

/// The removal path is separate from connection deletion: it changes exactly
/// three remote Servergy files, while the local SSH profile and WOL data stay
/// available for a later setup.
Future<void> _offerHelperRemoval(
  BuildContext context,
  ServerController controller,
) async {
  final remove = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: Icon(
        Icons.warning_amber_rounded,
        color: Theme.of(dialog).colorScheme.error,
      ),
      title: const Text('Servergy-Ausschalt-Helper entfernen?'),
      content: const Text(
        'Dadurch werden der Servergy-Helper, seine systemd-Unit und die dazugehörige sudoers-Regel vom Server entfernt. SSH, Wake-on-LAN und deine gespeicherte Verbindung bleiben erhalten. Danach kann Servergy den Server erst nach einer erneuten Vorbereitung wieder herunterfahren.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialog).colorScheme.error,
            foregroundColor: Theme.of(dialog).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Vom Server entfernen'),
        ),
      ],
    ),
  );
  if (remove != true) return;
  await controller.removePoweroffHelper(
    (request) => _askCredentials(context, request),
    () => _askSudoPassword(context),
    (fingerprint) => _confirmTrust(context, fingerprint),
  );
  if (!context.mounted) return;
  final notice = controller.lastNotice;
  if (notice != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice)));
    controller.clearNotice();
  }
}

/// The explicit choice separating guided installation from manual instructions.
enum _PreparationChoice { install, manual }

bool _needsManualPoweroffSetup(String? code) => switch (code) {
  'provision_sudo_denied' ||
  'provision_sudo_missing' ||
  'provision_sudo_tty_required' ||
  'provision_systemd_unavailable' => true,
  _ => false,
};

/// Copyable fallback for operators whose server cannot use guided provisioning.
/// `SSH-BENUTZER` is intentionally the only placeholder in this fixed recipe.
const _manualPoweroffSetup =
    '''# Auf dem Debian-Server als Administrator ausführen.
sudo install -o root -g root -m 0644 /dev/stdin /etc/systemd/system/servergy-poweroff.service <<'EOF'
[Unit]
Description=Power off this host after a Servergy request

[Service]
Type=oneshot
ExecStartPre=/usr/bin/sleep 2
ExecStart=/usr/bin/systemctl poweroff --no-block
EOF
sudo install -o root -g root -m 0755 /dev/stdin /usr/local/sbin/servergy-poweroff <<'EOF'
#!/bin/sh
set -eu
/usr/bin/systemctl start --no-block servergy-poweroff.service
printf '%s\\n' 'servergy-poweroff-accepted'
EOF
sudo systemctl daemon-reload
# SSH-BENUTZER durch den in Servergy eingetragenen Namen ersetzen:
echo 'SSH-BENUTZER ALL=(root) NOPASSWD: /usr/local/sbin/servergy-poweroff' | sudo tee /etc/sudoers.d/servergy >/dev/null
sudo chmod 0440 /etc/sudoers.d/servergy
sudo visudo -cf /etc/sudoers.d/servergy''';

/// Shows (and optionally copies) the static setup recipe without executing it.
Future<void> _showManualPoweroffSetup(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Manuelle Debian-Einrichtung'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: SelectableText(
            '${context.tr('Führe diesen festen Ablauf an der Serverkonsole aus. Ersetze ausschließlich SSH-BENUTZER; gib keine eigenen Befehle in Servergy ein.')}\n\n$_manualPoweroffSetup',
            style: Theme.of(
              dialog,
            ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(
              const ClipboardData(text: _manualPoweroffSetup),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Anleitung wurde kopiert.')),
              );
            }
          },
          icon: const Icon(Icons.copy_outlined),
          label: const Text('Kopieren'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Fertig'),
        ),
      ],
    ),
  );
}

/// Presents the SSH host key as a non-dismissible first-contact decision.
/// Rejecting it returns `false` to the gateway and blocks authentication.
Future<bool> _confirmTrust(BuildContext context, String fingerprint) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        title: const Text('SSH-Server bestätigen'),
        content: SelectableText(
          'Fingerprint:\n\n$fingerprint\n\n${context.tr('Vergleiche ihn mit dem Homeserver, bevor du vertraust.')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Vertrauen'),
          ),
        ],
      ),
    ) ??
    false;

/// Collects a secret for the current operation only. The dialog returns it to
/// the controller; it does not put text on a route, log, or clipboard.
Future<SshCredentials?> _askCredentials(
  BuildContext context,
  CredentialRequest request,
) async {
  final input = TextEditingController();
  final value = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.key_outlined),
      title: Text(
        request == CredentialRequest.keyPassphrase
            ? 'Passphrase für SSH-Schlüssel'
            : 'SSH-Passwort',
      ),
      content: SecretTextField(
        controller: input,
        autofocus: true,
        decoration: InputDecoration(labelText: context.tr('Geheimnis')),
        visibilityToggleKey: const ValueKey('credential-password-visibility'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, input.text),
          child: const Text('Fortfahren'),
        ),
      ],
    ),
  );
  input.dispose();
  if (value == null || value.isEmpty) return null;
  return request == CredentialRequest.keyPassphrase
      ? SshCredentials(keyPassphrase: value)
      : SshCredentials(password: value);
}

/// Dedicated one-operation sudo prompt used only by explicit helper changes.
Future<String?> _askSudoPassword(BuildContext context) async {
  final input = TextEditingController();
  final value = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text('Einmaliges sudo-Passwort'),
      content: SecretTextField(
        controller: input,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (value) => Navigator.pop(dialog, value),
        decoration: InputDecoration(
          labelText: context.tr('sudo-Passwort'),
          helperText: context.tr(
            'Wird nur für diese Servervorbereitung verwendet.',
          ),
        ),
        visibilityToggleKey: const ValueKey('sudo-password-visibility'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, input.text),
          child: const Text('Vorbereiten'),
        ),
      ],
    ),
  );
  input.dispose();
  return value == null || value.isEmpty ? null : value;
}

/// Groups configuration that is intentionally separate from the dashboard.
///
/// The screen observes appearance and language save failures locally, while
/// server-operation notices remain owned by the initiating dialog or route.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AppearanceState>(appearanceProvider, (_, next) {
      final error = next.error;
      if (error == null || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      ref.read(appearanceProvider.notifier).clearError();
    });
    ref.listen<LanguageState>(languageProvider, (_, next) {
      final error = next.error;
      if (error == null || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      ref.read(languageProvider.notifier).clearError();
    });
    final state = ref.watch(controllerProvider);
    final appearance = ref.watch(appearanceProvider);
    final language = ref.watch(languageProvider);
    final profile = state.profile;
    final controller = ref.read(controllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          const _SectionHeading(
            title: 'Dein Servergy',
            subtitle: 'Verbindung, Steuerung und Produktinformationen.',
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            title: 'Darstellung',
            children: [
              ListTile(
                key: const ValueKey('appearance-setting'),
                leading: Icon(_appearanceIcon(appearance.preference)),
                title: const Text('Darstellung'),
                subtitle: Text(_appearanceLabel(appearance.preference)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showAppearancePicker(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            title: 'Sprache',
            children: [
              ListTile(
                key: const ValueKey('language-setting'),
                leading: const Icon(Icons.language_outlined),
                title: const Text('Sprache'),
                subtitle: Text(_languageLabel(language.preference)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showLanguagePicker(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (profile == null) ...[
            _SettingsGroup(
              title: 'Homeserver',
              children: [
                ListTile(
                  leading: const Icon(Icons.add_home_outlined),
                  title: const Text('Homeserver einrichten'),
                  subtitle: const Text(
                    'Starte den sicheren Einrichtungsassistenten.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: !state.busy,
                  onTap: () => _open(context, const SetupScreen()),
                ),
              ],
            ),
          ] else ...[
            _SettingsGroup(
              title: 'Verbindung',
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  enabled: !state.busy,
                  title: const Text('Serververbindung'),
                  subtitle: Text(
                    '${profile.name} · ${profile.host}:${profile.sshPort}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      _open(context, const SetupScreen(initialStep: 1)),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _SettingsGroup(
              title: 'Steuerung',
              children: [
                ListTile(
                  leading: const Icon(Icons.wifi_tethering_rounded),
                  enabled: !state.busy,
                  title: const Text('Wake-on-LAN'),
                  subtitle: Text(
                    profile.canWake
                        ? 'Für diesen Server eingerichtet'
                        : 'Noch nicht eingerichtet',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      _open(context, const SetupScreen(initialStep: 4)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined),
                  enabled: !state.busy,
                  title: const Text('Sicheres Herunterfahren'),
                  subtitle: const Text(
                    'Servergy-Helper auf dem Server verwalten',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _open(
                    context,
                    _PoweroffSettingsScreen(controller: controller),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          _SettingsGroup(
            title: 'Datenschutz & Diagnose',
            children: [
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Ereignisse'),
                subtitle: const Text(
                  'Lokales, redigiertes Aktivitätsprotokoll',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _open(context, const EventsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: const Text('Feedback geben'),
                subtitle: const Text(
                  'Öffnet die Servergy-Issue-Vorlagen auf GitHub',
                ),
                trailing: const Icon(Icons.open_in_new_rounded),
                onTap: () => _showFeedbackNotice(context),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _AboutServergySection(),
          if (profile != null) ...[
            const SizedBox(height: 20),
            _SettingsGroup(
              title: 'Gefahrenbereich',
              children: [
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(
                    'Verbindung löschen',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  subtitle: const Text(
                    'Profil und lokale Zugangsdaten entfernen',
                  ),
                  enabled: !state.busy,
                  onTap: () async {
                    if (!await _confirmConnectionDeletion(context) ||
                        !context.mounted)
                      return;
                    final deleted = await controller.deleteConnection();
                    if (!context.mounted) return;
                    final notice = controller.lastNotice;
                    controller.clearNotice();
                    if (notice != null)
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(notice)));
                    if (deleted) Navigator.pop(context);
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _appearanceLabel(AppearancePreference preference) =>
    switch (preference) {
      AppearancePreference.system => 'System',
      AppearancePreference.light => 'Hell',
      AppearancePreference.dark => 'Dunkel',
    };

IconData _appearanceIcon(AppearancePreference preference) =>
    switch (preference) {
      AppearancePreference.system => Icons.brightness_auto_outlined,
      AppearancePreference.light => Icons.light_mode_outlined,
      AppearancePreference.dark => Icons.dark_mode_outlined,
    };

Future<void> _showAppearancePicker(BuildContext context, WidgetRef ref) async {
  final current = ref.read(appearanceProvider).preference;
  final selected = await showDialog<AppearancePreference>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Darstellung'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final preference in AppearancePreference.values)
              RadioListTile<AppearancePreference>(
                value: preference,
                groupValue: current,
                selected: preference == current,
                secondary: Icon(_appearanceIcon(preference)),
                title: Text(_appearanceLabel(preference)),
                onChanged: (value) {
                  if (value != null) Navigator.pop(dialog, value);
                },
              ),
          ],
        ),
      ),
    ),
  );
  if (selected == null || !context.mounted) return;
  await ref.read(appearanceProvider.notifier).select(selected);
}

String _languageLabel(LanguagePreference preference) => switch (preference) {
  LanguagePreference.system => 'Systemstandard',
  LanguagePreference.german => 'Deutsch',
  LanguagePreference.english => 'English',
};

Future<void> _showLanguagePicker(BuildContext context, WidgetRef ref) async {
  final current = ref.read(languageProvider).preference;
  final selected = await showDialog<LanguagePreference>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Sprache'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final preference in LanguagePreference.values)
              RadioListTile<LanguagePreference>(
                value: preference,
                groupValue: current,
                selected: preference == current,
                secondary: const Icon(Icons.language_outlined),
                title: Text(_languageLabel(preference)),
                onChanged: (value) {
                  if (value != null) Navigator.pop(dialog, value);
                },
              ),
          ],
        ),
      ),
    ),
  );
  if (selected == null || !context.mounted) return;
  await ref.read(languageProvider.notifier).select(selected);
}

final _feedbackUri = Uri.parse(
  'https://github.com/Web-Developer-DB/Servergy/issues/new/choose',
);

Future<void> _showFeedbackNotice(BuildContext context) async {
  final continueToGithub = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.privacy_tip_outlined),
      title: const Text('Feedback sicher senden'),
      content: const Text(
        'GitHub wird in deinem Browser geöffnet. Reiche keine Passwörter, privaten Schlüssel, vollständigen IP-Adressen oder MAC-Adressen ein. Ein Diagnoseexport ist bereits redigiert und kann bei Bedarf bewusst angehängt werden.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Abbrechen'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(dialog, true),
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('GitHub öffnen'),
        ),
      ],
    ),
  );
  if (continueToGithub != true) return;
  final opened = await launchUrl(
    _feedbackUri,
    mode: LaunchMode.externalApplication,
  );
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'GitHub konnte nicht geöffnet werden. Prüfe deine Browser-Einstellungen.',
        ),
      ),
    );
  }
}

/// Narrow settings route for the two explicit server-side helper mutations.
class _PoweroffSettingsScreen extends StatelessWidget {
  const _PoweroffSettingsScreen({required this.controller});
  final ServerController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sicheres Herunterfahren')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const _StepInfo(
          icon: Icons.shield_outlined,
          text:
              'Der eingeschränkte Servergy-Helper erlaubt ausschließlich das sichere Herunterfahren. Das sudo-Passwort wird nie gespeichert.',
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => _offerServerPreparation(context, controller),
          icon: const Icon(Icons.admin_panel_settings_outlined),
          label: const Text('Server vorbereiten'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _offerHelperRemoval(context, controller),
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
            side: BorderSide(color: Theme.of(context).colorScheme.error),
          ),
          icon: const Icon(Icons.delete_sweep_outlined),
          label: const Text('Installierten Helper entfernen'),
        ),
      ],
    ),
  );
}

/// Shared card grouping used to keep independent settings visually scannable.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      Card(child: Column(children: children)),
    ],
  );
}

/// About section containing product metadata and bundled, read-only documents.
class _AboutServergySection extends ConsumerWidget {
  const _AboutServergySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metadata = ref.watch(appMetadataProvider);
    final english = Localizations.localeOf(context).languageCode != 'de';
    return _SettingsGroup(
      title: 'Über Servergy',
      children: [
        ListTile(
          leading: const ServergyMark(),
          title: const Text('Servergy'),
          subtitle: Text(
            metadata.when(
              data: (value) =>
                  '${context.tr(value.releaseChannel)} · ${value.versionLabel}',
              loading: () => 'Produktinformationen werden geladen',
              error: (_, _) => 'Produktinformationen nicht verfügbar',
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Text(
            'Wake-on-LAN und sichere SSH-Steuerung für deinen Homeserver.',
          ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('Datenschutz'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _open(
            context,
            DocumentScreen(
              title: 'Datenschutz',
              asset: english ? 'docs/privacy.en.md' : 'docs/privacy.md',
            ),
          ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: const Text('Serveranleitung'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _open(
            context,
            DocumentScreen(
              title: 'Serveranleitung',
              asset: english
                  ? 'docs/server-setup.en.md'
                  : 'docs/server-setup.md',
            ),
          ),
        ),
        metadata.maybeWhen(
          data: (value) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: _localizedSupportText(context, value)),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Versionsinformationen kopiert.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Versionsinformationen kopieren'),
            ),
          ),
          orElse: () => const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// Formats copied support metadata in the UI language without profile details.
String _localizedSupportText(BuildContext context, AppMetadata value) {
  final english = Localizations.localeOf(context).languageCode != 'de';
  return english
      ? '${value.name}\nVersion: ${value.version}\nBuild: ${value.build}\nChannel: ${context.tr(value.releaseChannel)}\nPlatform: ${value.platform}'
      : value.supportText;
}

/// Renders a bundled Markdown-like document selected by the current locale.
/// Documents are application assets, not web content or remote server files.
class DocumentScreen extends StatelessWidget {
  const DocumentScreen({super.key, required this.title, required this.asset});
  final String title;
  final String asset;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: FutureBuilder<String>(
      future: rootBundle.loadString(asset),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('Dieses Dokument konnte nicht geladen werden.'),
            ),
          );
        }
        return SelectionArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                snapshot.requireData,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(height: 1.5),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Five-step setup wizard for the one Servergy connection.
///
/// Draft values remain in controllers until step four successfully verifies
/// SSH and host-key trust. Only then does the core controller persist them.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.initialStep = 0});
  final int initialStep;
  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

/// Owns editable form state, progression locks, and ephemeral discovery
/// selection. It deliberately delegates every persistence and network action
/// to a provider controller.
class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(text: 'Homeserver');
  final _host = TextEditingController();
  final _sshPort = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _mac = TextEditingController();
  final _broadcast = TextEditingController(text: '255.255.255.255');
  final _wolPort = TextEditingController(text: '9');
  final _password = TextEditingController();
  // Reveal the values that a selection just filled in. This prevents long
  // search results from hiding the next required field on small phones.
  final _hostFieldKey = GlobalKey();
  final _macFieldKey = GlobalKey();
  // The focused setup flow keeps one step visible at a time. The controller
  // preserves a stable scroll position while discovery results expand.
  final _stepScrollController = ScrollController();
  var _step = 0;
  // A new setup must be completed in order. Existing profiles unlock every
  // step and are opened from the dedicated settings overview.
  var _furthestUnlockedStep = 0;
  var _mode = AuthenticationMode.keyPreferred;
  var _passwordObscured = true;
  var _configureWake = false;
  var _connectionVerified = false;
  String? _feedback;
  int _run = 0;
  bool _working = false;

  /// Ignore completions from a previous attempt, even if the user has already
  /// retried. A cancelled OS socket may complete after a new form was opened.
  Future<T?> _runSetup<T>(Future<T> Function(ServerController) work) async {
    final controller = ref.read(controllerProvider.notifier);
    if (_working || ref.read(controllerProvider).busy) return null;
    final run = ++_run;
    setState(() {
      _working = true;
      _feedback = null;
    });
    final result = await work(controller);
    if (!mounted || run != _run) return null;
    final next = ref.read(controllerProvider);
    final feedback =
        next.error ??
        ((result == false || result == null) ? next.message : null);
    controller.clearNotice();
    setState(() {
      _working = false;
      _feedback = feedback;
    });
    if (feedback != null && _stepScrollController.hasClients) {
      _stepScrollController.jumpTo(0);
    }
    return result;
  }

  void _cancelSetup() {
    final controller = ref.read(controllerProvider.notifier);
    if (!_working || ref.read(controllerProvider).locked) return;
    _run++;
    controller.cancelOperation();
    controller.clearNotice();
    setState(() {
      _working = false;
      _feedback = 'Prüfung abgebrochen.';
    });
  }

  String? _keyPem;
  String? _selectedCandidateKey;
  DiscoveredServer? _selectedCandidate;
  WakeOnLanCandidate? _wakeCandidate;

  @override
  /// Seeds form fields from an existing profile when editing, never from
  /// stored passwords or private keys (which are intentionally unreadable UI).
  void initState() {
    super.initState();
    final p = ref.read(controllerProvider).profile;
    if (p != null) {
      _furthestUnlockedStep = 4;
      _connectionVerified = true;
      _step = widget.initialStep.clamp(0, 4);
      _name.text = p.name;
      _host.text = p.host;
      _sshPort.text = '${p.sshPort}';
      _user.text = p.username;
      _configureWake = p.canWake;
      if (p.wakeOnLan case final wol?) {
        _mac.text = '${wol.mac}';
        _broadcast.text = wol.broadcast;
        _wolPort.text = '${wol.port}';
      }
      _mode = p.authenticationMode;
    }
  }

  @override
  /// Disposes all local text/scroll resources; secure data stays in its owning
  /// platform store rather than in this widget after it is closed.
  void dispose() {
    _stepScrollController.dispose();
    for (final item in [
      _name,
      _host,
      _sshPort,
      _user,
      _mac,
      _broadcast,
      _wolPort,
      _password,
    ]) {
      item.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(controllerProvider);
    final existing = state.profile != null;
    return PopScope(
      canPop: !_working,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _working && state.busy && !state.locked) _cancelSetup();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            existing ? 'Verbindung bearbeiten' : 'Homeserver einrichten',
          ),
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _form,
            child: Column(
              children: [
                _SetupProgress(step: _step),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _stepScrollController,
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                    child: AbsorbPointer(
                      absorbing: _working,
                      child: _stepContent(),
                    ),
                  ),
                ),
                if (_working) const LinearProgressIndicator(),
                _setupControls(state),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Selects a single page of the linear setup flow; later pages stay locked
  /// until their prerequisites are satisfied by [_continue].
  Widget _stepContent() {
    final (title, description, content) = switch (_step) {
      0 => (
        'Dein Netzwerk',
        'Lege zuerst die sichere Grundlage für die Verbindung.',
        const _StepInfo(
          icon: Icons.home_outlined,
          text:
              'Für die Ersteinrichtung muss dein Homeserver eingeschaltet und im Heimnetz erreichbar sein. Servergy arbeitet im Heimnetz oder über ein vorhandenes VPN. Die automatische Suche prüft nur dein aktuelles lokales Netz; VPN-Ziele trägst du manuell ein.',
        ),
      ),
      1 => (
        'Server finden',
        'Suche im Heimnetz oder trage deine Daten manuell ein.',
        Column(
          children: [
            _field(
              _name,
              'Anzeigename',
              Icons.badge_outlined,
              onChanged: _markConnectionUnverified,
            ),
            _field(
              _sshPort,
              'SSH-Port',
              Icons.settings_ethernet_rounded,
              number: true,
              onChanged: _markConnectionUnverified,
            ),
            _discoveryCard(),
            const SizedBox(height: 12),
            _field(
              _host,
              'Hostname oder IP-Adresse',
              Icons.lan_outlined,
              containerKey: _hostFieldKey,
              onChanged: _markConnectionUnverified,
            ),
            _field(
              _user,
              'SSH-Benutzername',
              Icons.person_outline_rounded,
              onChanged: _markConnectionUnverified,
            ),
          ],
        ),
      ),
      2 => (
        'SSH-Zugang',
        'Wähle, wie Servergy sich sicher anmelden soll.',
        _authStep(),
      ),
      3 => (
        'Verbindung prüfen',
        'Bestätige die Identität deines Servers vor dem Speichern.',
        const _StepInfo(
          icon: Icons.verified_user_outlined,
          text:
              'Prüfe jetzt SSH-Zugang und Serveridentität. Beim ersten Kontakt auf diesem Gerät wird Schlüsseltyp und SHA-256-Fingerprint angezeigt. Vergleiche ihn direkt am Server, bevor du vertraust.',
        ),
      ),
      _ => (
        'Server später starten',
        'Wake-on-LAN ist optional und kann jederzeit geändert werden.',
        _wakeStep(),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          description,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (_feedback case final feedback?) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              feedback,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
        const SizedBox(height: 28),
        content,
      ],
    );
  }

  Widget _setupControls(AppState state) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: state.busy || _working ? null : _continue,
            child: Text(switch (_step) {
              3 when _working =>
                state.locked
                    ? 'Verbindung wird gespeichert …'
                    : 'SSH-Verbindung wird geprüft …',
              3 => 'Verbindung prüfen und speichern',
              4 => 'Einrichtung abschließen',
              _ => 'Weiter',
            }),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _working
                ? (state.locked || !state.busy ? null : _cancelSetup)
                : _step == 0
                ? () => Navigator.pop(context)
                : () => _goToStep(_step - 1),
            child: Text(_working || _step == 0 ? 'Abbrechen' : 'Zurück'),
          ),
        ],
      ),
    ),
  );

  bool _isStepUnlocked(int target) => target <= _furthestUnlockedStep;

  /// Allows backward navigation freely but prevents skipping unverified setup
  /// prerequisites through the progress indicator.
  void _goToStep(int target) {
    if (!_isStepUnlocked(target)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Dieser Schritt wird nach dem vorherigen Schritt freigeschaltet.',
          ),
        ),
      );
      return;
    }
    if (target == _step) return;
    setState(() {
      _feedback = null;
      _step = target;
    });
  }

  void _selectAuthentication(AuthenticationMode? value) {
    if (value == null || value == _mode) return;
    setState(() {
      _mode = value;
      _keyPem = null;
      _password.clear();
      _passwordObscured = true;
      _connectionVerified = false;
    });
  }

  Widget _authStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RadioListTile<AuthenticationMode>(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        value: AuthenticationMode.keyPreferred,
        groupValue: _mode,
        onChanged: _selectAuthentication,
        title: const Text('SSH-Schlüssel (empfohlen)'),
        subtitle: Text(
          _keyPem == null
              ? 'Importiere einen privaten OpenSSH-, RSA- oder EC-Schlüssel.'
              : 'Schlüssel ist für den Import ausgewählt.',
        ),
        secondary: const Icon(Icons.key_outlined),
      ),
      if (_mode == AuthenticationMode.keyPreferred)
        Padding(
          // Keep the button's rounded border clear of the Stepper rail on
          // narrow displays. It also leaves room for focus and touch effects.
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: OutlinedButton.icon(
            onPressed: _importKey,
            icon: const Icon(Icons.file_open_outlined),
            label: Text(
              _keyPem == null
                  ? 'Schlüsseldatei auswählen'
                  : 'Schlüsseldatei ändern',
            ),
          ),
        ),
      RadioListTile<AuthenticationMode>(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        value: AuthenticationMode.passwordOnly,
        groupValue: _mode,
        onChanged: _selectAuthentication,
        title: const Text('Passwort'),
        subtitle: const Text(
          'Das Passwort wird nach dem Speichern sicher auf diesem Gerät hinterlegt.',
        ),
      ),
      if (_mode == AuthenticationMode.passwordOnly)
        _field(
          _password,
          'SSH-Passwort',
          null,
          obscureText: true,
          helperText: context.tr(
            'Leer: vorhandenes gespeichertes Passwort beibehalten.',
          ),
          onChanged: _markConnectionUnverified,
        ),
    ],
  );

  Widget _wakeStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Nach der sicheren SSH-Prüfung kann Servergy den aktiven Debian-Netzwerkadapter erkennen und passende WOL-Werte vorschlagen.',
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _connectionVerified && !ref.watch(controllerProvider).busy
            ? _detectWakeOnLan
            : null,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('WOL automatisch erkennen'),
      ),
      if (!_connectionVerified)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Prüfe und speichere zuerst die SSH-Verbindung im vorherigen Schritt.',
          ),
        ),
      if (_wakeCandidate case final candidate?) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Automatisch erkannt'),
                const SizedBox(height: 6),
                Text(
                  '${context.tr('Netzwerkadapter')}: ${candidate.interfaceName}',
                ),
                Text('${context.tr('MAC-Adresse')}: ${candidate.settings.mac}'),
                Text(
                  '${context.tr('Broadcast')}: ${candidate.settings.broadcast}',
                ),
                Text('${context.tr('UDP-Port')}: ${candidate.settings.port}'),
              ],
            ),
          ),
        ),
      ],
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: _configureWake,
        onChanged: (value) {
          setState(() => _configureWake = value);
          if (value) _scrollTo(_macFieldKey);
        },
        title: const Text('Wake-on-LAN jetzt einrichten'),
        subtitle: const Text(
          'Du kannst Werte prüfen oder manuell ergänzen. Dieser Schritt bleibt optional.',
        ),
      ),
      if (_configureWake) ...[
        _field(
          _mac,
          'MAC-Adresse',
          Icons.memory_rounded,
          containerKey: _macFieldKey,
        ),
        _field(
          _broadcast,
          'Broadcast-Adresse',
          Icons.broadcast_on_home_outlined,
        ),
        _field(
          _wolPort,
          'UDP-Port',
          Icons.send_to_mobile_outlined,
          number: true,
        ),
        const _StepInfo(
          icon: Icons.info_outline_rounded,
          text:
              'Wake-on-LAN startet einen ausgeschalteten Server später wieder. Ein echter Starttest erfolgt erst, nachdem der Server heruntergefahren wurde.',
        ),
      ] else
        const _StepInfo(
          icon: Icons.schedule_outlined,
          text:
              'Kein Problem: Wake-on-LAN kannst du später in den Einstellungen ergänzen.',
        ),
    ],
  );

  /// Renders the optional, ephemeral discovery flow. Results are candidates;
  /// selecting one only copies host and port into the editable draft fields.
  Widget _discoveryCard() {
    final discovery = ref.watch(discoveryProvider);
    final searching = discovery.isSearching;
    if (_selectedCandidate case final candidate?) {
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 6,
          ),
          leading: const Icon(Icons.check_circle_outline_rounded),
          title: const Text('Serveradresse übernommen'),
          subtitle: Text(
            context.usesEnglish
                ? '${candidate.host}:${candidate.port} · Now add the SSH username.'
                : '${candidate.host}:${candidate.port} · Ergänze jetzt den SSH-Benutzernamen.',
          ),
          trailing: TextButton(
            onPressed: () => setState(() {
              _selectedCandidateKey = null;
              _selectedCandidate = null;
            }),
            child: const Text('Ändern'),
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Server im Netzwerk suchen',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Sucht nur mögliche SSH-Server im aktuellen Heimnetz. Ein Treffer ist noch keine Identitätsbestätigung.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: searching
                  ? ref.read(discoveryProvider.notifier).cancel
                  : () {
                      // A fresh scan must not make an old result look like it
                      // was selected in the newly returned result list.
                      setState(() {
                        _selectedCandidateKey = null;
                        _selectedCandidate = null;
                      });
                      try {
                        ref
                            .read(discoveryProvider.notifier)
                            .search(
                              validatePort(_sshPort.text, label: 'SSH-Port'),
                            );
                      } on ServergyError catch (error) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(error.message)));
                      }
                    },
              icon: Icon(
                searching ? Icons.close_rounded : Icons.search_rounded,
              ),
              label: Text(searching ? 'Suche abbrechen' : 'Server suchen'),
            ),
            if (discovery.scope != null) ...[
              const SizedBox(height: 8),
              Text('Geprüfter Bereich: ${discovery.scope!.label}'),
            ],
            if (searching) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (discovery.error != null) ...[
              const SizedBox(height: 12),
              Text(
                discovery.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            for (final candidate in discovery.candidates) ...[
              const Divider(height: 24),
              _discoveredServerCandidate(candidate),
            ],
            if (discovery.status == DiscoveryStatus.completed &&
                discovery.candidates.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Keine SSH-Server gefunden. Gib Hostname oder IP-Adresse manuell ein.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Displays a result without putting an action into ListTile.trailing. A
  /// trailing text was too narrow on real phones and did not look clickable.
  Widget _discoveredServerCandidate(DiscoveredServer candidate) {
    final selected = _selectedCandidateKey == _candidateKey(candidate);
    final summary = [
      if (candidate.serviceName != null) candidate.serviceName!,
      if (candidate.banner.isNotEmpty) candidate.banner,
    ].join('\n');
    return Semantics(
      container: true,
      liveRegion: selected,
      label: selected
          ? context.tr('Serveradresse und SSH-Port wurden übernommen.')
          : context.usesEnglish
          ? 'Found possible SSH server ${candidate.host} on port ${candidate.port}.'
          : 'Gefundener möglicher SSH-Server ${candidate.host} auf Port ${candidate.port}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.dns_outlined),
            title: Text('${candidate.host}:${candidate.port}'),
            subtitle: summary.isEmpty ? null : Text(summary),
            onTap: () => _applyCandidate(candidate),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _applyCandidate(candidate),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            icon: Icon(
              selected
                  ? Icons.check_circle_outline_rounded
                  : Icons.download_rounded,
            ),
            label: Text(
              selected ? 'Übernommen' : 'Übernehmen',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  /// Stable local identity used to keep selection independent of list updates.
  String _candidateKey(DiscoveredServer candidate) =>
      '${candidate.host}:${candidate.port}';

  /// Copies, rather than persists, a discovery candidate into the form.
  void _applyCandidate(DiscoveredServer candidate) {
    setState(() {
      _connectionVerified = false;
      _host.text = candidate.host;
      _sshPort.text = '${candidate.port}';
      _selectedCandidateKey = _candidateKey(candidate);
      _selectedCandidate = candidate;
    });
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            context.usesEnglish
                ? 'Server address and SSH port were applied. Now add the SSH username.'
                : 'Serveradresse und SSH-Port wurden übernommen. Ergänze jetzt den SSH-Benutzernamen.',
          ),
        ),
      );
    _scrollTo(_hostFieldKey);
  }

  /// Builds a form field with consistent accessibility and secret handling.
  /// Validation here only covers requiredness; domain validation runs when the
  /// connection profile is constructed before controller invocation.
  Widget _field(
    TextEditingController controller,
    String label,
    IconData? icon, {
    bool number = false,
    bool obscureText = false,
    String? helperText,
    Key? containerKey,
    ValueChanged<String>? onChanged,
  }) => Padding(
    // The label is part of the same card as its value. This avoids the visual
    // break created by Material's floating labels above filled input fields.
    padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
    child: Semantics(
      container: true,
      label: context.tr(label),
      child: Container(
        key: containerKey ?? ValueKey('field-container-$label'),
        decoration: BoxDecoration(
          color: Theme.of(
            context,
          ).colorScheme.surfaceContainerHighest.withValues(alpha: .52),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(
                        icon,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('field-$label'),
                      controller: controller,
                      keyboardType: number ? TextInputType.number : null,
                      obscureText: obscureText && _passwordObscured,
                      enableSuggestions: !obscureText,
                      autocorrect: !obscureText,
                      textAlignVertical: TextAlignVertical.center,
                      style: Theme.of(context).textTheme.titleMedium,
                      onChanged: onChanged,
                      validator: (v) {
                        final required = switch (label) {
                          'MAC-Adresse' ||
                          'Broadcast-Adresse' ||
                          'UDP-Port' => _configureWake,
                          _ => true,
                        };
                        return required && (v == null || v.trim().isEmpty)
                            ? _requiredFieldLabel(context, label)
                            : null;
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        suffixIcon: obscureText
                            ? _PasswordVisibilityButton(
                                obscured: _passwordObscured,
                                toggleKey: ValueKey(
                                  'password-visibility-$label',
                                ),
                                onPressed: () => setState(
                                  () => _passwordObscured = !_passwordObscured,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
              if (helperText != null) ...[
                const SizedBox(height: 6),
                Text(
                  helperText,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  /// Imports a candidate PEM into draft state. The private key reaches secure
  /// storage only after the later SSH verification succeeds.
  Future<void> _importKey() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted || _mode != AuthenticationMode.keyPreferred || _working)
      return;
    try {
      final pem = utf8.decode(bytes);
      if (!pem.contains('PRIVATE KEY')) throw const FormatException();
      setState(() {
        _keyPem = pem;
        _connectionVerified = false;
      });
    } on FormatException {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Die Datei enthält keinen unterstützten privaten SSH-Schlüssel.',
            ),
          ),
        );
    }
  }

  /// Advances a linear wizard one step, making step four the SSH commit gate.
  Future<void> _continue() async {
    if (_step < 3) {
      if (_step == 2 &&
          _mode == AuthenticationMode.passwordOnly &&
          _password.text.isEmpty &&
          ref.read(controllerProvider).profile?.authenticationMode != _mode) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gib ein SSH-Passwort ein.')),
        );
        return;
      }
      if (_step == 2 &&
          _mode == AuthenticationMode.keyPreferred &&
          _keyPem == null &&
          ref.read(controllerProvider).profile?.authenticationMode != _mode) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Wähle einen privaten SSH-Schlüssel aus.'),
          ),
        );
        return;
      }
      setState(() {
        _step++;
        _furthestUnlockedStep = math.max(_furthestUnlockedStep, _step);
      });
      return;
    }
    if (_step == 3) {
      await _verifyAndSaveSsh();
      return;
    }
    await _finishSetup();
  }

  /// Invalidates prior verification whenever a connection-form value changes.
  void _markConnectionUnverified(String _) {
    if (_connectionVerified) setState(() => _connectionVerified = false);
  }

  /// Converts editable fields into validated public profile data.
  /// Existing WOL data survives only when host and port remain the same,
  /// because host-key and network settings must not follow a new endpoint.
  ServerProfile _connectionProfile() {
    final existing = ref.read(controllerProvider).profile;
    final host = validateHost(_host.text);
    final port = validatePort(_sshPort.text, label: 'SSH-Port');
    final username = _user.text.trim();
    if (username.isEmpty) {
      throw const ServergyError(
        'SSH-Benutzername ist erforderlich.',
        code: 'username_required',
      );
    }
    final keepWake =
        existing != null && existing.host == host && existing.sshPort == port;
    return ServerProfile(
      name: _name.text.trim().isEmpty ? 'Homeserver' : _name.text.trim(),
      host: host,
      sshPort: port,
      username: username,
      wakeOnLan: keepWake ? existing.wakeOnLan : null,
      authenticationMode: _mode,
    );
  }

  /// Encodes the blank-password edit policy without reading a stored secret.
  SecretUpdate _passwordUpdate() => _mode == AuthenticationMode.keyPreferred
      ? const SecretUpdate.delete()
      : _password.text.isEmpty
      ? const SecretUpdate.keep()
      : SecretUpdate.replace(_password.text);

  /// Asks the core controller to test, confirm, and atomically save the draft.
  /// Only a success unlocks WOL setup and the final "finish" action.
  Future<void> _verifyAndSaveSsh() async {
    try {
      final profile = _connectionProfile();
      final saved = await _runSetup(
        (controller) => controller.verifyAndSave(
          profile,
          passwordUpdate: _passwordUpdate(),
          privateKeyPem: _mode == AuthenticationMode.keyPreferred
              ? _keyPem
              : null,
          credentials: (request) => _askCredentials(context, request),
          trust: (fingerprint) => _confirmTrust(context, fingerprint),
        ),
      );
      if (saved == true && mounted) {
        setState(() {
          _connectionVerified = true;
          _keyPem = null;
          _password.clear();
          _passwordObscured = true;
          _configureWake = profile.canWake;
          if (profile.wakeOnLan case final wake?) {
            _mac.text = '${wake.mac}';
            _broadcast.text = wake.broadcast;
            _wolPort.text = '${wake.port}';
          }
          _step = 4;
          _furthestUnlockedStep = 4;
        });
      }
    } on ServergyError catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Requests a WOL proposal through the already verified SSH connection; the
  /// user still sees and can edit the proposed values before saving.
  Future<void> _detectWakeOnLan() async {
    final candidate = await _runSetup(
      (controller) => controller.detectWakeOnLan(
        (request) => _askCredentials(context, request),
        (fingerprint) => _confirmTrust(context, fingerprint),
      ),
    );
    if (candidate == null || !mounted) return;
    setState(() {
      _wakeCandidate = candidate;
      _configureWake = true;
      _mac.text = '${candidate.settings.mac}';
      _broadcast.text = candidate.settings.broadcast;
      _wolPort.text = '${candidate.settings.port}';
    });
    _scrollTo(_macFieldKey);
  }

  /// Scrolls after layout so dynamically inserted discovery/results fields have
  /// a real render position; no hard-coded page offsets are relied on.
  void _scrollTo(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext?.findRenderObject();
      if (target is! RenderBox ||
          !mounted ||
          !_stepScrollController.hasClients) {
        return;
      }
      final position = _stepScrollController.position;
      // The focused page may grow when discovery results arrive. The rendered
      // on-screen position remains reliable while that happens.
      final targetOffset =
          position.pixels +
          target.localToGlobal(Offset.zero).dy -
          kToolbarHeight -
          24;
      final offset = targetOffset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      position.animateTo(
        offset,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Final commit for optional WOL data. It refuses to save a form that has not
  /// passed the SSH verification gate, even if a caller reaches this method.
  Future<void> _finishSetup() async {
    if (!_connectionVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Prüfe und speichere zuerst die SSH-Verbindung.'),
        ),
      );
      return;
    }
    WakeOnLanSettings? settings;
    try {
      if (_configureWake) {
        settings = WakeOnLanSettings(
          mac: MacAddress.parse(_mac.text),
          broadcast: validateBroadcast(_broadcast.text),
          port: validatePort(_wolPort.text, label: 'UDP-Port'),
        );
      }
    } on ServergyError catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    final saved = await _runSetup(
      (controller) => controller.saveWakeOnLanSettings(settings),
    );
    if (saved == true && mounted) Navigator.pop(context);
  }
}

/// Read-only progress indicator; tappable navigation is implemented by the
/// wizard controls so it cannot bypass prerequisite checks.
class _SetupProgress extends StatelessWidget {
  const _SetupProgress({required this.step});
  final int step;

  static const _labels = ['Netzwerk', 'Server', 'Zugang', 'Prüfung', 'Starten'];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.usesEnglish
              ? 'Step ${step + 1} of ${_labels.length}'
              : 'Schritt ${step + 1} von ${_labels.length}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Row(
          children: List.generate(
            _labels.length,
            (index) => Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: index == _labels.length - 1 ? 0 : 5,
                ),
                child: Container(
                  height: 5,
                  decoration: BoxDecoration(
                    color: index <= step
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _labels[step],
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

/// Localizes the generic required-field error without duplicating each label.
String _requiredFieldLabel(BuildContext context, String label) =>
    context.usesEnglish
    ? '${context.tr(label)} is required.'
    : '$label ist erforderlich.';

/// Explicit local-data deletion confirmation. Remote server configuration is
/// never touched by this action.
Future<bool> _confirmConnectionDeletion(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Verbindung löschen?'),
        content: const Text(
          'Das Serverprofil, das gespeicherte SSH-Passwort oder der importierte Schlüssel sowie der bestätigte SSH-Fingerprint werden von diesem Gerät gelöscht. Dieser Schritt kann nicht rückgängig gemacht werden. Das redigierte Diagnoseprotokoll bleibt erhalten.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Theme.of(dialog).colorScheme.onError,
            ),
            child: const Text('Löschen'),
          ),
        ],
      ),
    ) ??
    false;

/// Compact explanatory row used where a security or setup decision needs
/// context but not another interactive control.
class _StepInfo extends StatelessWidget {
  const _StepInfo({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, color: Theme.of(context).colorScheme.secondary),
      const SizedBox(width: 12),
      Expanded(child: Text(text)),
    ],
  );
}

/// Read-only view of the controller's privacy-safe event history.
/// Export uses the same [DiagnosticEvent.toExportLine] representation and does
/// not enrich it with profile, credential, MAC, or discovery information.
class EventsScreen extends ConsumerWidget {
  const EventsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(controllerProvider).diagnostics.reversed.toList();
    final report = events.map((e) => e.toExportLine()).join('\n');
    final latest = events.isEmpty ? null : events.first;
    return Scaffold(
      appBar: AppBar(title: const Text('Ereignisse')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          const _SectionHeading(
            title: 'Aktivität',
            subtitle: 'Lokale Ereignisse ohne sensible Verbindungsdaten.',
          ),
          const SizedBox(height: 20),
          _EventSummary(event: latest, total: events.length),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: events.isEmpty ? null : () => _export(context, report),
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('Redigierte Diagnose exportieren'),
          ),
          const SizedBox(height: 28),
          if (events.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Noch keine Ereignisse vorhanden. Aktionen und Prüfungen erscheinen hier automatisch.',
                ),
              ),
            ),
          for (final entry in events.indexed) ...[
            if (entry.$1 == 0 ||
                !_isSameDay(events[entry.$1 - 1].at, entry.$2.at))
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 4),
                child: Text(
                  _formatDay(context, entry.$2.at),
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            _EventRow(event: entry.$2),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  /// Invokes the platform save picker only after the report was generated from
  /// already-redacted fields.
  Future<void> _export(BuildContext context, String report) async {
    final path = await FilePicker.saveFile(
      fileName: 'servergy-diagnose.txt',
      bytes: utf8.encode('$report\n'),
    );
    if (context.mounted && path != null)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Diagnose exportiert.')));
  }
}

/// At-a-glance summary of the newest diagnostic without exposing raw errors.
class _EventSummary extends StatelessWidget {
  const _EventSummary({required this.event, required this.total});
  final DiagnosticEvent? event;
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = event;
    final success = current?.success ?? true;
    final color = success ? scheme.primary : scheme.error;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: .25)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .13),
              shape: BoxShape.circle,
            ),
            child: Icon(
              success ? Icons.check_rounded : Icons.priority_high_rounded,
              color: color,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current == null
                      ? 'Noch keine Aktivität'
                      : success
                      ? 'Letzte Aktion erfolgreich'
                      : 'Letzte Aktion braucht Aufmerksamkeit',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  current == null
                      ? 'Starte eine Prüfung oder richte deinen Server ein.'
                      : '${_eventActionLabel(context, current.action)} · ${_formatMoment(context, current.at)} · ${_eventCount(context, total)}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Navigable, intentionally terse presentation of one diagnostic event.
class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});
  final DiagnosticEvent event;

  @override
  Widget build(BuildContext context) {
    final color = event.success
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.error;
    return Card(
      child: ListTile(
        leading: Icon(
          event.success
              ? Icons.check_circle_outline_rounded
              : Icons.error_outline_rounded,
          color: color,
        ),
        title: Text(_eventActionLabel(context, event.action)),
        subtitle: Text(
          '${context.tr(event.success ? 'Erfolgreich' : 'Nicht erfolgreich')} · ${_formatMoment(context, event.at)}',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _open(context, EventDetailScreen(event: event)),
      ),
    );
  }
}

/// Displays the complete safe fields of one diagnostic event for support.
class EventDetailScreen extends StatelessWidget {
  const EventDetailScreen({super.key, required this.event});
  final DiagnosticEvent event;

  @override
  Widget build(BuildContext context) {
    final success = event.success;
    final color = success
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Ereignisdetails')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Icon(
            success ? Icons.check_circle_rounded : Icons.error_rounded,
            color: color,
            size: 48,
          ),
          const SizedBox(height: 16),
          Text(
            _eventActionLabel(context, event.action),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            success
                ? 'Die Aktion wurde erfolgreich abgeschlossen.'
                : 'Die Aktion konnte nicht abgeschlossen werden.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 28),
          _DetailRow(
            label: 'Zeitpunkt',
            value: _formatFullMoment(context, event.at),
          ),
          _DetailRow(
            label: 'Dauer',
            value: '${event.duration.inMilliseconds} ms',
          ),
          _DetailRow(
            label: 'Ergebnis',
            value: context.tr(success ? 'Erfolgreich' : 'Nicht erfolgreich'),
          ),
          _DetailRow(label: 'Technische Kennung', value: event.code),
        ],
      ),
    );
  }
}

/// Label/value row with selectable values for safe copying.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        SelectableText(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}

/// Calendar comparison used for event grouping and friendly relative labels.
bool _isSameDay(DateTime? a, DateTime b) =>
    a != null && a.year == b.year && a.month == b.month && a.day == b.day;

/// Formats a diagnostic date using localized today/yesterday shortcuts.
String _formatDay(BuildContext context, DateTime date) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final now = DateTime.now();
  if (_isSameDay(now, date)) return context.tr('Heute');
  final yesterday = now.subtract(const Duration(days: 1));
  if (_isSameDay(yesterday, date)) return context.tr('Gestern');
  return DateFormat.yMMMd(locale).format(date);
}

String _formatFullMoment(BuildContext context, DateTime time) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return '${_formatDay(context, time)}, ${DateFormat.Hms(locale).format(time)}';
}

String _eventCount(BuildContext context, int value) =>
    Localizations.localeOf(context).languageCode == 'de'
    ? '$value Einträge'
    : '$value ${value == 1 ? 'entry' : 'entries'}';

/// Single localization map for the fixed diagnostic-action vocabulary.
String _eventActionLabel(BuildContext context, DiagnosticAction action) =>
    context.tr(switch (action) {
      DiagnosticAction.load => 'App-Status geladen',
      DiagnosticAction.refresh => 'Serverstatus geprüft',
      DiagnosticAction.wake => 'Startsignal gesendet',
      DiagnosticAction.sshTest => 'SSH-Verbindung geprüft',
      DiagnosticAction.shutdown => 'Herunterfahren angefordert',
      DiagnosticAction.provisioning => 'Server vorbereitet',
      DiagnosticAction.helperRemoval => 'Servergy-Helper entfernt',
      DiagnosticAction.configuration => 'Einstellungen gespeichert',
      DiagnosticAction.discovery => 'Server im Netzwerk gesucht',
    });

/// Lightweight vector-like in-app brand mark, independent of asset loading.
class ServergyMark extends StatelessWidget {
  const ServergyMark({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: const _ServergyMarkPainter()),
    ),
  );
}

/// The in-app mark mirrors the launcher asset without requiring an SVG
/// renderer at runtime. It stays crisp at compact app-bar and settings sizes.
class _ServergyMarkPainter extends CustomPainter {
  const _ServergyMarkPainter();

  @override
  /// Draws the mark from normalized 34px geometry, scaling each primitive so
  /// it remains sharp in compact app bars and larger settings presentations.
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 34;
    final background = Paint()..color = const Color(0xff092a3d);
    final surface = Paint()..color = const Color(0xffd8d8d5);
    final green = Paint()..color = const Color(0xff00f07a);
    final cyan = Paint()..color = const Color(0xff06bdf4);
    final navy = Paint()..color = const Color(0xff06293b);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(9 * scale)),
      background,
    );

    final flow = Paint()
      ..color = const Color(0xff00f07a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6 * scale
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(4.1 * scale, 4.3 * scale, 24.2 * scale, 24.2 * scale),
      .78,
      math.pi * 1.43,
      false,
      flow,
    );
    final upArrow = Path()
      ..moveTo(22.5 * scale, 5.6 * scale)
      ..lineTo(27.1 * scale, 10.2 * scale)
      ..quadraticBezierTo(
        27.6 * scale,
        10.8 * scale,
        26.7 * scale,
        10.8 * scale,
      )
      ..lineTo(25.5 * scale, 10.8 * scale)
      ..lineTo(25.5 * scale, 15.4 * scale)
      ..quadraticBezierTo(
        25.5 * scale,
        16.4 * scale,
        24.5 * scale,
        16.4 * scale,
      )
      ..lineTo(23.2 * scale, 16.4 * scale)
      ..quadraticBezierTo(
        22.3 * scale,
        16.4 * scale,
        22.3 * scale,
        15.4 * scale,
      )
      ..lineTo(22.3 * scale, 10.8 * scale)
      ..lineTo(21.2 * scale, 10.8 * scale)
      ..quadraticBezierTo(20.4 * scale, 10.8 * scale, 21 * scale, 10.2 * scale)
      ..close();
    canvas.drawPath(upArrow, green);

    for (final top in [12.1, 16.1, 20.1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10.1 * scale, top * scale, 11.6 * scale, 2.8 * scale),
          Radius.circular(.7 * scale),
        ),
        surface,
      );
      canvas.drawCircle(
        Offset(12.2 * scale, (top + 1.4) * scale),
        1.1 * scale,
        navy,
      );
      canvas.drawCircle(
        Offset(12.2 * scale, (top + 1.4) * scale),
        .72 * scale,
        green,
      );
    }

    final downArrow = Path()
      ..moveTo(24.1 * scale, 18.8 * scale)
      ..lineTo(28.1 * scale, 18.8 * scale)
      ..lineTo(27.3 * scale, 23.2 * scale)
      ..lineTo(29.7 * scale, 23.2 * scale)
      ..quadraticBezierTo(
        30.4 * scale,
        23.2 * scale,
        29.9 * scale,
        23.9 * scale,
      )
      ..lineTo(26.4 * scale, 27.5 * scale)
      ..quadraticBezierTo(25.9 * scale, 28 * scale, 25.4 * scale, 27.5 * scale)
      ..lineTo(21.9 * scale, 23.9 * scale)
      ..quadraticBezierTo(
        21.4 * scale,
        23.2 * scale,
        22.2 * scale,
        23.2 * scale,
      )
      ..lineTo(24.4 * scale, 23.2 * scale)
      ..close();
    canvas.drawPath(downArrow, cyan);
  }

  @override
  bool shouldRepaint(covariant _ServergyMarkPainter oldDelegate) => false;
}
