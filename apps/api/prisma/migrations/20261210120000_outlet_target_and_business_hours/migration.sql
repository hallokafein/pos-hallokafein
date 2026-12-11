-- Target omzet harian dan jam buka outlet.

-- CreateTable
CREATE TABLE "outlet_revenue_targets" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "effective_from" DATE NOT NULL,
    "amount" INTEGER NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "outlet_revenue_targets_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "outlet_business_hours" (
    "id" UUID NOT NULL,
    "outlet_id" UUID NOT NULL,
    "weekday" INTEGER NOT NULL,
    "is_closed" BOOLEAN NOT NULL DEFAULT false,
    "open_minute" INTEGER NOT NULL DEFAULT 0,
    "close_minute" INTEGER NOT NULL DEFAULT 0,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "outlet_business_hours_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "outlet_revenue_targets_outlet_id_effective_from_key" ON "outlet_revenue_targets"("outlet_id", "effective_from");

-- CreateIndex
CREATE UNIQUE INDEX "outlet_business_hours_outlet_id_weekday_key" ON "outlet_business_hours"("outlet_id", "weekday");

-- AddForeignKey
ALTER TABLE "outlet_revenue_targets" ADD CONSTRAINT "outlet_revenue_targets_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "outlet_business_hours" ADD CONSTRAINT "outlet_business_hours_outlet_id_fkey" FOREIGN KEY ("outlet_id") REFERENCES "outlets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
