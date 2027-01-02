import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

final httpClient = HttpClient();
const base = 'https://three-chat-production.up.railway.app';
const token = 'bb03cb881f1aa280f1bed68316b4c4277cde4377ff769498';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: const Chat(),
  );
}

class Chat extends StatefulWidget {
  const Chat({super.key});
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final msgs = <Map<String, dynamic>>[];
  final ctrl = TextEditingController();
  final scroll = ScrollController();
  int since = 0;
  bool polling = false;
  final pending = <String>[];
  final recorder = AudioRecorder();
  bool recording = false;
  Timer? timer;
  WebSocket? ws;

  @override
  void initState() {
    super.initState();
    loadCache();
    poll();
    connectWs();
    timer = Timer.periodic(const Duration(seconds: 2), (_) {
      poll();
      if (pending.isNotEmpty) flushPending();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<File> cacheFile() async =>
      File('${(await getApplicationDocumentsDirectory()).path}/msgs.json');

  Future<void> loadCache() async {
    try {
      final list = (jsonDecode(
        await (await cacheFile()).readAsString(),
      ) as List).cast<Map<String, dynamic>>();
      if (mounted && msgs.isEmpty) {
        setState(() {
          msgs.addAll(list);
          since = msgs.isEmpty ? 0 : msgs.last['seq'] as int;
        });
      }
    } catch (_) {}
  }

  Future<void> connectWs() async {
    try {
      ws = await WebSocket.connect('wss://three-chat-production.up.railway.app/ws?token=$token');
      ws!.listen((data) {
        try {
          final m = jsonDecode(data as String) as Map<String, dynamic>;
          if (m['seq'] != null && (m['seq'] as int) > since && mounted) {
            setState(() { msgs.add(m); since = m['seq'] as int; });
            WidgetsBinding.instance.addPostFrameCallback((_) { if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent); });
          }
        } catch (_) {}
      }, onDone: () => Future.delayed(const Duration(seconds: 1), connectWs), onError: (_) => Future.delayed(const Duration(seconds: 1), connectWs));
    } catch (_) { Future.delayed(const Duration(seconds: 1), connectWs); }
  }

  Future<void> poll() async {
    if (polling) return;
    polling = true;
    try {
      final c = httpClient;
      final r = await c.getUrl(
        Uri.parse('$base/messages?since=$since&wait=20000'),
      );
      r.headers.set('x-token', token);
      final resp = await r.close();
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final list = (data['messages'] as List).cast<Map<String, dynamic>>();
      if (list.isNotEmpty && mounted) {
        setState(() {
          for (final m in list) { if (!msgs.any((x) => x['seq'] == m['seq'])) msgs.add(m); }
          since = msgs.last['seq'] as int;
        });
        cacheFile().then((f) => f.writeAsString(jsonEncode(msgs)));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (scroll.hasClients) {
            scroll.jumpTo(scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (_) {}
    polling = false;
  }

  Future<void> send() async {
    final text = ctrl.text.trim();
    if (text.isEmpty) return;
    ctrl.clear();
    pending.add(text);
    await flushPending();
  }

  Future<void> flushPending() async {
    while (pending.isNotEmpty) {
      final text = pending.first;
      try {
        final c = httpClient;
        final r = await c.postUrl(Uri.parse('$base/messages'));
        r.headers.set('x-token', token);
        r.headers.contentType = ContentType.json;
        r.write(jsonEncode({'from': 'mahmoud', 'text': text}));
        await (await r.close()).drain();
          pending.removeAt(0);
      } catch (_) {
        break;
      }
    }
    poll();
  }

  Future<void> toggleRecord() async {
    if (!recording) {
      if (await recorder.hasPermission()) {
        final path = '${(await getTemporaryDirectory()).path}/voice.m4a';
        await recorder.start(const RecordConfig(), path: path);
        setState(() => recording = true);
      }
    } else {
      final path = await recorder.stop();
      setState(() => recording = false);
      if (path == null) return;
      final f = File(path);
      final c = httpClient;
      final r = await c.postUrl(Uri.parse('$base/files?name=voice.m4a'));
      r.headers.set('x-token', token);
      await r.addStream(f.openRead());
      final body = await (await r.close()).transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      pending.add('🎤 رسالة صوتية\n$base${data['url']}');
      flushPending();
    }
  }

  Future<void> sendFile() async {
    final picked = await FilePicker.platform.pickFiles();
    if (picked == null || picked.files.single.path == null) return;
    final f = File(picked.files.single.path!);
    final name = picked.files.single.name;
    try {
      final c = httpClient;
      final r = await c.postUrl(
        Uri.parse('$base/files?name=${Uri.encodeComponent(name)}'),
      );
      r.headers.set('x-token', token);
      await r.addStream(f.openRead());
      final resp = await r.close();
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final r2 = await httpClient.postUrl(Uri.parse('$base/messages'));
      r2.headers.set('x-token', token);
      r2.headers.contentType = ContentType.json;
      r2.write(
        jsonEncode({
          'from': 'mahmoud',
          'text': '📎 $name\n$base${data['url']}',
        }),
      );
      await (await r2.close()).drain();
      poll();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('شات التلاتة'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () async {
              final q = await showDialog<String>(
                context: context,
                builder: (c) {
                  final tc = TextEditingController();
                  return AlertDialog(
                    content: TextField(controller: tc, autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, tc.text),
                        child: const Text('ابحث'),
                      ),
                    ],
                  );
                },
              );
              if (q == null || q.isEmpty) return;
              final i = msgs.indexWhere((m) => '${m['text']}'.contains(q));
              if (i >= 0 && scroll.hasClients) {
                scroll.jumpTo(i * 80.0);
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.all(12),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final m = msgs[i];
                  final mine = m['from'] == 'mahmoud';
                  final name = mine
                      ? 'محمود'
                      : (m['from'] == 'muse'
                            ? 'Muse'
                            : (m['from'] == 'chatgpt' ? 'ChatGPT' : (m['from'] == 'agent2' ? 'انستنكت 2' : 'الوكيل')));
                  return GestureDetector(
                    onDoubleTap: () {
                      ctrl.text = '↩ ${m['text']}\n';
                    },
                    onTap: () {
                      final t = '${m['text']}';
                      final i = t.indexOf('http');
                      if (i >= 0)
                        launchUrl(
                          Uri.parse(t.substring(i).trim()),
                          mode: LaunchMode.externalApplication,
                        );
                    },
                    onLongPress: () {
                      Clipboard.setData(ClipboardData(text: '${m['text']}'));
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(const SnackBar(content: Text('اتنسخت')));
                    },
                    child: Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(12),
                        constraints: const BoxConstraints(maxWidth: 300),
                        decoration: BoxDecoration(
                          color: mine
                              ? Colors.blue
                              : (m['from'] == 'muse'
                                    ? Colors.green.shade100
                                    : (m['from'] == 'agent2' ? Colors.purple.shade100 : Colors.orange.shade100)),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 12,
                                color: (mine || m['from'] == 'chatgpt')
                                    ? Colors.white70
                                    : Colors.black54,
                              ),
                            ),
                            if (mine) const Text('✓✓', style: TextStyle(fontSize: 11, color: Colors.white70)),
                            Text(
                              '${m['text']}',
                              style: TextStyle(
                                color: (mine || m['from'] == 'chatgpt')
                                    ? Colors.white
                                    : Colors.black,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      maxLines: 5,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: 'اكتب رسالة',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onSubmitted: (_) => send(),
                    ),
                  ),
                  IconButton(
                    onPressed: toggleRecord,
                    icon: Icon(recording ? Icons.stop : Icons.mic),
                  ),
                  IconButton(
                    onPressed: sendFile,
                    icon: const Icon(Icons.attach_file),
                  ),
                  IconButton(onPressed: send, icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
