import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32_dart/src/bindings/jobs.dart';
import 'package:win32_dart/src/text.dart';
import 'package:win32_dart/src/win32_handle.dart';

/// Owns one generation of confined processes, including their descendants.
interface class ProcessJob {
  ProcessJob._(this._handle);
  final Win32Handle _handle;

  /// Creates a fresh job, rejecting collisions. The owner handle is private.
  static ProcessJob? create([String? name]) {
    GetLastError();
    final handle = name == null
        ? CreateJobObjectW(nullptr, nullptr)
        : withWideString(name, (pointer) {
            final job = CreateJobObjectW(nullptr, pointer);
            if (job != nullptr && GetLastError() == ERROR_ALREADY_EXISTS) {
              CloseHandle(job);
              return nullptr;
            }
            return job;
          });
    if (handle == nullptr) return null;
    final configured = using((arena) {
      final limits = arena<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>();
      limits.ref.BasicLimitInformation.LimitFlags =
          JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
      return SetInformationJobObject(
            handle,
            JOBOBJECTINFOCLASS.JobObjectExtendedLimitInformation,
            limits.cast(),
            sizeOf<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>(),
          ) !=
          0;
    });
    if (!configured) {
      CloseHandle(handle);
      return null;
    }
    return ProcessJob._(Win32Handle(handle));
  }

  /// A short-lived, non-inheritable handle for the spawn attribute.
  static Win32Handle openForSpawn(String name) => Win32Handle(
    withWideString(
      name,
      (pointer) => OpenJobObjectW(JOB_OBJECT_ASSIGN_PROCESS, 0, pointer),
    ),
  );

  /// A failed query must never authorize reclamation.
  bool get idle => using((arena) {
    final info = arena<JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>();
    return QueryInformationJobObject(
              _handle,
              JOBOBJECTINFOCLASS.JobObjectBasicAccountingInformation,
              info.cast(),
              sizeOf<JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>(),
              nullptr,
            ) !=
            0 &&
        info.ref.ActiveProcesses == 0;
  });

  /// Non-inheritable handle retained by the owner until teardown.
  Win32Handle get handle => _handle;

  /// Stops the process tree and releases ownership.
  bool close() {
    final stopped = TerminateJobObject(_handle, 1) != 0 || idle;
    return CloseHandle(_handle) != 0 && stopped;
  }
}
