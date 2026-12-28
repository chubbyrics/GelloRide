import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/alerts.dart';
import '../services/api.dart';
import '../services/chat.dart';

/// Temporary chat for one trip. Nothing is kept after the trip ends.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.bookingId,
    required this.otherName,
    required this.asDriver,
  });
  final String bookingId;
  final String otherName;
  final bool asDriver;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messages = <ChatMessage>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  bool _closed = false;
  bool _sending = false;
  bool _busy = false;

  /// Fast replies, so nobody has to type while riding.
  List<String> get _quick => widget.asDriver
      ? const ['I am here', 'On my way', 'Where exactly are you?']
      : const [
          'I am at the pickup point',
          'Please wait, I am coming',
          'Where are you now?',
        ];

  @override
  void initState() {
    super.initState();
    AlertWatcher.openChat = widget.bookingId;
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _fetch());
  }

  @override
  void dispose() {
    AlertWatcher.openChat = null;
    _timer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _add(Iterable<ChatMessage> fresh) {
    final known = _messages.map((m) => m.id).toSet();
    final added = fresh.where((m) => !known.contains(m.id)).toList();
    if (added.isEmpty) return;
    setState(() => _messages.addAll(added));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _fetch() async {
    if (_busy || _closed) return;
    _busy = true;
    try {
      final after = _messages.isEmpty ? 0 : _messages.last.id;
      _add(await Chat.list(widget.bookingId, after: after));
    } on ApiError catch (e) {
      // 403 or 404: the trip ended, so the chat is gone.
      if ((e.status == 403 || e.status == 404) && mounted) {
        setState(() => _closed = true);
        _timer?.cancel();
      }
    } catch (_) {}
    _busy = false;
  }

  Future<void> _send(String text) async {
    final body = text.trim();
    if (body.isEmpty || _sending || _closed) return;
    setState(() => _sending = true);
    try {
      _add([await Chat.send(widget.bookingId, body)]);
      _input.clear();
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  Widget _bubble(ChatMessage m) => Align(
    alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.75,
      ),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: m.mine ? Brand.blue : Brand.ice,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        m.body,
        style: TextStyle(color: m.mine ? Colors.white : Brand.deep),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.otherName)),
    body: Column(
      children: [
        Container(
          width: double.infinity,
          color: Brand.peach,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: const Text(
            'This chat is deleted when the trip ends. Do not share passwords or card numbers.',
            style: TextStyle(fontSize: 12, color: Brand.deep),
          ),
        ),
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: Text(
                    _closed ? 'This chat is closed.' : 'Say hi to start.',
                    style: const TextStyle(color: Brand.muted),
                  ),
                )
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  children: [for (final m in _messages) _bubble(m)],
                ),
        ),
        if (_closed)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'The trip has ended, so the chat is closed.',
              style: TextStyle(color: Brand.accent),
            ),
          )
        else ...[
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final q in _quick)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(q),
                      onPressed: () => _send(q),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                4,
                12,
                MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _sending ? null : () => _send(_input.text),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
