import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../core/errors.dart';
import '../core/store.dart';
import 'dav_account.dart';
import 'nextcloud.dart';
import 'saf_store.dart';

String _workingCopyBase =
    '${Directory.systemTemp.path}${Platform.pathSeparator}wordterm-gui';

/// Where working copies live (always an ordinary local folder). The system's
/// temp folder can be emptied by iOS/Android while the app is away, so [initPlatform]
/// switches to the app's own support folder.
String get workingCopyBase => _workingCopyBase;

/// Call once at start-up, before the app is shown.
Future<void> initPlatform() async {
  try {
    final dir = await getApplicationSupportDirectory();
    _workingCopyBase = '${dir.path}${Platform.pathSeparator}working-copies';
  } catch (_) {
    // keep the temp-folder default
  }
}

bool get isDesktop =>
    Platform.isLinux || Platform.isMacOS || Platform.isWindows;

bool get isAndroid => Platform.isAndroid;

/// Phones and tablets: touch first, no hardware shortcuts to rely on.
bool get isMobile => Platform.isAndroid || Platform.isIOS;

/// Why projects cannot be opened on this platform yet, or null if they can.
String? get unsupportedReason => null;

/// Asks for a folder: a path on desktop, an opaque folder handle on Android/iOS.
Future<String?> pickFolder({
  String? confirmText,
  String? initialDirectory,
}) =>
    isMobile
        ? SafStore.pickFolder()
        : getDirectoryPath(
            confirmButtonText: confirmText,
            initialDirectory: initialDirectory,
          );

/// A folder chosen by the user, as text that can be stored and shown: a path on
/// desktop, a "saf:..." descriptor (with the folder's name) on Android/iOS.
Future<String?> pickFolderDescriptor({String? confirmText}) async {
  final picked = await pickFolder(confirmText: confirmText);
  if (picked == null) return null;
  return (await storeForPicked(picked)).description;
}

/// Store for a recent-projects entry (path or "saf:..." text). On Android the
/// folder's display name is looked up if the entry does not have it yet.
Future<ProjectStore?> resolveStore(String descriptor) async {
  if (DavDescriptor.isDescriptor(descriptor)) return NextcloudStore.fromDescriptor(descriptor);
  if (SafStore.isDescriptor(descriptor)) return SafStore.decode(descriptor)?.withResolvedName();
  if (Platform.isAndroid && descriptor.startsWith('content://')) {
    return SafStore(descriptor).withResolvedName();
  }
  return DirStore(descriptor);
}

/// A store for a folder just returned by [pickFolder].
Future<ProjectStore> storeForPicked(String picked) async =>
    isMobile ? SafStore(picked).withResolvedName() : DirStore(picked);

/// Equal for entries that point at the same project (they can differ in the
/// saved folder name only).
String descriptorIdentity(String descriptor) =>
    DavDescriptor.decode(descriptor)?.identity ?? SafStore.decode(descriptor)?.identity ?? descriptor;

/// Short name for showing a recent-projects entry.
String labelForDescriptor(String descriptor) {
  final dav = DavDescriptor.decode(descriptor);
  if (dav != null) return dav.name;
  if (SafStore.isDescriptor(descriptor)) return SafStore.labelFor(descriptor);
  final parts = descriptor.split(Platform.pathSeparator).where((s) => s.isNotEmpty);
  return parts.isEmpty ? descriptor : parts.last;
}

/// Secondary line for a recent-projects entry.
String detailForDescriptor(String descriptor) {
  final dav = DavDescriptor.decode(descriptor);
  if (dav != null) {
    final host = Uri.tryParse(dav.account.server)?.host ?? dav.account.server;
    return 'Nextcloud: ${dav.account.user} @ $host / ${dav.path.join(' / ')}';
  }
  return SafStore.isDescriptor(descriptor) ? 'Folder on this device' : descriptor;
}

/// Is the recent entry obviously gone? (Only checkable for plain folders.)
bool descriptorMissing(String descriptor) =>
    !DavDescriptor.isDescriptor(descriptor) &&
    !SafStore.isDescriptor(descriptor) &&
    !Directory(descriptor).existsSync();

/// Creates the project folder [name] inside [parent] (a path, or on Android the
/// tree URI of the picked folder) and returns a store for it.
Future<ProjectStore> createProjectFolder(String parent, String name) async {
  if (isMobile) {
    // [parent] is a "saf:..." descriptor, or the raw handle from the picker.
    return SafStore.createChild(SafStore.decode(parent) ?? SafStore(parent), name);
  }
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
