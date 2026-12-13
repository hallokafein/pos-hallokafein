import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsIn,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateNested,
} from 'class-validator';

export const CUP_SIZES = ['ESPRESSO', 'REGULAR', 'LARGE'] as const;

export class DevelopmentLineDto {
  @IsUUID()
  inventoryItemId!: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(1000000)
  quantity!: number;
}

export class CreateMenuDevelopmentDto {
  @IsString()
  @MaxLength(160)
  @Matches(/\S/)
  name!: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  description?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(99)
  targetMarginPercent?: number;

  @IsOptional()
  @IsIn(CUP_SIZES)
  cupSize?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(20)
  @ValidateNested({ each: true })
  @Type(() => DevelopmentLineDto)
  lines!: DevelopmentLineDto[];
}

export class UpdateMenuDevelopmentDto {
  @IsOptional()
  @IsString()
  @MaxLength(160)
  @Matches(/\S/)
  name?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  description?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(99)
  targetMarginPercent?: number;

  @IsOptional()
  @IsIn(CUP_SIZES)
  cupSize?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;

  @IsOptional()
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(20)
  @ValidateNested({ each: true })
  @Type(() => DevelopmentLineDto)
  lines?: DevelopmentLineDto[];
}

export class CreateDevelopmentTrialDto {
  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.1)
  @Max(10000)
  doseGram?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(1)
  @Max(100000)
  waterMl?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0)
  @Max(100)
  brewTempC?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(7200)
  brewSeconds?: number;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  grindSetting?: string;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(2000)
  servingMl?: number;

  @IsInt()
  @Min(1)
  @Max(9)
  score!: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(9)
  aroma?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(9)
  acidity?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(9)
  body?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(9)
  sweetness?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(9)
  aftertaste?: number;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  taster?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  nextStep?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;
}

export class RejectMenuDevelopmentDto {
  @IsString()
  @MaxLength(300)
  @Matches(/\S/)
  reason!: string;
}
