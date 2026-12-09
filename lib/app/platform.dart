import 'dart:io';

import 'package:file_selector/file_selector.dart';

import '../core/errors.dart';
import '../core/store.dart';
import 'saf_store.dart';

/// Where working copies live (always an ordinary local folder).
String get workingCopyBase =>
    '${Directory.systemTemp.path}${Platform.pathSeparator}wordterm-gui';

bool get isDesktop =>
    Platform.isLinux || Platform.isMacOS || Platform.isWindows;

bool get isAndroid => Platform.isAndroid;

/// Phones and tablets: touch first, no hardware shortcuts to rely on.
bool get isMobile => Platform.isAndroid || Platform.isIOS;

/// Why projects cannot be opened on this platform yet, or null if they can.
String? get unsupportedReason => Platform.isIOS
    ? 'Opening and saving projects on iOS and iPadOS is not available yet.'
    : null;

/// Asks for a folder: a path on desktop, a document-tree URI on Android.
Future<String?> pickFolder({String? confirmText}) =>
    isAndroid ? SafStore.pickFolder() : getDirectoryPath(confirmButtonText: confirmText);

/// Store for a recent-projects entry (path or "saf:..." text). On Android the
/// folder's display name is looked up if the entry does not have it yet.
Future<ProjectStore?> resolveStore(String descriptor) async {
  if (SafStore.isDescriptor(descriptor)) return SafStore.decode(descriptor)?.withResolvedName();
  if (isAndroid && descriptor.startsWith('content://')) {
    return SafStore(descriptor).withResolvedName();
  }
  return DirStore(descriptor);
}

/// A store for a folder just returned by [pickFolder].
Future<ProjectStore> storeForPicked(String picked) async =>
    isAndroid ? SafStore(picked).withResolvedName() : DirStore(picked);

/// Equal for entries that point at the same project (they can differ in the
/// saved folder name only).
String descriptorIdentity(String descriptor) =>
    SafStore.decode(descriptor)?.identity ?? descriptor;

/// Short name for showing a recent-projects entry.
String labelForDescriptor(String descriptor) {
  if (SafStore.isDescriptor(descriptor)) return SafStore.labelFor(descriptor);
  final parts = descriptor.split(Platform.pathSeparator).where((s) => s.isNotEmpty);
  return parts.isEmpty ? descriptor : parts.last;
}

/// Secondary line for a recent-projects entry.
String detailForDescriptor(String descriptor) =>
    SafStore.isDescriptor(descriptor) ? 'Android folder' : descriptor;

/// Is the recent entry obviously gone? (Only checkable for plain folders.)
bool descriptorMissing(String descriptor) =>
    !SafStore.isDescriptor(descriptor) && !Directory(descriptor).existsSync();

/// Creates the project folder [name] inside [parent] (a path, or on Android the
/// tree URI of the picked folder) and returns a store for it.
Future<ProjectStore> createProjectFolder(String parent, String name) async {
  if (isAndroid) return SafStore.createChild(parent, name);
  if (!Directory(parent).existsSync()) {
    throw ProjectException('The folder does not exist: $parent');
  }
  final target = '$parent${Platform.pathSeparator}$name';
  if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
    throw ProjectException('$target already exists; not overwriting.');
  }
  Directory(target).createSync();
  return DirStore(target);
}

/// Removes a project folder created by [createProjectFolder] after a failure.
Future<void> discardProjectFolder(ProjectStore store) async {
  if (store is DirStore) {
    try {
      Directory(store.path).deleteSync(recursive: true);
    } catch (_) {}
  }
}
