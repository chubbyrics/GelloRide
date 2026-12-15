import { Controller, DynamicModule, Get, Header, Module } from '@nestjs/common';
import { APP_GUARD } from '@nestjs/core';
import { AdminController, AdminService } from './admin';
import { AuthController, AuthService } from './auth';
import { BookingsController, BookingsService } from './bookings';
import { Db } from './db';
import { DriverController, DriverService } from './driver';
import { PaymentsController, PaymentsService } from './payments';
import { AuthGuard, Config, Public } from './security';

const page = (title: string, text: string) =>
  `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title></head><body style="font-family:sans-serif;text-align:center;padding:48px 20px;color:#34495F;background:#F4F5EE"><h1>${title}</h1><p>${text}</p></body></html>`;

@Controller()
class HealthController {
  @Public() @Get('health') health() { return { ok: true }; }
  @Public() @Get('paid.html') @Header('Content-Type', 'text/html')
  paid() { return page('Payment received', 'Thank you! You can go back to the GelloRide app now.'); }
  @Public() @Get('cancelled.html') @Header('Content-Type', 'text/html')
  cancelled() { return page('Payment cancelled', 'No charge was made. Go back to the GelloRide app to try again.'); }
}

@Module({})
export class AppModule {
  static register(db: Db, config: Config): DynamicModule {
    return {
      module: AppModule,
      controllers: [HealthController, AuthController, BookingsController, DriverController, PaymentsController, AdminController],
      providers: [
        { provide: 'DB', useValue: db },
        { provide: 'CONFIG', useValue: config },
        { provide: APP_GUARD, useClass: AuthGuard },
        AuthService,
        BookingsService,
        DriverService,
        PaymentsService,
        AdminService,
      ],
    };
  }
}
