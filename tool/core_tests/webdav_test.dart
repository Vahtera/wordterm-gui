// dart run tool/core_tests/webdav_test.dart <path to Examples folder>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:wordterm_gui/core/errors.dart';
import 'package:wordterm_gui/core/model.dart';
import 'package:wordterm_gui/core/project.dart';
import 'package:wordterm_gui/core/store.dart';
import 'package:wordterm_gui/core/webdav_store.dart';
import 'package:wordterm_gui/core/workspace.dart';
import 'package:wordterm_gui/core/dav_transport.dart';
import 'fake_dav.dart';

/// Fails the first [failures] requests (as a proxy would), then behaves.
class FlakyTransport implements DavTransport {
  FlakyTransport(this.inner, this.failures, {this.asStatus = 0});
  final IoDavTransport inner;
  int failures;
  final int asStatus; // 0 = throw a network error, otherwise answer with this status
  int resets = 0;

  @override
  void reset() {
    resets++;
    inner.reset();
  }

  @override
  Future<DavResponse> send(String method, Uri url,
      {Map<String, String> headers = const {}, List<int>? body}) async {
    if (failures > 0) {
      failures--;
      if (asStatus == 0) throw const SocketException('connection closed');
      return DavResponse(asStatus, const [], const {'server': 'cloudflare'});
    }
    return inner.send(method, url, headers: headers, body: body);
  }
}

int _fail = 0, _pass = 0;
void check(bool ok, String what) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
    stderr.writeln('FAIL: $what');
  }
}

void copyDir(String from, String to) {
  Directory(to).createSync(recursive: true);
  for (final e in Directory(from).listSync(recursive: true)) {
    final rel = e.path.substring(from.length + 1);
    if (e is Directory) {
      Directory('$to/$rel').createSync(recursive: true);
    } else if (e is File) {
      e.copySync('$to/$rel');
    }
  }
}

