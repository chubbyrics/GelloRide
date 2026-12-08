// EDIT THIS FILE to set your contacts and prices.
import 'fare.dart';

/// Facebook Page username, e.g. 'gelloride' for m.me/gelloride.
const messengerPage = '';

/// Booking mobile number for text messages, e.g. '09XXXXXXXXX'.
const bookingNumber = '';

/// SAMPLE PRICES ONLY - replace with your real rates before launch.
const rates = <Service, Rate>{
  Service.sakay: Rate(
    base: 40,
    includedKm: 2,
    perKm: 10,
    perWaitMin: 2,
    serviceFee: 0,
  ),
  Service.pabili: Rate(
    base: 40,
    includedKm: 2,
    perKm: 10,
    perWaitMin: 2,
    serviceFee: 30,
  ),
  Service.padala: Rate(
    base: 50,
    includedKm: 2,
    perKm: 10,
    perWaitMin: 2,
    serviceFee: 0,
  ),
};
