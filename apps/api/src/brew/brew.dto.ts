import {
  ArrayMaxSize,
  IsArray,
  IsDateString,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Max,
  MaxLength,
  Min,
} from 'class-validator';

export class CreateBrewSampleDto {
  @IsUUID()
  menuItemId!: string;

  @IsUUID()
  beanItemId!: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(1)
  @Max(200)
  doseGram!: number;

  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(5)
  @Max(1000)
  yieldMl!: number;

  @IsInt()
  @Min(1)
  @Max(2000)
  servingMl!: number;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  grindSetting?: string;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(1)
  @Max(300)
  brewSeconds?: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(20)
  @IsString({ each: true })
  @MaxLength(60, { each: true })
  modifierCodes?: string[];

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(100)
  tdsPercent?: number;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  sessionId?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;

  @IsOptional()
  @IsDateString()
  brewedAt?: string;
}

export class CreateBrewRatingDto {
  @IsInt()
  @Min(1)
  @Max(5)
  score!: number;

  @IsOptional()
  @IsString()
  @MaxLength(300)
  notes?: string;
}
