import { Type } from 'class-transformer';
import { IsInt, IsOptional, IsUUID, Matches, Max, Min } from 'class-validator';

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const TIME_PATTERN = /^([01]\d|2[0-3]):([0-5]\d)$/;

export class ForecastQueryDto {
  @IsUUID()
  inventoryItemId!: string;
}

export class SalesForecastQueryDto {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(5)
  limit?: number;
}

export class SalesComparisonQueryDto {
  @IsOptional()
  @Matches(DATE_PATTERN)
  day?: string;

  @IsOptional()
  @Matches(TIME_PATTERN)
  until?: string;
}

export class AnalyticsRangeQueryDto {
  @IsOptional()
  @Matches(DATE_PATTERN)
  from?: string;

  @IsOptional()
  @Matches(DATE_PATTERN)
  to?: string;
}
