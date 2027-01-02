import { Controller, DynamicModule, Get, Header, Module } from '@nestjs/common';
import { APP_GUARD } from '@nestjs/core';
import { AdminController, AdminService } from './admin';
import { AuthController, AuthService } from './auth';
import { BookingsController, BookingsService } from './bookings';
import { ChatController, ChatService } from './chat';
import { Db } from './db';
import { DriverController, DriverService } from './driver';
import { PlacesController, PlacesService } from './places';
import { PhotosController, PhotosService } from './photos';
import { PaymentsController, PaymentsService } from './payments';
import { AuthGuard, Config, Public } from './security';
import { APP_INTERCEPTOR } from '@nestjs/core';
import { AdminLogInterceptor, AdminSafetyController, SafetyController, SafetyService } from './safety';
import { PushController, PushService } from './push';
import { PagesController } from './pages';
import { initVault } from './vault';

const page = (title: string, text: string) =>
  `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title></head><body style="font-family:sans-serif;text-align:center;padding:48px 20px;color:#34495F;background:#F4F5EE"><h1>${title}</h1><p>${text}</p></body></html>`;

@Controller()
class HealthController {
  @Public() @Get('health') health() { return { ok: true }; }
  @Public() @Get('paid.html') @Header('Content-Type', 'text/html')
  paid() { return page('Payment received', 'Thank you! You can go back to the GelloRide app now.'); }
  @Public() @Get('demo-pay.html') @Header('Content-Type', 'text/html')
  demoPay() {
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Demo payment</title></head><body style="font-family:sans-serif;text-align:center;padding:40px 20px;color:#34495F;background:#F4F5EE"><h1>Demo payment</h1><p><b>TEST ONLY: no real money is charged.</b></p><p>Tap the button to pretend the payment went through.</p><button id="pay" style="font-size:18px;padding:14px 28px;border:0;border-radius:10px;background:#4F6D92;color:#fff">Pay (demo)</button><p id="msg"></p><script>const q=new URLSearchParams(location.search);document.getElementById('pay').onclick=async()=>{const m=document.getElementById('msg');m.textContent='Please wait...';try{const r=await fetch('/payments/demo-confirm',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({bookingId:q.get('b'),key:q.get('k')})});const d=await r.json().catch(()=>({}));if(r.ok){document.getElementById('pay').style.display='none';m.textContent='Payment received (demo). You can go back to the GelloRide app now.'}else{m.textContent=d.message||'Something went wrong.'}}catch(e){m.textContent='Cannot reach the server.'}};</script></body></html>`;
  }
  @Public() @Get('cancelled.html') @Header('Content-Type', 'text/html')
  cancelled() { return page('Payment cancelled', 'No charge was made. Go back to the GelloRide app to try again.'); }
}

/** Settings shared by the real server and the tests. */
export function configureApp(app: any) {
  // Selfies and license photos arrive as base64 text, so allow bigger bodies than the 100kb default.
  app.useBodyParser('json', { limit: '3mb' });
}

@Module({})
export class AppModule {
  static register(db: Db, config: Config): DynamicModule {
    initVault(config.dataKey, config.jwtSecret);
    return {
      module: AppModule,
      controllers: [HealthController, AuthController, BookingsController, DriverController, PaymentsController, AdminController, PhotosController, ChatController, PlacesController, SafetyController, AdminSafetyController, PagesController, PushController],
      providers: [
        { provide: 'DB', useValue: db },
        { provide: 'CONFIG', useValue: config },
        { provide: APP_GUARD, useClass: AuthGuard },
        { provide: APP_INTERCEPTOR, useClass: AdminLogInterceptor },
        SafetyService,
        AuthService,
        BookingsService,
        DriverService,
        PaymentsService,
        AdminService,
        PhotosService,
        ChatService,
        PlacesService,
        PushService,
      ],
    };
  }
}
