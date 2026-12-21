// EDIT THIS FILE to set your contacts, prices and database.
import 'fare.dart';

/// Address of the GelloRide server (the api/ folder), for example
/// 'https://gelloride-api.onrender.com' (no slash at the end).
/// Leave empty for demo mode, where everything stays on this phone.
var apiUrl = 'https://gelloride-api.onrender.com';

/// Google Cloud console > Credentials > the "Web application" OAuth client ID.
/// Needed for "Continue with Google". Not secret.
const googleServerClientId = '';

/// Test builds show the 3 intro slides every time the app is opened.
/// Set to false before launch so they only show the first time.
var introEveryLaunch = true;

/// Launch setting: only cash is offered in the app. Also set CASH_ONLY=true
/// on the server so it refuses other methods too.
const cashOnly = true;

/// Lets customers pay GCash / Maya / card inside the app. The server decides
/// how: PayMongo when its keys are set, or the fake DEMO payment page while
/// DEMO_PAYMENTS=true (testing only). Needs apiUrl. When false, GCash and Maya
/// stay manual: the customer pays the rider.
const payMongoEnabled = true;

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
