import {
  ArrayMaxSize,
  IsArray,
  IsBoolean,
  IsInt,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateNested,
} from 'class-validator';
import { Type } from 'class-transformer';

export class MenuModifierDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  id!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(120)
  name!: string;

  @IsInt()
  @Min(0)
  @Max(2147483647)
  priceAdjustment!: number;
}

export class MenuModifierGroupDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  id!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(120)
  title!: string;

  @IsBoolean()
  required!: boolean;

  @IsInt()
  @Min(0)
  @Max(20)
  maxSelections!: number;

  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => MenuModifierDto)
  options!: MenuModifierDto[];
}

export class CreateMenuItemDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  code!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(200)
  name!: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  description?: string;

  @IsInt()
  @Min(0)
  @Max(2147483647)
  price!: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(16777215)
  accent?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(99)
  targetMarginPercent?: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => MenuModifierGroupDto)
  modifierGroups?: MenuModifierGroupDto[];
}

export class UpdateMenuItemDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(200)
  name?: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  description?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(16777215)
  accent?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  price?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(99)
  targetMarginPercent?: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => MenuModifierGroupDto)
  modifierGroups?: MenuModifierGroupDto[];
}
