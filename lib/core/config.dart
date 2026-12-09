// EDIT THIS FILE to set your contacts, prices and database.
import 'fare.dart';

/// From Supabase > Project Settings > API. Leave empty for demo mode.
/// Use the anon / publishable key only, NEVER the service_role key.
const supabaseUrl = '';
const supabaseKey = '';

/// Facebook Page username, e.g. 'gelloride' for m.me/gelloride.
const messengerPage = '';

/// Booking mobile number for text messages, e.g. '09XXXXXXXXX'.
const bookingNumber = '';

/// Numbers customers pay to. Leave empty to "ask the rider".
const gcashNumber = '';
const mayaNumber = '';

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
