import 'package:mocktail/mocktail.dart';
import 'package:sandbox_windows/src/provision_protocol.dart';
import 'package:sandbox_windows/src/win32_provisioner.dart';
import 'package:sandbox_windows/src/windows_elevator.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart';

class _Bindings extends Mock implements WindowsBindings {}

class _Profiles extends Mock implements AppContainerProfiles {}

class _Profile extends Mock implements AppContainerProfile {}

class _Sid extends Mock implements Sid {}

class _Sids extends Mock implements Sids {}

class _Dacls extends Mock implements Dacls {}

class _Loopback extends Mock implements LoopbackExemptions {}

class _Elevations extends Mock implements Elevations {}

Win32Failure _error([int code = 5]) => Win32Failure(
  function: 'native',
  code: code,
  message: 'failed',
  channel: Win32ErrorChannel.lastError,
);

void main() {
  late _Profiles profiles;
  late _Profile profile;
  late _Sids sids;
  late _Sid sid;
  late _Dacls dacls;
  late _Loopback network;
  late Win32Provisioner host;
  const id = 'S-1';
  const file = PlanGrant('one', id, WindowsAccess.readFile);
  AppContainerProfileResult create() =>
      profiles.provision(name: 'app', displayName: 'bestie sandbox');

  setUp(() {
    profiles = _Profiles();
    profile = _Profile();
    sids = _Sids();
    sid = _Sid();
    dacls = _Dacls();
    network = _Loopback();
    host = Win32Provisioner.withAdapters(
      profiles: profiles,
      sids: sids,
      dacls: dacls,
      loopback: network,
    );
    when(() => sids.fromString(id)).thenReturn(SidSucceeded(sid));
    when(sid.asString).thenReturn(id);
    when(() => profile.sid).thenReturn(sid);
    when(profile.folder).thenReturn(const AppContainerFolderSucceeded('home'));
    when(
      create,
    ).thenReturn(AppContainerProfileSucceeded(profile, created: true));
  });

  test('creating the adapters does not provision or request elevation', () {
    final bindings = _Bindings();
    Win32Provisioner(bindings: bindings);
    Win32Elevator(bindings: bindings);
    verifyZeroInteractions(bindings);
  });

  test('retains one profile handle until disposal', () {
    final result = host.provision('app') as ProvisionSucceeded;
    expect(result.created, isTrue);
    expect(result.containerSid, id);
    expect(result.folder, 'home');
    final duplicate = _Profile();
    when(() => duplicate.sid).thenReturn(sid);
    when(
      duplicate.folder,
    ).thenReturn(const AppContainerFolderSucceeded('home'));
    when(create).thenReturn(AppContainerProfileSucceeded(duplicate));
    expect((host.provision('app') as ProvisionSucceeded).created, isFalse);
    verify(duplicate.close).called(1);
    verifyNever(profile.close);
    when(profile.delete).thenReturn(_error());
    expect(host.dispose(id), _error().toString());
    expect(host.dispose(id), isNull);
    verifyInOrder([profile.delete, profile.close]);
  });

  test('failed provisioning closes any acquired handle', () {
    when(create).thenReturn(AppContainerProfileFailed(_error()));
    expect(host.provision('app'), isA<ProvisionFailed>());
    when(create).thenReturn(AppContainerProfileSucceeded(profile));
    when(profile.folder).thenReturn(AppContainerFolderFailed(_error()));
    expect(host.provision('app'), isA<ProvisionFailed>());
    when(sid.asString).thenReturn(null);
    expect(host.provision('app'), isA<ProvisionFailed>());
    verify(profile.close).called(2);
    expect(host.dispose(id), isNull);
    verifyNever(profile.delete);
  });

  for (final mode in WindowsAccess.values) {
    test('$mode checks exactly the rights and inheritance it grants', () {
      final grant = PlanGrant('one', id, mode);
      final rights = mode == WindowsAccess.modifyTree
          ? fileModifyRights
          : fileGenericRead | fileGenericExecute;
      final inheritance = mode == WindowsAccess.readFile
          ? NO_INHERITANCE
          : SUB_CONTAINERS_AND_OBJECTS_INHERIT;
      DaclInspection inspect() => dacls.holds(
        path: 'one',
        trustee: sid,
        rights: rights,
        inheritance: inheritance,
        exact: true,
      );
      DaclResult add() => dacls.grant(
        path: 'one',
        trustee: sid,
        rights: rights,
        inheritance: inheritance,
      );
      when(inspect).thenReturn(const DaclMissing());
      expect(host.holds(grant), isA<GrantMissing>());
      when(add).thenReturn(const DaclSucceeded());
      expect(host.grant(grant), isNull);
      when(inspect).thenReturn(const DaclHeld());
      expect(host.holds(grant), isA<GrantHeld>());
      when(inspect).thenReturn(DaclInspectionFailed(_error()));
      expect(host.holds(grant), isA<GrantInspectionFailed>());
      when(add).thenReturn(DaclFailed(_error()));
      expect(host.grant(grant), _error().toString());
      verify(sid.close).called(5);
    });
  }

  test('malformed trustees cannot reach the DACL', () {
    when(() => sids.fromString(id)).thenReturn(SidFailed(_error()));
    expect(host.holds(file), isA<GrantInspectionFailed>());
    expect(host.grant(file), isNotNull);
    expect(host.revokeCapability(capabilitySid: id, path: 'one'), isNotNull);
    verifyZeroInteractions(dacls);
  });

  test(
    'revocation releases parsed SIDs and tolerates deleted profile targets',
    () {
      DaclResult revoke() => dacls.revoke(path: 'one', trustee: sid);
      when(revoke).thenReturn(const DaclSucceeded());
      expect(host.revokeCapability(capabilitySid: id, path: 'one'), isNull);
      verify(sid.close).called(1);
      String? remove() => host.revoke(containerSid: id, path: 'one');
      expect(remove(), isNotNull);
      host.provision('app');
      for (final code in [2, 3]) {
        when(revoke).thenReturn(DaclFailed(_error(code)));
        expect(remove(), isNull);
      }
      when(revoke).thenReturn(DaclFailed(_error()));
      expect(remove(), _error().toString());
    },
  );

  test('loopback changes preserve unrelated entries and report denial', () {
    when(network.list).thenReturn(LoopbackExemptionListFailed(_error()));
    expect(host.addLoopback(id), isA<LoopbackFailed>());
    expect(host.removeLoopback(id), isNotNull);
    when(network.list).thenReturn(const LoopbackExemptionListed(['other']));
    expect(host.removeLoopback(id), isNull);
    LoopbackExemptionSetResult add() => network.replaceAll(['other', id]);
    when(add).thenReturn(const LoopbackExemptionDenied());
    expect(host.addLoopback(id), isA<LoopbackDeveloperModeOff>());
    when(add).thenReturn(LoopbackExemptionSetFailed(_error()));
    expect(host.addLoopback(id), isA<LoopbackFailed>());
    when(add).thenReturn(const LoopbackExemptionSet());
    expect(host.addLoopback(id), isA<LoopbackApplied>());
    when(network.list).thenReturn(const LoopbackExemptionListed([id, 'other']));
    expect(host.addLoopback(id), isA<LoopbackApplied>());
    when(
      () => network.replaceAll(['other']),
    ).thenReturn(const LoopbackExemptionDenied());
    expect(host.removeLoopback(id), isNotNull);
    when(
      () => network.replaceAll(['other']),
    ).thenReturn(const LoopbackExemptionSet());
    expect(host.removeLoopback(id), isNull);
  });

  test('elevation distinguishes declined consent, errors, and exit codes', () {
    final broker = _Elevations();
    final elevator = Win32Elevator.withBroker(broker);
    ElevationOutcome request() =>
        broker.run(executable: 'app', arguments: ['reset']);
    ElevatedRunOutcome run() =>
        elevator.run(executable: 'app', arguments: ['reset']);
    when(request).thenReturn(const ElevationDeclined());
    expect(run(), isA<ElevatedRunDeclined>());
    when(request).thenReturn(ElevationFailed(_error()));
    expect(run(), isA<ElevatedRunFailed>());
    when(request).thenReturn(const ElevationCompleted(2));
    expect((run() as ElevatedRunCompleted).exitCode, 2);
  });
}
