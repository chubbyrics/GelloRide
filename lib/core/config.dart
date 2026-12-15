// EDIT THIS FILE to set your contacts, prices and database.
import 'fare.dart';

/// From Firebase console > Project settings > Your apps > Android app.
/// Leave empty for demo mode. These values are not secret.
const firebaseApiKey = '';
const firebaseAppId = '';
const firebaseMessagingSenderId = '';
const firebaseProjectId = '';

/// Test builds show the 3 intro slides every time the app is opened.
/// Set to false before launch so they only show the first time.
var introEveryLaunch = true;

/// Turn on after the PayMongo server part is deployed (see README).
/// When false, GCash and Maya stay manual: the customer pays the rider.
const payMongoEnabled = false;

/// Region where the Cloud Functions run (see functions/index.js).
const functionsRegion = 'asia-southeast1';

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
