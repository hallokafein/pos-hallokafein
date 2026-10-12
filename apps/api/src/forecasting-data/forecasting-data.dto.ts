import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsDateString,
  IsEnum,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateNested,
} from 'class-validator';
import { Type } from 'class-transformer';
import { MenuAvailabilitySource, PurchaseOrderStatus } from '../generated/prisma/enums.js';

export class PurchaseOrderLineDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  inventoryItemId!: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(100000000)
  quantity!: number;

  @IsInt()
  @Min(0)
  @Max(2147483647)
  unitCost!: number;
}

export class CreatePurchaseOrderDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(80)
  supplierId!: string;

  @IsOptional()
  @IsDateString()
  expectedAt?: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  orderNumber?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => PurchaseOrderLineDto)
  lines!: PurchaseOrderLineDto[];
}

export class UpdatePurchaseOrderStatusDto {
  @IsEnum(PurchaseOrderStatus)
  status!: PurchaseOrderStatus;
}

export class SaveHolidayDto {
  @IsDateString({ strict: true })
  date!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(160)
  name!: string;

  @IsOptional()
  @IsBoolean()
  isOpen?: boolean;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;
}

export class CreateOperatingExpenseDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsDateString()
  occurredAt!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(80)
  category!: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  description?: string;

  @IsInt()
  @Min(1)
  @Max(2147483647)
  amount!: number;
}

export class CreateMenuAvailabilityEventDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  menuCode!: string;

  @IsBoolean()
  isAvailable!: boolean;

  @IsEnum(MenuAvailabilitySource)
  source!: MenuAvailabilitySource;

  @IsOptional()
  @IsString()
  @MaxLength(300)
  reason?: string;
}
