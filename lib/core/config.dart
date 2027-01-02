// EDIT THIS FILE to set your contacts, prices and database.
import 'fare.dart';

/// Address of the GelloRide server (the api/ folder), for example
/// 'https://gelloride-api.onrender.com' (no slash at the end).
/// Leave empty for demo mode, where everything stays on this phone.
var apiUrl = 'https://gelloride-api.onrender.com';

/// Google Cloud console > Credentials > the "Web application" OAuth client ID.
/// Needed for "Continue with Google". Not secret.
const googleServerClientId = '';

/// Firebase console > Project settings > Your apps > Android app. Needed for
/// notifications when the app is closed. These four are not secret.
const firebaseApiKey = 'AIzaSyClVSfCsqNqx30LFlHZQQcZWv-MhEP8CQI';
const firebaseAppId = '1:691942985298:android:1e5514c77b576687e0598b';
const firebaseSenderId = '691942985298';
const firebaseProjectId = 'augmented-works-462103-m2';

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

/// Rates from the GelloRide team. Keep in step with api/src/rates.ts.
/// Past the included km, every started step adds a fixed amount
/// (P10 per km for all three).
const rates = <Service, Rate>{
  Service.sakay: Rate(
    base: 50,
    includedKm: 2,
    stepKm: 1,
    perStep: 10,
    perWaitMin: 0,
    serviceFee: 10,
  ),
  Service.pabili: Rate(
    base: 40,
    includedKm: 2,
    stepKm: 1,
    perStep: 10,
    perWaitMin: 0,
    serviceFee: 10,
    feePerStore: true,
  ),
  Service.padala: Rate(
    base: 40,
    includedKm: 2,
    stepKm: 1,
    perStep: 10,
    perWaitMin: 0,
    serviceFee: 10,
  ),
};
