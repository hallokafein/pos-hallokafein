import { Type } from 'class-transformer';
import {
  IsArray,
  IsBoolean,
  IsInt,
  ArrayMinSize,
  ArrayMaxSize,
  Matches,
  Max,
  Min,
  ValidateNested,
} from 'class-validator';

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

/** Batas atas yang masuk akal untuk satu target harian (1 miliar rupiah). */
const REVENUE_TARGET_MAX_AMOUNT = 1_000_000_000;
const MINUTES_IN_DAY = 1_440;

export class RevenueTargetDto {
  @Matches(DATE_PATTERN, { message: 'effectiveFrom harus format YYYY-MM-DD' })
  effectiveFrom!: string;

  @IsInt()
  @Min(0)
  @Max(REVENUE_TARGET_MAX_AMOUNT)
  amount!: number;
}

export class BusinessHourDto {
  @IsInt()
  @Min(0)
  @Max(6)
  weekday!: number;

  @IsBoolean()
  isClosed!: boolean;

  /** Menit sejak 00.00 waktu outlet. 420 = 07.00. */
  @IsInt()
  @Min(0)
  @Max(MINUTES_IN_DAY - 1)
  openMinute!: number;

  /** Bila lebih kecil dari `openMinute`, outlet tutup lewat tengah malam. */
  @IsInt()
  @Min(0)
  @Max(MINUTES_IN_DAY - 1)
  closeMinute!: number;
}

export class BusinessHoursDto {
  @IsArray()
  @ArrayMinSize(7)
  @ArrayMaxSize(7)
  @ValidateNested({ each: true })
  @Type(() => BusinessHourDto)
  hours!: BusinessHourDto[];
}
