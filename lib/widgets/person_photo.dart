import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/api.dart';

/// The selfie of the rider (or customer) on a trip. The server only shows it
/// to the two people on that trip.
class PersonPhoto extends StatefulWidget {
  const PersonPhoto({
    super.key,
    required this.bookingId,
    required this.who,
    this.size = 52,
  });
  final String bookingId;

  /// 'driver' or 'customer'.
  final String who;
  final double size;

  @override
  State<PersonPhoto> createState() => _PersonPhotoState();
}

class _PersonPhotoState extends State<PersonPhoto> {
  late final Future<Map<String, String>> _headers = Api.authHeaders();

  Widget get _fallback => CircleAvatar(
    radius: widget.size / 2,
    backgroundColor: Brand.ice,
    child: Icon(Icons.person, color: Brand.blue, size: widget.size * 0.6),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, String>>(
    future: _headers,
    builder: (context, snap) {
      if (!snap.hasData) return _fallback;
      return ClipOval(
        child: Image.network(
          '$apiUrl/bookings/${widget.bookingId}/photo/${widget.who}',
          headers: snap.data,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => _fallback,
        ),
      );
    },
  );
}
