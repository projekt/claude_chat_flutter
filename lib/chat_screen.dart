import 'dart:async';

import 'package:flutter/material.dart';

import 'claude_client.dart';

/// Formats a token count with thousands separators, e.g. 12345 -> "12,345".
String formatTokens(int n) => n.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.client});

  final ClaudeClient client;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messages = <ChatMessage>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  String? _error;

  // Live count of what the next send would cost in input tokens.
  Timer? _countDebounce;
  int _countRequest = 0;
  int? _draftTokens;

  @override
  void initState() {
    super.initState();
    _input.addListener(_scheduleCount);
  }

  /// Counts the conversation plus the draft, 600 ms after typing stops.
  void _scheduleCount() {
    _countDebounce?.cancel();
    final draft = _input.text.trim();
    if (draft.isEmpty || _sending) {
      _countRequest++; // Discard any count still in flight.
      if (_draftTokens != null) setState(() => _draftTokens = null);
      return;
    }
    _countDebounce = Timer(const Duration(milliseconds: 600), () async {
      final request = ++_countRequest;
      try {
        final tokens = await widget.client.countTokens([
          ..._messages,
          ChatMessage(role: 'user', text: draft),
        ]);
        if (mounted && request == _countRequest) {
          setState(() => _draftTokens = tokens);
        }
      } catch (_) {
        // The count is only a hint; a failure shouldn't interrupt the chat.
        if (mounted && request == _countRequest) {
          setState(() => _draftTokens = null);
        }
      }
    });
  }

  TokenUsage get _sessionUsage => _messages
      .map((m) => m.usage)
      .whereType<TokenUsage>()
      .fold(const TokenUsage(), (a, b) => a + b);

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;

    final reply = ChatMessage(role: 'assistant', text: '');
    setState(() {
      _messages.add(ChatMessage(role: 'user', text: text));
      _sending = true;
      _error = null;
      _input.clear();
    });
    _scrollToEnd();

    // Send the history *before* adding the empty assistant placeholder.
    final history = List<ChatMessage>.of(_messages);
    setState(() => _messages.add(reply));

    try {
      final stream = widget.client.streamReply(
        history,
        onUsage: (usage) => setState(() => reply.usage = usage),
      );
      await for (final chunk in stream) {
        setState(() => reply.text += chunk);
        _scrollToEnd();
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
        // Drop the failed exchange so the history stays valid for the API.
        _messages.remove(reply);
        _messages.removeLast();
        _input.text = text;
      });
    } finally {
      setState(() => _sending = false);
      // Recount any draft typed (or restored after an error) meanwhile.
      _scheduleCount();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _newChat() {
    if (_sending) return;
    setState(() {
      _messages.clear();
      _error = null;
    });
    _scheduleCount();
  }

  @override
  void dispose() {
    _countDebounce?.cancel();
    _input.dispose();
    _scroll.dispose();
    widget.client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Claude Chat'),
        actions: [
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _newChat,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.auto_awesome, color: scheme.primary),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Ask Claude anything. Replies stream in as '
                                'they are written, and the whole conversation '
                                'is sent with every message.',
                                style:
                                    TextStyle(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: _messages.length,
                      itemBuilder: (context, i) =>
                          _MessageBubble(message: _messages[i]),
                    ),
            ),
            if (_error != null)
              Container(
                width: double.infinity,
                color: scheme.errorContainer,
                padding: const EdgeInsets.all(8),
                child: Text(
                  _error!,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            _TokenBar(draftTokens: _draftTokens, session: _sessionUsage),
            _InputBar(controller: _input, sending: _sending, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.role == 'user';

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isUser
                ? scheme.primaryContainer
                : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: message.text.isEmpty
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SelectableText(message.text),
                    if (message.usage case final usage?)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${formatTokens(usage.inputTokens)} in · '
                          '${formatTokens(usage.outputTokens)} out',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// One line above the input: the next send's input cost and the session total.
class _TokenBar extends StatelessWidget {
  const _TokenBar({required this.draftTokens, required this.session});

  final int? draftTokens;
  final TokenUsage session;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final hasSession = session.inputTokens > 0 || session.outputTokens > 0;
    if (draftTokens == null && !hasSession) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              draftTokens == null
                  ? ''
                  : 'Next send: ${formatTokens(draftTokens!)} input tokens',
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              hasSession
                  ? 'Conversation: ${formatTokens(session.inputTokens)} in · '
                        '${formatTokens(session.outputTokens)} out'
                  : '',
              style: style,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: const InputDecoration(
                hintText: 'Message Claude…',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Send',
            onPressed: sending ? null : onSend,
            icon: sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_upward),
          ),
        ],
      ),
    );
  }
}
