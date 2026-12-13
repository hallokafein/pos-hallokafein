import {
  IsEnum,
  IsNumber,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import { StocktakeKind } from '../generated/prisma/enums.js';

export class CreateMonthlyStocktakeDto {
  @IsString()
  @Matches(/^\d{4}-(0[1-9]|1[0-2])$/)
  periodKey!: string;

  @IsOptional()
  @IsEnum(StocktakeKind)
  kind?: StocktakeKind;
}

export class UpdateMonthlyStocktakeCountDto {
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(99999999999.999)
  physicalQuantity!: number;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

export class ReopenMonthlyStocktakeDto {
  @IsString()
  // Teks wajib panjang minimal; @Min berlaku untuk angka, bukan string.
  @MinLength(3)
  @MaxLength(500)
  reason!: string;
}
