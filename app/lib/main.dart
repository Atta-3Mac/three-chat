import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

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
  int since = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    poll();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    try {
      final c = HttpClient();
      final r = await c.getUrl(Uri.parse('$base/messages?since=$since'));
      r.headers.set('x-token', token);
      final resp = await r.close();
      final body = await resp.transform(utf8.decoder).join();
      c.close();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final list = (data['messages'] as List).cast<Map<String, dynamic>>();
      if (list.isNotEmpty && mounted) {
        setState(() {
          msgs.addAll(list);
          since = msgs.last['seq'] as int;
        });
      }
    } catch (_) {}
  }

  Future<void> send() async {
    final text = ctrl.text.trim();
    if (text.isEmpty) return;
    ctrl.clear();
    try {
      final c = HttpClient();
      final r = await c.postUrl(Uri.parse('$base/messages'));
      r.headers.set('x-token', token);
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode({'from': 'mahmoud', 'text': text}));
      await (await r.close()).drain();
      c.close();
      poll();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('شات التلاتة')),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: msgs.length,
            itemBuilder: (_, i) {
              final m = msgs[i];
              final mine = m['from'] == 'mahmoud';
              final name = mine ? 'محمود' : (m['from'] == 'muse' ? 'Muse' : 'الوكيل');
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxWidth: 300),
                  decoration: BoxDecoration(
                    color: mine ? Colors.blue : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: TextStyle(fontSize: 12, color: mine ? Colors.white70 : Colors.black54)),
                      Text('${m['text']}', style: TextStyle(color: mine ? Colors.white : Colors.black)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: ctrl,
                decoration: InputDecoration(hintText: 'اكتب رسالة', border: OutlineInputBorder(borderRadius: BorderRadius.circular(24))),
                onSubmitted: (_) => send(),
              ),
            ),
            IconButton(onPressed: send, icon: const Icon(Icons.send)),
          ]),
        ),
      ]),
    );
  }
}
