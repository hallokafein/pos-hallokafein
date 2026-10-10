import { IsOptional, IsString, MaxLength } from 'class-validator';

export class ApplyDiscountDto {
  @IsOptional()
  @IsString()
  @MaxLength(80)
  discountPresetId?: string;
}
