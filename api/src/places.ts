import { BadRequestException, Body, Controller, Delete, Get, Inject, Injectable, NotFoundException, Param, Post, Query, Req } from '@nestjs/common';
import { text } from './auth';
import { Db } from './db';
import { Roles, Super, UUID } from './security';

const coord = (v: unknown, name: string, lim: number) => {
  if (typeof v !== 'number' || !Number.isFinite(v) || Math.abs(v) > lim) throw new BadRequestException(`${name} is invalid.`);
  return v;
};
const like = (q: string) => `%${q.replace(/[\\%_]/g, (c) => '\\' + c)}%`;

@Injectable()
export class PlacesService {
  constructor(@Inject('DB') private readonly db: Db) {}

  /** Saved places (nearest first when the phone's position is known) and the person's own recent destinations. */
  async search(userId: string, q?: string, lat?: string, lng?: string) {
    const term = (q ?? '').trim().slice(0, 80);
    const la = lat !== undefined && lat !== '' ? Number(lat) : null;
    const ln = lng !== undefined && lng !== '' ? Number(lng) : null;
    const near = la !== null && ln !== null && Number.isFinite(la) && Number.isFinite(ln) && Math.abs(la) <= 90 && Math.abs(ln) <= 180;
    const places = (
      await this.db.query(
        `SELECT id, name, address, category, lat, lng,
           CASE WHEN $2::float8 IS NULL THEN NULL ELSE
             12742 * asin(sqrt(power(sin(radians(lat - $2::float8) / 2), 2)
               + cos(radians($2::float8)) * cos(radians(lat)) * power(sin(radians(lng - $3::float8) / 2), 2))) END AS km
         FROM places
         WHERE ($1 = '' OR name ILIKE $4 OR address ILIKE $4 OR category ILIKE $4)
         ORDER BY km ASC NULLS LAST, name LIMIT 8`,
        [term, near ? la : null, near ? ln : null, like(term)],
      )
    ).rows;
    const recent = (
      await this.db.query(
        `SELECT drop_label AS name, drop_lat AS lat, drop_lng AS lng FROM bookings
         WHERE customer_id = $1 AND drop_label NOT ILIKE 'Pinned%' AND ($2 = '' OR drop_label ILIKE $3)
         GROUP BY drop_label, drop_lat, drop_lng ORDER BY max(created_at) DESC LIMIT 5`,
        [userId, term, like(term)],
      )
    ).rows;
    return { places, recent };
  }

  list() {
    return this.db.query('SELECT id, name, address, category, lat, lng, created_at FROM places ORDER BY lower(name) LIMIT 500').then((r) => r.rows);
  }

  async add(b: any) {
    const r = await this.db.query('INSERT INTO places (name, address, category, lat, lng) VALUES ($1,$2,$3,$4,$5) RETURNING id, name, address, category, lat, lng', [
      text(b.name, 120, 'Name'),
      text(b.address, 200, 'Address', false),
      text(b.category, 40, 'Category', false),
      coord(b.lat, 'Latitude', 90),
      coord(b.lng, 'Longitude', 180),
    ]);
    return r.rows[0];
  }

  async remove(id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const r = await this.db.query('DELETE FROM places WHERE id = $1 RETURNING id', [id]);
    if (!r.rows.length) throw new NotFoundException('Place not found.');
    return { id };
  }
}

@Controller()
export class PlacesController {
  constructor(private readonly s: PlacesService) {}
  @Get('places') search(@Req() r: any, @Query('q') q?: string, @Query('lat') lat?: string, @Query('lng') lng?: string) {
    return this.s.search(r.user.id, q, lat, lng);
  }
  @Roles('admin') @Get('admin/places') list() { return this.s.list(); }
  @Roles('admin') @Post('admin/places') add(@Body() b: any) { return this.s.add(b ?? {}); }
  @Roles('admin') @Super() @Delete('admin/places/:id') remove(@Param('id') id: string) { return this.s.remove(id); }
}
