import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/api.dart';

/// The rider's money. Two dashboards, each by day, week or month:
///  1. Earnings: what the rider earned.
///  2. Service fee and GelloRide share: the service fees plus the 18%.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  String _period = 'day';
  late Future<Map<String, dynamic>> _data = _load();

  Future<Map<String, dynamic>> _load() async {
    final r = await Api.call('GET', '/driver/earnings?period=$_period') as Map;
    return Map<String, dynamic>.from(r);
  }

  void _setPeriod(String p) {
    if (p == _period) return;
    setState(() {
      _period = p;
      _data = _load();
    });
  }

  static const _months = [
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

  String _label(String ymd, int index) {
    final s = DateTime.parse(ymd);
    switch (_period) {
      case 'day':
        return index == 0 ? 'Today' : '${_months[s.month - 1]} ${s.day}';
      case 'week':
        final e = s.add(const Duration(days: 6));
        final range =
            '${_months[s.month - 1]} ${s.day} – ${_months[e.month - 1]} ${e.day}';
        return index == 0 ? 'This week · $range' : range;
      default:
        return index == 0
            ? 'This month · ${_months[s.month - 1]} ${s.year}'
            : '${_months[s.month - 1]} ${s.year}';
    }
  }

  int _n(Map<String, dynamic> m, String k) => (m[k] as num).toInt();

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

  Widget _header(String title, int trips) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            color: Brand.deep,
          ),
        ),
      ),
      Text(
        '$trips trip${trips == 1 ? '' : 's'}',
        style: const TextStyle(color: Brand.muted),
      ),
    ],
  );

  /// Dashboard 1: what the rider earned.
  Widget _earningsView(List<Map<String, dynamic>> rows) {
    final now = rows.first;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Brand.blue,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _label(now['start'] as String, 0),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Total earnings',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                Text(
                  '₱${_n(now, 'income')}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  '${_n(now, 'trips')} trip${_n(now, 'trips') == 1 ? '' : 's'}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < rows.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _header(
                    _label(rows[i]['start'] as String, i),
                    _n(rows[i], 'trips'),
                  ),
                  const Divider(),
                  _row('Fares collected', '₱${_n(rows[i], 'fares')}'),
                  _row(
                    'Total earnings',
                    '₱${_n(rows[i], 'income')}',
                    bold: true,
                  ),
                ],
              ),
            ),
          ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text(
            'Total earnings are the fares you collected without the GelloRide '
            'service fee. The service fee and the GelloRide share are on the '
            'next tab.',
            style: TextStyle(color: Brand.muted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  /// Dashboard 2: service fee and the GelloRide share, with total earnings.
  Widget _shareView(List<Map<String, dynamic>> rows, int pct) {
    final now = rows.first;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Brand.deep,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _label(now['start'] as String, 0),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 4),
                Text(
                  _n(now, 'owes') < 0
                      ? 'GelloRide pays you'
                      : 'You pay GelloRide',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
                Text(
                  '₱${_n(now, 'owes').abs()}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  pct == 0
                      ? 'Service fees only. No GelloRide share during the pilot.'
                      : 'Service fees ₱${_n(now, 'serviceFees')} + $pct% share ₱${_n(now, 'adminFee')}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < rows.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _header(
                    _label(rows[i]['start'] as String, i),
                    _n(rows[i], 'trips'),
                  ),
                  const Divider(),
                  _row('Fares collected', '₱${_n(rows[i], 'fares')}'),
                  _row('Service fees', '₱${_n(rows[i], 'serviceFees')}'),
                  _row(
                    'Total earnings',
                    '₱${_n(rows[i], 'income')}',
                    bold: true,
                  ),
                  _row(
                    'GelloRide share ($pct%)',
                    '₱${_n(rows[i], 'adminFee')}',
                  ),
                  const Divider(),
                  if (_n(rows[i], 'discounts') > 0)
                    _row(
                      'Less promo GelloRide pays you',
                      '-₱${_n(rows[i], 'discounts')}',
                    ),
                  _row(
                    _n(rows[i], 'owes') < 0
                        ? 'GelloRide pays you'
                        : 'Pay GelloRide',
                    '₱${_n(rows[i], 'owes').abs()}',
                    bold: true,
                  ),
                  _row(
                    'You keep',
                    '₱${_n(rows[i], 'keep')}',
                    bold: true,
                    color: Brand.blue,
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'The service fee helps maintain the GelloRide app. The $pct% share '
            'is taken from your total earnings. Pay GelloRide = service fees + '
            'share.',
            style: const TextStyle(color: Brand.muted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My earnings'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Earnings'),
              Tab(text: 'Service fee & share'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'day', label: Text('Day')),
                  ButtonSegment(value: 'week', label: Text('Week')),
                  ButtonSegment(value: 'month', label: Text('Month')),
                ],
                selected: {_period},
                onSelectionChanged: (s) => _setPeriod(s.first),
              ),
            ),
            Expanded(
              child: FutureBuilder<Map<String, dynamic>>(
                future: _data,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(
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
                    );
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final pct = (snap.data!['adminFeePct'] as num).toInt();
                  final rows = (snap.data!['rows'] as List)
                      .map((e) => Map<String, dynamic>.from(e as Map))
                      .toList();
                  return TabBarView(
                    children: [_earningsView(rows), _shareView(rows, pct)],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
