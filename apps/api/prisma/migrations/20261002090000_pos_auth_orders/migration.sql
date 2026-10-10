CREATE TYPE "UserRole" AS ENUM ('OWNER', 'BARISTA');
CREATE TYPE "MenuItemStatus" AS ENUM ('ACTIVE', 'INACTIVE');
CREATE TYPE "FulfillmentStatus" AS ENUM ('PROCESSING', 'COMPLETED');
CREATE TYPE "PaymentMethod" AS ENUM ('CASH', 'QRIS');

CREATE TABLE "outlets" (
  "id" UUID NOT NULL,
  "name" TEXT NOT NULL,
  "timezone" TEXT NOT NULL DEFAULT 'Asia/Jakarta',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "outlets_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "users" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "name" TEXT NOT NULL,
  "email" TEXT NOT NULL,
  "password_hash" TEXT NOT NULL,
  "role" "UserRole" NOT NULL,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "users_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "menu_items" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "code" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "price" DECIMAL(12,2) NOT NULL,
  "status" "MenuItemStatus" NOT NULL DEFAULT 'ACTIVE',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "menu_items_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "auth_sessions" (
  "token_hash" TEXT NOT NULL,
  "user_id" UUID NOT NULL,
  "expires_at" TIMESTAMP(3) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "auth_sessions_pkey" PRIMARY KEY ("token_hash")
);

CREATE TABLE "orders" (
  "id" UUID NOT NULL,
  "outlet_id" UUID NOT NULL,
  "idempotency_key" TEXT NOT NULL,
  "idempotency_hash" TEXT NOT NULL,
  "fulfillment_status" "FulfillmentStatus" NOT NULL DEFAULT 'PROCESSING',
  "payment_method" "PaymentMethod" NOT NULL,
  "currency" CHAR(3) NOT NULL DEFAULT 'IDR',
  "subtotal_amount" INTEGER NOT NULL,
  "discount_amount" INTEGER NOT NULL DEFAULT 0,
  "service_charge" INTEGER NOT NULL DEFAULT 0,
  "tax_amount" INTEGER NOT NULL DEFAULT 0,
  "total_amount" INTEGER NOT NULL,
  "amount_received" INTEGER,
  "change_amount" INTEGER,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "orders_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "order_lines" (
  "id" UUID NOT NULL,
  "order_id" UUID NOT NULL,
  "product_id" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "quantity" INTEGER NOT NULL,
  "unit_price" INTEGER NOT NULL,
  "total" INTEGER NOT NULL,
  "options" JSONB NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "order_lines_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "users_email_key" ON "users"("email");
CREATE INDEX "users_outlet_id_role_idx" ON "users"("outlet_id", "role");
CREATE UNIQUE INDEX "menu_items_outlet_id_code_key" ON "menu_items"("outlet_id", "code");
CREATE INDEX "menu_items_outlet_id_status_idx" ON "menu_items"("outlet_id", "status");
CREATE INDEX "auth_sessions_user_id_expires_at_idx" ON "auth_sessions"("user_id", "expires_at");
CREATE UNIQUE INDEX "orders_outlet_id_idempotency_key_key" ON "orders"("outlet_id", "idempotency_key");
CREATE INDEX "orders_outlet_id_created_at_idx" ON "orders"("outlet_id", "created_at");
CREATE INDEX "order_lines_order_id_idx" ON "order_lines"("order_id");

ALTER TABLE "users" ADD CONSTRAINT "users_outlet_id_fkey"
  FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "menu_items" ADD CONSTRAINT "menu_items_outlet_id_fkey"
  FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "auth_sessions" ADD CONSTRAINT "auth_sessions_user_id_fkey"
  FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "orders" ADD CONSTRAINT "orders_outlet_id_fkey"
  FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "order_lines" ADD CONSTRAINT "order_lines_order_id_fkey"
  FOREIGN KEY ("order_id") REFERENCES "orders"("id") ON DELETE CASCADE ON UPDATE CASCADE;
