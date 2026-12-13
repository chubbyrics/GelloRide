import { Controller, DynamicModule, Get, Module } from '@nestjs/common';
import { APP_GUARD } from '@nestjs/core';
import { AdminController, AdminService } from './admin';
import { AuthController, AuthService } from './auth';
import { BookingsController, BookingsService } from './bookings';
import { Db } from './db';
import { DriverController, DriverService } from './driver';
import { PaymentsController, PaymentsService } from './payments';
import { AuthGuard, Config, Public } from './security';

@Controller()
class HealthController {
  @Public() @Get('health') health() { return { ok: true }; }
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
