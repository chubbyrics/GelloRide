enum Service {
  sakay('Sakay', 'Passenger ride'),
  pabili('Pabili', 'We buy it for you'),
  padala('Padala', 'Parcel delivery');

  const Service(this.label, this.subtitle);
  final String label;
  final String subtitle;
}

class Rate {
  const Rate({
    required this.base,
    required this.includedKm,
    required this.perKm,
    required this.perWaitMin,
    required this.serviceFee,
  });

  final double base;
  final double includedKm;
  final double perKm;
  final double perWaitMin;
  final double serviceFee;

  /// Total fare in whole pesos, rounded up. Only full waiting minutes count.
  int fare(double km, [Duration waiting = Duration.zero]) {
    final extraKm = km > includedKm ? km - includedKm : 0.0;
    final total =
        base + extraKm * perKm + waiting.inMinutes * perWaitMin + serviceFee;
    return (total - 1e-6).ceil();
  }
}
