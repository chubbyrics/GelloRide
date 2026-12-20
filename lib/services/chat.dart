import 'api.dart';

class ChatMessage {
  const ChatMessage(this.id, this.mine, this.body, this.at);
  final int id;
  final bool mine;
  final String body;
  final DateTime at;

  factory ChatMessage.fromApi(Map<String, dynamic> j) => ChatMessage(
    (j['id'] as num).toInt(),
    j['mine'] == true,
    j['body'] as String,
    DateTime.tryParse((j['at'] as String?) ?? '')?.toLocal() ?? DateTime.now(),
  );
}

/// Chat between the customer and the rider of one trip. The server deletes it
/// when the trip ends.
class Chat {
  static Future<List<ChatMessage>> list(
    String bookingId, {
    int after = 0,
  }) async {
    final j = await Api.call(
      'GET',
      '/bookings/$bookingId/messages?after=$after',
    ) as List;
    return [
      for (final m in j)
        ChatMessage.fromApi(Map<String, dynamic>.from(m as Map)),
    ];
  }

  static Future<ChatMessage> send(String bookingId, String body) async {
    final j = await Api.call(
      'POST',
      '/bookings/$bookingId/messages',
      body: {'body': body},
    ) as Map;
    return ChatMessage.fromApi(Map<String, dynamic>.from(j));
  }
}
