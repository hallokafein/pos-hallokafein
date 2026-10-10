import type { INestApplication } from '@nestjs/common';

export function configureCors(
  app: Pick<INestApplication, 'enableCors'>,
  configuredOrigins: string | undefined,
): void {
  const origins = configuredOrigins
    ?.split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);

  if (!origins?.length) return;
  app.enableCors({ origin: origins });
}
