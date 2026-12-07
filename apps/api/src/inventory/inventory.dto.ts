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
  IsUUID,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
  ValidateNested,
} from 'class-validator';
import { Transform, Type } from 'class-transformer';
import {
  BeanSpecies,
  BrewMethod,
  DiscountPresetType,
  InventoryItemType,
  InventoryUnit,
  NutritionSource,
  ProcessMethod,
  RoastLevel,
} from '../generated/prisma/enums.js';
export {
  CreateMonthlyStocktakeDto,
  ReopenMonthlyStocktakeDto,
  UpdateMonthlyStocktakeCountDto,
} from './monthly-stocktake.dto.js';

export class ItemNutritionDto {
  @IsOptional()
  @IsString()
  @MaxLength(80)
  takaranSaji?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  energi?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  protein?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  lemak?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  lemakJenuh?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  kolesterol?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  kalsium?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  karbohidrat?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  gula?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  serat?: string;

  @IsOptional()
  @IsString()
  @MaxLength(60)
  sodium?: string;
}

export class SaveDiscountPresetDto {
  @IsString()
  @MinLength(1)
  @MaxLength(120)
  @Matches(/\S/)
  name!: string;

  @IsEnum(DiscountPresetType)
  type!: DiscountPresetType;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(100)
  @IsString({ each: true })
  @MaxLength(80, { each: true })
  menuCodes?: string[];

  @IsInt()
  @Min(0)
  @Max(2147483647)
  value!: number;

  @IsDateString()
  startsAt!: string;

  @IsDateString()
  endsAt!: string;

  @IsOptional()
  @IsBoolean()
  isActive?: boolean;
}

export class CreateInventoryItemDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  code?: string;

  @IsString()
  @MinLength(1)
  @MaxLength(160)
  @Matches(/\S/)
  name!: string;

  @IsEnum(InventoryUnit)
  baseUnit!: InventoryUnit;

  @IsOptional()
  @IsEnum(InventoryItemType)
  type?: InventoryItemType;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(40)
  packageLabel?: string;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(100000000)
  packageQuantity?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(3650)
  openedShelfLifeDays?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(100000000)
  initialStock?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100000000)
  initialPackageCount?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  initialUnitCost?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  initialPackageCost?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(99999999999.999)
  reorderLevel?: number;

  @IsString()
  @MinLength(1)
  @MaxLength(80)
  @Matches(/\S/)
  category!: string;

  @IsOptional()
  @ValidateNested()
  @Type(() => ItemNutritionDto)
  nutrition?: ItemNutritionDto;

  @IsOptional()
  @IsEnum(NutritionSource)
  nutritionSource?: NutritionSource;

  @IsOptional()
  @IsEnum(BeanSpecies)
  beanSpecies?: BeanSpecies | null;

  @IsOptional()
  @IsEnum(RoastLevel)
  roastLevel?: RoastLevel | null;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  process?: string | null;

  @IsOptional()
  @IsEnum(ProcessMethod)
  processMethod?: ProcessMethod | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(6000)
  altitudeMaslMin?: number | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(6000)
  altitudeMaslMax?: number | null;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  variety?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  origin?: string | null;
}

export class UpdateInventoryItemDto {
  @IsOptional()
  @IsEnum(InventoryItemType)
  type?: InventoryItemType;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(160)
  @Matches(/\S/)
  name?: string;

  @IsOptional()
  @IsEnum(InventoryUnit)
  baseUnit?: InventoryUnit;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(40)
  packageLabel?: string;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(100000000)
  packageQuantity?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(3650)
  openedShelfLifeDays?: number | null;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0)
  @Max(99999999999.999)
  reorderLevel?: number;

  @IsOptional()
  @IsBoolean()
  isActive?: boolean;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  category?: string;

  @IsOptional()
  @IsBoolean()
  clearNutrition?: boolean;

  @IsOptional()
  @ValidateNested()
  @Type(() => ItemNutritionDto)
  nutrition?: ItemNutritionDto;

  @IsOptional()
  @IsEnum(NutritionSource)
  nutritionSource?: NutritionSource;

  @IsOptional()
  @IsEnum(BeanSpecies)
  beanSpecies?: BeanSpecies | null;

  @IsOptional()
  @IsEnum(RoastLevel)
  roastLevel?: RoastLevel | null;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  process?: string | null;

  @IsOptional()
  @IsEnum(ProcessMethod)
  processMethod?: ProcessMethod | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(6000)
  altitudeMaslMin?: number | null;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(6000)
  altitudeMaslMax?: number | null;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  variety?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  origin?: string | null;
}

export class CreateSupplierDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  code!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(160)
  name!: string;

  @IsOptional()
  @IsString()
  @MaxLength(40)
  phone?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;
}

export class ReceiptLineDto {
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

export class CreateGoodsReceiptDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsString()
  @MinLength(1)
  @MaxLength(80)
  supplierId!: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  reference?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => ReceiptLineDto)
  lines!: ReceiptLineDto[];
}

