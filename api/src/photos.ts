import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Inject,
  Injectable,
  NotFoundException,
  Param,
  Put,
  Req,
  Res,
  StreamableFile,
} from '@nestjs/common';
import { Db } from './db';
import { open, seal } from './vault';
import { Roles, UUID } from './security';

const MAX_BYTES = 1_500_000;
export const KINDS = ['selfie', 'license', 'orcr', 'valid_id'] as const;
export type Kind = (typeof KINDS)[number];

/** Decodes base64 and accepts only real JPEG or PNG pictures of a sane size. */
export function decodeImage(v: unknown): { data: Buffer; type: string } {
  if (typeof v !== 'string' || v.length < 100) throw new BadRequestException('Photo is missing.');
  const raw = v.replace(/^data:[^,]*,/, '');
  if (raw.length > MAX_BYTES * 1.4) throw new BadRequestException('Photo is too big. Try again.');
  const data = Buffer.from(raw, 'base64');
  if (data.length > MAX_BYTES) throw new BadRequestException('Photo is too big. Try again.');
  if (data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff) return { data, type: 'image/jpeg' };
  if (data[0] === 0x89 && data[1] === 0x50 && data[2] === 0x4e && data[3] === 0x47) return { data, type: 'image/png' };
  throw new BadRequestException('Photo must be a JPEG or PNG picture.');
}

@Injectable()
export class PhotosService {
  constructor(@Inject('DB') private readonly db: Db) {}

  async save(userId: string, role: string, kind: string, image: unknown) {
    if (!(KINDS as readonly string[]).includes(kind)) throw new NotFoundException();
    if (kind !== 'selfie' && role !== 'driver') throw new BadRequestException('Only drivers upload documents.');
    const { data, type } = decodeImage(image);
    await this.db.query(
      `INSERT INTO user_photos (user_id, kind, content_type, data) VALUES ($1,$2,$3,$4)
       ON CONFLICT (user_id, kind) DO UPDATE SET content_type = $3, data = $4, created_at = now()`,
      [userId, kind, type, seal(data)],
    );
    return { ok: true };
  }

  async read(userId: string, kind: string) {
    if (!UUID.test(userId) || !(KINDS as readonly string[]).includes(kind)) throw new NotFoundException();
    const r = (await this.db.query('SELECT content_type, data FROM user_photos WHERE user_id = $1 AND kind = $2', [userId, kind])).rows[0];
    if (!r) throw new NotFoundException('No photo.');
    return { type: r.content_type as string, data: open(Buffer.from(r.data)) };
  }
}

export function sendPhoto(res: any, p: { type: string; data: Buffer }) {
  res.set({ 'Content-Type': p.type, 'Cache-Control': 'private, max-age=300', 'X-Content-Type-Options': 'nosniff' });
  return new StreamableFile(p.data);
}

@Controller()
export class PhotosController {
  constructor(private readonly s: PhotosService) {}

  @Put('me/photo/:kind') save(@Req() r: any, @Param('kind') kind: string, @Body() b: any) {
    return this.s.save(r.user.id, r.user.role, kind, b?.image);
  }
  @Get('me/photo/:kind') async mine(@Req() r: any, @Param('kind') kind: string, @Res({ passthrough: true }) res: any) {
    return sendPhoto(res, await this.s.read(r.user.id, kind));
  }
  @Roles('admin') @Get('admin/users/:id/photo/:kind')
  async forAdmin(@Param('id') id: string, @Param('kind') kind: string, @Res({ passthrough: true }) res: any) {
    return sendPhoto(res, await this.s.read(id, kind));
  }
}
