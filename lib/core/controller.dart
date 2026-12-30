// ignore_for_file: curly_braces_in_flow_control_structures, prefer_initializing_formals

import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'services.dart';

// Controllers translate explicit UI intent into gateway calls and immutable
// state transitions. They contain timing, cancellation, and error mapping;
// widgets render state but do not perform I/O themselves.

/// Riverpod entry point for the single configured server and power actions.
final controllerProvider = NotifierProvider<ServerController, AppState>(
  ServerController.new,
);

/// Independent entry point for setup discovery so scanning never makes the
/// dashboard's start/shutdown controls appear busy.
final discoveryProvider = NotifierProvider<DiscoveryController, DiscoveryState>(
  DiscoveryController.new,
);

/// Lifecycle for one foreground discovery run.
enum DiscoveryStatus {
  idle,
  preparing,
  searching,
  completed,
  cancelled,
  failed,
}

/// Immutable discovery progress and ephemeral candidate list.
class DiscoveryState {
  const DiscoveryState({
    this.status = DiscoveryStatus.idle,
    this.scope,
    this.candidates = const [],
    this.error,
  });

  final DiscoveryStatus status;
  final NetworkScope? scope;
  final List<DiscoveredServer> candidates;
  final String? error;

  bool get isSearching =>
      status == DiscoveryStatus.preparing ||
      status == DiscoveryStatus.searching;
}

/// Owns a short-lived, user-triggered discovery run. It intentionally has its
/// own state so searching never locks the power-control buttons on the home UI.
class DiscoveryController extends Notifier<DiscoveryState> {
  DiscoveryController({DiscoveryGateway? discovery})
    : _discovery = discovery ?? DiscoveryService();

  final DiscoveryGateway _discovery;
  final LocalNetworkAccess _localAccess = LocalNetworkAccess();
  var _run = 0;

  @override
  DiscoveryState build() => const DiscoveryState();

  /// Resolves network scope, then forwards streaming candidates into state.
  ///
  /// `_run` is a cancellation generation: a delayed result from a cancelled
  /// scan cannot overwrite the current state or revive its progress UI.
  Future<void> search(int port) async {
    if (state.isSearching) return;
    final token = ++_run;
    state = const DiscoveryState(status: DiscoveryStatus.preparing);
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk wurde nicht erteilt. Du kannst den Server weiterhin manuell eintragen.',
          code: 'local_network_permission_denied',
        );
      }
      final scope = await _discovery.currentScope();
      if (!_active(token)) return;
      state = DiscoveryState(status: DiscoveryStatus.searching, scope: scope);
      final candidates = <String, DiscoveredServer>{};
      await for (final candidate in _discovery.discover(
        scope,
        port: port,
        isCancelled: () => !_active(token),
      )) {
        if (!_active(token)) return;
        final key = '${candidate.host}:${candidate.port}';
        candidates[key] = candidate;
        state = DiscoveryState(
          status: DiscoveryStatus.searching,
          scope: scope,
          candidates: candidates.values.toList(growable: false),
        );
      }
      if (_active(token)) {
        state = DiscoveryState(
          status: DiscoveryStatus.completed,
          scope: scope,
          candidates: candidates.values.toList(growable: false),
        );
      }
    } on ServergyError catch (error) {
      if (_active(token)) {
        state = DiscoveryState(
          status: DiscoveryStatus.failed,
          error: error.message,
        );
      }
    } catch (_) {
      if (_active(token)) {
        state = const DiscoveryState(
          status: DiscoveryStatus.failed,
          error:
              'Die Serversuche konnte nicht gestartet werden. Gib die Adresse manuell ein.',
        );
      }
    }
  }

  /// Invalidates the active scan but retains already found candidates for the
  /// user to choose from.
  void cancel() {
    if (!state.isSearching) return;
    _run++;
    state = DiscoveryState(
      status: DiscoveryStatus.cancelled,
      scope: state.scope,
      candidates: state.candidates,
    );
  }

  bool _active(int token) => ref.mounted && token == _run;
}

/// Complete, immutable UI state for the configured-server controller.
///
/// Notice/error strings are transient; diagnostics are the durable redacted
/// history. `busy` serializes destructive or long-running operations.
class AppState {
  const AppState({
    this.profile,
    this.status = ServerStatus.unknown,
    this.message,
    this.error,
    this.errorCode,
    this.busy = false,
    this.locked = false,
    this.dispatched = false,
    this.diagnostics = const [],
  });

  final ServerProfile? profile;
  final ServerStatus status;
  final String? message;
  final String? error;

  /// A redacted, stable code lets the UI offer a safe remediation without
  /// parsing German error text or exposing remote stderr.
  final String? errorCode;
  final bool busy;

