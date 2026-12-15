// ignore_for_file: avoid_relative_lib_imports
// dart run tool/core_tests/dav_account_test.dart
import 'dart:io';

import '../../lib/app/dav_account.dart';

int _fail = 0, _pass = 0;
void check(bool ok, String what) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
    stderr.writeln('FAIL: $what');
  }
}

void main() {
  check(DavAccount.normalizeServer('cloud.example.com') == 'https://cloud.example.com', 'adds https');
  check(DavAccount.normalizeServer(' https://cloud.example.com/ ') == 'https://cloud.example.com', 'trims, drops slash');
  check(DavAccount.normalizeServer('https://h.example/nextcloud/') == 'https://h.example/nextcloud', 'keeps sub-path');
  check(DavAccount.normalizeServer('https://h.example/remote.php/dav/files/anna/') == 'https://h.example',
      'cuts a pasted WebDAV address');
  check(DavAccount.normalizeServer('https://h.example/nextcloud/remote.php/webdav') == 'https://h.example/nextcloud',
      'cuts the legacy webdav address, keeps sub-path');
  check(DavAccount.normalizeServer('https://h.example:8443') == 'https://h.example:8443', 'keeps the port');
  check(DavAccount.normalizeServer('') == null && DavAccount.normalizeServer('ftp://x') == null, 'rejects junk');

  const a = DavAccount('https://h.example/nextcloud', 'anna');
  check(a.filesRoot(['Novels', 'My Book', 'Ö']).toString() ==
          'https://h.example/nextcloud/remote.php/dav/files/anna/Novels/My%20Book/%C3%96',
      'files root encodes segments: ${a.filesRoot(['Novels', 'My Book', 'Ö'])}');
  check(a.filesRoot().toString() == 'https://h.example/nextcloud/remote.php/dav/files/anna',
      'files root without path');

  const d = DavDescriptor(a, ['Novels', 'Example']);
  final back = DavDescriptor.decode(d.encode())!;
  check(back.account.server == a.server && back.account.user == 'anna', 'descriptor round trip: account');
  check(back.path.join('/') == 'Novels/Example' && back.name == 'Example', 'descriptor round trip: path');
  check(DavDescriptor.decode('dav:%%%') == null && DavDescriptor.decode('/home/x') == null, 'bad descriptors rejected');

  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
