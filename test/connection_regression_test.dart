import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:servergy/core/controller.dart';
import 'package:servergy/core/models.dart';
import 'package:servergy/core/services.dart';
import 'package:servergy/l10n/generated/app_localizations.dart';
import 'package:servergy/servergy_app.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = ServerProfile(
  name: 'Test',
  host: 'server.test',
  sshPort: 22,
  username: 'demo',
  authenticationMode: AuthenticationMode.passwordOnly,
);
final _wol = WakeOnLanSettings(
  mac: MacAddress.parse('02:11:22:33:44:55'),
  broadcast: '192.0.2.255',
  port: 9,
);
final _old = ServerProfile(
  name: 'Old',
  host: 'old.test',
  sshPort: 22,
  username: 'demo',
  authenticationMode: AuthenticationMode.passwordOnly,
  wakeOnLan: _wol,
);

const _oldTrust = HostKeyTrust(
  scope: 'old.test:22',
  algorithm: 'ssh-ed25519',
  fingerprint: 'SHA256:previous',
);

class _Datagram extends Mock implements RawDatagramSocket {}

class _Preferences extends Mock implements SharedPreferencesAsync {}

class _Secrets extends Mock implements FlutterSecureStorage {}

/// Use production SettingsStore and replace only its platform plugins.
class _Disk {
  final prefs = _Preferences();
  final secrets = _Secrets();
  final values = <String, String>{};
  final keys = <String, String>{};
  bool failSecrets = false,
      failProfile = false,
      failLog = false,
      failTrust = false,
      failLegacyCleanup = false;
  _Disk() {
    when(
      () => prefs.getString(any()),
    ).thenAnswer((call) async => values[call.positionalArguments.first]);
    when(() => prefs.setString(any(), any())).thenAnswer((call) async {
      final key = call.positionalArguments.first as String;
      if (key.contains('diagnostics') ? failLog : failProfile) {
        throw StateError('write');
      }
      values[key] = call.positionalArguments.last as String;
    });
    when(() => prefs.remove(any())).thenAnswer((call) async {
      values.remove(call.positionalArguments.first);
    });
    when(
      () => secrets.read(key: any(named: 'key')),
    ).thenAnswer((call) async => keys[call.namedArguments[#key]]);
    when(
      () => secrets.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      if (failTrust &&
          (call.namedArguments[#key] as String).contains('host-key')) {
        throw StateError('host key');
      }
      if (failSecrets) throw StateError('keyring');
      keys[call.namedArguments[#key] as String] =
          call.namedArguments[#value] as String;
    });
    when(() => secrets.delete(key: any(named: 'key'))).thenAnswer((call) async {
      if (failLegacyCleanup &&
          call.namedArguments[#key] == 'servergy.password.v1') {
        throw StateError('locked');
      }
      keys.remove(call.namedArguments[#key]);
    });
  }
  SettingsStore open() => SettingsStore(preferences: prefs, secrets: secrets);
  void seed() {
    values['servergy.profile.v3'] = jsonEncode(_old.toJson());
    keys['servergy.password.v1'] = 'previous';
  }
}

class _Network implements NetworkGateway {
  int wakes = 0, probes = 0;
  Future<bool> Function() probe = () async => true;
  @override
  Future<bool> isReachable(
    ServerProfile profile, {
    Duration timeout = PowerTiming.probe,
  }) {
    probes++;
    return probe();
  }

  @override
  Future<void> wake(
    ServerProfile profile, {
    required CancelCheck isCancelled,
    required void Function() onSent,
  }) async {
    wakes++;
    onSent();
  }
}

class _Ssh implements SshGateway {
  Object? failure;
  int tests = 0;
  Completer<void>? verifyGate;
  @override
  Future<HostKeyTrust> test(
    ServerProfile profile,
    SshCredentials credentials, {
    required HostKeyPrompter onUnknownHostKey,
    required CancelCheck isCancelled,
    bool draft = false,
  }) async {
    tests++;
    await verifyGate?.future;
    if (failure case final error?) throw error;
    return HostKeyTrust(
      scope: '${profile.host.toLowerCase()}:${profile.sshPort}',
      algorithm: 'ssh-ed25519',
      fingerprint: 'SHA256:test',
    );
  }

  @override
  Future<void> poweroff(
    ServerProfile profile,
    SshCredentials credentials, {
    required HostKeyPrompter onUnknownHostKey,
    required CancelCheck isCancelled,
    required void Function() onDispatch,
  }) async {
    onDispatch();
    if (failure case final error?) throw error;
  }

  @override
  Future<WakeOnLanCandidate> inspectWakeOnLan(
    ServerProfile profile,
    SshCredentials credentials, {
    required String broadcast,
    required HostKeyPrompter onUnknownHostKey,
    required CancelCheck isCancelled,
  }) async => throw UnimplementedError();
}

class _Controller extends ServerController {
  _Controller(this.initial, _Disk disk, _Network network, _Ssh ssh)
    : super(store: disk.open(), network: network, ssh: ssh);
  final ServerProfile? initial;
  @override
  AppState build() => AppState(profile: initial);
}

void main() {
  late _Disk disk;
  late _Network network;
  late _Ssh ssh;
  late ProviderContainer container;
  AppState state() => container.read(controllerProvider);
  ServerController start({ServerProfile? initial}) {
    container = ProviderContainer(
      overrides: [
        controllerProvider.overrideWith(
          () => _Controller(initial, disk, network, ssh),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container.read(controllerProvider.notifier);
  }

  Future<bool> save(ServerController controller, {String? key}) =>
      controller.verifyAndSave(
        _profile,
        passwordUpdate: const SecretUpdate.replace('new-secret'),
        privateKeyPem: key,
        credentials: (_) async => null,
        trust: (_) async => true,
      );
  setUp(() {
    disk = _Disk();
    ssh = _Ssh();
    network = _Network();
  });
  test('01 cancellation during initial probe prevents WOL', () async {
    final gate = Completer<bool>();
    network.probe = () => gate.future;
    final controller = start(initial: _old);
    final action = controller.wake();
    await Future<void>.delayed(Duration.zero);
    expect(network.probes, 1);
    controller.cancelOperation();
    gate.complete(false);
    await action;
    expect(network.wakes, 0);
  });
  test(
    '02 failed credential write preserves active profile on restart',
    () async {
      disk.seed();
      disk.failSecrets = true;
      expect(await save(start(initial: _old)), false);
      expect((await disk.open().loadProfile())?.host, _old.host);
      expect(await disk.open().password(), 'previous');
    },
  );
  test('03 password login never stores a discarded key', () async {
    expect(await save(start(), key: 'unused key'), true);
    expect(disk.keys.values.join(), isNot(contains('unused key')));
  });
  Future<void> home(WidgetTester tester) async {
    tester.view.physicalSize = const Size(540, 1250);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable().last);
    await tester.pumpAndSettle();
  }

  testWidgets('04 setup displays an SSH rejection', (tester) async {
    start();
    ssh.failure = SSHAuthFailError('denied');
    await home(tester);
    await tap(tester, 'Homeserver einrichten');
    await tap(tester, 'Weiter');
    await tester.enterText(
      find.byKey(const ValueKey('field-Hostname oder IP-Adresse')),
      'example.test',
    );
    await tester.enterText(
      find.byKey(const ValueKey('field-SSH-Benutzername')),
      'demo',
    );
    await tap(tester, 'Weiter');
    await tap(tester, 'Passwort');
    await tester.enterText(
      find.byKey(const ValueKey('field-SSH-Passwort')),
      'example',
    );
    await tap(tester, 'Weiter');
    await tap(tester, 'Verbindung prüfen und speichern');
    expect(ssh.tests, 1);
    expect(
      find.textContaining('SSH-Anmeldung wurde abgelehnt'),
      findsOneWidget,
    );
    ssh.failure = null;
    await tap(tester, 'Verbindung prüfen und speichern');
    expect(find.textContaining('SSH-Anmeldung wurde abgelehnt'), findsNothing);
    expect(find.text('Einrichtung abschließen'), findsOneWidget);
    await tap(tester, 'Einrichtung abschließen');
    expect(find.byType(SetupScreen), findsNothing);
  });
  test('05 missing password clears shuttingDown', () async {
    await start(initial: _old).shutdown((_) async => null, (_) async => false);
    expect(state().errorCode, 'password_missing');
    expect(state().busy, false);
    expect(state().status, isNot(ServerStatus.shuttingDown));
  });
  test('06 late refresh cannot change a newly verified profile', () async {
    final gate = Completer<bool>();
    network.probe = () => gate.future;
    final controller = start(initial: _old);
    final result = controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(network.probes, 1);
    expect(await save(controller), true);
    gate.complete(false);
    await result;
    expect(state().status, ServerStatus.online);
  });
  testWidgets('07 WOL polling expires after 90s including slow probes', (
    tester,
  ) async {
    network.probe = () =>
        Future.delayed(const Duration(seconds: 2), () => false);
    final action = start(initial: _old).wake();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(network.wakes, 1);
    for (int i = 0; i < 45; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    final busy = state().busy;
    for (int i = 0; i < 45; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    await action;
    expect(state().errorCode, 'wake_timeout');
    expect(busy, false);
  });
  test('08 diagnostic failure leaves a successful save successful', () async {
    disk.failLog = true;
    final saved = await save(start());
    expect((await disk.open().loadProfile())?.host, _profile.host);
    expect(await disk.open().password(), 'new-secret');
    expect(saved, true);
  });
  testWidgets('09 cancelled shutdown does not replay the setup dialog', (
    tester,
  ) async {
    disk.seed();
    start(initial: _old);
    ssh.failure = const ServergyError(
      'Missing helper',
      code: 'poweroff_helper_missing',
    );
    await home(tester);
    await tap(tester, 'Server herunterfahren');
    await tap(tester, 'Herunterfahren');
    const question = 'Server für sicheres Herunterfahren vorbereiten?';
    expect(find.text(question), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, 'Server herunterfahren');
    await tap(tester, 'Abbrechen');
    expect(find.text(question), findsNothing);
  });
  test(
    'refresh results arriving out of order preserve the newest status',
    () async {
      final gate = Completer<bool>();
      network.probe = () =>
          network.probes == 1 ? gate.future : Future.value(true);
      final controller = start(initial: _old);
      final first = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      await controller.refresh();
      gate.complete(false);
      await first;
      expect(state().status, ServerStatus.online);
      expect(state().diagnostics.map((event) => event.code), ['online']);
    },
  );

  test('deletion invalidates a pending refresh', () async {
    disk.seed();
    final gate = Completer<bool>();
    network.probe = () => gate.future;
    final controller = start(initial: _old);
    final first = controller.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(await controller.deleteConnection(), true);
    gate.complete(true);
    await first;
    expect(state().profile, isNull);
    expect(state().status, ServerStatus.unknown);
    expect(await disk.open().loadProfile(), isNull);
    expect(disk.keys, isEmpty);
  });

  test(
    'a cancelled verification cannot publish the new profile or trust',
    () async {
      disk.seed();
      final verification = Completer<void>();
      ssh.verifyGate = verification;
      final controller = start(initial: _old);
      final action = save(controller);
      await Future<void>.delayed(Duration.zero);
      expect(ssh.tests, 1);
      expect(await controller.deleteConnection(), false);
      expect(await save(controller), false);
      controller.cancelOperation();
      verification.complete();
      expect(await action, false);
      expect((await disk.open().loadProfile())?.host, _old.host);
      expect(disk.keys.values, ['previous']);
    },
  );

  testWidgets(
    'a cancelled probe cannot publish a wake success or schedule another probe',
    (tester) async {
      final gate = Completer<bool>();
      network.probe = () =>
          network.probes == 1 ? Future.value(false) : gate.future;
      final controller = start(initial: _old);
      final action = controller.wake();
      await tester.pump();
      await tester.pump(PowerTiming.interval);
      expect(network.probes, 2);
      controller.cancelOperation();
      await tester.pump();
      await action;
      gate.complete(true);
      await tester.pump(PowerTiming.wake);
      expect(network.probes, 2);
      expect(state().busy, false);
      expect(state().status, ServerStatus.unknown);
      expect(state().diagnostics, isEmpty);
    },
  );

  for (final stopAfter in [0, 1, 2, 3]) {
    testWidgets(
      'WOL sender stops after $stopAfter packets and closes its socket',
      (tester) async {
        var sent = 0;
        var notices = 0;
        final socket = _Datagram();
        registerFallbackValue(InternetAddress.loopbackIPv4);
        when(() => socket.send(any(), any(), any())).thenAnswer((call) {
          sent++;
          return (call.positionalArguments.first as List<int>).length;
        });
        var cancelled = false;
        final service = NetworkService(
          bindSocket: () async {
            cancelled = stopAfter == 0;
            return socket;
          },
        );
        final action = service.wake(
          _old,
          isCancelled: () => cancelled || (stopAfter > 0 && sent >= stopAfter),
          onSent: () {
            notices++;
          },
        );
        await tester.pump();
        await tester.pump(PowerTiming.packetDelay);
        await tester.pump(PowerTiming.packetDelay);
        await action;
        expect(sent, stopAfter);
        expect(notices, stopAfter == 0 ? 0 : 1);
        verify(() => socket.close()).called(1);
      },
    );
  }

  testWidgets('shutdown expires after 60s even with a pending TCP check', (
    tester,
  ) async {
    disk.seed();
    final gate = Completer<bool>();
    network.probe = () =>
        network.probes == 1 ? Future.value(true) : gate.future;
    final action = start(
      initial: _old,
    ).shutdown((_) async => null, (_) async => true);
    await tester.pump();
    expect(state().dispatched, true);
    await tester.pump(PowerTiming.interval);
    await tester.pump(const Duration(seconds: 57));
    expect(state().busy, true);
    await tester.pump(const Duration(seconds: 1));
    expect(await action, 'shutdown_timeout');
    gate.complete(false);
    await tester.pump();
    expect(state().busy, false);
    expect(state().status, ServerStatus.unknown);
    expect(state().diagnostics.single.code, 'shutdown_timeout');
  });

  testWidgets(
    'cancelling after dispatch stops monitoring without promising a rollback',
    (tester) async {
      disk.seed();
      final controller = start(initial: _old);
      final action = controller.shutdown((_) async => null, (_) async => true);
      await tester.pump();
      controller.cancelOperation();
      await tester.pump();
      expect(await action, isNull);
      expect(state().message, contains('Statusprüfung beendet'));
      expect(network.probes, 1);
    },
  );

  for (final version in [1, 2, 3]) {
    test(
      'V$version credentials survive a failed upgrade and migrate after success',
      () async {
        disk.values['servergy.profile.v$version'] = jsonEncode({
          ..._old.toJson(),
          'version': version,
        });
        disk.keys['servergy.password.v1'] = 'previous';
        disk.keys['servergy.host-key.v3'] = jsonEncode(_oldTrust.toJson());
        final controller = start(initial: _old);
        disk.failProfile = true;
        expect(await save(controller), false);
        expect(state().errorCode, 'profile_commit_failed');
        final oldStore = disk.open();
        expect((await oldStore.loadProfile())?.canWake, true);
        expect(await oldStore.password(), 'previous');
        expect(
          (await oldStore.hostKeyFor(_old))?.fingerprint,
          _oldTrust.fingerprint,
        );
        disk.failProfile = false;
        expect(await save(controller), true);
        final newStore = disk.open();
        expect((await newStore.loadProfile())?.host, _profile.host);
        expect(await newStore.password(), 'new-secret');
        expect(await newStore.hostKeyFor(_old), isNull);
        expect(
          (await newStore.hostKeyFor(_profile))?.fingerprint,
          'SHA256:test',
        );
        expect(disk.values.values.join(), isNot(contains('new-secret')));
        expect(disk.values.values.join(), isNot(contains('SHA256')));
        expect(disk.keys.values, isNot(contains('previous')));
      },
    );
  }

  test(
    'failed second secure write retains previous verified slot including its host key',
    () async {
      final store = disk.open();
      await store.commitConnection(_old, 'old-secret', _oldTrust);
      disk.failTrust = true;
      expect(await save(start(initial: _old)), false);
      final reopened = disk.open();
      expect((await reopened.loadProfile())?.host, _old.host);
      expect(await reopened.password(), 'old-secret');
      expect(
        (await reopened.hostKeyFor(_old))?.fingerprint,
        _oldTrust.fingerprint,
      );
      expect(disk.keys.values, isNot(contains('new-secret')));
    },
  );

  test(
    'switching methods and saving WOL keeps only the selected credential',
    () async {
      final store = disk.open();
      await store.commitConnection(_old, 'old-secret', _oldTrust);
      const keyProfile = ServerProfile(
        name: 'Old',
        host: 'old.test',
        sshPort: 22,
        username: 'demo',
      );
      await store.commitConnection(keyProfile, 'test-key', _oldTrust);
      expect(await store.password(), isNull);
      expect(await store.privateKey(), 'test-key');
      final controller = start(initial: keyProfile);
      expect(await controller.saveWakeOnLanSettings(_wol), true);
      final reopened = disk.open();
      expect((await reopened.loadProfile())?.canWake, true);
      expect(await reopened.privateKey(), 'test-key');
      expect(
        (await reopened.hostKeyFor(keyProfile))?.fingerprint,
        _oldTrust.fingerprint,
      );
      await reopened.commitConnection(_old, 'updated', _oldTrust);
      expect(await reopened.privateKey(), isNull);
      expect(await reopened.password(), 'updated');
      expect(disk.keys.values, isNot(contains('test-key')));
      await reopened.deleteConnection();
      expect(disk.keys, isEmpty);
      expect((await reopened.diagnostics()).single.code, 'wol_saved');
    },
  );

  test('orphaned inactive credentials are removed on restart', () async {
    final store = disk.open();
    await store.commitConnection(_old, 'old-secret', _oldTrust);
    disk.keys['servergy.password.v1.b'] = 'partial';
    final reopened = disk.open();
    expect((await reopened.loadProfile())?.host, _old.host);
    expect(await reopened.password(), 'old-secret');
    expect(disk.keys.values, isNot(contains('partial')));
  });

  test(
    'cleanup failures do not undo a commit and are retried on restart',
    () async {
      disk.seed();
      disk.failLegacyCleanup = true;
      expect(await save(start(initial: _old)), true);
      expect(disk.keys.values, contains('previous'));
      disk.failLegacyCleanup = false;
      final store = disk.open();
      expect((await store.loadProfile())?.host, _profile.host);
      expect(disk.keys.values, isNot(contains('previous')));
      expect(await store.password(), 'new-secret');
    },
  );

  test('logging failures do not replace the authentication error', () async {
    disk.failLog = true;
    ssh.failure = SSHAuthFailError('denied');
    expect(await save(start()), false);
    await Future<void>.delayed(Duration.zero);
    expect(state().errorCode, 'auth_denied');
    expect(state().diagnostics, isEmpty);
  });

  test('concurrent log entries are serialized and bounded', () async {
    final store = disk.open();
    await Future.wait([
      for (var i = 0; i < 60; i++)
        store.addDiagnostic(
          DiagnosticEvent(
            at: DateTime.utc(2026),
            action: DiagnosticAction.refresh,
            success: true,
            code: 'event_$i',
            duration: Duration.zero,
          ),
        ),
    ]);
    final entries = await store.diagnostics();
    expect(entries.map((event) => event.code), [
      for (var i = 10; i < 60; i++) 'event_$i',
    ]);
  });
  testWidgets(
    'a narrow English setup page shows the rejection and allows a retry',
    (tester) async {
      disk.seed();
      start(initial: _old);
      ssh.failure = SSHAuthFailError('denied');
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SetupScreen(initialStep: 3),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Check and save connection');
      expect(
        find.textContaining('SSH authentication was rejected'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text('Check and save connection').hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'cancelling and retrying setup ignores the previous verification',
    (tester) async {
      disk.seed();
      start(initial: _old);
      final gate = Completer<void>();
      ssh.verifyGate = gate;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SetupScreen(initialStep: 3)),
        ),
      );
      await tester.tap(find.text('Verbindung prüfen und speichern'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsWidgets);
      expect(ssh.tests, 1);
      await tap(tester, 'Abbrechen');
      expect(find.text('Prüfung abgebrochen.'), findsOneWidget);
      ssh.verifyGate = null;
      await tap(tester, 'Verbindung prüfen und speichern');
      expect(ssh.tests, 2);
      expect(find.text('Einrichtung abschließen'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Einrichtung abschließen'), findsOneWidget);
      expect(
        state().diagnostics.where((event) => event.code == 'verified'),
        hasLength(1),
      );
    },
  );

  test(
    'a secure-store read failure does not masquerade as an SSH problem',
    () async {
      disk.seed();
      when(
        () => disk.secrets.read(key: any(named: 'key')),
      ).thenThrow(StateError('locked'));
      final controller = start(initial: _old);
      await controller.testSsh((_) async => null, (_) async => false);
      expect(state().errorCode, 'secure_storage_unavailable');
      expect(ssh.tests, 0);
      expect(state().status, ServerStatus.unknown);
    },
  );

  test(
    'a draft rejected by SSH preserves an existing verified connection',
    () async {
      await disk.open().commitConnection(_old, 'old-secret', _oldTrust);
      ssh.failure = SSHAuthFailError('denied');
      expect(await save(start(initial: _old)), false);
      final reopened = disk.open();
      expect((await reopened.loadProfile())?.host, _old.host);
      expect(await reopened.password(), 'old-secret');
      expect(
        (await reopened.hostKeyFor(_old))?.fingerprint,
        _oldTrust.fingerprint,
      );
    },
  );

  test(
    'a failed WOL edit leaves prior settings in place and releases the lock',
    () async {
      disk.seed();
      disk.failProfile = true;
      final controller = start(initial: _old);
      expect(await controller.saveWakeOnLanSettings(null), false);
      expect(state().errorCode, 'profile_save_failed');
      expect(state().busy, false);
      expect(state().locked, false);
      expect(state().profile?.canWake, true);
      expect((await disk.open().loadProfile())?.canWake, true);
      expect(await disk.open().password(), 'previous');
    },
  );
}
