import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/api.dart';

/// The rider's weeks: what was collected, the GelloRide share, and what the rider keeps.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  late Future<Map<String, dynamic>> _data = _load();

  Future<Map<String, dynamic>> _load() async {
    final r = await Api.call('GET', '/driver/earnings') as Map;
    return Map<String, dynamic>.from(r);
  }

  String _label(String ymd) {
    final s = DateTime.parse(ymd);
    final e = s.add(const Duration(days: 6));
    const m = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${m[s.month - 1]} ${s.day} – ${m[e.month - 1]} ${e.day}';
  }

  Widget _row(String a, String b, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            a,
            style: TextStyle(
              color: bold ? Brand.deep : Brand.muted,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        Text(
          b,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            fontSize: bold ? 18 : 15,
            color: color ?? Brand.deep,
          ),
        ),
      ],
    ),
  );

  Widget _week(Map<String, dynamic> w, int pct, {required bool current}) {
    int n(String k) => (w[k] as num).toInt();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  current ? 'This week' : _label(w['week'] as String),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: Brand.deep,
                  ),
                ),
                const Spacer(),
                Text(
                  '${n('trips')} trip${n('trips') == 1 ? '' : 's'}',
                  style: const TextStyle(color: Brand.muted),
                ),
              ],
            ),
            if (current)
              Text(
                _label(w['week'] as String),
                style: const TextStyle(color: Brand.muted, fontSize: 12),
              ),
            const Divider(),
            _row('Collected from customers', '₱${n('fares')}'),
            _row('Less: service fees', '- ₱${n('serviceFees')}'),
            _row('Your income', '₱${n('income')}', bold: true),
            _row('Less: GelloRide share ($pct%)', '- ₱${n('adminFee')}'),
            const Divider(),
            _row('You keep', '₱${n('keep')}', bold: true, color: Brand.blue),
            const SizedBox(height: 6),
            Text(
              'Pay GelloRide ₱${n('owes')} for the week '
              '(service fees ₱${n('serviceFees')} + share ₱${n('adminFee')}).',
              style: const TextStyle(color: Brand.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My earnings')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load your earnings.'),
                    TextButton(
                      onPressed: () => setState(() => _data = _load()),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final pct = (snap.data!['adminFeePct'] as num).toInt();
          final weeks = (snap.data!['weeks'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _data = _load());
              await _data;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Weeks run Monday to Sunday. Your income is the fares '
                  'collected without the service fee. GelloRide takes a share '
                  'of that income each week.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < weeks.length; i++)
                  _week(weeks[i], pct, current: i == 0),
              ],
            ),
          );
        },
      ),
    );
  }
}