  /// Storage commits cannot be interrupted. After dispatch, only monitoring
  /// can be stopped, not an already submitted power request.
  final bool locked;
  final bool dispatched;
  final List<DiagnosticEvent> diagnostics;

  AppState copyWith({
    ServerProfile? profile,
    ServerStatus? status,
    String? message,
    String? error,
    String? errorCode,
    bool? busy,
    bool? locked,
    bool? dispatched,
    List<DiagnosticEvent>? diagnostics,
    bool clearMessage = false,
    bool clearError = false,
    bool clearErrorCode = false,
  }) => AppState(
    profile: profile ?? this.profile,
    status: status ?? this.status,
    message: clearMessage ? null : message ?? this.message,
    error: clearError ? null : error ?? this.error,
    errorCode: clearErrorCode ? null : errorCode ?? this.errorCode,
    busy: busy ?? this.busy,
    locked: locked ?? this.locked,
    dispatched: dispatched ?? this.dispatched,
    diagnostics: diagnostics ?? this.diagnostics,
  );
}

/// UI callback used only when an operation needs a password or key passphrase.
/// It returns short-lived [SshCredentials], never writes to storage itself.
typedef CredentialPrompter =
    Future<SshCredentials?> Function(CredentialRequest request);

/// UI callback for an explicit first-contact SSH identity decision.
typedef HostKeyPrompter = Future<bool> Function(String fingerprint);

/// UI callback for the one-operation administrator password during setup.
typedef SudoPasswordPrompter = Future<String?> Function();

/// The two secret prompts that an SSH workflow may request.
enum CredentialRequest { password, keyPassphrase }

/// Coordinates user-triggered server actions and makes all blocking I/O
/// replaceable in tests.
///
/// Important invariant: each long-running action receives an incrementing
/// `_operation` token. Every completion checks that token before changing
/// state, so cancelling or starting a later action cannot be undone by an old
/// socket response or polling timer.
class ServerController extends Notifier<AppState> {
  ServerController({
    ProfileStore? store,
    NetworkGateway? network,
    NetworkScopeGateway? networkScope,
    SshGateway? ssh,
    ServerProvisioningGateway? provisioning,
  }) : _store = store ?? SettingsStore(),
       _network = network ?? NetworkService(),
       _networkScope = networkScope ?? DiscoveryService(),
       _ssh = ssh,
       _provisioning = provisioning;

  final ProfileStore _store;
  final NetworkGateway _network;
  final NetworkScopeGateway _networkScope;
  final LocalNetworkAccess _localAccess = LocalNetworkAccess();
  SshGateway? _ssh;
  ServerProvisioningGateway? _provisioning;
  var _operation = 0;
  var _stableStatus = ServerStatus.unknown;
  void Function()? _stopPolling;
  Future<void> _logQueue = Future.value();

  int _begin(ServerStatus status, {bool locked = false}) {
    final token = ++_operation;
    _stableStatus = switch (state.status) {
      ServerStatus.online || ServerStatus.offline => state.status,
      _ => ServerStatus.unknown,
    };
    state = state.copyWith(
      busy: true,
      locked: locked,
      dispatched: false,
      status: status,
      clearError: true,
      clearMessage: true,
      clearErrorCode: true,
    );
    return token;
  }

  SshGateway get _sshService => _ssh ??= SshService(_store);
  ServerProvisioningGateway get _provisioningService =>
      _provisioning ??= _sshService is ServerProvisioningGateway
      ? _sshService as ServerProvisioningGateway
      : SshService(_store);

  /// Exposes only the redacted code needed by the UI to offer a safe recovery
  /// action; widgets must not inspect notifier state directly.
  String? get lastErrorCode => state.errorCode;

  /// The currently pending, user-safe message. A route that initiated an
  /// action can display it itself instead of letting an inactive background
  /// route attempt to show a Snackbar during a dialog transition.
  String? get lastNotice => state.error ?? state.message;

  @override
  /// Starts asynchronous state restoration after Riverpod has an initial state.
  /// `unawaited` is intentional: Notifier.build must return synchronously.
  AppState build() {
    ref.onDispose(() => _stopPolling?.call());
    unawaited(_load());
    return const AppState(busy: true, locked: true);
  }

