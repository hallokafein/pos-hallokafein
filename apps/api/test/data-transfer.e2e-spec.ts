import { jest } from '@jest/globals';
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AuthGuard } from '../src/auth/auth.guard.js';
import { DataTransferController } from '../src/data-transfer/data-transfer.controller.js';
import { WorkbookService } from '../src/data-transfer/workbook.service.js';

describe('Outlet workbook transfer API', () => {
  let app: INestApplication;
  let ownerMode = true;
  const workbookBytes = Buffer.from('fake-xlsx-bytes');
  const workbook = {
    exportOutlet: jest.fn<WorkbookService['exportOutlet']>(),
    exportStockUsageReport:
      jest.fn<WorkbookService['exportStockUsageReport']>(),
    validateImport: jest.fn<WorkbookService['validateImport']>(),
    importOutlet: jest.fn<WorkbookService['importOutlet']>(),
  };

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      controllers: [DataTransferController],
      providers: [{ provide: WorkbookService, useValue: workbook }],
    })
      .overrideGuard(AuthGuard)
      .useValue({
        canActivate: (context: {
          switchToHttp: () => { getRequest: () => Record<string, unknown> };
        }) => {
          const request = context.switchToHttp().getRequest();
          request.identity = {
            userId: 'user-session',
            outletId: 'session-outlet',
            role: ownerMode ? 'OWNER' : 'BARISTA',
            ownerModeExpiresAt: ownerMode
              ? new Date(Date.now() + 60_000)
              : null,
            expiresAt: new Date(Date.now() + 60_000),
          };
          return true;
        },
      })
      .compile();
    app = module.createNestApplication();
    app.setGlobalPrefix('api/v1');
    // supertest 7 no longer starts the server; listen on an ephemeral port.
    await app.listen(0);
    workbook.exportOutlet.mockResolvedValue(workbookBytes);
    workbook.exportStockUsageReport.mockResolvedValue(workbookBytes);
    workbook.validateImport.mockResolvedValue({
      format: 'test',
      sourceOutletId: 'source-id',
      sourceOutletName: 'Source',
      rows: 3,
      additions: 2,
      updates: 1,
      unchanged: 0,
      conflicts: [],
      warnings: [],
      safeToImport: true,
    });
    workbook.importOutlet.mockResolvedValue({
      imported: 3,
      additions: 2,
      updates: 1,
      unchanged: 0,
      warnings: [],
    });
  });

  afterAll(async () => app.close());

  beforeEach(() => {
    ownerMode = true;
    jest.clearAllMocks();
    workbook.exportOutlet.mockResolvedValue(workbookBytes);
    workbook.exportStockUsageReport.mockResolvedValue(workbookBytes);
    workbook.validateImport.mockResolvedValue({
      format: 'test',
      sourceOutletId: 'source-id',
      sourceOutletName: 'Source',
      rows: 1,
      additions: 0,
      updates: 0,
      unchanged: 1,
      conflicts: [],
      warnings: [],
      safeToImport: true,
    });
    workbook.importOutlet.mockResolvedValue({
      imported: 3,
      additions: 0,
      updates: 0,
      unchanged: 3,
      warnings: [],
    });
  });

  it('exports only the outlet bound to the authenticated session as an xlsx attachment', async () => {
    const response = await request(app.getHttpServer())
      .get('/api/v1/data-transfer/outlet/export')
      .set('Authorization', 'Bearer session-token')
      .buffer(true)
      .parse((res, callback) => {
        const chunks: Buffer[] = [];
        res.on('data', (chunk: Buffer) => chunks.push(chunk));
        res.on('end', () => callback(null, Buffer.concat(chunks)));
      })
      .expect(200);

    expect(workbook.exportOutlet).toHaveBeenCalledWith('session-outlet');
    expect(response.headers['content-type']).toContain('spreadsheetml.sheet');
    expect(response.headers['content-disposition']).toContain(
      'hallo-kafein-backup-outlet.xlsx',
    );
    expect(response.body).toEqual(workbookBytes);
  });

  it('exports the full outlet usage report only for the authenticated outlet', async () => {
    const response = await request(app.getHttpServer())
      .get('/api/v1/data-transfer/outlet/stock-usage-report')
      .set('Authorization', 'Bearer session-token')
      .buffer(true)
      .parse((res, callback) => {
        const chunks: Buffer[] = [];
        res.on('data', (chunk: Buffer) => chunks.push(chunk));
        res.on('end', () => callback(null, Buffer.concat(chunks)));
      })
      .expect(200);
    expect(workbook.exportStockUsageReport).toHaveBeenCalledWith(
      'session-outlet',
      { from: undefined, to: undefined },
    );
    expect(response.headers['content-type']).toContain('spreadsheetml.sheet');
    expect(response.headers['content-disposition']).toContain(
      'hallo-kafein-laporan-lengkap.xlsx',
    );
    expect(response.body).toEqual(workbookBytes);
  });

  it('forwards optional UTC report dates and keeps outlet scope bound to the session', async () => {
    await request(app.getHttpServer())
      .get(
        '/api/v1/data-transfer/outlet/stock-usage-report?from=2026-10-05&to=2026-10-06&outletId=foreign-outlet',
      )
      .set('Authorization', 'Bearer session-token')
      .expect(200);
    expect(workbook.exportStockUsageReport).toHaveBeenCalledWith(
      'session-outlet',
      { from: '2026-10-05', to: '2026-10-06' },
    );
  });

  it('previews and commits the uploaded workbook against the session outlet', async () => {
    await request(app.getHttpServer())
      .post('/api/v1/data-transfer/outlet/preview')
      .set('Authorization', 'Bearer session-token')
      .attach('file', workbookBytes, {
        filename: 'backup.xlsx',
        contentType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      })
      .expect(201)
      .expect(({ body }) => expect(body.safeToImport).toBe(true));
    expect(workbook.validateImport).toHaveBeenCalledWith(
      'session-outlet',
      expect.any(Buffer),
    );
    expect(workbook.validateImport.mock.calls[0][1]).toEqual(workbookBytes);

    await request(app.getHttpServer())
      .post('/api/v1/data-transfer/outlet/import')
      .set('Authorization', 'Bearer session-token')
      .attach('file', workbookBytes, {
        filename: 'backup.xlsx',
        contentType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      })
      .expect(201)
      .expect(({ body }) => expect(body.imported).toBe(3));
    expect(workbook.importOutlet).toHaveBeenCalledWith(
      'session-outlet',
      expect.any(Buffer),
    );
    expect(workbook.importOutlet.mock.calls[0][1]).toEqual(workbookBytes);
  });

  it('rejects transfers unless Owner mode is active', async () => {
    ownerMode = false;
    await request(app.getHttpServer())
      .get('/api/v1/data-transfer/outlet/export')
      .set('Authorization', 'Bearer session-token')
      .expect(403);
    await request(app.getHttpServer())
      .get('/api/v1/data-transfer/outlet/stock-usage-report')
      .set('Authorization', 'Bearer session-token')
      .expect(403);
    await request(app.getHttpServer())
      .post('/api/v1/data-transfer/outlet/preview')
      .set('Authorization', 'Bearer session-token')
      .attach('file', workbookBytes, {
        filename: 'backup.xlsx',
        contentType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      })
      .expect(403);
    expect(workbook.exportOutlet).not.toHaveBeenCalled();
    expect(workbook.exportStockUsageReport).not.toHaveBeenCalled();
    expect(workbook.validateImport).not.toHaveBeenCalled();
  });

  it('rejects missing and non-xlsx uploads', async () => {
    await request(app.getHttpServer())
      .post('/api/v1/data-transfer/outlet/preview')
      .set('Authorization', 'Bearer session-token')
      .expect(400);
    await request(app.getHttpServer())
      .post('/api/v1/data-transfer/outlet/preview')
      .set('Authorization', 'Bearer session-token')
      .attach('file', workbookBytes, {
        filename: 'backup.xlsx',
        contentType: 'text/csv',
      })
      .expect(400);
    expect(workbook.validateImport).not.toHaveBeenCalled();
  });
});
