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
    required this.stepKm,
    required this.perStep,
    required this.perWaitMin,
    required this.serviceFee,
    this.feePerStore = false,
  });

  final double base;
  final double includedKm;

  /// Every started [stepKm] past [includedKm] adds [perStep].
  final double stepKm;
  final double perStep;
  final double perWaitMin;
  final double serviceFee;

  /// Pabili: the service fee is charged once per shop.
  final bool feePerStore;

  int steps(double km) {
    final extraKm = km > includedKm ? km - includedKm : 0.0;
    return (extraKm / stepKm - 1e-6).ceil();
  }

  double fee(int stores) =>
      serviceFee * (feePerStore ? (stores < 1 ? 1 : stores) : 1);

  /// Total fare in whole pesos. Only full waiting minutes count.
  int fare(double km, [Duration waiting = Duration.zero, int stores = 1]) {
    final total =
        base +
        steps(km) * perStep +
        waiting.inMinutes * perWaitMin +
        fee(stores);
    return total.ceil();
  }
}
