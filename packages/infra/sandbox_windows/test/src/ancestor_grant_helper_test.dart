import 'package:file/memory.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sandbox_windows/sandbox_windows.dart';
import 'package:sandbox_windows/src/windows_provisioner.dart';
import 'package:test/test.dart';
import 'package:win32_dart/win32_dart.dart'
    show Capabilities, NO_INHERITANCE, Sid, SidSucceeded, fileReadAttributes;

class _Capabilities extends Mock implements Capabilities {}

class _Sid extends Mock implements Sid {}

class _MockProvisioner extends Mock implements WindowsProvisioner {}

const _cap = 'S-1-15-3-1024-cow';

void main() {
  late _MockProvisioner provisioner;
  late StringBuffer stderr;

  setUp(() {
    provisioner = _MockProvisioner();
    stderr = StringBuffer();
    when(
      () => provisioner.grantCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: any(named: 'path'),
        rights: fileReadAttributes,
        inheritance: any(named: 'inheritance'),
      ),
    ).thenReturn(null);
  });

  SandboxAncestorGrant helper({String? capabilitySid = _cap}) =>
      SandboxAncestorGrant(
        provisioner: provisioner,
        capabilitySid: capabilitySid,
        stderr: stderr,
      );

  test('derives and releases only the parent capability', () {
    final capabilities = _Capabilities();
    final sid = _Sid();
    when(
      () => capabilities.sidFor('bestie.parents'),
    ).thenReturn(SidSucceeded(sid));
    when(sid.asString).thenReturn(_cap);
    expect(
      SandboxAncestorGrant.derivedCapabilitySid(capabilities: capabilities),
      _cap,
    );
    verify(sid.close).called(1);
  });

  group('verified helper', () {
    const path = r'C:\Users';
    late SandboxAncestorGrant verified;
    setUp(() {
      final fs = MemoryFileSystem(style: FileSystemStyle.windows);
      fs.directory(path).createSync();
      verified = SandboxAncestorGrant(
        capabilitySid: _cap,
        provisioner: provisioner,
        fileSystem: fs,
        identity: (_) => 'id',
      );
    });

    GrantInspection inspect() => provisioner.holdsCapability(
      capabilitySid: _cap,
      path: path,
      rights: fileReadAttributes,
      inheritance: NO_INHERITANCE,
      exact: true,
    );

    test('rejects invalid operations, aliases, and changed identities', () {
      for (final args in [
        <String>[],
        ['add', path, 'id', 'extra'],
        ['edit', path, 'id'],
        ['add', r'\\server\share', 'id'],
        ['add', r'C:\Users:alt', 'id'],
        ['add', r'C:\gone', 'id'],
        ['add', path, 'other'],
      ]) {
        expect(verified.runVerified(args), SandboxAncestorGrant.failed);
      }
      verifyZeroInteractions(provisioner);
    });

    test('only adds absent grants and removes present grants', () {
      const add = ['add', path, 'id'];
      const remove = ['remove', path, 'id'];
      when(inspect).thenReturn(const GrantMissing());
      expect(verified.runVerified(add), SandboxAncestorGrant.applied);
      expect(verified.runVerified(remove), SandboxAncestorGrant.applied);
      when(inspect).thenReturn(const GrantHeld());
      expect(verified.runVerified(add), SandboxAncestorGrant.applied);
      verify(
        () => provisioner.grantCapability(
          capabilitySid: _cap,
          path: path,
          rights: fileReadAttributes,
          inheritance: NO_INHERITANCE,
        ),
      ).called(1);
      when(
        () => provisioner.revokeCapability(capabilitySid: _cap, path: path),
      ).thenReturn('denied');
      expect(verified.runVerified(remove), SandboxAncestorGrant.failed);
      when(inspect).thenReturn(const GrantInspectionFailed('unreadable'));
      expect(verified.runVerified(remove), SandboxAncestorGrant.failed);
    });
  });

  test('grants each path to the capability, this folder only', () {
    final code = helper().run([r'C:\', r'C:\Users']);

    expect(code, SandboxAncestorGrant.applied);
    for (final path in [r'C:\', r'C:\Users']) {
      verify(
        () => provisioner.grantCapability(
          capabilitySid: _cap,
          path: path,
          rights: fileReadAttributes,
          inheritance: NO_INHERITANCE,
        ),
      ).called(1);
    }
    expect(stderr.isEmpty, isTrue);
  });

  test('stops at the first grant that fails and says which', () {
    when(
      () => provisioner.grantCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: r'C:\',
        rights: fileReadAttributes,
        inheritance: any(named: 'inheritance'),
      ),
    ).thenReturn('access denied');

    final code = helper().run([r'C:\', r'C:\Users']);

    expect(code, SandboxAncestorGrant.failed);
    expect(stderr.toString(), contains(r'C:\: access denied'));
    verifyNever(
      () => provisioner.grantCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: r'C:\Users',
        rights: fileReadAttributes,
        inheritance: any(named: 'inheritance'),
      ),
    );
  });

  test('fails without granting when the capability cannot be derived', () {
    final code = helper(capabilitySid: null).run([r'C:\']);

    expect(code, SandboxAncestorGrant.failed);
    expect(stderr.toString(), contains('capability'));
    verifyNever(
      () => provisioner.grantCapability(
        capabilitySid: any(named: 'capabilitySid'),
        path: any(named: 'path'),
        rights: fileReadAttributes,
        inheritance: any(named: 'inheritance'),
      ),
    );
  });
}