Future<void> main(List<String> args) async {
  final examples = args.isNotEmpty ? args[0] : 'Examples';
  final tmp = Directory.systemTemp.createTempSync('wt-dav-test-').path;
  final storage = '$tmp/storage'; // what the "server" serves (a user's file area)
  copyDir('$examples/Example', '$storage/Novels/Example');

  // Non-ASCII and spaces must survive URL encoding.
  Directory('$storage/Novels/Example/Örkki ja Ääkköset').createSync();
  File('$storage/Novels/Example/Örkki ja Ääkköset/Ürgurth & Co.txt').writeAsStringSync('ääkköset');

  final dav = FakeDav(storage);
  await dav.start();
  final transport = IoDavTransport();
  WebDavStore storeAt(String rel, {String password = 'secret'}) =>
      WebDavStore(root: dav.url(rel), user: 'anna', password: password, transport: transport);

  // ---- XML parsing variants ------------------------------------------------
  {
    const xml = '<D:multistatus xmlns:D="DAV:"><D:response><D:href>/a/b%20c/</D:href>'
        '<D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype>'
        '<D:getetag>"x&amp;y"</D:getetag></D:prop></D:propstat></D:response>'
        '<D:response><D:href>/a/b%20c/F%C3%B6%C3%B6.txt</D:href><D:propstat><D:prop>'
        '<D:resourcetype/><D:getcontentlength>5</D:getcontentlength>'
        '<D:getlastmodified>Mon</D:getlastmodified></D:prop></D:propstat></D:response></D:multistatus>';
    final r = parseMultistatus(xml);
    check(r.length == 2 && r[0].isDir && !r[1].isDir, 'multistatus: dir and file');
    check(r[0].segments.join('|') == 'a|b c', 'multistatus: decoded href');
    check(r[0].fingerprint == '"x&y"', 'multistatus: entity decoded etag');
    check(r[1].segments.last == 'Föö.txt', 'multistatus: utf-8 name');
    check(r[1].fingerprint == '5|Mon', 'multistatus: size|modified fallback');
    final plain = parseMultistatus(
        '<multistatus><response><href>/x/</href><propstat><prop><resourcetype><collection/></resourcetype></prop></propstat></response></multistatus>');
    check(plain.length == 1 && plain[0].isDir, 'multistatus: no namespace prefix');
  }

  // ---- basic store operations ----------------------------------------------
  final store = storeAt('Novels/Example');
  await store.checkAccess();
  check(true, 'checkAccess ok');

  final listed = await store.list();
  final local = await DirStore('$storage/Novels/Example').list();
  check(listed.length == local.length, 'list matches the folder (${listed.length} vs ${local.length})');
  check(listed.any((e) => e.path == 'Örkki ja Ääkköset/Ürgurth & Co.txt'), 'umlaut/space/& path listed');
  check(utf8.decode(await store.read('Örkki ja Ääkköset/Ürgurth & Co.txt')) == 'ääkköset',
      'file with umlauts and & in its path can be read');
  check(listed.any((e) => e.path.contains(' ')), 'name with a space listed');
  check(listed.where((e) => !e.isDir).every((e) => e.fingerprint != null), 'files have fingerprints');
  final aFile = listed.firstWhere((e) => !e.isDir && e.path.endsWith('.txt'));
  check((await store.read(aFile.path)).length ==
          File('$storage/Novels/Example/${aFile.path}').lengthSync(),
      'read returns the file');

  try {
    await storeAt('Novels/Example', password: 'wrong').checkAccess();
    check(false, 'bad password should fail');
  } on ProjectException catch (e) {
    check(e.message.contains('refused the login'), 'bad password message: ${e.message}');
  }
  try {
    await storeAt('Novels/Nope').checkAccess();
    check(false, 'missing folder should fail');
  } on ProjectException catch (e) {
    check(e.message.contains('Not found'), 'missing folder message: ${e.message}');
  }

  // mkdir (nested), write, delete rules
  await store.mkdir('New/Deep');
  check(Directory('$storage/Novels/Example/New/Deep').existsSync(), 'mkdir creates nested folders');
  await store.mkdir('New/Deep'); // already there: fine
  await store.write('New/Deep/a.txt', Uint8List.fromList([104, 105]));
  check(File('$storage/Novels/Example/New/Deep/a.txt').readAsStringSync() == 'hi', 'write creates a file');
  await store.write('New/Deep/a.txt', Uint8List.fromList([111]));
  check(File('$storage/Novels/Example/New/Deep/a.txt').readAsStringSync() == 'o', 'write replaces (shorter)');
  try {
    await store.delete('New');
    check(false, 'deleting a non-empty folder must be refused');
  } on ProjectException catch (e) {
    check(e.message.contains('not empty'), 'non-empty delete refused: ${e.message}');
  }
  check(File('$storage/Novels/Example/New/Deep/a.txt').existsSync(), 'refused delete removed nothing');
  await store.delete('New/Deep/a.txt');
  await store.delete('New/Deep');
  await store.delete('New');
  check(!Directory('$storage/Novels/Example/New').existsSync(), 'files then folders can be deleted');
  await store.delete('New'); // gone already: fine

  // ---- retries on transient trouble (proxy 520, dropped connections) --------
  {
    final flaky = FlakyTransport(transport, 2, asStatus: 520);
    final st = WebDavStore(
        root: dav.url('Novels/Example'), user: 'anna', password: 'secret',
        transport: flaky, retryDelay: Duration.zero);
    await st.checkAccess();
    check(flaky.resets == 2, 'two 520s are retried on fresh connections (resets=${flaky.resets})');

    final dropped = FlakyTransport(transport, 1);
    final st2 = WebDavStore(
        root: dav.url('Novels/Example'), user: 'anna', password: 'secret',
        transport: dropped, retryDelay: Duration.zero);
    check((await st2.list()).isNotEmpty, 'a dropped connection is retried');

    final broken = FlakyTransport(transport, 99, asStatus: 520);
    final st3 = WebDavStore(
        root: dav.url('Novels/Example'), user: 'anna', password: 'secret',
        transport: broken, retryDelay: Duration.zero);
    try {
      await st3.list();
      check(false, 'a permanent 520 must fail');
    } on ProjectException catch (e) {
      check(e.message.contains('HTTP 520') && e.message.contains('cloudflare') && e.message.contains('try again'),
          'permanent 520 explained: ${e.message}');
    }
  }

  // ---- the real editing flow over WebDAV -----------------------------------
  final base = '$tmp/sessions';
  dav.gets = 0;
  final ws = await Workspace.open(storeAt('Novels/Example'), tempBase: base);
  final filesInProject = listed.where((e) => !e.isDir).length;
  check(dav.gets == filesInProject, 'open downloads each file once (${dav.gets} of $filesInProject)');
  check(ws.current != null, 'workspace opened over WebDAV');

  // no-change save does not re-download anything
  dav.gets = 0;
  await ws.save();
  check(dav.gets == 0, 'a save with nothing changed downloads nothing (${dav.gets})');

  // edit + structure change, then save: only changed files travel
  final cur = ws.current!;
  ws.setText('über words over webdav');
  final newCh = ws.addChapter('', 'Via Dav');
  ws.addScene(newCh.chapter, 'First');
  dav.gets = 0;
  dav.puts = 0;
  await ws.save();
  check(File(Project.sceneFile('$storage/Novels/Example', cur)).readAsStringSync() == 'über words over webdav',
      'edited scene reached the server (utf-8 intact)');
  check(File('$storage/Novels/Example/Via Dav/First.txt').existsSync(), 'new chapter + scene created');
  check(dav.puts <= 4, 'only changed files are uploaded (${dav.puts} PUTs)');
  check(dav.gets <= 4, 'few downloads after saving (${dav.gets} GETs)');
  check(Project.load('$storage/Novels/Example').meta.chapters.any((c) => c.name == 'Via Dav'),
      'server copy is a valid project');
  check(!ws.hasUnsavedChanges, 'clean after save');

  // two saves at once share one run (a double tap must not upload twice)
  ws.setText('double tap');
  dav.puts = 0;
  final s1 = ws.save();
  final s2 = ws.save();
  check(identical(s1, s2) || ws.isSaving, 'second save joins the running one');
  await Future.wait([s1, s2]);
  check(dav.puts <= 2, 'one upload run for two save calls (${dav.puts} PUTs)');

  // delete over WebDAV (scene, then empty chapter)
  ws.delete(const SceneRef('Via Dav', 'First'));
  ws.delete(const SceneRef('Via Dav'));
  await ws.save();
  check(!Directory('$storage/Novels/Example/Via Dav').existsSync(), 'deleted chapter is gone on the server');

  // someone else changes a file (the terminal app, another device)
  await Future<void>.delayed(const Duration(milliseconds: 30));
  final victim = File(Project.sceneFile('$storage/Novels/Example', cur));
  victim.writeAsStringSync('changed by someone else, longer text');
  ws.setText('my version');
  var refused = false;
  try {
    await ws.save();
  } on OriginalChangedException {
    refused = true;
  }
  check(refused, 'outside change detected through ETags');
  await ws.save(force: true);
  check(victim.readAsStringSync() == 'my version', 'forced save overwrites');

  // foreign files in the project folder survive
  File('$storage/Novels/Example/notes.md').writeAsStringSync('keep');
  ws.setText('again');
  await ws.save(force: true);
  check(File('$storage/Novels/Example/notes.md').existsSync(), 'foreign files untouched');

  // new project straight into an empty WebDAV folder
  Directory('$storage/Novels/Fresh').createSync();
  final nw = await Workspace.createNew(storeAt('Novels/Fresh'),
      name: 'Fresh', author: 'A', tempBase: base);
  nw.setText('hello');
  await nw.save();
  check(File('$storage/Novels/Fresh/Chapter1/Scene1.txt').readAsStringSync() == 'hello',
      'new project created over WebDAV');

  ws.dispose();
  nw.dispose();
  transport.close();
  await dav.stop();
  Directory(tmp).deleteSync(recursive: true);
  stdout.writeln('passed: $_pass, failed: $_fail');
  exit(_fail == 0 ? 0 : 1);
}
