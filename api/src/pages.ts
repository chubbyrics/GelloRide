import { Controller, Get, Header, Param } from '@nestjs/common';
import { Public } from './security';

const shell = (title: string, body: string, script = '') =>
  `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title} - GelloRide</title>
<style>body{font-family:system-ui,sans-serif;margin:0;background:#F4F5EE;color:#34495F;line-height:1.5}main{max-width:680px;margin:0 auto;padding:24px 18px 60px}h1{font-size:26px}h2{font-size:18px;margin-top:26px}input,button,select,textarea{font:inherit;padding:12px;border-radius:8px;border:1px solid #cfd8d4;width:100%;box-sizing:border-box;margin:6px 0}button{background:#4F6D92;color:#fff;border:0;font-weight:700;cursor:pointer}button.danger{background:#C9775A}.muted{color:#66778A}.box{background:#fff;border-radius:12px;padding:16px;margin:14px 0}</style></head><body><main>${body}</main>${script}</body></html>`;

const TERMS = `
<h2>1. About GelloRide</h2><p>GelloRide connects passengers with independent motorcycle and vehicle drivers in Southern Leyte for rides, pabili (buy for me) and padala (deliver for me). GelloRide is a booking platform. Drivers are independent and are not employees of GelloRide.</p>
<h2>2. Your account</h2><p>Give true information. Keep your password private. You are responsible for what happens under your account. One person, one account.</p>
<h2>3. Fares and payment</h2><p>You see an estimated fare before you book. The fare is based on distance and the service you choose. For now you pay the driver in cash. Tolls, parking and purchases for pabili are paid by the passenger.</p>
<h2>4. Safety rules</h2><p>Passengers: be at the pickup point, be respectful, and do not carry illegal or dangerous items. Drivers: carry a valid license and registration, drive safely, follow traffic laws, wear a helmet and provide one to the passenger. We may suspend any account that puts people at risk.</p><p><b>Accidents and insurance.</b> GelloRide has just started and is still working on insurance for drivers and passengers. We plan to offer Palawan Life accident insurance for drivers soon. Until insurance is in place, and to the extent allowed by law, GelloRide is not liable for any accident, injury, death, or loss or damage to property that happens to a driver, a passenger or anyone else during a trip. By using the app you accept this. Please ride and drive carefully.</p>
<h2>5. Driver requirements</h2><p>Drivers must give a mobile number, selfie, motorcycle model, color and plate number, a valid driver's license, the motorcycle's OR/CR, and one valid government ID. An admin checks these before the driver can go online.</p>
<h2>6. Cancellations</h2><p>You may cancel or change a booking before the trip starts. Repeated cancellations or no-shows may limit your account.</p>
<h2>7. Changes</h2><p>We may update these terms. If we do, the app will ask you to accept them again.</p>`;

const PRIVACY = `
<h2>What we collect</h2><p>Name, email, mobile number, a selfie, your location while you use the app, and your bookings. Drivers also give photos of their driver's license, OR/CR and a valid ID, and their motorcycle details.</p>
<h2>Why</h2><p>To run the service: match passengers and drivers, show the driver on your map, calculate the fare, keep trips safe (including the emergency button and trip sharing), and let the GelloRide admin verify drivers.</p>
<h2>Who sees it</h2><p>The passenger and driver on a trip see each other's name, selfie and rating during that trip. Driver documents are seen only by the GelloRide admin. If you share a trip link, the person with the link sees the driver's first name, motorcycle, plate and live position until the trip ends. We do not sell your data.</p>
<h2>How long we keep it</h2><p>Trip chat is deleted when the trip ends. Driver position history for a trip is kept only for that trip record. Trip and fare records are kept for our accounting.</p>
<h2>Your rights</h2><p>Under the Data Privacy Act of 2012 (RA 10173) you may ask to see, correct or delete your data. You can delete your account in the app (Account tab) or at <a href="/delete-account">the delete-account page</a>. Deleting removes your name, contact details, photos, messages, location history and documents. Trip and fare records stay, without your name or contact.</p>
<h2>Contact</h2><p>Message GelloRide on our Facebook page for any privacy question.</p>`;

