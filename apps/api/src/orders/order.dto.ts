import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsEnum,
  IsInt,
  IsISO8601,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateNested,
} from 'class-validator';
import { Type } from 'class-transformer';

enum PaymentMethodDto {
  CASH = 'CASH',
  QRIS = 'QRIS',
}

enum FulfillmentStatusDto {
  PROCESSING = 'PROCESSING',
  COMPLETED = 'COMPLETED',
}

enum OrderChannelDto {
  ONSITE = 'ONSITE',
  PICKUP = 'PICKUP',
  DELIVERY = 'DELIVERY',
}

export class CreateOrderLineDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  productId!: string;

  @IsInt()
  @Min(1)
  @Max(1000000)
  quantity!: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(50)
  @IsString({ each: true })
  modifierIds?: string[];

  // Legacy offline snapshots carry names and prices; the server ignores prices.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(50)
  @IsString({ each: true })
  options?: string[];

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  sizeVariantId?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  name?: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  unitPrice?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  total?: number;
}

export class CreateOrderDto {
  @IsString()
  @MinLength(1)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsISO8601({ strict: true })
  createdAt!: string;

  @IsEnum(PaymentMethodDto)
  paymentMethod!: PaymentMethodDto;

  @IsOptional()
  @IsEnum(OrderChannelDto)
  channel?: OrderChannelDto;

  // Deprecated compatibility field; automatic discount selection ignores it.
  @IsOptional()
  @IsString()
  @MaxLength(80)
  discountPresetId?: string;

  // Legacy client amounts/status are accepted for queued orders but never trusted.

  @IsOptional()
  @IsEnum(FulfillmentStatusDto)
  fulfillmentStatus?: FulfillmentStatusDto;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  subtotal?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  discount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  serviceCharge?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  tax?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  total?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  amountReceived?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  change?: number;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => CreateOrderLineDto)
  lines!: CreateOrderLineDto[];
}

export class QuoteDiscountLineDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  productId!: string;

  @IsInt()
  @Min(1)
  @Max(1000000)
  quantity!: number;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  sizeVariantId?: string;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(50)
  @IsString({ each: true })
  modifierIds?: string[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(50)
  @IsString({ each: true })
  options?: string[];
}

export class QuoteDiscountDto {
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => QuoteDiscountLineDto)
  lines!: QuoteDiscountLineDto[];

  // Deprecated compatibility field; automatic discount selection ignores it.
  @IsOptional()
  @IsString()
  @MaxLength(80)
  discountPresetId?: string;
}

export class CreateFinancialEventDto {
  @IsString()
  @MinLength(1)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsString()
  @MinLength(3)
  @MaxLength(500)
  @Matches(/\S/)
  reason!: string;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(2147483647)
  amount?: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RefundLineQuantityDto)
  lines?: RefundLineQuantityDto[];
}

export class RefundLineQuantityDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  orderLineId!: string;

  @IsInt()
  @Min(1)
  @Max(1000000)
  quantity!: number;
}

export class UpdateFulfillmentDto {
  @IsEnum(FulfillmentStatusDto)
  fulfillmentStatus!: FulfillmentStatusDto;
}

export class ListOrdersQueryDto {
  @IsOptional()
  @IsISO8601({ strict: true })
  from?: string;

  @IsOptional()
  @IsISO8601({ strict: true })
  to?: string;

  @IsOptional()
  @IsString()
  @Matches(/^\d{1,4}$/)
  limit?: string;

  @IsOptional()
  @IsString()
  @MaxLength(200)
  cursor?: string;
}