export class ManualStockReceiptLineDto {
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
  totalCost!: number;
}

export class CreateManualStockReceiptDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  reference?: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => ManualStockReceiptLineDto)
  lines!: ManualStockReceiptLineDto[];
}

export class OpenInventoryPackageDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;
}

export class ReceiveInventoryPackagesDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsInt()
  @Min(1)
  @Max(1000000)
  packageCount!: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  unitCost?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  packageCost?: number;

  @IsOptional()
  @IsDateString()
  supplierExpiresAt?: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  reference?: string;
}

export class DiscardInventoryPackageDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(1000000)
  packageCount?: number;

  @IsString()
  @MinLength(3)
  @MaxLength(300)
  reason!: string;
}

export class StockAdjustmentDto {
  @IsString()
  @MinLength(8)
  @MaxLength(100)
  idempotencyKey!: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(-100000000)
  @Max(100000000)
  quantityDelta!: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  unitCostOverride?: number;

  @IsString()
  @MinLength(3)
  @MaxLength(300)
  reason!: string;
}

export class RecipeLineDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  inventoryItemId!: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  modifierId?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  replacesInventoryItemId?: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(1000000)
  quantity!: number;
}

export class RecipeComponentDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  recipeId!: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(1000000)
  quantity!: number;
}

export class RecipeModifierPriceOverrideDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  modifierId!: string;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  priceAdjustmentOverride!: number | null;
}

export class RecipeModifierGroupDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  groupId!: string;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(30)
  @IsString({ each: true })
  @MaxLength(80, { each: true })
  modifierIds!: string[];

  @IsBoolean()
  required!: boolean;

  @IsInt()
  @Min(0)
  @Max(20)
  minSelections!: number;

  @IsInt()
  @Min(1)
  @Max(20)
  maxSelections!: number;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @IsString({ each: true })
  priceOverrideModifierIds?: string[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => RecipeModifierPriceOverrideDto)
  priceOverrides?: RecipeModifierPriceOverrideDto[];
}

export class RecipeSizeVariantLineDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  inventoryItemId?: string;

  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  recipeId?: string;

  @IsNumber({ maxDecimalPlaces: 3 })
  @Min(0.001)
  @Max(1000000)
  quantity!: number;
}

export class RecipeSizeVariantDto {
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  @Matches(/\S/)
  name!: string;

  @IsOptional()
  @IsInt()
  @Min(-100000000)
  @Max(100000000)
  priceAdjustment?: number;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(2147483647)
  manualHpp?: number | null;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(5000)
  servingMl?: number | null;

  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RecipeSizeVariantLineDto)
  lines!: RecipeSizeVariantLineDto[];
}

export class SaveInventoryRecipeDto {
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(30)
  @ValidateNested({ each: true })
  @Type(() => RecipeModifierGroupDto)
  modifierGroups?: RecipeModifierGroupDto[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(20)
  @ValidateNested({ each: true })
  @Type(() => RecipeSizeVariantDto)
  sizeVariants?: RecipeSizeVariantDto[];

  @IsString()
  @MinLength(1)
  @MaxLength(160)
  @Matches(/\S/)
  name!: string;

  @IsOptional()
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  @Matches(/\S/)
  category?: string;

  @IsOptional()
  @IsString()
  @MaxLength(80)
  menuCode?: string;

  @IsOptional()
  @IsBoolean()
  createMenu?: boolean;

  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(99)
  targetMarginPercent?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.1)
  @Max(1000)
  targetYieldMl?: number | null;

  @IsOptional()
  @IsUUID()
  brewBaseId?: string | null;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(2147483647)
  manualHpp?: number | null;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(2147483647)
  salePrice?: number | null;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RecipeLineDto)
  lines?: RecipeLineDto[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RecipeComponentDto)
  components?: RecipeComponentDto[];
}

export class SaveBrewBaseDto {
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  @Matches(/\S/)
  name!: string;

  @IsUUID()
  inventoryItemId!: string;

  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.1)
  @Max(200)
  doseGram!: number;

  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.1)
  @Max(500)
  yieldMl!: number;

  @IsOptional()
  @IsEnum(BrewMethod)
  method?: BrewMethod;
}

export class UpdateBrewBaseDto {
  @IsOptional()
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @MinLength(1)
  @MaxLength(80)
  @Matches(/\S/)
  name?: string;

  @IsOptional()
  @IsUUID()
  inventoryItemId?: string;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.1)
  @Max(200)
  doseGram?: number;

  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.1)
  @Max(500)
  yieldMl?: number;

  @IsOptional()
  @IsEnum(BrewMethod)
  method?: BrewMethod;

  @IsOptional()
  @IsBoolean()
  isActive?: boolean;
}

export class ReplaceRecipeDto {
  @IsArray()
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RecipeLineDto)
  lines!: RecipeLineDto[];

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(100)
  @ValidateNested({ each: true })
  @Type(() => RecipeComponentDto)
  components?: RecipeComponentDto[];
}
