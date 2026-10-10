import {
  IsEmail,
  IsIn,
  IsNumberString,
  IsString,
  MaxLength,
  MinLength,
} from 'class-validator';

export class LoginDto {
  @IsEmail()
  @MaxLength(254)
  email!: string;

  @IsString()
  @MinLength(12)
  @MaxLength(128)
  password!: string;
}

export class OwnerModeDto {
  @IsNumberString()
  @MinLength(6)
  @MaxLength(12)
  pin!: string;
}

export class CreateStaffDto {
  @IsEmail()
  @MaxLength(254)
  email!: string;

  @IsString()
  @MinLength(12)
  @MaxLength(128)
  password!: string;

  @IsString()
  @MinLength(2)
  @MaxLength(120)
  name!: string;

  @IsIn(['BARISTA'])
  role!: 'BARISTA';
}

export class CreateOutletDto {
  @IsString()
  @MinLength(2)
  @MaxLength(120)
  outletName!: string;

  @IsString()
  @MinLength(2)
  @MaxLength(120)
  ownerName!: string;

  @IsEmail()
  @MaxLength(254)
  email!: string;

  @IsString()
  @MinLength(12)
  @MaxLength(128)
  password!: string;

  @IsNumberString()
  @MinLength(6)
  @MaxLength(12)
  ownerPin!: string;
}

export class BootstrapDto extends LoginDto {
  @IsString()
  @MinLength(24)
  @MaxLength(256)
  bootstrapSecret!: string;

  @IsString()
  @MinLength(2)
  @MaxLength(120)
  outletName!: string;

  @IsString()
  @MinLength(2)
  @MaxLength(120)
  ownerName!: string;
}