const DELETE_PAGE = `<h1>Delete your GelloRide account</h1>
<p class="muted">This removes your name, email, mobile number, photos, documents, messages and location history. It cannot be undone. Trip and fare records stay, without your name or contact.</p>
<div class="box"><h2 style="margin-top:0">Delete now</h2>
<label>Email<input id="email" type="email" autocomplete="username"></label>
<label>Password<input id="pw" type="password" autocomplete="current-password"></label>
<button class="danger" id="go">Delete my account</button></div>
<div class="box"><h2 style="margin-top:0">Signed in with Google, or forgot your password?</h2>
<p>Send your email and we will delete the account for you (within 30 days).</p>
<input id="email2" type="email" placeholder="Your account email"><button id="req">Send deletion request</button></div>
<p id="msg" role="status"></p>`;
const DELETE_JS = `<script>
const $=(i)=>document.getElementById(i),m=$('msg');
async function post(p,b){m.textContent='Please wait...';try{const r=await fetch(p,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(b)});const d=await r.json().catch(()=>({}));m.textContent=r.ok?'':(Array.isArray(d.message)?d.message.join(' '):d.message||'Something went wrong.');return r.ok}catch(e){m.textContent='Cannot reach the server.';return false}}
$('go').onclick=async()=>{if(!confirm('Delete your account for good?'))return;if(await post('/public/delete-account',{email:$('email').value,password:$('pw').value}))m.textContent='Your account was deleted.'};
$('req').onclick=async()=>{if(await post('/public/deletion-request',{email:$('email2').value}))m.textContent='Request received. We will delete your account and your data.'};
</script>`;

const TRIP = `<h1>GelloRide trip</h1><div id="info" class="box">Loading...</div><div id="map" style="height:340px;border-radius:12px"></div><p class="muted">This link stops working when the trip ends.</p>`;
const TRIP_JS = (token: string) => `<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.css"><script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.js"></script><script>
const T=${JSON.stringify(token)};let map,mk;
function put(t){document.getElementById('info').textContent=t}
async function tick(){try{const r=await fetch('/public/trip/'+encodeURIComponent(T));if(!r.ok){put('This link has expired.');return}
const d=await r.json();
if(!d.live){put(d.status==='pending'?'Waiting for a rider to accept.':'This trip has ended.');return}
const x=d.rider;put(x.name+' on a '+[x.color,x.vehicle].filter(Boolean).join(' ')+' · plate '+(x.plate||'')+' · '+d.status+' · to '+d.drop);
if(x.lat!=null){if(!map){map=L.map('map').setView([x.lat,x.lng],15);L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png',{attribution:'&copy; OpenStreetMap contributors'}).addTo(map);mk=L.marker([x.lat,x.lng]).addTo(map)}else{mk.setLatLng([x.lat,x.lng]);map.panTo([x.lat,x.lng])}}
}catch(e){put('Cannot reach the server.')}}
tick();setInterval(tick,6000);</script>`;

@Controller()
export class PagesController {
  @Public() @Get('privacy') @Header('Content-Type', 'text/html')
  privacy() { return shell('Privacy Policy', `<h1>Privacy Policy</h1><p class="muted">Test version. To be reviewed by a lawyer before launch.</p>${PRIVACY}`); }
  @Public() @Get('terms') @Header('Content-Type', 'text/html')
  terms() { return shell('Terms and Conditions', `<h1>Terms and Conditions</h1><p class="muted">Test version. To be reviewed by a lawyer before launch.</p>${TERMS}`); }
  @Public() @Get('delete-account') @Header('Content-Type', 'text/html')
  deleteAccount() { return shell('Delete account', DELETE_PAGE, DELETE_JS); }
  @Public() @Get('t/:token') @Header('Content-Type', 'text/html') @Header('Referrer-Policy', 'no-referrer')
  trip(@Param('token') token: string) {
    return shell('Live trip', TRIP, TRIP_JS(/^[A-Za-z0-9_-]{10,64}$/.test(token) ? token : ''));
  }
}
