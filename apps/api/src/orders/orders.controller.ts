import {
  Body,
  Controller,
  Get,
  Param,
  Patch,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { AuthenticatedRequest } from '../auth/auth.guard.js';
import { AuthGuard } from '../auth/auth.guard.js';
import { OwnerGuard } from '../auth/owner.guard.js';
import {
  CreateFinancialEventDto,
  CreateOrderDto,
  ListOrdersQueryDto,
  QuoteDiscountDto,
  UpdateFulfillmentDto,
} from './order.dto.js';
import { OrdersService } from './orders.service.js';

@Controller('orders')
@UseGuards(AuthGuard)
export class OrdersController {
  constructor(private readonly orders: OrdersService) {}

  @Post('discount-quote')
  quoteDiscount(
    @Req() request: AuthenticatedRequest,
    @Body() input: QuoteDiscountDto,
  ) {
    return this.orders.calculateDiscount(request.identity.outletId, input);
  }

  @Post()
  create(@Req() request: AuthenticatedRequest, @Body() input: CreateOrderDto) {
    return this.orders.create(
      request.identity.outletId,
      input,
      request.identity.userId,
    );
  }

  @Post(':id/void')
  @UseGuards(OwnerGuard)
  voidOrder(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: CreateFinancialEventDto,
  ) {
    return this.orders.voidOrder(
      request.identity.outletId,
      id,
      request.identity.userId,
      input,
    );
  }

  @Post(':id/refunds')
  @UseGuards(OwnerGuard)
  refundOrder(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: CreateFinancialEventDto,
  ) {
    return this.orders.refundOrder(
      request.identity.outletId,
      id,
      request.identity.userId,
      input,
    );
  }

  @Get()
  list(
    @Req() request: AuthenticatedRequest,
    @Query() query: ListOrdersQueryDto,
  ) {
    return this.orders.list(request.identity.outletId, query);
  }

  @Patch(':id/fulfillment')
  updateFulfillment(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Body() input: UpdateFulfillmentDto,
  ) {
    return this.orders.updateFulfillment(
      request.identity.outletId,
      id,
      input.fulfillmentStatus,
      request.identity.userId,
    );
  }
}