  Future<void> _load() async {
    final token = _operation;
    final watch = Stopwatch()..start();
    ServerProfile? profile;
    try {
      profile = await _store.loadProfile();
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die gespeicherte Verbindung konnte nicht geladen werden.',
            code: 'profile_restore_failed',
          ),
          DiagnosticAction.load,
          watch.elapsed,
        );
      }
      return;
    }
    if (!_active(token)) return;
    state = AppState(profile: profile);
    await _record(DiagnosticAction.load, true, 'ok', watch.elapsed);
    if (_active(token) && profile != null) await refresh();
  }

  /// Deletes local public and secret connection data after UI confirmation.
  /// Diagnostics survive by design because their schema is redacted.
  Future<bool> deleteConnection() async {
    if (state.profile == null || state.busy) return false;
    final watch = Stopwatch()..start();
    _begin(ServerStatus.unknown, locked: true);
    try {
      await _store.deleteConnection();
      if (!ref.mounted) return false;
      // Construct a fresh state instead of copyWith: a nullable profile value
      // in copyWith means "keep the old one" and must not resurrect it here.
      state = AppState(
        status: ServerStatus.unknown,
        message: 'Die Verbindung wurde von diesem Gerät gelöscht.',
        diagnostics: state.diagnostics,
      );
      await _record(
        DiagnosticAction.configuration,
        true,
        'connection_deleted',
        watch.elapsed,
      );
      return true;
    } catch (_) {
      if (ref.mounted) {
        _fail(
          const ServergyError(
            'Die Verbindung konnte nicht vollständig gelöscht werden. Versuche es erneut.',
            code: 'connection_delete_failed',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return false;
    }
  }

  /// Reads the MAC address only after the profile, credentials, and host key
  /// have already passed the normal SSH verification flow.
  Future<WakeOnLanCandidate?> detectWakeOnLan(
    CredentialPrompter credentials,
    HostKeyPrompter trust,
  ) async {
    final profile = state.profile;
    if (profile == null || state.busy) return null;
    final watch = Stopwatch()..start();
    final token = _begin(ServerStatus.checking);
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Wake-on-LAN kann weiterhin manuell eingerichtet werden.',
          code: 'local_network_permission_denied',
        );
      }
      if (!_active(token)) return null;
      final auth = await _readCredentials(profile, credentials, token);
      if (auth == null || !_active(token)) {
        if (_active(token))
          _complete(token, _stableStatus, 'WOL-Erkennung abgebrochen.');
        return null;
      }
      final scope = await _networkScope.currentScope();
      if (!_active(token)) return null;
      final candidate = await _sshService.inspectWakeOnLan(
        profile,
        auth,
        broadcast: scope.broadcast,
        isCancelled: () => !_active(token),
        onUnknownHostKey: trust,
      );
      if (!_active(token)) return null;
      _complete(
        token,
        ServerStatus.online,
        'Wake-on-LAN-Daten wurden erkannt. Prüfe sie vor dem Speichern.',
      );
      await _record(
        DiagnosticAction.configuration,
        true,
        'wol_detected',
        watch.elapsed,
      );
      return candidate;
    } on ServergyError catch (error) {
      if (_active(token))
        _fail(error, DiagnosticAction.configuration, watch.elapsed);
      return null;
    } on SSHAuthFailError {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Anmeldung wurde abgelehnt. Prüfe Schlüssel oder Passwort.',
            code: 'auth_denied',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return null;
    } on SocketException {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Der Server ist über SSH nicht erreichbar. Wake-on-LAN kann manuell eingerichtet werden.',
            code: 'ssh_unreachable',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return null;
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die Wake-on-LAN-Daten konnten nicht erkannt werden. Richte sie manuell ein.',
            code: 'wol_detection_failed',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return null;
    }
  }

  /// Replaces or removes only WOL configuration while retaining SSH secrets and
  /// host-key trust for the same endpoint.
  Future<bool> saveWakeOnLanSettings(WakeOnLanSettings? settings) async {
    final profile = state.profile;
    if (profile == null || state.busy) return false;
    final watch = Stopwatch()..start();
    final updated = ServerProfile(
      name: profile.name,
      host: profile.host,
      sshPort: profile.sshPort,
      username: profile.username,
      authenticationMode: profile.authenticationMode,
      wakeOnLan: settings,
    );
    try {
      _begin(switch (state.status) {
        ServerStatus.online || ServerStatus.offline => state.status,
        _ => ServerStatus.unknown,
      }, locked: true);
      await _store.saveWakeSettings(updated);
      if (!ref.mounted) return false;
      state = state.copyWith(
        profile: updated,
        busy: false,
        locked: false,
        message: settings == null
            ? 'Wake-on-LAN wurde nicht eingerichtet.'
            : 'Wake-on-LAN-Einstellungen gespeichert.',
        clearError: true,
      );
      await _record(
        DiagnosticAction.configuration,
        true,
        settings == null ? 'wol_skipped' : 'wol_saved',
        watch.elapsed,
      );
      return true;
    } catch (_) {
      if (ref.mounted) {
        _fail(
          const ServergyError(
            'Die Verbindung konnte nicht gespeichert werden.',
            code: 'profile_save_failed',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return false;
    }
  }

  /// Tests a draft before its credentials are committed to secure storage.
  ///
  /// This prevents a mistyped first password from becoming the saved state. The
  /// host-key callback remains user-controlled, so a discovered IP can never
  /// silently become a trusted server.
  Future<bool> verifyAndSave(
    ServerProfile profile, {
    required SecretUpdate passwordUpdate,
    required String? privateKeyPem,
    required CredentialPrompter credentials,
    required HostKeyPrompter trust,
  }) async {
    if (state.busy) return false;
    final watch = Stopwatch()..start();
    final token = _begin(ServerStatus.checking);
    try {
      final auth = await _draftCredentials(
        profile,
        passwordUpdate: passwordUpdate,
        privateKeyPem: privateKeyPem,
        prompt: credentials,
        token: token,
      );
      if (auth == null || !_active(token)) {
        if (_active(token))
          _complete(token, ServerStatus.unknown, 'Prüfung abgebrochen.');
        return false;
      }
      final verifiedKey = await _sshService.test(
        profile,
        auth,
        onUnknownHostKey: trust,
        isCancelled: () => !_active(token),
        draft: true,
      );
      if (!_active(token)) return false;
      // The exact credential used for this login is the only one committed.
      // Keep the passphrase in memory and lock cancellation during publication.
      state = state.copyWith(locked: true);
      try {
        await _store.commitConnection(
          profile,
          auth.password ?? auth.privateKeyPem!,
          verifiedKey,
        );
      } on ServergyError {
        rethrow;
      } catch (_) {
        throw const ServergyError(
          'Die Verbindung konnte nicht gespeichert werden.',
          code: 'profile_save_failed',
        );
      }
      if (!_active(token)) return false;
      // Make the freshly verified draft immediately visible on the dashboard.
      state = state.copyWith(profile: profile);
      _complete(
        token,
        ServerStatus.online,
        'SSH-Verbindung geprüft und Einstellungen sicher gespeichert.',
      );
      await _record(
        DiagnosticAction.configuration,
        true,
        'verified',
        watch.elapsed,
      );
      return true;
    } on ServergyError catch (error) {
      if (_active(token))
        _fail(error, DiagnosticAction.configuration, watch.elapsed);
      return false;
    } on SSHAuthFailError {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Anmeldung wurde abgelehnt. Prüfe Benutzername und Passwort oder Schlüssel.',
            code: 'auth_denied',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return false;
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Verbindung konnte nicht geprüft werden. Prüfe Heimnetz, VPN und Serveradresse.',
            code: 'setup_ssh_failed',
          ),
          DiagnosticAction.configuration,
          watch.elapsed,
        );
      }
      return false;
    }
  }

  /// Passive requests never cancel a busy action. Starting any newer operation
  /// (including another refresh) invalidates all outstanding probe results.
  Future<void> refresh() async {
    final profile = state.profile;
    if (profile == null || state.busy) return;
    final token = ++_operation;
    final watch = Stopwatch()..start();
    state = state.copyWith(
      status: ServerStatus.checking,
      clearError: true,
      clearErrorCode: true,
      clearMessage: true,
    );
    try {
      final allowed = await _localAccess.ensureAllowed();
      if (!_active(token)) return;
      if (!allowed) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Erlaube sie in Android und aktualisiere danach erneut.',
          code: 'local_network_permission_denied',
        );
      }
      final online = await _network.isReachable(profile);
      if (!_active(token)) return;
      state = state.copyWith(
        status: online ? ServerStatus.online : ServerStatus.offline,
      );
      await _record(
        DiagnosticAction.refresh,
        true,
        online ? 'online' : 'offline',
        watch.elapsed,
      );
    } catch (error) {
      if (!_active(token)) return;
      _stableStatus = ServerStatus.unknown;
      _fail(
        error is ServergyError
            ? error
            : const ServergyError(
                'Der Serverstatus konnte nicht geprüft werden.',
                code: 'refresh_failed',
              ),
        DiagnosticAction.refresh,
        watch.elapsed,
      );
    }
  }

  void cancelOperation() {
    if (!state.busy || state.locked) return;
    _operation++;
    _stopPolling?.call();
    state = state.copyWith(
      busy: false,
      status: ServerStatus.unknown,
      message: state.dispatched
          ? 'Statusprüfung beendet. Die Serveraktion kann weiterhin ausgeführt werden.'
          : 'Aktion abgebrochen. Aktualisiere den Status bei Bedarf.',
      dispatched: false,
      clearError: true,
      clearErrorCode: true,
    );
  }

  /// A single deadline covers both the pauses and the asynchronous TCP probes.
  /// Stopping the timer chain also ignores a probe already in flight.
  Future<bool> _poll(ServerProfile profile, int token, {required bool online}) {
    final result = Completer<bool>();
    final limit = online ? PowerTiming.wake : PowerTiming.shutdown;
    final elapsed = Stopwatch()..start();
    Timer? pause;
    late final Timer deadline;
    void finish([bool reached = false]) {
      if (result.isCompleted) return;
      pause?.cancel();
      deadline.cancel();
      _stopPolling = null;
      result.complete(reached);
    }

    void schedule() {
      pause = Timer(PowerTiming.interval, () async {
        if (!_active(token)) return finish();
        try {
          final left = limit - elapsed.elapsed;
          if (left <= Duration.zero) return finish();
          final reachable = await _network.isReachable(
            profile,
            timeout: left < PowerTiming.probe ? left : PowerTiming.probe,
          );
          if (elapsed.elapsed >= limit) return finish();
          if (result.isCompleted || !_active(token)) return;
          if (reachable == online) {
            finish(true);
          } else {
            schedule();
          }
        } catch (error, stack) {
          if (result.isCompleted) return;
          deadline.cancel();
          _stopPolling = null;
          result.completeError(error, stack);
        }
      });
    }

    deadline = Timer(limit, finish);
    _stopPolling = finish;
    schedule();
    return result.future;
  }

  /// Sends WOL only when SSH is offline, then visibly polls up to 90 seconds.
  /// The server might boot more slowly; the user can cancel and retry rather
  /// than the app continuing a hidden background operation.
  Future<void> wake() async {
    final profile = state.profile;
    if (profile == null || state.busy) return;
    final watch = Stopwatch()..start();
    final token = _begin(ServerStatus.waking);
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Erlaube sie in Android und versuche den Start erneut.',
          code: 'local_network_permission_denied',
        );
      }
      if (!_active(token)) return;
      final online = await _network.isReachable(profile);
      if (!_active(token)) return;
      if (online) {
        _complete(token, ServerStatus.online, 'Der Server läuft bereits.');
        await _record(
          DiagnosticAction.wake,
          true,
          'already_online',
          watch.elapsed,
        );
        return;
      }
      await _network.wake(
        profile,
        isCancelled: () => !_active(token),
        onSent: () {
          if (_active(token)) state = state.copyWith(dispatched: true);
        },
      );
      if (!_active(token)) return;
      state = state.copyWith(
        message: 'Startsignal gesendet – warte auf den Server …',
      );
      final started = await _poll(profile, token, online: true);
      if (!_active(token)) return;
      if (started) {
        _complete(token, ServerStatus.online, 'Server ist erreichbar.');
        await _record(DiagnosticAction.wake, true, 'online', watch.elapsed);
        return;
      }
      throw const ServergyError(
        'Startsignal gesendet, aber der Server ist nach 90 Sekunden nicht erreichbar. Prüfe Broadcast-Adresse und WOL.',
        code: 'wake_timeout',
      );
    } on ServergyError catch (error) {
      if (_active(token)) _fail(error, DiagnosticAction.wake, watch.elapsed);
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Das Netzwerk ist nicht erreichbar. Verbinde dich mit Heimnetz oder VPN.',
            code: 'network_unavailable',
          ),
          DiagnosticAction.wake,
          watch.elapsed,
        );
      }
    }
  }

  /// Runs the fixed harmless SSH test via the shared SSH action workflow.
  Future<void> testSsh(
    CredentialPrompter credentials,
    HostKeyPrompter trust,
  ) async {
    await _sshAction(false, credentials, trust);
  }

  /// Performs the one deliberate server-side setup flow. A sudo password is
  /// requested only after SSH and host-key verification have succeeded and is
  /// passed straight to the gateway; ProfileStore never receives it.
  Future<void> provisionPoweroffHelper(
    CredentialPrompter credentials,
    SudoPasswordPrompter sudoPassword,
    HostKeyPrompter trust,
  ) async {
    final profile = state.profile;
    if (profile == null || state.busy) return;
    final watch = Stopwatch()..start();
    final token = _begin(ServerStatus.checking);
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Erlaube sie in Android und versuche die Servervorbereitung erneut.',
          code: 'local_network_permission_denied',
        );
      }
      if (!_active(token)) return;
      final auth = await _readCredentials(profile, credentials, token);
      if (auth == null || !_active(token)) {
        if (_active(token)) {
          _complete(
            token,
            ServerStatus.unknown,
            'Servervorbereitung abgebrochen.',
          );
        }
        return;
      }
      // Establish the SSH session and make the host-key decision before the
      // user enters a privileged password. Provisioning reconnects afterwards
      // because its gateway owns the short-lived sudo session.
      await _sshService.test(
        profile,
        auth,
        onUnknownHostKey: trust,
        isCancelled: () => !_active(token),
      );
      if (!_active(token)) return;
      final temporaryPassword = await sudoPassword();
      if (temporaryPassword == null ||
          temporaryPassword.isEmpty ||
          !_active(token)) {
        if (_active(token)) {
          _complete(
            token,
            ServerStatus.online,
            'Servervorbereitung abgebrochen.',
          );
        }
        return;
      }
      await _provisioningService.provisionPoweroffHelper(
        profile,
        auth,
        sudoPassword: temporaryPassword,
        onUnknownHostKey: trust,
        isCancelled: () => !_active(token),
      );
      if (!_active(token)) return;
      _complete(
        token,
        ServerStatus.online,
        'Der sichere Servergy-Ausschalt-Helper wurde vorbereitet. Der erste echte Ausschaltvorgang prüft die Einrichtung.',
      );
      await _record(
        DiagnosticAction.provisioning,
        true,
        'provisioned',
        watch.elapsed,
      );
    } on ServergyError catch (error) {
      if (_active(token))
        _fail(error, DiagnosticAction.provisioning, watch.elapsed);
    } on SSHAuthFailError {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Anmeldung wurde abgelehnt. Die Servervorbereitung wurde nicht gestartet.',
            code: 'auth_denied',
          ),
          DiagnosticAction.provisioning,
          watch.elapsed,
        );
      }
    } on SocketException {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Der Server ist über SSH nicht erreichbar. Verbinde dich mit Heimnetz oder VPN und versuche es erneut.',
            code: 'ssh_unreachable',
          ),
          DiagnosticAction.provisioning,
          watch.elapsed,
        );
      }
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die Servervorbereitung ist fehlgeschlagen. Öffne die manuelle Serveranleitung für Details.',
            code: 'provision_failed',
          ),
          DiagnosticAction.provisioning,
          watch.elapsed,
        );
      }
    }
  }

  /// Removes only the server-side shutdown helper, systemd unit, and narrow
  /// sudoers entry. SSH access, Wake-on-LAN, and the local app profile remain
  /// untouched so the user can reconfigure the connection afterwards.
  Future<void> removePoweroffHelper(
    CredentialPrompter credentials,
    SudoPasswordPrompter sudoPassword,
    HostKeyPrompter trust,
  ) async {
    final profile = state.profile;
    if (profile == null || state.busy) return;
    final watch = Stopwatch()..start();
    final token = _begin(ServerStatus.checking);
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Erlaube sie in Android und versuche die Entfernung erneut.',
          code: 'local_network_permission_denied',
        );
      }
      if (!_active(token)) return;
      final auth = await _readCredentials(profile, credentials, token);
      if (auth == null || !_active(token)) {
        if (_active(token)) {
          _complete(
            token,
            ServerStatus.unknown,
            'Entfernung der Servergy-Dateien abgebrochen.',
          );
        }
        return;
      }
      // As with installation, trust the current SSH identity before asking for
      // a privileged password or changing anything on the remote machine.
      await _sshService.test(
        profile,
        auth,
        onUnknownHostKey: trust,
        isCancelled: () => !_active(token),
      );
      if (!_active(token)) return;
      final temporaryPassword = await sudoPassword();
      if (temporaryPassword == null ||
          temporaryPassword.isEmpty ||
          !_active(token)) {
        if (_active(token)) {
          _complete(
            token,
            ServerStatus.online,
            'Entfernung der Servergy-Dateien abgebrochen.',
          );
        }
        return;
      }
      await _provisioningService.removePoweroffHelper(
        profile,
        auth,
        sudoPassword: temporaryPassword,
        onUnknownHostKey: trust,
        isCancelled: () => !_active(token),
      );
      if (!_active(token)) return;
      _complete(
        token,
        ServerStatus.online,
        'Die Servergy-Ausschaltdateien wurden vom Server entfernt. SSH und Wake-on-LAN bleiben eingerichtet.',
      );
      await _record(
        DiagnosticAction.helperRemoval,
        true,
        'removed',
        watch.elapsed,
      );
    } on ServergyError catch (error) {
      if (_active(token))
        _fail(error, DiagnosticAction.helperRemoval, watch.elapsed);
    } on SSHAuthFailError {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Anmeldung wurde abgelehnt. Die Servergy-Dateien wurden nicht verändert.',
            code: 'auth_denied',
          ),
          DiagnosticAction.helperRemoval,
          watch.elapsed,
        );
      }
    } on SocketException {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Der Server ist über SSH nicht erreichbar. Die Servergy-Dateien wurden nicht verändert.',
            code: 'ssh_unreachable',
          ),
          DiagnosticAction.helperRemoval,
          watch.elapsed,
        );
      }
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die Servergy-Dateien konnten nicht vollständig entfernt werden. Prüfe die Anleitung im README.',
            code: 'removal_failed',
          ),
          DiagnosticAction.helperRemoval,
          watch.elapsed,
        );
      }
    }
  }

  /// Initiates the fixed server-side shutdown helper and polls up to 60 seconds
  /// for SSH to become unreachable.
  Future<String?> shutdown(
    CredentialPrompter credentials,
    HostKeyPrompter trust,
  ) => _sshAction(true, credentials, trust);

  /// Shared implementation for SSH testing and shutdown.
  ///
  /// Authentication is fetched only after the local-network permission and
  /// offline short-circuit. The remote service remains responsible for
  /// host-key verification and never accepts a UI-provided shell command.
  Future<String?> _sshAction(
    bool shutdown,
    CredentialPrompter prompt,
    HostKeyPrompter trust,
  ) async {
    final profile = state.profile;
    if (profile == null || state.busy) return null;
    final action = shutdown
        ? DiagnosticAction.shutdown
        : DiagnosticAction.sshTest;
    final watch = Stopwatch()..start();
    final token = _begin(
      shutdown ? ServerStatus.shuttingDown : ServerStatus.checking,
    );
    try {
      if (!await _localAccess.ensureAllowed()) {
        throw const ServergyError(
          'Die Freigabe für das lokale Netzwerk fehlt. Erlaube sie in Android und versuche die SSH-Aktion erneut.',
          code: 'local_network_permission_denied',
        );
      }
      if (!_active(token)) return null;
      final unreachable = shutdown && !await _network.isReachable(profile);
      if (!_active(token)) return null;
      if (unreachable) {
        _complete(
          token,
          ServerStatus.offline,
          'Der Server ist bereits ausgeschaltet.',
        );
        await _record(action, true, 'already_offline', watch.elapsed);
        return null;
      }
      final auth = await _readCredentials(profile, prompt, token);
      if (auth == null || !_active(token)) {
        if (_active(token))
          _complete(token, ServerStatus.unknown, 'Aktion abgebrochen.');
        return null;
      }
      if (shutdown) {
        await _sshService.poweroff(
          profile,
          auth,
          onUnknownHostKey: trust,
          isCancelled: () => !_active(token),
          onDispatch: () {
            if (_active(token)) state = state.copyWith(dispatched: true);
          },
        );
      } else {
        await _sshService.test(
          profile,
          auth,
          onUnknownHostKey: trust,
          isCancelled: () => !_active(token),
        );
      }
      if (!_active(token)) return null;
      if (!shutdown) {
        _complete(
          token,
          ServerStatus.online,
          'SSH-Verbindung erfolgreich getestet.',
        );
        await _record(action, true, 'ok', watch.elapsed);
        return null;
      }
      final stopped = await _poll(profile, token, online: false);
      if (!_active(token)) return null;
      if (stopped) {
        _complete(
          token,
          ServerStatus.offline,
          'Server wurde heruntergefahren.',
        );
        await _record(action, true, 'offline', watch.elapsed);
        return null;
      }
      throw const ServergyError(
        'Der Server ist weiterhin erreichbar. Prüfe ihn manuell und die sudoers-Regel.',
        code: 'shutdown_timeout',
      );
    } on ServergyError catch (error) {
      if (_active(token)) {
        _fail(error, action, watch.elapsed);
        return error.code;
      }
    } on SSHAuthFailError {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Anmeldung wurde abgelehnt. Prüfe Schlüssel oder Passwort.',
            code: 'auth_denied',
          ),
          action,
          watch.elapsed,
        );
      }
    } on SocketException {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Der Server ist über SSH nicht erreichbar. Prüfe Heimnetz oder VPN.',
            code: 'ssh_unreachable',
          ),
          action,
          watch.elapsed,
        );
      }
    } catch (_) {
      if (_active(token)) {
        _fail(
          const ServergyError(
            'Die SSH-Aktion ist fehlgeschlagen. Öffne die Diagnose für Details.',
            code: 'ssh_failed',
          ),
          action,
          watch.elapsed,
        );
      }
    }
    return null;
  }

  /// Obtains persisted credentials for an existing profile. Encrypted key
  /// passphrases are prompted per operation and never saved.
  Future<SshCredentials?> _readCredentials(
    ServerProfile profile,
    CredentialPrompter prompt,
    int token,
  ) async {
    final key = profile.authenticationMode == AuthenticationMode.keyPreferred
        ? await _store.privateKey()
        : null;
    if (!_active(token)) return null;
    if (profile.authenticationMode == AuthenticationMode.keyPreferred &&
        key != null) {
      String? passphrase;
      if (SSHKeyPair.isEncryptedPem(key)) {
        passphrase = (await prompt(
          CredentialRequest.keyPassphrase,
        ))?.keyPassphrase;
        if (passphrase == null || passphrase.isEmpty) return null;
      }
      return SshCredentials(privateKeyPem: key, keyPassphrase: passphrase);
    }
    if (profile.authenticationMode == AuthenticationMode.keyPreferred) {
      throw const ServergyError(
        'Der gespeicherte SSH-Schlüssel fehlt. Importiere ihn erneut in den Einstellungen.',
        code: 'key_missing',
      );
    }
    final password = await _store.password();
    if (password != null && password.isNotEmpty)
      return SshCredentials(password: password);
    throw const ServergyError(
      'Das gespeicherte SSH-Passwort fehlt. Hinterlege es erneut in den Einstellungen.',
      code: 'password_missing',
    );
  }

  /// Builds credentials for a setup draft, preferring values entered in the
  /// current form over secure-store values that have not yet been replaced.
  Future<SshCredentials?> _draftCredentials(
    ServerProfile profile, {
    required SecretUpdate passwordUpdate,
    required String? privateKeyPem,
    required CredentialPrompter prompt,
    required int token,
  }) async {
    if (profile.authenticationMode == AuthenticationMode.passwordOnly) {
      final password = switch (passwordUpdate.kind) {
        SecretUpdateKind.replace => passwordUpdate.value,
        SecretUpdateKind.keep
            when state.profile?.authenticationMode ==
                AuthenticationMode.passwordOnly =>
          await _store.password(),
        _ => null,
      };
      if (password == null || password.isEmpty) {
        throw const ServergyError(
          'Gib ein SSH-Passwort ein, damit die Verbindung geprüft werden kann.',
          code: 'password_required',
        );
      }
      return SshCredentials(password: password);
    }
    final key =
        privateKeyPem ??
        (state.profile?.authenticationMode == AuthenticationMode.keyPreferred
            ? await _store.privateKey()
            : null);
    if (!_active(token)) return null;
    if (key == null || key.isEmpty) {
      throw const ServergyError(
        'Wähle einen privaten SSH-Schlüssel aus.',
        code: 'key_missing',
      );
    }
    String? passphrase;
    if (SSHKeyPair.isEncryptedPem(key)) {
      passphrase = (await prompt(
        CredentialRequest.keyPassphrase,
      ))?.keyPassphrase;
      if (passphrase == null || passphrase.isEmpty) return null;
    }
    return SshCredentials(privateKeyPem: key, keyPassphrase: passphrase);
  }

  /// Central guard for every asynchronous completion that can mutate state.
  bool _active(int token) => ref.mounted && token == _operation;

  /// Finalizes a successful, still-current operation and clears stale errors.
  void _complete(int token, ServerStatus status, String message) {
    if (!_active(token)) return;
    state = state.copyWith(
      busy: false,
      locked: false,
      dispatched: false,
      status: status,
      message: message,
      clearError: true,
      clearErrorCode: true,
    );
  }

  /// Consumes transient UI feedback once the foreground route displayed it.
  void clearNotice() =>
      state = state.copyWith(clearMessage: true, clearError: true);

  /// Moves the controller out of busy state and records only the safe code.
  void _fail(ServergyError error, DiagnosticAction action, Duration elapsed) {
    state = state.copyWith(
      busy: false,
      locked: false,
      dispatched: false,
      status:
          state.dispatched ||
              action == DiagnosticAction.wake ||
              action == DiagnosticAction.shutdown
          ? ServerStatus.unknown
          : _stableStatus,
      error: error.message,
      errorCode: error.code,
      clearMessage: true,
    );
    unawaited(_record(action, false, error.code, elapsed));
  }

  /// Persists then reloads redacted diagnostics so widgets receive a canonical
  /// list; mount checks prevent a disposed notifier from being updated late.
  Future<void> _record(
    DiagnosticAction action,
    bool success,
    String code,
    Duration duration,
  ) async {
    final event = DiagnosticEvent(
      at: DateTime.now(),
      action: action,
      success: success,
      code: code,
      duration: duration,
    );
    // Queue the complete read-modify-write cycle. A logging failure must never
    // change the outcome of an action or escape an unawaited failure handler.
    _logQueue = _logQueue.then((_) async {
      try {
        await _store.addDiagnostic(event);
      } catch (_) {
        // A read-only store may still have useful history from earlier runs.
      }
      try {
        final diagnostics = await _store.diagnostics();
        if (ref.mounted) state = state.copyWith(diagnostics: diagnostics);
      } catch (_) {
        // Keep the last readable snapshot. Do not recursively log this error.
      }
    });
    await _logQueue;
  }
}
