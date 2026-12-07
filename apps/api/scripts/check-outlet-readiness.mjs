// Memeriksa kesiapan data satu outlet untuk evaluasi model.
// Hanya membaca; tidak menulis ke database dan tidak menampilkan kredensial.
//
// Jalankan dari apps/api:
//   node scripts/check-outlet-readiness.mjs "Feelin Coffee"

import dotenv from 'dotenv';
import pg from 'pg';

dotenv.config({ path: '.env.local', quiet: true });
dotenv.config({ path: '.env', quiet: true });

const args = process.argv.slice(2);
let portOverride;
const nameParts = [];
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === '--port') {
    portOverride = Number(args[index + 1]);
    index += 1;
  } else {
    nameParts.push(args[index]);
  }
}
const needle = nameParts.join(' ').trim();
if (!needle) {
  console.error('Sebutkan nama outlet, mis. node scripts/check-outlet-readiness.mjs "Feelin Coffee"');
  process.exit(1);
}
const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  console.error('DATABASE_URL tidak ditemukan di apps/api/.env.local atau apps/api/.env');
  process.exit(1);
}

const target = new URL(connectionString);
if (portOverride) target.port = String(portOverride);
const client = new pg.Client({ connectionString: target.toString() });
await client.connect();
console.log(`Koneksi : ${target.hostname}:${target.port}${target.pathname}`);

const { rows: outlets } = await client.query(
  `select id, name, timezone, created_at::text as created_at
     from outlets
    where name ilike '%' || $1 || '%'
    order by name`,
  [needle],
);

if (outlets.length === 0) {
  console.log(`Tidak ada outlet dengan nama mengandung "${needle}".`);
  await client.end();
  process.exit(0);
}
if (outlets.length > 1) {
  console.log(`Ada ${outlets.length} outlet yang cocok; pilih satu dengan nama lebih spesifik:`);
  for (const outlet of outlets) console.log(`  - ${outlet.name} (${outlet.id})`);
  await client.end();
  process.exit(0);
}

const outlet = outlets[0];
console.log(`Outlet    : ${outlet.name}`);
console.log(`Timezone  : ${outlet.timezone}`);
console.log(`Dibuat    : ${outlet.created_at.slice(0, 10)}`);

const { rows: orderSummary } = await client.query(
  `select count(*)::int as orders,
          count(distinct local_day)::int as days,
          min(local_day) as first_day,
          max(local_day) as last_day
     from orders
    where outlet_id = $1`,
  [outlet.id],
);
const orders = orderSummary[0];
console.log(
  `Order     : ${orders.orders} transaksi pada ${orders.days} hari` +
    (orders.orders > 0 ? ` (${orders.first_day} s.d. ${orders.last_day})` : ''),
);

const { rows: movementSummary } = await client.query(
  `select count(*)::int as movements,
          count(distinct (created_at at time zone $2)::date)::int as days,
          min((created_at at time zone $2)::date)::text as first_day,
          max((created_at at time zone $2)::date)::text as last_day
     from stock_movements
    where outlet_id = $1 and kind = 'SALE_CONSUMPTION'`,
  [outlet.id, outlet.timezone],
);
const movements = movementSummary[0];
console.log(
  `Pemakaian : ${movements.movements} mutasi SALE_CONSUMPTION pada ${movements.days} hari` +
    (movements.movements > 0 ? ` (${movements.first_day} s.d. ${movements.last_day})` : ''),
);

const { rows: items } = await client.query(
  `select ii.code, ii.name, ii.base_unit::text as unit, ii.is_active,
          ii.on_hand::float8 as on_hand, ii.reorder_level::float8 as reorder_level,
          count(distinct (sm.created_at at time zone $2)::date)::int as usage_days,
          min((sm.created_at at time zone $2)::date)::text as first_day,
          max((sm.created_at at time zone $2)::date)::text as last_day,
          coalesce(sum(-sm.quantity_delta), 0)::float8 as consumed
     from inventory_items ii
     left join stock_movements sm
       on sm.inventory_item_id = ii.id
      and sm.outlet_id = ii.outlet_id
      and sm.kind = 'SALE_CONSUMPTION'
    where ii.outlet_id = $1
    group by ii.id, ii.code, ii.name, ii.base_unit, ii.is_active,
             ii.on_hand, ii.reorder_level
    order by usage_days desc, ii.code`,
  [outlet.id, outlet.timezone],
);

const spanDays = (first, last) =>
  first && last ? Math.round((Date.parse(last) - Date.parse(first)) / 86400000) + 1 : 0;

const classify = (item) => {
  const span = spanDays(item.first_day, item.last_day);
  if (item.usage_days < 14) return 'BELUM (pemakaian < 14 hari)';
  if (span >= 71) return '3-fold (71+ hari)';
  if (span >= 43) return '1-fold (43-70 hari)';
  if (span >= 29) return 'forecast saja';
  return `BELUM (span ${span} hari)`;
};

console.log('\nBahan (aktif dan nonaktif):');
console.log(
  'Kode'.padEnd(16) +
    'Hari pakai'.padStart(10) +
    'Span'.padStart(6) +
    '  Rentang'.padEnd(25) +
    'Status',
);
for (const item of items) {
  const span = spanDays(item.first_day, item.last_day);
  const range = item.first_day ? `${item.first_day}..${item.last_day}` : '-';
  console.log(
    String(item.code).padEnd(16) +
      String(item.usage_days).padStart(10) +
      String(span).padStart(6) +
      `  ${range.padEnd(23)}` +
      `${classify(item)}${item.is_active ? '' : ' [nonaktif]'}`,
  );
}

const active = items.filter((item) => item.is_active);
const counts = {
  three: active.filter((item) => item.usage_days >= 14 && spanDays(item.first_day, item.last_day) >= 71).length,
  one: active.filter((item) => {
    const span = spanDays(item.first_day, item.last_day);
    return item.usage_days >= 14 && span >= 43 && span < 71;
  }).length,
  forecast: active.filter((item) => {
    const span = spanDays(item.first_day, item.last_day);
    return item.usage_days >= 14 && span >= 29 && span < 43;
  }).length,
  insufficient: active.filter((item) => {
    const span = spanDays(item.first_day, item.last_day);
    return item.usage_days < 14 || span < 29;
  }).length,
};

console.log('\nRingkasan bahan aktif:');
console.log(`  Siap evaluasi 3 fold : ${counts.three}`);
console.log(`  Hanya 1 fold        : ${counts.one}`);
console.log(`  Hanya forecast      : ${counts.forecast}`);
console.log(`  Belum cukup         : ${counts.insufficient}`);
console.log(`  Total aktif         : ${active.length}`);
console.log(
  `  Reorder level > 0   : ${active.filter((item) => item.reorder_level > 0).length}`,
);
console.log(
  '\nAmbang: forecast 29 hari kalender, evaluasi 1 fold 43 hari, evaluasi 3 fold 71 hari; minimal 14 hari ada pemakaian.',
);

await client.end();
